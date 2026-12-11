# farm_manager.gd
# 全局农场管理器 - 管理作物种植、生长、收获与持久化
extends Node

class CropData:
	var position: Vector2i
	var plantData: PlantData
	var currentStage: int = 0
	var growthProgress: int = 0
	var isMature: bool = false
	var isWithered: bool = false
	var matureDays: int = 0
	var cropNode: Node2D
	var harvestCount: int = 0

signal cropPlanted(position: Vector2i)
signal cropHarvested(position: Vector2i)
signal cropWithered(position: Vector2i)
signal configured

const SAVE_PATH: String = "user://farm_save.json"
const SAVE_VERSION: int = 1

var cropMap: Dictionary = {}
# layer_name -> vertex_key -> { "masks": { Vector2i: Array[int] } }
# 记录被工具挖开、可再恢复的角点，以及挖开前 4 个格子的原始掩码
var _dug_vertices: Dictionary = {}

var plantableLayers: Array[War3TileMapLayer] = []
var referenceLayer: TileMapLayer = null
var tilemapLayer: War3TileMapLayer = null

var cropsContainer: Node2D = null

# 由游戏场景显式调用 configure() 注入引用后置为 true
var is_configured: bool = false

const CROP_SCENE = "res://scenes/objects/plants/crop.tscn"

# 种植范围：以玩家所在格为中心的 3×3 菱形（等轴视角）。
# 先转换到项目的菱形坐标，再取 ±1 的 3×3，最后转回 TileMapLayer 的 STACKED 坐标。
const PLANTING_RADIUS: int = 1

# 主地图地形层使用的 terrain 编号（custom_tilesets.tres）
const WORLD_TERRAIN_DIRT: int = 1
const WORLD_TERRAIN_GRASS: int = 2

# 与 war3tilemaplayer 编辑器插件一致的等轴测四角掩码表
const ISO_CORNER_BITS: Array[int] = [
	TileSet.CELL_NEIGHBOR_LEFT_CORNER,
	TileSet.CELL_NEIGHBOR_TOP_CORNER,
	TileSet.CELL_NEIGHBOR_RIGHT_CORNER,
	TileSet.CELL_NEIGHBOR_BOTTOM_CORNER,
]
const ISO_CELL_MAP: Array[int] = [2, 3, 0, 1]
const ISO_OFFSET_EVEN: Dictionary = {
	0: [Vector2i(0, 0), Vector2i(-1, -1), Vector2i(0, -2), Vector2i(0, -1)],
	1: [Vector2i(0, 0), Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1)],
	2: [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(-1, 1)],
	3: [Vector2i(0, 0), Vector2i(-1, -1), Vector2i(-1, 0), Vector2i(-1, 1)],
}
const ISO_OFFSET_ODD: Dictionary = {
	0: [Vector2i(0, 0), Vector2i(0, -1), Vector2i(0, -2), Vector2i(1, -1)],
	1: [Vector2i(0, 0), Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1)],
	2: [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(1, 1)],
	3: [Vector2i(0, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)],
}

func get_planting_cells(player_grid: Vector2i) -> Array[Vector2i]:
	var center := InnManager.map_cell_to_diamond(player_grid)
	var cells: Array[Vector2i] = []
	for dx in range(-PLANTING_RADIUS, PLANTING_RADIUS + 1):
		for dy in range(-PLANTING_RADIUS, PLANTING_RADIUS + 1):
			cells.append(InnManager.diamond_to_map_cell(center + Vector2i(dx, dy)))
	return cells

# ==================== 初始化 ====================
func _ready():
	if not TimeManager.dayEnded.is_connected(_onDayEnd):
		TimeManager.dayEnded.connect(_onDayEnd)
	load_crops()

