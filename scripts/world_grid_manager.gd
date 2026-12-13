# world_grid_manager.gd
# 世界场景（inn 以外的所有可放置场景）的统一地图格服务。
#
# 设计原则：
# - 世界放置物的格标准与 inn 完全一致：菱形格（x 右下、y 左下），
#   PlaceableData.footprint 的 (x, y) 在 inn 和世界场景里语义相同。
# - FarmManager 的 STACKED 地图格只用于地形/作物查询，通过菱形 <-> STACKED 转换。
# - 本管理器只负责：格占位、占位物识别、放置校验、地形/种植查询、存档。
# - 作物生长仍归 FarmManager；这里只把作物当作一种占位物（kind = "plant"）来查询。
# - 每个世界场景一个 WorldGrid，按 scene_file_path 区分，inn 不在这里管理。
#
# 坐标约定：
# - “格”= inn 的菱形格；cell 中心 = 视觉 TileMap 格中心。
# - local 坐标是参考 TileMapLayer 的局部坐标；global 坐标是场景世界坐标。
# - 世界放置物的 anchor/cells/footprint 一律使用菱形格坐标。
extends Node

signal object_placed(scene_id: String, obj: WorldGridObject)
signal object_removed(scene_id: String, obj: WorldGridObject)
signal grid_changed(scene_id: String)

const SAVE_PATH: String = "user://world_grid.json"
const SAVE_VERSION: int = 2
const PLACEABLE_DIR: String = "res://resources/objects_placeables"

var _grids: Dictionary = {}          # scene_id -> WorldGrid
var _active_scene_id: String = ""
var _disk_loaded: bool = false
# 本次运行进入过（configure/attach）的世界场景，保存时会写入这些场景
var _registered_scenes: Dictionary = {}
# 存档文件里已经出现过的场景（用于判断是否要放默认 ToolShed）
var _initialized_scenes: Dictionary = {}
var _world_placeables: Array[PlaceableData] = []
var _world_placeables_loaded: bool = false

# ==================== 场景 / 配置 ====================
# 场景协调器在进入世界场景时调用一次：
# - 由本管理器负责配置 FarmManager（地形层/作物容器），保证坐标参考层一致
# - 创建/加载该场景的 WorldGrid
func configure(scene_id: String, plantable_layers: Array[War3TileMapLayer], crops_container: Node2D) -> bool:
	var id := scene_id if not scene_id.is_empty() else current_scene_id()
	_active_scene_id = id
	_ensure_disk_loaded()
	var ok := FarmManager.configure(plantable_layers, crops_container)
	_register_scene(id)
	get_grid(id)
	return ok

# 如果 FarmManager 已经由别处 configure，可以直接用这个挂接当前场景。
func attach_scene(scene_id: String) -> void:
	var id := scene_id if not scene_id.is_empty() else current_scene_id()
	_active_scene_id = id
	_ensure_disk_loaded()
	_register_scene(id)
	get_grid(id)

func _register_scene(scene_id: String) -> void:
	if not scene_id.is_empty():
		_registered_scenes[scene_id] = true

func is_scene_initialized(scene_id: String) -> bool:
	_ensure_disk_loaded()
	return _initialized_scenes.has(scene_id)

# 世界可放置物：Category.WORLD 的资源，由世界建造面板使用。
func get_world_placeables() -> Array[PlaceableData]:
	if not _world_placeables_loaded:
		_load_world_placeables()
	return _world_placeables

func _load_world_placeables() -> void:
	_world_placeables_loaded = true
	_world_placeables.clear()
	var dir := DirAccess.open(PLACEABLE_DIR)
	if dir == null:
		push_warning("WorldGridManager: 无法读取可放置物目录 %s" % PLACEABLE_DIR)
		return
	for file_name in dir.get_files():
		if not file_name.ends_with(".tres"):
			continue
		var res = load(PLACEABLE_DIR + "/" + file_name)
		if res is PlaceableData:
			var data := res as PlaceableData
			if data.buildable and data.category == PlaceableData.Category.WORLD:
				_world_placeables.append(data)
	_world_placeables.sort_custom(func(a: PlaceableData, b: PlaceableData) -> bool:
		return a.itemId < b.itemId
	)

func get_active_scene_id() -> String:
	return _active_scene_id

func current_scene_id() -> String:
	var scene := get_tree().current_scene
	if scene != null and not scene.scene_file_path.is_empty():
		return scene.scene_file_path
	return ""

