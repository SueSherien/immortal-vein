# inn_manager.gd
# 客栈建造管理器（Autoload: InnManager）
# 只保存与场景无关的建造数据，跨场景切换时不会丢失。
#
# 坐标约定（等轴测 / 菱形网格）：
# 本项目所有 (x, y) 都是「菱形地图格」坐标，不是屏幕像素坐标。
#   - x 轴：沿红色方向，即屏幕右下（每 +1 格，屏幕偏移 (16, 8)）
#   - y 轴：沿蓝色方向，即屏幕左下（每 +1 格，屏幕偏移 (-16, 8)）
# 因此：
#   - 「上方 / 背面」= x 变小 或 y 变小（屏幕偏上）
#   - 「下方 / 正面」= x 变大 或 y 变大（屏幕偏下）
#
# 场景里的 TileSet（custom_tilesets / original_tileset）使用的是 Godot 默认的
# STACKED 布局，格子索引与上面的菱形坐标不是同一套。数据层面统一使用菱形
# 坐标，绘制时再用 diamond_to_map_cell() / map_cell_to_diamond() 转换。
#
# 可放置物品的占地：PlaceableData.footprint 描述（x, y）方向的格数，
# 锚点是占地范围的「后角」格（min x, min y），实际覆盖
# anchor + (0..footprint.x-1, 0..footprint.y-1)。
extends Node

# 玩家最多可以额外放置的地板数量（不含默认地板）
const MAX_PLACED_FLOORS: int = 2000
const MAX_TABLES: int = 10

# 四个菱形方向（按上、下、左、右的网格含义命名）
const DIR_X_POS: Vector2i = Vector2i(1, 0)   # 屏幕右下
const DIR_X_NEG: Vector2i = Vector2i(-1, 0)  # 屏幕左上
const DIR_Y_POS: Vector2i = Vector2i(0, 1)   # 屏幕左下
const DIR_Y_NEG: Vector2i = Vector2i(0, -1)  # 屏幕右上

const ALL_DIRS: Array[Vector2i] = [DIR_X_POS, DIR_X_NEG, DIR_Y_POS, DIR_Y_NEG]
const ALL_DIRS_8: Array[Vector2i] = [
	DIR_X_POS, DIR_X_NEG, DIR_Y_POS, DIR_Y_NEG,
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]

# 无效格子哨兵必须放在建造区之外；(-1,-1) 是合法坐标，不能再用作“没找到”。
const INVALID_CELL: Vector2i = Vector2i(-999999, -999999)

# 蓝色可建造区域：48×48 格（面积约为旧版 24×24 的 4 倍）。
# 默认地板位于它的「正前缘」（y 最大的一侧），入口在区域之外（位于 -y / 屏幕右上侧）。
# 入口 x 范围为 5..8（中心 6.5），x 起点取 -17，使入口对齐区域前缘中间。
# x ∈ [-17, 30]，y ∈ [-46, 1]
const BUILD_ZONE: Rect2i = Rect2i(-17, -46, 48, 48)

# 黄色默认地板：x ∈ [5, 8]，y ∈ [0, 1]，共 4×2 格（沿 x 方向 4 格，沿 y 方向 2 格）。
const DEFAULT_FLOOR_RECT: Rect2i = Rect2i(5, 0, 4, 2)

# 红色入口/出口：x ∈ [5, 8]，y ∈ [2, 3]，共 4×2 格，紧贴默认地板的下方（+y）。
const ENTRANCE_RECT: Rect2i = Rect2i(5, 2, 4, 2)

# 墙体高度类型
const WALL_VARIANT_TALL: int = 0
const WALL_VARIANT_SHORT: int = 1

# 逻辑区域
enum Zone {
	NONE,
	KITCHEN,    # 蓝色厨房区
	OPERATING,  # 橙色经营区
}

# 地板样式
const FLOOR_STYLE_WOOD: int = 0
const FLOOR_STYLE_STONE: int = 1
const FLOOR_STYLE_EARTH: int = 2

const SAVE_PATH: String = "user://inn_layout.json"

# 可放置类物品资源目录（PlaceableData）。新增 .tres 后自动被扫描加载。
const PLACEABLE_DIR: String = "res://resources/objects_placeables"

# 玩家在蓝色区域手动铺设的地板：Vector2i -> FLOOR_STYLE_*
var placed_floors: Dictionary = {}

# 玩家手动放置的墙：Vector2i -> WALL_VARIANT_*
var manual_walls: Dictionary = {}

# 逻辑区域：Vector2i -> Zone
var zones: Dictionary = {}

# 放置的可放置物品：锚点(后角) -> PlaceableData.itemId
var objects: Dictionary = {}

# 已放置物品是否使用镜像贴图：锚点 -> true
var mirrored_objects: Dictionary = {}

# 占地占用表：任意占地格 -> 锚点。用于 O(1) 重叠检测与拆除反查。
var occupancy: Dictionary = {}

# 储物柜库存：锚点 -> Inventory（内存中保留，存档只保存布局）
var storage_inventories: Dictionary = {}

# 桌子组合：桌子锚点 -> [椅子锚点]；椅子锚点 -> 桌子锚点
var table_chairs: Dictionary = {}
var chair_tables: Dictionary = {}
# 柜台组合：前体/后柜互相映射（两个 4×1 实体，中间 4×2 过道）
var counter_links: Dictionary = {}

# 本次编辑开始时的布局快照
var _snapshot_floors: Dictionary = {}
var _snapshot_walls: Dictionary = {}
var _snapshot_zones: Dictionary = {}
var _snapshot_objects: Dictionary = {}
var _snapshot_mirrored: Dictionary = {}
var _loaded_from_disk: bool = false

# 当前内存布局是否与最近一次保存/读取的布局不同
var layout_dirty: bool = false
var _saved_floors: Dictionary = {}
var _saved_walls: Dictionary = {}
var _saved_zones: Dictionary = {}
var _saved_objects: Dictionary = {}
var _saved_mirrored: Dictionary = {}
var _has_saved_snapshot: bool = false

var _placeables: Array[PlaceableData] = []
var _placeables_loaded: bool = false

# ==================== 坐标转换 ====================
# 菱形坐标 -> TileMapLayer（STACKED）格子坐标
func diamond_to_map_cell(cell: Vector2i) -> Vector2i:
	return Vector2i(floori((cell.x - cell.y) / 2.0), cell.x + cell.y)

# TileMapLayer（STACKED）格子坐标 -> 菱形坐标
func map_cell_to_diamond(cell: Vector2i) -> Vector2i:
	var diff: int = 2 * cell.x + (cell.y & 1)
	return Vector2i((cell.y + diff) / 2, (cell.y - diff) / 2)

# ==================== 可放置物品数据 ====================
# 扫描 resources/objects_placeables/ 下的所有 PlaceableData，方便统一管理未来素材
func _ensure_placeables_loaded() -> void:
	if _placeables_loaded:
		return
	_placeables_loaded = true
	var dir := DirAccess.open(PLACEABLE_DIR)
	if dir == null:
		push_warning("InnManager: 无法读取可放置物品目录 %s" % PLACEABLE_DIR)
		return
	dir.list_dir_begin()
	var file := dir.get_next()
	while file != "":
		if not dir.current_is_dir() and file.ends_with(".tres"):
			var res = load("%s/%s" % [PLACEABLE_DIR, file])
			if res is PlaceableData:
				_placeables.append(res)
		file = dir.get_next()
	dir.list_dir_end()
	_placeables.sort_custom(func(a, b): return a.itemId < b.itemId)

	# 运行时兜底：编辑器插件已自动分配唯一 ID，这里再检测一次重复
	var seen_ids: Dictionary = {}
	for data in _placeables:
		if seen_ids.has(data.itemId):
			push_warning("InnManager: PlaceableData.itemId 重复: %d（%s / %s）" % [
				data.itemId,
				seen_ids[data.itemId],
				data.resource_path,
			])
		else:
			seen_ids[data.itemId] = data.resource_path