# 由游戏场景显式注入地形层与作物容器，避免按节点名递归扫描场景树。
# 注意：configure() 不会清空 cropMap，作物数据会跨场景保留；
# 旧场景里的作物节点已经随场景释放，这里会把它们重新挂到新的容器上。
func configure(plantable_layers: Array[War3TileMapLayer], crops_container: Node2D) -> bool:
	_dug_vertices.clear()
	plantableLayers.clear()
	for layer in plantable_layers:
		if is_instance_valid(layer):
			plantableLayers.append(layer)

	cropsContainer = crops_container

	if plantableLayers.is_empty():
		push_warning("FarmManager.configure: 未提供任何可种植地形层")
		is_configured = false
		return false

	# 确保每个地形容器都已创建角点子层
	for layer in plantableLayers:
		if not layer.has_all_corner_layers():
			layer.build_all_layers()

	# 选取第一个可用的角点子层作为网格坐标参考
	referenceLayer = null
	tilemapLayer = null
	for layer in plantableLayers:
		var subLayers = layer.get_corner_layers()
		if not subLayers.is_empty() and subLayers[0] is TileMapLayer:
			referenceLayer = subLayers[0]
			tilemapLayer = layer
			break

	is_configured = referenceLayer != null
	if is_configured:
		_restore_crop_nodes()
		configured.emit()
	return is_configured

# 只清理引用，保留 cropMap。离开种田场景（例如进入客栈）时调用。
func detach() -> void:
	for position in cropMap.keys():
		var crop = cropMap[position]
		if crop == null:
			continue
		if crop.cropNode and is_instance_valid(crop.cropNode):
			crop.cropNode.queue_free()
		crop.cropNode = null
	plantableLayers.clear()
	referenceLayer = null
	tilemapLayer = null
	cropsContainer = null
	_dug_vertices.clear()
	is_configured = false

# 场景切换后把已有作物重新实例化到新的 Crops 容器
func _restore_crop_nodes() -> void:
	for position in cropMap.keys():
		var crop = cropMap[position]
		if crop == null or not crop.plantData:
			continue
		if crop.cropNode and is_instance_valid(crop.cropNode):
			crop.cropNode.queue_free()
		crop.cropNode = _createCropNode(position, crop.plantData, crop.currentStage)
		if crop.cropNode:
			_updateDisplay(position)

# 完全重置：清理引用并丢弃所有作物数据与存档
func reset():
	detach()
	cropMap.clear()
	_dug_vertices.clear()
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))

# ==================== 地形检测 ====================
func isPlantable(gridPosition: Vector2i) -> bool:
	if not is_configured or plantableLayers.is_empty():
		return false

	var foundPlantable := false

	for war3Layer in plantableLayers:
		if not is_instance_valid(war3Layer):
			continue
		var subLayers = war3Layer.get_corner_layers()
		for sub in subLayers:
			if not is_instance_valid(sub):
				continue
			var tileData = sub.get_cell_tile_data(gridPosition)
			if not tileData:
				continue
			var groundType = tileData.get_custom_data("ground_type")
			if groundType == "dry_field" or groundType == "wet_field":
				foundPlantable = true
			else:
				return false

	return foundPlantable

# ==================== 距离检测 ====================
# 判定目标格是否在玩家可种植的菱形 3×3 范围内（含脚下一格）
func isWithinRange(playerGrid: Vector2i, targetGrid: Vector2i) -> bool:
	var delta := InnManager.map_cell_to_diamond(targetGrid) - InnManager.map_cell_to_diamond(playerGrid)
	return absi(delta.x) <= PLANTING_RADIUS and absi(delta.y) <= PLANTING_RADIUS

# 工具使用的 3×3 范围：不包含玩家脚下所在格
func get_tool_cells(player_grid: Vector2i) -> Array[Vector2i]:
	var cells := get_planting_cells(player_grid)
	cells.erase(player_grid)
	return cells

# ==================== 地形层工具 ====================
func get_terrain_layer(layer_name: String) -> War3TileMapLayer:
	for layer in plantableLayers:
		if is_instance_valid(layer) and String(layer.name) == layer_name:
			return layer
	return null

func get_terrain_base(layer_name: String) -> TileMapLayer:
	var layer := get_terrain_layer(layer_name)
	if layer == null:
		return null
	var sub_layers := layer.get_corner_layers()
	for sub in sub_layers:
		if sub is TileMapLayer:
			return sub
	return null

func get_layer_terrain_id(layer_name: String) -> int:
	match layer_name:
		"Dirt":
			return WORLD_TERRAIN_DIRT
		"Grass":
			return WORLD_TERRAIN_GRASS
	return -1

func _layer_has_any_tile(layer_name: String, grid_position: Vector2i) -> bool:
	var layer := get_terrain_layer(layer_name)
	if layer == null:
		return false
	for sub in layer.get_corner_layers():
		if sub is TileMapLayer and sub.get_cell_source_id(grid_position) != -1:
			return true
	return false