func is_configured() -> bool:
	return FarmManager.is_configured

func get_grid(scene_id: String = "") -> WorldGrid:
	_ensure_disk_loaded()
	var id := _resolve_scene_id(scene_id)
	if id.is_empty():
		return null
	if not _grids.has(id):
		var grid := WorldGrid.new()
		grid.scene_id = id
		grid.changed.connect(func() -> void: grid_changed.emit(id))
		_grids[id] = grid
	return _grids[id]

func set_bounds(scene_id: String, rect: Rect2i) -> void:
	var grid := get_grid(scene_id)
	if grid != null:
		grid.set_bounds(rect)

func _resolve_scene_id(scene_id: String) -> String:
	if not scene_id.is_empty():
		return scene_id
	if not _active_scene_id.is_empty():
		return _active_scene_id
	return current_scene_id()

# ==================== 坐标标准（与 inn 完全一致的菱形格） ====================
# 世界放置物的 anchor/cells/footprint 一律使用 inn 的菱形格：
#   x +1 = 屏幕右下 (16, 8)，y +1 = 屏幕左下 (-16, 8)
# FarmManager 的 STACKED 格只用于地形/作物查询，通过菱形 <-> STACKED 转换。
# 这样 PlaceableData.footprint 的 (x, y) 在 inn 和世界场景里语义完全一致。

func _reference() -> TileMapLayer:
	return FarmManager.get_reference_layer()

# 菱形格 -> FarmManager 使用的 STACKED 地图格
func cell_to_map_cell(cell: Vector2i) -> Vector2i:
	return InnManager.diamond_to_map_cell(cell)

# STACKED 地图格 -> 菱形格
func map_cell_to_cell(map_cell: Vector2i) -> Vector2i:
	return InnManager.map_cell_to_diamond(map_cell)

func local_to_cell(local_position: Vector2) -> Vector2i:
	var ref := _reference()
	if ref == null:
		return Vector2i.ZERO
	return InnManager.map_cell_to_diamond(ref.local_to_map(local_position))

func global_to_cell(global_position: Vector2) -> Vector2i:
	var ref := _reference()
	if ref == null:
		return Vector2i.ZERO
	return local_to_cell(ref.to_local(global_position))

func local_to_vertex(local_position: Vector2) -> Vector2i:
	return FarmManager.world_to_vertex(local_position)

func global_to_vertex(global_position: Vector2) -> Vector2i:
	var ref := _reference()
	if ref == null:
		return Vector2i.ZERO
	return FarmManager.world_to_vertex(ref.to_local(global_position))

func cell_to_vertex(cell: Vector2i) -> Vector2i:
	return FarmManager.cell_to_vertex(InnManager.diamond_to_map_cell(cell))

func vertex_to_cell(vertex: Vector2i) -> Vector2i:
	return InnManager.map_cell_to_diamond(FarmManager.vertex_to_cell(vertex))

func vertex_to_local(vertex: Vector2i) -> Vector2:
	return FarmManager.vertex_to_local(vertex)

func vertex_to_global(vertex: Vector2i) -> Vector2:
	return FarmManager.vertex_to_global(vertex)

# 菱形格中心（视觉 TileMap 格中心）的参考层局部坐标
func cell_to_local(cell: Vector2i) -> Vector2:
	var ref := _reference()
	if ref == null:
		return Vector2.ZERO
	return ref.map_to_local(InnManager.diamond_to_map_cell(cell))

func cell_to_global(cell: Vector2i) -> Vector2:
	var ref := _reference()
	if ref == null:
		return Vector2.ZERO
	return ref.to_global(cell_to_local(cell))

func canonicalize_vertex(vertex: Vector2i) -> Vector2i:
	return FarmManager.canonicalize_vertex(vertex)

func get_vertex_cells(vertex: Vector2i) -> Array:
	return FarmManager.get_vertex_cells(vertex)

# ==================== 地形 / 种植查询（转发 FarmManager） ====================
func has_terrain_at_vertex(layer_name: String, vertex: Vector2i, terrain_id: int) -> bool:
	return FarmManager.has_terrain_at_vertex(layer_name, vertex, terrain_id)

func set_terrain_at_vertex(layer_name: String, vertex: Vector2i, terrain_id: int) -> bool:
	return FarmManager.set_terrain_at_vertex(layer_name, vertex, terrain_id)