func get_placeable(item_id: int) -> PlaceableData:
	if item_id <= 0:
		return null
	_ensure_placeables_loaded()
	for data in _placeables:
		if data.itemId == item_id:
			return data
	return null

func get_placeable_list(category: int) -> Array[PlaceableData]:
	_ensure_placeables_loaded()
	var result: Array[PlaceableData] = []
	for data in _placeables:
		if data.category == category and data.buildable:
			result.append(data)
	return result

# ==================== 查询 ====================
func is_in_build_zone(cell: Vector2i) -> bool:
	return BUILD_ZONE.has_point(cell)

func is_default_floor(cell: Vector2i) -> bool:
	return DEFAULT_FLOOR_RECT.has_point(cell)

func is_entrance(cell: Vector2i) -> bool:
	return ENTRANCE_RECT.has_point(cell)

func has_floor(cell: Vector2i) -> bool:
	return is_default_floor(cell) or placed_floors.has(cell)

func placed_floor_count() -> int:
	return placed_floors.size()

func remaining_floor_count() -> int:
	return maxi(0, MAX_PLACED_FLOORS - placed_floors.size())

# ==================== 地板 ====================
func can_place_floor(cell: Vector2i) -> bool:
	if not is_in_build_zone(cell):
		return false
	if is_default_floor(cell) or is_entrance(cell):
		return false
	if placed_floors.has(cell) or manual_walls.has(cell) or occupancy.has(cell):
		return false
	if placed_floors.size() >= MAX_PLACED_FLOORS:
		return false
	# 文档要求：新地板必须与已有地板（最终与黄色默认地板）相连。
	return _has_floor_neighbor(cell)

func place_floor(cell: Vector2i, style: int = FLOOR_STYLE_WOOD) -> bool:
	# 已铺设地板允许直接替换样式
	if placed_floors.has(cell):
		if get_floor_style(cell) != style:
			placed_floors[cell] = style
			return true
		return false
	if not can_place_floor(cell):
		return false
	placed_floors[cell] = style
	return true

# 地板样式：默认地板 / 未记录样式固定显示为夯土地面；已铺设地板返回保存的样式。
func get_floor_style(cell: Vector2i) -> int:
	if not placed_floors.has(cell):
		return FLOOR_STYLE_EARTH
	var value = placed_floors[cell]
	if typeof(value) == TYPE_BOOL:
		return FLOOR_STYLE_WOOD
	return int(value)

func remove_floor(cell: Vector2i) -> bool:
	# 地板上的可放置物品一并移除，避免出现悬空家具
	if occupancy.has(cell):
		_remove_object_at_cell(cell)
	if not placed_floors.erase(cell):
		return false
	zones.erase(cell)
	return true

# ==================== 地板笔刷（1×1 / 2×2 / 4×4） ====================
func _can_floor_cell_ignore_adjacency(cell: Vector2i) -> bool:
	if not is_in_build_zone(cell):
		return false
	if is_default_floor(cell) or is_entrance(cell):
		return false
	if placed_floors.has(cell) or manual_walls.has(cell) or occupancy.has(cell):
		return false
	return true

# 笔刷内至少有一格可放（或可替换样式），并且整块与已有地板相连
func can_place_floor_block(cells: Array[Vector2i]) -> bool:
	var any_replaceable := false
	for cell in cells:
		if placed_floors.has(cell):
			any_replaceable = true
			break
	# 达到上限后仍允许替换已有地板的样式
	if placed_floors.size() >= MAX_PLACED_FLOORS and not any_replaceable:
		return false
	var any := false
	var connected := false
	for cell in cells:
		# 已铺设地板也算有效操作：可以直接替换成另一种地板样式
		if _can_floor_cell_ignore_adjacency(cell) or placed_floors.has(cell):
			any = true
		# 笔刷内已有地板（默认 / 已铺设）也算作连接点
		if has_floor(cell):
			connected = true
		for dir in ALL_DIRS_8:
			var neighbor := cell + dir
			if not cells.has(neighbor) and has_floor(neighbor):
				connected = true
	return any and connected

func place_floor_block(cells: Array[Vector2i], style: int = FLOOR_STYLE_WOOD) -> bool:
	if not can_place_floor_block(cells):
		return false
	var changed := false
	for cell in cells:
		# 已有地板：直接把样式替换成当前选择
		if placed_floors.has(cell):
			if get_floor_style(cell) != style:
				placed_floors[cell] = style
				changed = true
			continue
		if not _can_floor_cell_ignore_adjacency(cell):
			continue
		if placed_floors.size() >= MAX_PLACED_FLOORS:
			break
		placed_floors[cell] = style
		changed = true
	if changed:
		mark_dirty()
	return changed

func remove_floor_block(cells: Array[Vector2i]) -> bool:
	var changed := false
	for cell in cells:
		if remove_floor(cell):
			changed = true
	if changed:
		mark_dirty()
	return changed

# 地面外观替换：只修改已铺设地板（placed_floors）的样式，不新增或删除格子。
func can_restyle_floor_block(cells: Array[Vector2i], style: int) -> bool:
	for cell in cells:
		if placed_floors.has(cell) and get_floor_style(cell) != style:
			return true
	return false

func restyle_floor_block(cells: Array[Vector2i], style: int) -> bool:
	var changed := false
	for cell in cells:
		if not placed_floors.has(cell):
			continue
		if get_floor_style(cell) != style:
			placed_floors[cell] = style
			changed = true
	if changed:
		mark_dirty()
	return changed

# 夯土地面放置：除普通扩展外，也允许直接覆盖手动墙体（用于拆墙），并补回该格地面。
func can_place_earth_floor_block(cells: Array[Vector2i]) -> bool:
	var any_replaceable := false
	for cell in cells:
		if placed_floors.has(cell):
			any_replaceable = true
			break
	if placed_floors.size() >= MAX_PLACED_FLOORS and not any_replaceable:
		return false
	var any := false
	var connected := false
	for cell in cells:
		if not is_in_build_zone(cell) or is_default_floor(cell) or is_entrance(cell) or occupancy.has(cell):
			continue
		if placed_floors.has(cell):
			any = true
		elif manual_walls.has(cell):
			any = true
			connected = true
		elif _can_floor_cell_ignore_adjacency(cell):
			any = true
		if has_floor(cell) or manual_walls.has(cell):
			connected = true
		for dir in ALL_DIRS_8:
			var neighbor := cell + dir
			if not cells.has(neighbor) and has_floor(neighbor):
				connected = true
	return any and connected

func place_earth_floor_block(cells: Array[Vector2i]) -> bool:
	if not can_place_earth_floor_block(cells):
		return false
	var changed := false
	for cell in cells:
		if not is_in_build_zone(cell) or is_default_floor(cell) or is_entrance(cell) or occupancy.has(cell):
			continue
		if placed_floors.has(cell):
			if get_floor_style(cell) != FLOOR_STYLE_EARTH:
				placed_floors[cell] = FLOOR_STYLE_EARTH
				changed = true
			continue
		var overwriting_wall := manual_walls.has(cell)
		if not overwriting_wall and not _can_floor_cell_ignore_adjacency(cell):
			continue
		if placed_floors.size() >= MAX_PLACED_FLOORS:
			break
		if overwriting_wall:
			manual_walls.erase(cell)
			zones.erase(cell)
		placed_floors[cell] = FLOOR_STYLE_EARTH
		changed = true
	if changed:
		mark_dirty()
	return changed

func _has_floor_neighbor(cell: Vector2i) -> bool:
	# 允许斜角相邻：2x2 / 4x4 笔刷本来就能一次放下斜角格，
	# 1x1 笔刷也应当能补齐同样的拐角地板。
	for dir in ALL_DIRS_8:
		if has_floor(cell + dir):
			return true
	return false