func _get_layer_arrays(layer_name: String) -> Array:
	var layer := get_terrain_layer(layer_name)
	var result: Array = []
	if layer == null:
		return result
	for sub in layer.get_corner_layers():
		if sub is TileMapLayer:
			result.append(sub)
	return result

func _cell_has_terrain(layers: Array, cell: Vector2i, terrain_id: int) -> bool:
	var mask := _get_cell_mask(layers, cell)
	return mask.has(terrain_id)

# 目标层是否被更上层的同类地形覆盖（目前只处理 Dirt 被 Grass 覆盖）
func _is_layer_visible(layer_name: String, grid_position: Vector2i) -> bool:
	if layer_name == "Dirt":
		return not _layer_has_any_tile("Grass", grid_position)
	return true

func _cell_has_dug_vertex(layer_name: String, grid_position: Vector2i) -> bool:
	var dug: Dictionary = _dug_vertices.get(layer_name, {})
	for key in dug.keys():
		var data: Dictionary = dug[key]
		var masks: Dictionary = data.get("masks", {})
		if masks.has(grid_position):
			return true
	return false

# 工具是否可以作用在该格：当前格包含该地形，或该格有被本工具挖开的角
func can_use_tool_at(layer_name: String, grid_position: Vector2i) -> bool:
	if not is_configured or hasCrop(grid_position):
		return false
	var terrain_id := get_layer_terrain_id(layer_name)
	if terrain_id < 0 or not _is_layer_visible(layer_name, grid_position):
		return false
	var layers := _get_layer_arrays(layer_name)
	if layers.is_empty():
		return false
	if _cell_has_terrain(layers, grid_position, terrain_id):
		return true
	return _cell_has_dug_vertex(layer_name, grid_position)

# 挖开 / 恢复鼠标附近的一个角点（war3 角点笔刷行为）。
# 只影响共享该顶点的 4 个格子，并记录这 4 格挖开前的掩码用于精确恢复。
func toggle_terrain_vertex(layer_name: String, grid_position: Vector2i, world_position: Vector2, terrain_id: int) -> bool:
	if not is_configured or not can_use_tool_at(layer_name, grid_position):
		return false
	var layers := _get_layer_arrays(layer_name)
	if layers.is_empty():
		return false
	var first_layer: TileMapLayer = layers[0]
	var tile_set := first_layer.tile_set
	if tile_set == null:
		return false

	# 选择离鼠标最近的角点
	var local_pos := first_layer.to_local(world_position)
	var center := first_layer.map_to_local(grid_position)
	var half_x := float(tile_set.tile_size.x) * 0.5
	var half_y := float(tile_set.tile_size.y) * 0.5
	var corners: Array[Vector2] = [
		center + Vector2(-half_x, 0),
		center + Vector2(0, -half_y),
		center + Vector2(half_x, 0),
		center + Vector2(0, half_y),
	]
	var nearest := 0
	var min_distance := INF
	for i in range(4):
		var distance := local_pos.distance_squared_to(corners[i])
		if distance < min_distance:
			min_distance = distance
			nearest = i
	var vertex_local := corners[nearest]
	var vertex_grid := Vector2i(
		roundi(vertex_local.x / half_x),
		roundi(vertex_local.y / half_y)
	)
	var vertex_key := "%d,%d" % [vertex_grid.x, vertex_grid.y]
	var pairs := _get_iso_vertex_cells(first_layer, vertex_local, tile_set)

	var target_corner := -1
	for pair in pairs:
		if pair[0] == grid_position:
			target_corner = pair[1]
			break
	if target_corner < 0:
		return false

	var target_mask: Array = _get_cell_mask(layers, grid_position)
	var has_terrain: bool = target_mask[target_corner] == terrain_id
	var dug: Dictionary = _dug_vertices.get(layer_name, {})

	if has_terrain:
		# 记录 4 个格子的原始掩码
		var masks: Dictionary = {}
		for pair in pairs:
			var cell: Vector2i = pair[0]
			masks[cell] = _get_cell_mask(layers, cell)
		if not _dug_vertices.has(layer_name):
			_dug_vertices[layer_name] = {}
		_dug_vertices[layer_name][vertex_key] = {"masks": masks}
		for pair in pairs:
			var cell: Vector2i = pair[0]
			var corner: int = pair[1]
			var mask: Array = masks[cell].duplicate()
			mask[corner] = -1
			_apply_cell_mask(layers, cell, mask, tile_set)
		return true

	if dug.has(vertex_key):
		var entry: Dictionary = dug[vertex_key]
		var stored: Dictionary = entry["masks"]
		for cell in stored.keys():
			_apply_cell_mask(layers, cell, stored[cell], tile_set)
		_dug_vertices[layer_name].erase(vertex_key)
		return true
	return false