func is_plantable_vertex(vertex: Vector2i) -> bool:
	return FarmManager.is_plantable_vertex(vertex)

func is_plantable_cell(cell: Vector2i) -> bool:
	return FarmManager.is_plantable_vertex(cell_to_vertex(cell))

func get_terrain_layer_names() -> Array[String]:
	return FarmManager.get_terrain_layer_names()

func has_crop_at_cell(cell: Vector2i) -> bool:
	if not FarmManager.is_configured:
		return false
	return FarmManager.hasCrop(cell_to_vertex(cell))

# ==================== 占位查询 ====================
# 返回该逻辑格上的占位物：优先家具/建筑，其次是 FarmManager 里的作物。
func occupant_at(cell: Vector2i, scene_id: String = "") -> WorldGridObject:
	var grid := get_grid(scene_id)
	if grid != null:
		var obj := grid.occupant_at(cell)
		if obj != null:
			return obj
	return _plant_at_cell(cell, scene_id)

func is_cell_free(cell: Vector2i, scene_id: String = "") -> bool:
	return occupant_at(cell, scene_id) == null

func can_place_cells(cells: Array[Vector2i], scene_id: String = "") -> bool:
	var grid := get_grid(scene_id)
	if grid == null:
		return false
	for cell in cells:
		if grid.has_bounds() and not grid.is_inside(cell):
			return false
		if not is_cell_free(cell, scene_id):
			return false
	return true

func get_objects(scene_id: String = "") -> Array:
	var grid := get_grid(scene_id)
	if grid == null:
		return []
	return grid.get_objects()

# 给调试/UI 用：一次性拿到某格的所有信息
func get_cell_info(cell: Vector2i, scene_id: String = "") -> Dictionary:
	var obj := occupant_at(cell, scene_id)
	return {
		"cell": cell,
		"global": cell_to_global(cell),
		"occupant": obj,
		"kind": obj.kind if obj != null else &"",
		"free": obj == null,
		"plantable": is_plantable_cell(cell),
	}

func _plant_at_cell(cell: Vector2i, scene_id: String = "") -> WorldGridObject:
	if not FarmManager.is_configured:
		return null
	var vertex := cell_to_vertex(cell)
	if not FarmManager.hasCrop(vertex):
		return null
	var crop = FarmManager.getCropAt(vertex)
	var obj := WorldGridObject.new()
	obj.scene_id = _resolve_scene_id(scene_id)
	obj.kind = &"plant"
	obj.anchor = cell
	obj.cells = [cell]
	obj.footprint = Vector2i.ONE
	obj.data = crop.plantData if crop != null else null
	if obj.data is Resource:
		obj.data_path = (obj.data as Resource).resource_path
	obj.meta = {"vertex_x": vertex.x, "vertex_y": vertex.y}
	return obj

# ==================== 放置 / 移除 ====================
func cells_for_footprint(anchor: Vector2i, footprint: Vector2i, mirrored: bool = false) -> Array[Vector2i]:
	var fp := Vector2i(maxi(1, footprint.x), maxi(1, footprint.y))
	var size := Vector2i(fp.y, fp.x) if mirrored else fp
	var cells: Array[Vector2i] = []
	for dx in range(size.x):
		for dy in range(size.y):
			cells.append(anchor + Vector2i(dx, dy))
	return cells

func _bounds_size(cells: Array[Vector2i]) -> Vector2i:
	if cells.is_empty():
		return Vector2i.ONE
	var min_cell := cells[0]
	var max_cell := cells[0]
	for cell in cells:
		min_cell.x = mini(min_cell.x, cell.x)
		min_cell.y = mini(min_cell.y, cell.y)
		max_cell.x = maxi(max_cell.x, cell.x)
		max_cell.y = maxi(max_cell.y, cell.y)
	return Vector2i(maxi(1, max_cell.x - min_cell.x + 1), maxi(1, max_cell.y - min_cell.y + 1))

# 按 footprint 放置一个世界物件；成功返回 WorldGridObject，失败返回 null。
func place_footprint(
		anchor: Vector2i,
		footprint: Vector2i,
		item_id: int,
		kind: StringName = &"furniture",
		data: Variant = null,
		mirrored: bool = false,
		meta: Dictionary = {},
		scene_id: String = ""
) -> WorldGridObject:
	var cells := cells_for_footprint(anchor, footprint, mirrored)
	var obj := place_cells(anchor, cells, item_id, kind, data, mirrored, meta, scene_id)
	if obj != null:
		obj.footprint = Vector2i(maxi(1, footprint.x), maxi(1, footprint.y))
	return obj