# ==================== 手动墙 ====================
func can_place_wall(cell: Vector2i) -> bool:
	if not is_in_build_zone(cell):
		return false
	# 没有地板的黑色区域不能放置任何东西
	if not has_floor(cell):
		return false
	# 默认地板与入口不允许改动
	if is_default_floor(cell) or is_entrance(cell):
		return false
	if occupancy.has(cell):
		return false
	return true

func place_wall(cell: Vector2i, variant: int) -> bool:
	if not can_place_wall(cell):
		return false
	manual_walls[cell] = variant
	# 墙体占据该格后，地板 tilemap 不再绘制该格，避免墙直接叠在地板上。
	placed_floors.erase(cell)
	zones.erase(cell)
	mark_dirty()
	return true

# 自动按位置选择高 / 矮墙：高墙不会遮挡背后的地板或矮墙时用高墙，否则用矮墙（内部隔断）。
func choose_wall_variant(cell: Vector2i) -> int:
	var floor_set: Dictionary = {}
	for floor_cell in get_floor_cells():
		if floor_cell != cell:
			floor_set[floor_cell] = true
	var walls := get_all_walls()
	walls.erase(cell)
	if _tall_wall_blocks_behind(cell, floor_set, walls):
		return WALL_VARIANT_SHORT
	return WALL_VARIANT_TALL

func place_wall_auto(cell: Vector2i) -> bool:
	if not can_place_wall(cell):
		return false
	return place_wall(cell, choose_wall_variant(cell))

func remove_wall(cell: Vector2i) -> bool:
	if not manual_walls.has(cell):
		return false
	manual_walls.erase(cell)
	# 放置墙体时删除了该格地板；拆除墙体后补回夯土地面，
	# 否则空洞会被自动围墙重新填上，看起来像删除无效。
	if is_in_build_zone(cell) and not is_default_floor(cell) and not is_entrance(cell) and not occupancy.has(cell):
		placed_floors[cell] = FLOOR_STYLE_EARTH
	zones.erase(cell)
	mark_dirty()
	return true

# ==================== 逻辑区域 ====================
func zone_at(cell: Vector2i) -> int:
	return int(zones.get(cell, Zone.NONE))

func can_paint_zone(cell: Vector2i) -> bool:
	if not has_floor(cell):
		return false
	# 有装备的格子不允许改区域，避免出现装备落在错误区域
	if occupancy.has(cell):
		return false
	return true

func paint_zone(cell: Vector2i, zone: int) -> bool:
	if zone == Zone.NONE:
		return erase_zone(cell)
	if not can_paint_zone(cell):
		return false
	if zone_at(cell) == zone:
		return false
	zones[cell] = zone
	return true

func erase_zone(cell: Vector2i) -> bool:
	if not zones.has(cell):
		return false
	zones.erase(cell)
	return true

func paint_zone_block(cells: Array[Vector2i], zone: int) -> bool:
	var changed := false
	for cell in cells:
		if paint_zone(cell, zone):
			changed = true
	if changed:
		mark_dirty()
	return changed

func erase_zone_block(cells: Array[Vector2i]) -> bool:
	var changed := false
	for cell in cells:
		if erase_zone(cell):
			changed = true
	if changed:
		mark_dirty()
	return changed

func clear_zones() -> bool:
	if zones.is_empty():
		return false
	zones.clear()
	mark_dirty()
	return true

# ==================== 可放置物品 ====================
# 返回点击格对应的物品锚点；没有物品时返回 INVALID_CELL
func object_anchor_at(cell: Vector2i) -> Vector2i:
	return occupancy.get(cell, INVALID_CELL)

func object_id_at(cell: Vector2i) -> int:
	var anchor := object_anchor_at(cell)
	if anchor == INVALID_CELL:
		return 0
	return int(objects.get(anchor, 0))

# 把鼠标所在格当作占地范围的「中心格」，反推出后角锚点。
# 这样放置时鼠标指针会落在实际占地面积的中心附近。
func object_anchor_for_center(center_cell: Vector2i, data: PlaceableData, mirrored: bool = false) -> Vector2i:
	if data == null:
		return center_cell
	var footprint := data.get_footprint_mirrored(mirrored)
	return center_cell - Vector2i(
		floori((footprint.x - 1) / 2.0),
		floori((footprint.y - 1) / 2.0)
	)

# ==================== 桌子 / 椅子 ====================
func is_table(data: PlaceableData) -> bool:
	return data != null and data.role == PlaceableData.Role.TABLE

func is_chair(data: PlaceableData) -> bool:
	return data != null and data.role == PlaceableData.Role.CHAIR

func is_counter(data: PlaceableData) -> bool:
	return is_counter_body(data) or is_counter_cabinet(data)

func is_counter_body(data: PlaceableData) -> bool:
	return data != null and data.role == PlaceableData.Role.COUNTER

func is_counter_cabinet(data: PlaceableData) -> bool:
	return data != null and data.role == PlaceableData.Role.COUNTER_CABINET

# 前体在 +y（屏幕前侧），后柜在 -y（屏幕后侧），中间 y 两行留作过道。
const COUNTER_PART_OFFSET: Vector2i = Vector2i(0, 3)

func counter_part_offset(mirrored: bool) -> Vector2i:
	if mirrored:
		return Vector2i(COUNTER_PART_OFFSET.y, COUNTER_PART_OFFSET.x)
	return COUNTER_PART_OFFSET

func counter_partner(anchor: Vector2i) -> Vector2i:
	return counter_links.get(anchor, INVALID_CELL)

func counter_front_anchor(anchor: Vector2i) -> Vector2i:
	var data := get_placeable(int(objects.get(anchor, 0)))
	if is_counter_body(data):
		return anchor
	if is_counter_cabinet(data):
		return counter_partner(anchor)
	return INVALID_CELL

func counter_cabinet_anchor(anchor: Vector2i) -> Vector2i:
	var data := get_placeable(int(objects.get(anchor, 0)))
	if is_counter_cabinet(data):
		return anchor
	if is_counter_body(data):
		return counter_partner(anchor)
	return INVALID_CELL