# 求某个顶点被哪 4 个格子共享，以及每个格子对应的角下标（与 war3 插件一致）
func _get_iso_vertex_cells(layer: TileMapLayer, vertex_local: Vector2, tile_set: TileSet) -> Array:
	var tw := float(tile_set.tile_size.x)
	var th := float(tile_set.tile_size.y)
	var half_x := tw * 0.5
	var half_y := th * 0.5
	var corner_offsets: Array[Vector2] = [
		Vector2(0, -half_y),
		Vector2(half_x, 0),
		Vector2(0, half_y),
		Vector2(-half_x, 0),
	]
	var vertex_grid := Vector2i(
		roundi(vertex_local.x / half_x),
		roundi(vertex_local.y / half_y)
	)
	var snapped := Vector2(float(vertex_grid.x) * half_x, float(vertex_grid.y) * half_y)
	var map_pos := layer.local_to_map(snapped)
	var center := layer.map_to_local(map_pos)
	var nearest_idx := 0
	var min_distance := INF
	for i in range(4):
		var distance := snapped.distance_squared_to(center + corner_offsets[i])
		if distance < min_distance:
			min_distance = distance
			nearest_idx = i

	var offsets: Array = ISO_OFFSET_EVEN[nearest_idx] if map_pos.y % 2 == 0 else ISO_OFFSET_ODD[nearest_idx]
	var result: Array = []
	for i in range(4):
		result.append([map_pos + offsets[i], ISO_CELL_MAP[i]])
	return result

# 读取某格当前的四层角掩码：每个角记录该层瓦片对应的 terrain ID
func _get_cell_mask(layers: Array, cell: Vector2i) -> Array[int]:
	var mask: Array[int] = [-1, -1, -1, -1]
	for layer in layers:
		if not (layer is TileMapLayer):
			continue
		var tile_data: TileData = layer.get_cell_tile_data(cell)
		if tile_data == null:
			continue
		var terrain_id := tile_data.get_terrain()
		if terrain_id == -1:
			continue
		for i in range(4):
			if tile_data.get_terrain_peering_bit(ISO_CORNER_BITS[i]) == terrain_id:
				mask[i] = terrain_id
	return mask

# 按四层掩码重新分配每个 terrain 到对应子层，并选择匹配的瓦片
func _apply_cell_mask(layers: Array, cell: Vector2i, mask: Array, tile_set: TileSet) -> void:
	var terrain_masks: Dictionary = {}
	for i in range(4):
		var terrain_id := int(mask[i])
		if terrain_id == -1:
			continue
		if not terrain_masks.has(terrain_id):
			terrain_masks[terrain_id] = 0
		terrain_masks[terrain_id] |= 1 << i

	if terrain_masks.is_empty():
		for layer in layers:
			if layer is TileMapLayer:
				layer.erase_cell(cell)
		return

	var terrain_ids: Array = terrain_masks.keys()
	terrain_ids.sort()
	for layer_idx in range(layers.size()):
		var layer: TileMapLayer = layers[layer_idx]
		if layer_idx >= terrain_ids.size():
			layer.erase_cell(cell)
			continue
		var terrain_id: int = int(terrain_ids[layer_idx])
		var bits: int = int(terrain_masks[terrain_id])
		var source_id := _find_terrain_source(tile_set, terrain_id)
		if source_id < 0:
			layer.erase_cell(cell)
			continue
		var source := tile_set.get_source(source_id) as TileSetAtlasSource
		if source == null:
			layer.erase_cell(cell)
			continue
		var coords := _find_tile_for_mask(source, terrain_id, bits)
		if coords.x < 0:
			layer.erase_cell(cell)
		else:
			layer.set_cell(cell, source_id, coords)

func _find_tile_for_mask(source: TileSetAtlasSource, terrain_id: int, mask: int) -> Vector2i:
	for i in range(source.get_tiles_count()):
		var coords := source.get_tile_id(i)
		var tile_data := source.get_tile_data(coords, 0)
		if tile_data == null or tile_data.get_terrain() != terrain_id:
			continue
		var bits := 0
		for j in range(4):
			if tile_data.get_terrain_peering_bit(ISO_CORNER_BITS[j]) == terrain_id:
				bits |= 1 << j
		if bits == mask:
			return coords
	return Vector2i(-1, -1)