# 直接按给定格子放置（用于不规则占地/预生成的占位）。
func place_cells(
		anchor: Vector2i,
		cells: Array[Vector2i],
		item_id: int,
		kind: StringName = &"furniture",
		data: Variant = null,
		mirrored: bool = false,
		meta: Dictionary = {},
		scene_id: String = ""
) -> WorldGridObject:
	var grid := get_grid(scene_id)
	if grid == null or cells.is_empty():
		return null
	if not can_place_cells(cells, scene_id):
		return null

	var obj := WorldGridObject.new()
	obj.scene_id = _resolve_scene_id(scene_id)
	obj.item_id = item_id
	obj.kind = kind
	obj.anchor = anchor
	obj.cells = cells.duplicate()
	obj.footprint = _bounds_size(cells)
	obj.mirrored = mirrored
	obj.data = data
	if data is Resource:
		obj.data_path = (data as Resource).resource_path
	obj.meta = meta.duplicate(true)
	if not grid.add_object(obj):
		return null
	object_placed.emit(obj.scene_id, obj)
	return obj

func remove_object(obj: WorldGridObject, scene_id: String = "") -> bool:
	var grid := get_grid(scene_id)
	if grid == null or obj == null:
		return false
	if not grid.remove_object(obj):
		return false
	object_removed.emit(obj.scene_id, obj)
	return true

func remove_at_cell(cell: Vector2i, scene_id: String = "") -> bool:
	var grid := get_grid(scene_id)
	if grid == null:
		return false
	var obj := grid.occupant_at(cell)
	if obj == null:
		return false
	return remove_object(obj, scene_id)

# ==================== 存档 ====================
func _ensure_disk_loaded() -> void:
	if _disk_loaded:
		return
	_disk_loaded = true
	_read_save_file()

func _read_save_file() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		push_warning("WorldGridManager: 无法读取 %s" % SAVE_PATH)
		return
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_warning("WorldGridManager: 存档格式无效")
		return
	var saved_version := int((parsed as Dictionary).get("version", 1))
	if saved_version < 2:
		# v1 使用 FarmManager 的 STACKED 格；v2 改为与 inn 一致的菱形格。
		push_warning("WorldGridManager: 旧版网格坐标存档（v%d），已忽略 %s" % [saved_version, SAVE_PATH])
		return
	var scenes: Variant = (parsed as Dictionary).get("scenes", {})
	if not (scenes is Dictionary):
		return
	for id in (scenes as Dictionary).keys():
		var entry: Variant = (scenes as Dictionary)[id]
		if not (entry is Dictionary):
			continue
		var grid := WorldGrid.new()
		grid.scene_id = String(id)
		grid.from_dict(entry)
		grid.changed.connect(func() -> void: grid_changed.emit(String(id)))
		_grids[String(id)] = grid
		_initialized_scenes[String(id)] = true

func save_all() -> bool:
	_ensure_disk_loaded()
	var scenes: Dictionary = {}
	# 保存进入过的场景（即使为空也要保留，避免下次把默认 ToolShed 又放回来）
	for id in _registered_scenes.keys():
		var grid := get_grid(String(id))
		if grid == null:
			continue
		scenes[id] = grid.to_dict()
	# 防御：也带上非空但未注册的网格
	for id in _grids.keys():
		if scenes.has(id):
			continue
		var grid: WorldGrid = _grids[id]
		if not grid.is_empty() or grid.has_bounds():
			scenes[id] = grid.to_dict()
	var data := {
		"version": SAVE_VERSION,
		"scenes": scenes,
	}
	var tmp_path := SAVE_PATH + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		push_error("WorldGridManager: 无法写入 %s" % tmp_path)
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()

	var save_global := ProjectSettings.globalize_path(SAVE_PATH)
	var tmp_global := ProjectSettings.globalize_path(tmp_path)
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(save_global)
	var err := DirAccess.rename_absolute(tmp_global, save_global)
	if err != OK:
		push_error("WorldGridManager: 无法替换存档 %s (err=%d)" % [SAVE_PATH, err])
		return false
	# 本次运行内也标记为已初始化，避免删空后再次进入场景又补默认 ToolShed
	for id in scenes.keys():
		_initialized_scenes[String(id)] = true
	return true