func counter_corridor_cells(front_anchor: Vector2i, cabinet_anchor: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if front_anchor == INVALID_CELL or cabinet_anchor == INVALID_CELL:
		return cells
	var delta := cabinet_anchor - front_anchor
	if absi(delta.x) > absi(delta.y):
		# 镜像组合：前后实体是 1×4，过道为 2 列 × 4 行
		var min_x := mini(front_anchor.x, cabinet_anchor.x) + 1
		var max_x := maxi(front_anchor.x, cabinet_anchor.x) - 1
		for x in range(min_x, max_x + 1):
			for dy in range(4):
				cells.append(Vector2i(x, front_anchor.y + dy))
	else:
		# 正常组合：前后实体是 4×1，过道为 4 列 × 2 行
		var min_y := mini(front_anchor.y, cabinet_anchor.y) + 1
		var max_y := maxi(front_anchor.y, cabinet_anchor.y) - 1
		for y in range(min_y, max_y + 1):
			for dx in range(4):
				cells.append(Vector2i(front_anchor.x + dx, y))
	return cells

# 返回位于某组柜台过道里的柜台前体锚点；不在过道里返回 (-1,-1)
func counter_corridor_at_cell(cell: Vector2i) -> Vector2i:
	for front_anchor in counter_links.keys():
		var front_data := get_placeable(int(objects.get(front_anchor, 0)))
		if not is_counter_body(front_data):
			continue
		var cabinet_anchor: Vector2i = counter_links[front_anchor]
		if counter_corridor_cells(front_anchor, cabinet_anchor).has(cell):
			return front_anchor
	return INVALID_CELL

func _existing_counter_front_anchor() -> Vector2i:
	for anchor in objects.keys():
		if is_counter_body(get_placeable(int(objects[anchor]))):
			return anchor
	return INVALID_CELL

func _existing_counter_cabinet_anchor() -> Vector2i:
	for anchor in objects.keys():
		if is_counter_cabinet(get_placeable(int(objects[anchor]))):
			return anchor
	return INVALID_CELL

# 桌子独占 ZOC：桌子 footprint 向四周各扩 1 格（2×2 桌子 → 4×4 ZOC）
func table_zoc_rect(anchor: Vector2i, data: PlaceableData, mirrored: bool = false) -> Rect2i:
	return Rect2i(anchor - Vector2i.ONE, data.get_footprint_mirrored(mirrored) + Vector2i(2, 2))

func table_zoc_cells(anchor: Vector2i, data: PlaceableData, mirrored: bool = false) -> Array[Vector2i]:
	var rect := table_zoc_rect(anchor, data, mirrored)
	var cells: Array[Vector2i] = []
	for x in range(rect.position.x, rect.end.x):
		for y in range(rect.position.y, rect.end.y):
			cells.append(Vector2i(x, y))
	return cells

# 椅子所在边：必须紧贴桌子的一条边，且整把椅子不超出桌子该边的范围。
# 普通 2×1 椅子只能放上 / 下边；镜像后 1×2 椅子可以放左 / 右边。
func chair_side_of(table_anchor: Vector2i, table_data: PlaceableData, chair_anchor: Vector2i, chair_footprint: Vector2i = Vector2i.ZERO, table_mirrored: bool = false) -> StringName:
	var table_fp := table_data.get_footprint_mirrored(table_mirrored)
	var cw := chair_footprint.x if chair_footprint.x > 0 else table_fp.x
	var ch := chair_footprint.y if chair_footprint.y > 0 else 1
	var within_x := chair_anchor.x >= table_anchor.x and chair_anchor.x + cw <= table_anchor.x + table_fp.x
	var within_y := chair_anchor.y >= table_anchor.y and chair_anchor.y + ch <= table_anchor.y + table_fp.y
	if within_x and chair_anchor.y + ch == table_anchor.y:
		return &"top"
	if within_x and chair_anchor.y == table_anchor.y + table_fp.y:
		return &"bottom"
	if within_y and chair_anchor.x + cw == table_anchor.x:
		return &"left"
	if within_y and chair_anchor.x == table_anchor.x + table_fp.x:
		return &"right"
	return &""

func _opposite_side(side: StringName) -> StringName:
	match side:
		&"top":
			return &"bottom"
		&"bottom":
			return &"top"
		&"left":
			return &"right"
		&"right":
			return &"left"
	return &""

func table_at_zoc_cell(cell: Vector2i) -> Vector2i:
	for anchor in objects.keys():
		var data := get_placeable(int(objects[anchor]))
		if is_table(data) and table_zoc_rect(anchor, data, is_object_mirrored(anchor)).has_point(cell):
			return anchor
	return INVALID_CELL

func table_chair_count(table_anchor: Vector2i) -> int:
	return (table_chairs.get(table_anchor, []) as Array).size()

# 镜像整组时，椅子相对桌子的位置也要做同样的水平镜像。
# 屏幕水平镜像在菱形坐标中相当于绕桌子中心交换 x / y 方向。
func mirror_group_rel(rel: Vector2i, table_footprint: Vector2i) -> Vector2i:
	var half := float(table_footprint.x - table_footprint.y) * 0.5
	return Vector2i(roundi(float(rel.y) + half), roundi(float(rel.x) - half))

# 镜像整组后，按椅子所在的新边重新确定椅子是否需要镜像贴图/镜像占地：
# 上下边只能放正常朝向的椅子，左右边只能放镜像朝向的椅子。
# 不能直接沿用“桌子是否镜像”作为椅子的镜像状态（方桌的镜像状态与椅子朝向无关）。
func mirrored_chair_state_for_side(
	table_data: PlaceableData, rel: Vector2i, chair_data: PlaceableData,
	table_mirrored: bool, previous_mirrored: bool
) -> bool:
	if table_data == null or chair_data == null:
		return previous_mirrored
	var table_anchor := Vector2i.ZERO
	var normal_ok := chair_side_of(
		table_anchor, table_data, rel,
		chair_data.get_footprint_mirrored(false), table_mirrored
	) != &""
	var mirrored_ok := chair_side_of(
		table_anchor, table_data, rel,
		chair_data.get_footprint_mirrored(true), table_mirrored
	) != &""
	if normal_ok and not mirrored_ok:
		return false
	if mirrored_ok and not normal_ok:
		return true
	# 对称占地（两边都能放）时按水平镜像翻转贴图朝向。
	return not previous_mirrored



# 校验整个 footprint 是否都能放置（ignore_cells 用于整体移动时忽略自身占用）
func can_place_object(anchor: Vector2i, data: PlaceableData, ignore_cells: Array[Vector2i] = [], mirrored: bool = false) -> bool:
	if data == null or data.scene == null:
		return false
	if data.maxPlacements > 0:
		var existing := 0
		for other_anchor in objects.keys():
			if other_anchor == anchor or ignore_cells.has(other_anchor):
				continue
			var other_data := get_placeable(int(objects[other_anchor]))
			if other_data != null and other_data.itemId == data.itemId:
				existing += 1
		if existing >= data.maxPlacements:
			return false
	if occupancy.has(anchor) and not ignore_cells.has(anchor):
		return false
	for cell in data.footprint_cells_mirrored(anchor, mirrored):
		if not has_floor(cell):
			return false
		if occupancy.has(cell) and not ignore_cells.has(cell):
			return false
		if manual_walls.has(cell):
			return false
		if data.requiredZone != PlaceableData.RequiredZone.NONE:
			if zone_at(cell) != int(data.requiredZone):
				return false

	# 完整柜台组合的 4×2 过道不能被其它家具占用
	if not is_counter(data):
		for cell in data.footprint_cells_mirrored(anchor, mirrored):
			if counter_corridor_at_cell(cell) != INVALID_CELL:
				return false

	# 柜台前体 / 后柜：允许先放其中一个，放第二个时自动要求 3 格对齐
	if is_counter_body(data):
		var cabinet_anchor := _existing_counter_cabinet_anchor()
		if cabinet_anchor != INVALID_CELL:
			var offset := counter_part_offset(mirrored)
			if anchor != cabinet_anchor + offset or is_object_mirrored(cabinet_anchor) != mirrored:
				return false
			for cell in counter_corridor_cells(anchor, cabinet_anchor):
				if not has_floor(cell) or occupancy.has(cell):
					return false
	elif is_counter_cabinet(data):
		var front_anchor := _existing_counter_front_anchor()
		if front_anchor != INVALID_CELL:
			var offset := counter_part_offset(mirrored)
			if anchor != front_anchor - offset or is_object_mirrored(front_anchor) != mirrored:
				return false
			for cell in counter_corridor_cells(front_anchor, anchor):
				if not has_floor(cell) or occupancy.has(cell):
					return false

	if is_table(data):
		# 经营区最多 10 张桌子（小桌子 + 大桌子合计）
		var existing_tables := 0
		for other_anchor in objects.keys():
			if other_anchor == anchor or ignore_cells.has(other_anchor):
				continue
			if is_table(get_placeable(int(objects[other_anchor]))):
				existing_tables += 1
		if existing_tables >= MAX_TABLES:
			return false
		# 桌子的整个 ZOC 必须为空（包括已放置的椅子）
		for zoc_cell in table_zoc_cells(anchor, data, mirrored):
			if occupancy.has(zoc_cell) and not ignore_cells.has(zoc_cell):
				return false
	elif is_chair(data):
		var table_anchor := table_at_zoc_cell(anchor)
		if table_anchor != INVALID_CELL:
			var table_data := get_placeable(int(objects[table_anchor]))
			var table_mirrored := is_object_mirrored(table_anchor)
			var side := chair_side_of(table_anchor, table_data, anchor, data.get_footprint_mirrored(mirrored), table_mirrored)
			if side == &"":
				return false
			# 椅子必须完整落在 ZOC 内
			var zoc := table_zoc_rect(table_anchor, table_data, table_mirrored)
			for chair_cell in data.footprint_cells_mirrored(anchor, mirrored):
				if not zoc.has_point(chair_cell):
					return false
			var capacity := maxi(2, table_data.tableCapacity)
			var chairs: Array = table_chairs.get(table_anchor, [])
			if chairs.size() >= capacity:
				return false
			# 每条边最多一把椅子
			for existing_anchor in chairs:
				var existing_data := get_placeable(int(objects.get(existing_anchor, 0)))
				var existing_mirrored := is_object_mirrored(existing_anchor)
				var existing_fp := existing_data.get_footprint_mirrored(existing_mirrored) if existing_data != null else Vector2i.ZERO
				var existing_side := chair_side_of(table_anchor, table_data, existing_anchor, existing_fp, table_mirrored)
				if existing_side == side:
					return false
				# 小桌子仍保持两张椅子在相对边
				if capacity <= 2 and chairs.size() == 1 and existing_side != _opposite_side(side):
					return false
	else:
		# 非椅子物品不能放进任何桌子的 ZOC
		for cell in data.footprint_cells_mirrored(anchor, mirrored):
			if table_at_zoc_cell(cell) != INVALID_CELL:
				return false

	return true

func place_object(anchor: Vector2i, data: PlaceableData, mirrored: bool = false) -> bool:
	if not can_place_object(anchor, data, [], mirrored):
		return false
	objects[anchor] = data.itemId
	if mirrored:
		mirrored_objects[anchor] = true
	else:
		mirrored_objects.erase(anchor)
	for cell in data.footprint_cells_mirrored(anchor, mirrored):
		occupancy[cell] = anchor

	if is_table(data):
		table_chairs[anchor] = []
	elif is_chair(data):
		var table_anchor := table_at_zoc_cell(anchor)
		if table_anchor != INVALID_CELL:
			chair_tables[anchor] = table_anchor
			if not table_chairs.has(table_anchor):
				table_chairs[table_anchor] = []
			table_chairs[table_anchor].append(anchor)

	if data.is_storage():
		if not storage_inventories.has(anchor):
			storage_inventories[anchor] = Inventory.new()
		var inventory: Inventory = storage_inventories[anchor]
		inventory.ensureSlotCount(data.storageCapacity)
		inventory.sanitizeSlots()
	if is_counter(data):
		_rebuild_counter_links()
	mark_dirty()
	return true

# ==================== 柜台组合放置 ====================
# 建造面板里只显示一个“柜台”；放置时由程序自动生成前体 + 后柜。
func can_place_counter(anchor: Vector2i, mirrored: bool = false) -> bool:
	var cabinet_data := _counter_cabinet_data()
	var body_data := _counter_body_data()
	if cabinet_data == null or body_data == null:
		return false
	if not can_place_object(anchor, cabinet_data, [], mirrored):
		return false
	var body_anchor := anchor + counter_part_offset(mirrored)
	if not can_place_object(body_anchor, body_data, [], mirrored):
		return false
	for cell in counter_corridor_cells(body_anchor, anchor):
		if not has_floor(cell) or occupancy.has(cell):
			return false
	return true

func place_counter(anchor: Vector2i, mirrored: bool = false) -> bool:
	if not can_place_counter(anchor, mirrored):
		return false
	var cabinet_data := _counter_cabinet_data()
	var body_data := _counter_body_data()
	if cabinet_data == null or body_data == null:
		return false
	if not place_object(anchor, cabinet_data, mirrored):
		return false
	var body_anchor := anchor + counter_part_offset(mirrored)
	if not place_object(body_anchor, body_data, mirrored):
		_remove_single_object(anchor, cabinet_data)
		return false
	return true

func _counter_cabinet_data() -> PlaceableData:
	_ensure_placeables_loaded()
	for data in _placeables:
		if is_counter_cabinet(data):
			return data
	return null

# 点击 footprint 内任意一格都能拆除整个物品
func remove_object(cell: Vector2i) -> bool:
	var anchor := object_anchor_at(cell)
	if anchor == INVALID_CELL:
		return false
	_remove_object_at_cell(cell)
	mark_dirty()
	return true

func get_storage_inventory(anchor: Vector2i) -> Inventory:
	return storage_inventories.get(anchor, null)

func get_counter_anchor() -> Vector2i:
	# 柜台柜子的库存/交互只属于后柜实体
	for anchor in objects.keys():
		var data := get_placeable(int(objects[anchor]))
		if is_counter_cabinet(data):
			return anchor
	return INVALID_CELL

func get_counter_inventory() -> Inventory:
	var anchor := get_counter_anchor()
	if anchor == INVALID_CELL:
		return null
	var inventory := get_storage_inventory(anchor)
	if inventory == null:
		var data := get_placeable(int(objects.get(anchor, 0)))
		if data != null and data.is_storage():
			inventory = Inventory.new()
			inventory.ensureSlotCount(data.storageCapacity)
			inventory.sanitizeSlots()
			storage_inventories[anchor] = inventory
	return inventory

func is_object_mirrored(anchor: Vector2i) -> bool:
	return bool(mirrored_objects.get(anchor, false))

func _remove_object_at_cell(cell: Vector2i) -> void:
	var anchor := object_anchor_at(cell)
	if anchor == INVALID_CELL:
		return
	var data := get_placeable(int(objects.get(anchor, 0)))
	_remove_single_object(anchor, data)

func _remove_single_object(anchor: Vector2i, data: PlaceableData) -> void:
	var mirrored := is_object_mirrored(anchor)
	if is_table(data):
		# 桌子移除时连同组合里的椅子一起移除
		var chairs: Array = (table_chairs.get(anchor, []) as Array).duplicate()
		for chair_anchor in chairs:
			var chair_data := get_placeable(int(objects.get(chair_anchor, 0)))
			_remove_single_object(chair_anchor, chair_data)
		table_chairs.erase(anchor)
	elif is_chair(data):
		var table_anchor: Vector2i = chair_tables.get(anchor, INVALID_CELL)
		if table_anchor != INVALID_CELL:
			var chairs: Array = table_chairs.get(table_anchor, [])
			chairs.erase(anchor)
			table_chairs[table_anchor] = chairs
		chair_tables.erase(anchor)
	elif is_counter(data):
		# 柜台前体和后柜一起移除
		var partner := counter_partner(anchor)
		counter_links.erase(anchor)
		if partner != INVALID_CELL:
			counter_links.erase(partner)
			if objects.has(partner):
				_remove_single_object(partner, get_placeable(int(objects[partner])))

	if data != null:
		for cell in data.footprint_cells_mirrored(anchor, mirrored):
			occupancy.erase(cell)
	else:
		occupancy.erase(anchor)
	objects.erase(anchor)
	mirrored_objects.erase(anchor)
	storage_inventories.erase(anchor)

# ==================== 物品整体移动 ====================
# 拿起物品：从布局中移除并返回移动数据（桌子会带上组合里的椅子）
func pick_up_object(cell: Vector2i) -> Dictionary:
	var anchor := object_anchor_at(cell)
	if anchor == INVALID_CELL:
		return {}
	var data := get_placeable(int(objects.get(anchor, 0)))
	if data == null:
		return {}

	if is_table(data):
		var table_mirrored := is_object_mirrored(anchor)
		var chairs: Array = []
		for chair_anchor in table_chairs.get(anchor, []):
			var chair_id := int(objects.get(chair_anchor, 0))
			chairs.append({
				"rel": chair_anchor - anchor,
				"id": chair_id,
				"mirrored": is_object_mirrored(chair_anchor),
			})
		var chair_anchors: Array = (table_chairs.get(anchor, []) as Array).duplicate()
		for chair_anchor in chair_anchors:
			var chair_data := get_placeable(int(objects.get(chair_anchor, 0)))
			_remove_single_object(chair_anchor, chair_data)
		_remove_single_object(anchor, data)
		return {
			"kind": "table",
			"anchor": anchor,
			"id": data.itemId,
			"mirrored": table_mirrored,
			"chairs": chairs,
		}

	if is_counter(data):
		var front_anchor := counter_front_anchor(anchor)
		var cabinet_anchor := counter_cabinet_anchor(anchor)
		if front_anchor != INVALID_CELL and cabinet_anchor != INVALID_CELL:
			var front_data := get_placeable(int(objects.get(front_anchor, 0)))
			var cabinet_data := get_placeable(int(objects.get(cabinet_anchor, 0)))
			if front_data != null and cabinet_data != null:
				var cabinet_inventory: Inventory = storage_inventories.get(cabinet_anchor, null)
				var rel := cabinet_anchor - front_anchor
				var front_mirrored := is_object_mirrored(front_anchor)
				var cabinet_mirrored := is_object_mirrored(cabinet_anchor)
				_remove_single_object(front_anchor, front_data)
				return {
					"kind": "counter",
					"anchor": front_anchor,
					"id": front_data.itemId,
					"mirrored": front_mirrored,
					"chairs": [{
						"rel": rel,
						"id": cabinet_data.itemId,
						"mirrored": cabinet_mirrored,
						"inventory": cabinet_inventory,
					}],
				}

	var inventory: Inventory = storage_inventories.get(anchor, null)
	var single_mirrored := is_object_mirrored(anchor)
	_remove_single_object(anchor, data)
	return {
		"kind": "single",
		"anchor": anchor,
		"id": data.itemId,
		"mirrored": single_mirrored,
		"inventory": inventory,
	}

func can_place_moved_group(group: Dictionary, anchor: Vector2i) -> bool:
	if group.is_empty():
		return false
	var data := get_placeable(int(group["id"]))
	if data == null:
		return false
	var mirrored := bool(group.get("mirrored", false))
	if not can_place_object(anchor, data, [], mirrored):
		return false
	var kind := String(group.get("kind", ""))
	if kind == "table":
		var chair_entries: Array = group.get("chairs", [])
		var capacity := maxi(2, data.tableCapacity)
		if chair_entries.size() > capacity:
			return false
		var table_cells := data.footprint_cells_mirrored(anchor, mirrored)
		var zoc := table_zoc_rect(anchor, data, mirrored)
		var seen_sides := {}
		var pending_cells := {}
		for part in chair_entries:
			var part_data := get_placeable(int(part["id"]))
			if part_data == null or not is_chair(part_data):
				return false
			var part_anchor: Vector2i = anchor + Vector2i(part["rel"])
			var part_mirrored := bool(part.get("mirrored", false))
			# 此时桌子还没写入 objects，can_place_object 不会校验椅子与桌子的关系，
			# 需要在这里用候选桌子位置单独补全椅子方向、容量和 ZOC 校验。
			if not can_place_object(part_anchor, part_data, [], part_mirrored):
				return false
			var side := chair_side_of(
				anchor, data, part_anchor,
				part_data.get_footprint_mirrored(part_mirrored), mirrored
			)
			if side == &"" or seen_sides.has(side):
				return false
			var part_cells := part_data.footprint_cells_mirrored(part_anchor, part_mirrored)
			for cell in part_cells:
				if not zoc.has_point(cell) or table_cells.has(cell) or pending_cells.has(cell):
					return false
				pending_cells[cell] = true
			seen_sides[side] = true
		if capacity <= 2 and seen_sides.size() == 2:
			var sides: Array = seen_sides.keys()
			if _opposite_side(sides[0]) != sides[1]:
				return false
	elif kind == "counter":
		var parts: Array = group.get("chairs", [])
		var pending_counter_cells := {}
		for cell in data.footprint_cells_mirrored(anchor, mirrored):
			pending_counter_cells[cell] = true
		for part in parts:
			var part_data := get_placeable(int(part["id"]))
			if part_data == null:
				return false
			var part_anchor: Vector2i = anchor + Vector2i(part["rel"])
			var part_mirrored := bool(part.get("mirrored", false))
			if not can_place_object(part_anchor, part_data, [], part_mirrored):
				return false
			for cell in part_data.footprint_cells_mirrored(part_anchor, part_mirrored):
				if pending_counter_cells.has(cell):
					return false
				pending_counter_cells[cell] = true
		if not parts.is_empty():
			var cabinet_anchor: Vector2i = anchor + Vector2i(parts[0]["rel"])
			for cell in counter_corridor_cells(anchor, cabinet_anchor):
				if not has_floor(cell) or occupancy.has(cell):
					return false
	return true

func place_moved_group(group: Dictionary, anchor: Vector2i) -> bool:
	if not can_place_moved_group(group, anchor):
		return false
	var data := get_placeable(int(group["id"]))
	if String(group.get("kind", "")) == "single":
		if not place_object(anchor, data, bool(group.get("mirrored", false))):
			return false
		if group.get("inventory") != null:
			storage_inventories[anchor] = group["inventory"]
		return true

	# 桌子 + 椅子 / 柜台前体 + 后柜整体放置
	if not place_object(anchor, data, bool(group.get("mirrored", false))):
		return false
	var placed_parts: Array[Vector2i] = []
	for part in group.get("chairs", []):
		var part_data := get_placeable(int(part["id"]))
		var part_anchor: Vector2i = anchor + Vector2i(part["rel"])
		if not place_object(part_anchor, part_data, bool(part.get("mirrored", false))):
			for done_anchor in placed_parts:
				var done_data := get_placeable(int(objects.get(done_anchor, 0)))
				if done_data != null:
					_remove_single_object(done_anchor, done_data)
			_remove_single_object(anchor, data)
			return false
		placed_parts.append(part_anchor)
		if part.get("inventory") != null:
			storage_inventories[part_anchor] = part["inventory"]
	return true

func _rebuild_occupancy() -> void:
	occupancy.clear()
	for anchor in objects.keys():
		var data := get_placeable(int(objects[anchor]))
		if data == null:
			continue
		for cell in data.footprint_cells_mirrored(anchor, is_object_mirrored(anchor)):
			occupancy[cell] = anchor

func _rebuild_object_links() -> void:
	table_chairs.clear()
	chair_tables.clear()
	for anchor in objects.keys():
		var data := get_placeable(int(objects[anchor]))
		if is_table(data):
			table_chairs[anchor] = []
	for anchor in objects.keys():
		var data := get_placeable(int(objects[anchor]))
		if is_chair(data):
			var table_anchor := table_at_zoc_cell(anchor)
			if table_anchor != INVALID_CELL:
				chair_tables[anchor] = table_anchor
				table_chairs[table_anchor].append(anchor)
	# 读档后也要为储物家具补上运行时库存（柜台靠这里拿菜）
	for anchor in objects.keys():
		var data := get_placeable(int(objects[anchor]))
		if data != null and data.is_storage() and not storage_inventories.has(anchor):
			var inventory := Inventory.new()
			inventory.ensureSlotCount(data.storageCapacity)
			inventory.sanitizeSlots()
			storage_inventories[anchor] = inventory
	_rebuild_counter_links()

func _rebuild_counter_links() -> void:
	counter_links.clear()
	for anchor in objects.keys():
		var data := get_placeable(int(objects[anchor]))
		if not is_counter_body(data):
			continue
		var body_mirrored := is_object_mirrored(anchor)
		var cabinet_anchor: Vector2i = anchor - counter_part_offset(body_mirrored)
		var other := get_placeable(int(objects.get(cabinet_anchor, 0)))
		if is_counter_cabinet(other) and is_object_mirrored(cabinet_anchor) == body_mirrored:
			counter_links[anchor] = cabinet_anchor
			counter_links[cabinet_anchor] = anchor

func _counter_body_data() -> PlaceableData:
	_ensure_placeables_loaded()
	for data in _placeables:
		if is_counter_body(data):
			return data
	return null

# 旧存档里的柜台只有一个 4×4 实体；加载后自动补上 4×1 前体，
# 让它变成“前体 + 后柜 + 中间过道”的新结构。
func _migrate_missing_counter_bodies() -> void:
	var body_data := _counter_body_data()
	if body_data == null:
		return
	for anchor in objects.keys().duplicate():
		var data := get_placeable(int(objects.get(anchor, 0)))
		if not is_counter_cabinet(data):
			continue
		if counter_front_anchor(anchor) != INVALID_CELL:
			continue
		var cabinet_mirrored := is_object_mirrored(anchor)
		var front_anchor: Vector2i = anchor + counter_part_offset(cabinet_mirrored)
		if can_place_object(front_anchor, body_data, [], cabinet_mirrored):
			place_object(front_anchor, body_data, cabinet_mirrored)

# ==================== 地板集合 ====================
func get_default_floor_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in range(DEFAULT_FLOOR_RECT.position.y, DEFAULT_FLOOR_RECT.end.y):
		for x in range(DEFAULT_FLOOR_RECT.position.x, DEFAULT_FLOOR_RECT.end.x):
			cells.append(Vector2i(x, y))
	return cells

func get_floor_cells() -> Array[Vector2i]:
	var cells := get_default_floor_cells()
	for cell in placed_floors.keys():
		cells.append(cell)
	return cells

# ==================== 自动围墙 ====================
# 返回：Vector2i -> { "tall": bool, "dirs": Array[Vector2i] }
# dirs 是「从墙格指向相邻地板格」的方向，用于判断墙面的朝向与高矮。
# 背面（屏幕上方：地板在墙格的 +x 或 +y 方向）用高墙；
# 正面与内部（地板在墙格的 -x 或 -y 方向）用矮墙。
func get_auto_walls() -> Dictionary:
	var walls: Dictionary = {}
	var floor_cells := get_floor_cells()
	# 允许生成到区域外两圈，保证贴着区域边缘的地板也有一圈围墙
	var allowed_zone := BUILD_ZONE.grow(2)

	# 第一遍：紧贴地板四邻的空格生成外圈墙
	for floor_cell in floor_cells:
		for offset in ALL_DIRS:
			var wall_cell: Vector2i = floor_cell + offset
			if not allowed_zone.has_point(wall_cell):
				continue
			if has_floor(wall_cell) or is_entrance(wall_cell) or manual_walls.has(wall_cell):
				continue

			# 从墙格指向地板格的方向
			var to_floor: Vector2i = -offset
			# 背面（屏幕上方）的墙用高墙，正面与内部墙用矮墙。
			var is_tall: bool = to_floor == DIR_X_POS or to_floor == DIR_Y_POS

			if walls.has(wall_cell):
				var info: Dictionary = walls[wall_cell]
				info.dirs.append(to_floor)
				if not is_tall:
					info.tall = false
			else:
				walls[wall_cell] = {
					"tall": is_tall,
					"dirs": [to_floor],
				}

	# 第二遍：补「凸出的外拐角」，以地板格的角为准。
	# 凹角（内侧缺口）的单元格在上一遍已经是墙，会在下面的
	# walls.has(corner) 处自然跳过，不会叠出两层墙。
	for floor_cell in floor_cells:
		for dx in [-1, 1]:
			for dy in [-1, 1]:
				var corner: Vector2i = floor_cell + Vector2i(dx, dy)
				if not allowed_zone.has_point(corner):
					continue
				if walls.has(corner) or has_floor(corner) or is_entrance(corner) or manual_walls.has(corner):
					continue
				var edge_x: Vector2i = floor_cell + Vector2i(dx, 0)
				var edge_y: Vector2i = floor_cell + Vector2i(0, dy)
				# 两个相邻边都不是地板，才说明这里是地板格凸出来的角
				if has_floor(edge_x) or has_floor(edge_y):
					continue
				# 入口两侧不补角，保持入口畅通
				if is_entrance(edge_x) or is_entrance(edge_y):
					continue
				# 1×1 笔刷让直墙中间凸出一格时，两侧凸角贴着的地板分别属于
				# 房间和新凸出格，不能因此跳过补角，否则外圈墙的拐角瓦片会
				# 缺失并露出黑色背景。真正的凹角单元格在上一遍已经是墙，
				# 会在上面的 walls.has(corner) 处被跳过。

				var corner_tall := false
				if walls.has(edge_x) and bool((walls[edge_x] as Dictionary).get("tall", true)):
					corner_tall = true
				if walls.has(edge_y) and bool((walls[edge_y] as Dictionary).get("tall", true)):
					corner_tall = true
				walls[corner] = {
					"tall": corner_tall,
					"dirs": [],
					"corner": true,
				}

	# 第三遍：房间内部的空洞（四周被地板围住）一律使用矮墙
	var interior := _find_interior_cells(walls, allowed_zone)
	for cell in interior.keys():
		if walls.has(cell):
			(walls[cell] as Dictionary)["tall"] = false

	# 第四遍：如果一面高墙的正后方（屏幕上方）有地板或矮墙会被它挡住，
	# 就把这面高墙降为矮墙。这样不规则房间里伸向镜头的高墙就不会遮挡
	# 后面的矮墙 / 室内地板（等轴测视角的“切开”处理）。
	var floor_set: Dictionary = {}
	for cell in floor_cells:
		floor_set[cell] = true
	var lowered := true
	while lowered:
		lowered = false
		for cell in walls.keys():
			var info: Dictionary = walls[cell]
			if not bool(info.get("tall", true)):
				continue
			if _tall_wall_blocks_behind(cell, floor_set, walls):
				info["tall"] = false
				lowered = true

	return walls

# 高墙贴图宽度 32px（覆盖同一屏幕列 ±1），高度 128px（16 个 y 单位）。
const WALL_OCCLUDE_HALF_COLUMNS: int = 1
const WALL_OCCLUDE_HEIGHT_UNITS: int = 16

# 检查高墙正后方（屏幕上方、贴图覆盖范围内）是否有地板或矮墙。
# 有的话这面高墙会挡住它们，应当降为矮墙。
func _tall_wall_blocks_behind(cell: Vector2i, floors: Dictionary, walls: Dictionary) -> bool:
	var screen_x := cell.x - cell.y
	var screen_y := cell.x + cell.y
	for dy in range(1, WALL_OCCLUDE_HEIGHT_UNITS + 1):
		for dx in range(-WALL_OCCLUDE_HALF_COLUMNS, WALL_OCCLUDE_HALF_COLUMNS + 1):
			var sx := screen_x + dx
			var sy := screen_y - dy
			# 屏幕坐标反推菱形格：x = (sx + sy) / 2, y = (sy - sx) / 2
			if (sx + sy) % 2 != 0:
				continue
			var behind := Vector2i((sx + sy) / 2, (sy - sx) / 2)
			if floors.has(behind):
				return true
			if walls.has(behind) and not bool((walls[behind] as Dictionary).get("tall", true)):
				return true
	return false

# 从建造区域外沿洪水填充非地板格，返回无法从外部到达的墙格（内部空洞）。
func _find_interior_cells(walls: Dictionary, allowed_zone: Rect2i) -> Dictionary:
	var outer := allowed_zone.grow(2)
	var exterior: Dictionary = {}
	var stack: Array[Vector2i] = []

	for x in range(outer.position.x, outer.end.x):
		stack.append(Vector2i(x, outer.position.y))
		stack.append(Vector2i(x, outer.end.y - 1))
	for y in range(outer.position.y, outer.end.y):
		stack.append(Vector2i(outer.position.x, y))
		stack.append(Vector2i(outer.end.x - 1, y))

	while not stack.is_empty():
		var cell: Vector2i = stack.pop_back()
		if not outer.has_point(cell) or exterior.has(cell) or has_floor(cell):
			continue
		exterior[cell] = true
		for offset in ALL_DIRS:
			stack.append(cell + offset)

	var interior: Dictionary = {}
	for cell in walls.keys():
		if not exterior.has(cell):
			interior[cell] = true
	return interior



# 返回所有需要显示的墙：自动围墙 + 手动墙。
func get_all_walls() -> Dictionary:
	var result := get_auto_walls()
	for cell in manual_walls.keys():
		result[cell] = {
			"tall": manual_walls[cell] == WALL_VARIANT_TALL,
			"dirs": _get_floor_dirs(cell),
			"manual": true,
		}
	return result

func _get_floor_dirs(cell: Vector2i) -> Array[Vector2i]:
	var dirs: Array[Vector2i] = []
	for offset in ALL_DIRS:
		if has_floor(cell + offset):
			dirs.append(offset)
	return dirs

# ==================== 脏标记 / 已保存快照 ====================
func mark_dirty() -> void:
	layout_dirty = true

func is_layout_dirty() -> bool:
	return layout_dirty

func _capture_saved_snapshot() -> void:
	_saved_floors = placed_floors.duplicate()
	_saved_walls = manual_walls.duplicate()
	_saved_zones = zones.duplicate()
	_saved_objects = objects.duplicate()
	_saved_mirrored = mirrored_objects.duplicate()
	_has_saved_snapshot = true

# 放弃本次未保存的修改，回到最近一次保存/读取的布局
func discard_unsaved_layout() -> void:
	if not _has_saved_snapshot:
		reset_layout()
		layout_dirty = false
		return
	placed_floors = _saved_floors.duplicate()
	manual_walls = _saved_walls.duplicate()
	zones = _saved_zones.duplicate()
	objects = _saved_objects.duplicate()
	mirrored_objects = _saved_mirrored.duplicate()
	_rebuild_occupancy()
	_rebuild_object_links()
	for anchor in storage_inventories.keys():
		if not objects.has(anchor):
			storage_inventories.erase(anchor)
	for anchor in mirrored_objects.keys():
		if not objects.has(anchor):
			mirrored_objects.erase(anchor)
	_migrate_missing_counter_bodies()
	layout_dirty = false

# ==================== 编辑快照 ====================
# 进入编辑模式时记录本次编辑的初始布局
func begin_edit() -> void:
	_snapshot_floors = placed_floors.duplicate()
	_snapshot_walls = manual_walls.duplicate()
	_snapshot_zones = zones.duplicate()
	_snapshot_objects = objects.duplicate()
	_snapshot_mirrored = mirrored_objects.duplicate()

# 恢复到本次编辑开始时的布局
func restore_snapshot() -> void:
	placed_floors = _snapshot_floors.duplicate()
	manual_walls = _snapshot_walls.duplicate()
	zones = _snapshot_zones.duplicate()
	objects = _snapshot_objects.duplicate()
	mirrored_objects = _snapshot_mirrored.duplicate()
	_rebuild_occupancy()
	_rebuild_object_links()
	# 丢弃快照里已经不存在的柜子库存
	for anchor in storage_inventories.keys():
		if not objects.has(anchor):
			storage_inventories.erase(anchor)
	for anchor in mirrored_objects.keys():
		if not objects.has(anchor):
			mirrored_objects.erase(anchor)
	_migrate_missing_counter_bodies()
	mark_dirty()

# ==================== 存档 ====================
# 只保存与场景无关的布局数据（地板 / 墙 / 区域 / 家具 + 镜像）。
# 储物柜库存属于运行时数据，不写入存档，读档后由 _rebuild_object_links() 补空背包。
const SAVE_VERSION: int = 2

func save_layout() -> bool:
	var floors: Array = []
	for cell in placed_floors.keys():
		floors.append([cell.x, cell.y, int(placed_floors[cell])])
	var walls: Array = []
	for cell in manual_walls.keys():
		walls.append([cell.x, cell.y, int(manual_walls[cell])])
	var zone_list: Array = []
	for cell in zones.keys():
		zone_list.append([cell.x, cell.y, int(zones[cell])])
	var object_list: Array = []
	for anchor in objects.keys():
		var item_id := int(objects[anchor])
		# 跳过已经不存在于资源目录的旧物品，避免读档后出现空对象
		if get_placeable(item_id) == null:
			continue
		object_list.append([anchor.x, anchor.y, item_id, 1 if is_object_mirrored(anchor) else 0])

	var data := {
		"version": SAVE_VERSION,
		"floors": floors,
		"walls": walls,
		"zones": zone_list,
		"objects": object_list,
	}

	var tmp_path := SAVE_PATH + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		push_error("InnManager: 无法写入 %s" % tmp_path)
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()

	# 先写临时文件再替换，尽量避免写到一半导致存档损坏
	var save_global := ProjectSettings.globalize_path(SAVE_PATH)
	var tmp_global := ProjectSettings.globalize_path(tmp_path)
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(save_global)
	var err := DirAccess.rename_absolute(tmp_global, save_global)
	if err != OK:
		push_error("InnManager: 无法替换存档 %s (err=%d)" % [SAVE_PATH, err])
		return false
	layout_dirty = false
	_capture_saved_snapshot()
	return true

func load_layout() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		push_warning("InnManager: 无法读取 %s" % SAVE_PATH)
		return false
	var text := file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_warning("InnManager: 存档不是有效的 JSON 对象")
		return false
	var data: Dictionary = parsed

	# 读档前清空当前布局（默认地板由 get_floor_cells() 自动提供，不需要存）
	placed_floors.clear()
	manual_walls.clear()
	zones.clear()
	objects.clear()
	mirrored_objects.clear()
	occupancy.clear()
	storage_inventories.clear()
	table_chairs.clear()
	chair_tables.clear()
	counter_links.clear()

	var floors: Variant = data.get("floors", [])
	if floors is Array:
		for entry in floors:
			if entry is Array and entry.size() >= 3:
				placed_floors[Vector2i(int(entry[0]), int(entry[1]))] = int(entry[2])

	var walls: Variant = data.get("walls", [])
	if walls is Array:
		for entry in walls:
			if entry is Array and entry.size() >= 3:
				manual_walls[Vector2i(int(entry[0]), int(entry[1]))] = int(entry[2])

	var zone_list: Variant = data.get("zones", [])
	if zone_list is Array:
		for entry in zone_list:
			if entry is Array and entry.size() >= 3:
				var zone := int(entry[2])
				if zone == Zone.NONE:
					continue
				zones[Vector2i(int(entry[0]), int(entry[1]))] = zone

	var object_list: Variant = data.get("objects", [])
	if object_list is Array:
		for entry in object_list:
			if not (entry is Array) or entry.size() < 3:
				continue
			var item_id := int(entry[2])
			if get_placeable(item_id) == null:
				continue
			var anchor := Vector2i(int(entry[0]), int(entry[1]))
			objects[anchor] = item_id
			if entry.size() >= 4 and int(entry[3]) != 0:
				mirrored_objects[anchor] = true

	_rebuild_occupancy()
	_rebuild_object_links()
	_migrate_missing_counter_bodies()
	layout_dirty = false
	_capture_saved_snapshot()
	return true

# 本次运行第一次进入客栈时读取一次磁盘存档，之后以内存里的布局为准。
func ensure_loaded() -> void:
	if _loaded_from_disk:
		return
	_loaded_from_disk = true
	if not load_layout():
		_capture_saved_snapshot()
	layout_dirty = false

# ==================== 重置 ====================
func reset_layout() -> void:
	placed_floors.clear()
	manual_walls.clear()
	zones.clear()
	objects.clear()
	mirrored_objects.clear()
	occupancy.clear()
	storage_inventories.clear()
	table_chairs.clear()
	chair_tables.clear()
	counter_links.clear()