func _find_terrain_source(tile_set: TileSet, terrain_id: int) -> int:
	for i in range(tile_set.get_source_count()):
		var source_id := tile_set.get_source_id(i)
		var source := tile_set.get_source(source_id) as TileSetAtlasSource
		if source == null:
			continue
		for j in range(source.get_tiles_count()):
			var tile_data := source.get_tile_data(source.get_tile_id(j), 0)
			if tile_data != null and tile_data.get_terrain() == terrain_id:
				return source_id
	return -1

# ==================== 种植 ====================
func plantCrop(gridPosition: Vector2i, plantData: PlantData) -> bool:
	if not is_configured or not referenceLayer:
		return false
	if cropMap.has(gridPosition):
		return false
	if not plantData or not plantData.isValid():
		return false

	var crop = CropData.new()
	crop.position = gridPosition
	crop.plantData = plantData

	crop.cropNode = _createCropNode(gridPosition, plantData, 0)
	if not crop.cropNode:
		return false

	cropMap[gridPosition] = crop
	cropPlanted.emit(gridPosition)
	save_crops()
	return true

func _createCropNode(gridPosition: Vector2i, plantData: PlantData, stage: int) -> Node2D:
	var scene = load(CROP_SCENE)
	if not scene:
		return null

	var instance = scene.instantiate() as Node2D
	if not instance:
		return null

	var parent: Node = cropsContainer if is_instance_valid(cropsContainer) else get_tree().current_scene
	if not parent:
		parent = get_tree().root
	parent.add_child(instance)

	instance.global_position = referenceLayer.to_global(referenceLayer.map_to_local(gridPosition))

	# 交给 crop.gd 负责贴图与底部对齐
	if instance.has_method("setTileHeight") and referenceLayer.tile_set:
		instance.setTileHeight(float(referenceLayer.tile_set.tile_size.y))
	if instance.has_method("setStageTexture"):
		var texture = plantData.getStageTexture(stage)
		instance.setStageTexture(texture, plantData.yOffset)
	if instance.has_method("setGridPosition"):
		instance.setGridPosition(gridPosition)

	return instance

# ==================== 生长 ====================
func _onDayEnd():
	var changed := false
	for position in cropMap.keys():
		var crop = cropMap[position]
		if crop == null or crop.isWithered or crop.plantData == null:
			continue

		var data: PlantData = crop.plantData
		if crop.isMature:
			# 成熟后计时枯萎
			if data.witherAfterDays > 0:
				crop.matureDays += 1
				if crop.matureDays >= data.witherAfterDays:
					crop.isMature = false
					crop.isWithered = true
					crop.currentStage = 3
					_updateDisplay(position)
					cropWithered.emit(position)
					changed = true
			continue

		crop.growthProgress += maxi(1, data.growthMultiplier)

		var totalDays := maxi(1, data.growthDays)
		if crop.growthProgress >= totalDays:
			crop.isMature = true
			crop.matureDays = 0
			crop.currentStage = 3
			_updateDisplay(position)
			changed = true
		else:
			var newStage = _calculateStage(crop)
			if newStage != crop.currentStage:
				crop.currentStage = newStage
				_updateDisplay(position)
				changed = true

	if changed:
		save_crops()

func _calculateStage(crop: CropData) -> int:
	var totalDays = maxi(1, crop.plantData.growthDays)
	var ratio = float(crop.growthProgress) / float(totalDays)
	if ratio >= 0.75:
		return 2
	elif ratio >= 0.4:
		return 1
	return 0

func _updateDisplay(gridPosition: Vector2i):
	var crop = cropMap.get(gridPosition)
	if not crop or not is_instance_valid(crop.cropNode):
		return

	var texture: Texture2D
	if crop.isWithered:
		texture = crop.plantData.witheredTexture
		if texture == null:
			texture = crop.plantData.getStageTexture(3)
	elif crop.isMature:
		texture = crop.plantData.getStageTexture(3)
	else:
		texture = crop.plantData.getStageTexture(crop.currentStage)

	if texture and crop.cropNode.has_method("setStageTexture"):
		crop.cropNode.setStageTexture(texture, crop.plantData.yOffset)

# ==================== 收获 ====================
# 返回 { "item": ItemData, "count": int }；不可收获时返回空字典
func harvestCrop(gridPosition: Vector2i) -> Dictionary:
	var crop = cropMap.get(gridPosition)
	if not crop or not crop.isMature or crop.isWithered:
		return {}

	var data: PlantData = crop.plantData
	if data == null or data.harvestItem == null:
		return {}

	var count := maxi(1, data.harvestCount)
	crop.harvestCount += 1

	if data.harvestType == PlantData.HarvestType.ONE_TIME:
		_removeCrop(gridPosition)
	else:
		var totalDays := maxi(1, data.growthDays)
		var regrow := maxi(0, data.regrowthDays)
		crop.isMature = false
		crop.matureDays = 0
		if regrow > 0:
			crop.growthProgress = clampi(totalDays - regrow, 0, totalDays - 1)
		else:
			crop.growthProgress = 0
		crop.currentStage = _calculateStage(crop)
		_updateDisplay(gridPosition)

	save_crops()
	cropHarvested.emit(gridPosition)
	return {"item": data.harvestItem, "count": count}

func _removeCrop(gridPosition: Vector2i):
	var crop = cropMap.get(gridPosition)
	if crop:
		if is_instance_valid(crop.cropNode):
			crop.cropNode.queue_free()
		cropMap.erase(gridPosition)

# ==================== 铲除枯萎 ====================
func removeWithered(gridPosition: Vector2i) -> bool:
	var crop = cropMap.get(gridPosition)
	if crop and crop.isWithered:
		_removeCrop(gridPosition)
		save_crops()
		return true
	return false

# ==================== 存档 ====================
func save_crops() -> bool:
	var data := {
		"version": SAVE_VERSION,
		"crops": [],
	}
	for position in cropMap.keys():
		var crop = cropMap[position]
		if crop == null or crop.plantData == null:
			continue
		var path: String = crop.plantData.resource_path
		if path.is_empty():
			push_warning("FarmManager.save_crops: PlantData 没有 resource_path，跳过 %s" % position)
			continue
		data["crops"].append({
			"x": position.x,
			"y": position.y,
			"plant": path,
			"stage": crop.currentStage,
			"progress": crop.growthProgress,
			"mature": crop.isMature,
			"withered": crop.isWithered,
			"mature_days": crop.matureDays,
			"harvests": crop.harvestCount,
		})

	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("FarmManager: 无法写入存档 %s" % SAVE_PATH)
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return true

func load_crops() -> void:
	cropMap.clear()
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return
	var text := file.get_as_text()
	file.close()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("FarmManager: 作物存档格式不正确，已忽略")
		return

	for entry in parsed.get("crops", []):
		if not (entry is Dictionary):
			continue
		var path := String(entry.get("plant", ""))
		if path.is_empty():
			continue
		var plant := load(path) as PlantData
		if plant == null:
			push_warning("FarmManager: 找不到作物资源 %s，已跳过" % path)
			continue

		var crop := CropData.new()
		crop.position = Vector2i(int(entry.get("x", 0)), int(entry.get("y", 0)))
		crop.plantData = plant
		crop.currentStage = clampi(int(entry.get("stage", 0)), 0, 3)
		crop.growthProgress = maxi(0, int(entry.get("progress", 0)))
		crop.isMature = bool(entry.get("mature", false))
		crop.isWithered = bool(entry.get("withered", false))
		crop.matureDays = maxi(0, int(entry.get("mature_days", 0)))
		crop.harvestCount = maxi(0, int(entry.get("harvests", 0)))
		cropMap[crop.position] = crop

# ==================== 查询接口 ====================
func hasCrop(gridPosition: Vector2i) -> bool:
	return cropMap.has(gridPosition)

func isCropMature(gridPosition: Vector2i) -> bool:
	var crop = cropMap.get(gridPosition)
	return crop != null and crop.isMature and not crop.isWithered

func isCropWithered(gridPosition: Vector2i) -> bool:
	var crop = cropMap.get(gridPosition)
	return crop != null and crop.isWithered

func getCropAt(gridPosition: Vector2i) -> CropData:
	return cropMap.get(gridPosition, null)

func getAllCrops() -> Dictionary:
	return cropMap

func getCropCount() -> int:
	return cropMap.size()
