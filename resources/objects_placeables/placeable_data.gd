# placeable_data.gd
# 可放置类物品数据（家具、装饰、植物等），继承 ItemData 的基础物品属性。
# 上传新素材时：在 resources/objects_placeables/ 下新建 PlaceableData 资源，
# 设置 itemId / itemName / itemTexture / scene，并手动填写 footprint（菱形格）。
#
# footprint 约定：
#   - 单位是菱形地图格（x 向右下、y 向左下），不是像素
#   - 锚点 = 占地范围的「后角」格（min x, min y）
#   - 实际占地 = anchor + (0..footprint.x-1, 0..footprint.y-1)
@tool
extends ItemData
class_name PlaceableData

enum Category {
	KITCHEN,    # 厨房功能设施
	OPERATING,  # 经营功能设施
	EQUIPMENT,  # 普通功能设施
	WORLD,      # 世界场景可放置物（inn 以外，由 WorldGridManager 管理）
	DECORATION, # 装饰物品
}

enum DecorationLayer {
	FLOOR,
	WALL,
	TABLETOP,
}

enum RequiredZone {
	NONE,       # 不限区域
	KITCHEN,    # 只能放在蓝色厨房区
	OPERATING,  # 只能放在橙色经营区
}

# 特殊交互角色：桌子会生成独占 ZOC，椅子可以与桌子组合
enum Role {
	NONE,
	TABLE,
	CHAIR,
	COUNTER,          # 柜台前体（4×1，菜单侧）
	COUNTER_CABINET,  # 柜台后柜（4×1，储物/交互侧）
}

# 放置到地图上时实例化的场景
@export var scene: PackedScene
# BuildUI 分类
@export var category: Category = Category.KITCHEN
# 装饰物品的层级；仅 Category.DECORATION 使用
@export var decoration_layer: DecorationLayer = DecorationLayer.FLOOR
# 允许放置的逻辑区域
@export var requiredZone: RequiredZone = RequiredZone.NONE
# 厨房烹饪设备类型：灶台 / 烧锅 / 未来新增工具；非烹饪设备保持 NONE
@export var cooking_tool: CookingTool.Kind = CookingTool.Kind.NONE
# 特殊交互角色（桌子 / 椅子）
@export var role: Role = Role.NONE
# 占地面积（沿 x / y 方向的菱形格数），至少 1×1
@export var footprint: Vector2i = Vector2i.ONE
# 全局唯一/数量上限；0 = 不限。柜台使用 1。
@export var maxPlacements: int = 0
# 贴图相对「占地前角格中心」的像素偏移，用于微调美术对齐
@export var visualOffset: Vector2 = Vector2.ZERO
# 镜像贴图（美术预先导出的镜像版本；中键切换时直接替换，不做 Sprite.flip_h）
@export var mirroredTexture: Texture2D = null
# 阴影贴图（手动设置；渲染在主贴图下层，并随镜像翻转自动水平镜像）
@export var shadowTexture: Texture2D = null
# 是否使用 .tscn 里手写的 CollisionPolygon2D / CollisionShape2D。
# 默认 false：按 footprint 自动生成每格一个菱形碰撞体；
# 大型物品需要精确碰撞时设为 true，然后在场景里编辑碰撞多边形。
@export var useSceneCollision: bool = false

# 是否出现在建造面板中；组合物品的内部实体可以设为 false
@export var buildable: bool = true

# 桌子最多搭配几把椅子（大桌子/小桌子现在都是 2）
@export var tableCapacity: int = 2
# 桌子最多坐几位客人；0 = 按实际座位数
@export var maxSeats: int = 0
# 没有镜像贴图时也允许旋转占地/占用（用于贴图留空的新家具）
@export var mirrorable: bool = false

# 储物类装备（Storage Cabinet）的属性与容量；容量按具体箱子决定
@export var storageType: String = ""
@export var storageCapacity: int = 0

# 椅子专用：座位数量 + 按坐姿朝向分别微调角色根节点。
# 第 1 个座位使用 Seat / SeatMirrored，第 2 个使用 Seat1 / Seat1Mirrored。
@export_group("Seat")
@export var seat_count: int = 1

@export_group("Seat Offsets")
@export var seat_offset_sw: Vector2 = Vector2.ZERO
@export var seat_offset_nw: Vector2 = Vector2.ZERO
@export var seat_offset_ne: Vector2 = Vector2.ZERO
@export var seat_offset_se: Vector2 = Vector2.ZERO

@export_group("Seat 2 Offsets")
@export var seat_offset_2_sw: Vector2 = Vector2.ZERO
@export var seat_offset_2_nw: Vector2 = Vector2.ZERO
@export var seat_offset_2_ne: Vector2 = Vector2.ZERO
@export var seat_offset_2_se: Vector2 = Vector2.ZERO

func get_seat_count() -> int:
	var count := maxi(1, seat_count)
	if count > 2:
		push_warning("PlaceableData %s: seat_count 最多支持 2，已按 2 处理" % itemName)
		count = 2
	return count

func get_seat_offset(facing: StringName, seat_index: int, mirrored: bool = false) -> Vector2:
	var offset := Vector2.ZERO
	if seat_index == 1:
		match facing:
			&"sw":
				offset = seat_offset_2_sw
			&"nw":
				offset = seat_offset_2_nw
			&"ne":
				offset = seat_offset_2_ne
			&"se":
				offset = seat_offset_2_se
	else:
		match facing:
			&"sw":
				offset = seat_offset_sw
			&"nw":
				offset = seat_offset_nw
			&"ne":
				offset = seat_offset_ne
			&"se":
				offset = seat_offset_se
	if mirrored:
		offset.x = -offset.x
	return offset

func is_storage() -> bool:
	return storageCapacity > 0 and not storageType.is_empty()

func get_footprint() -> Vector2i:
	return Vector2i(maxi(1, footprint.x), maxi(1, footprint.y))

# 镜像贴图在屏幕上是水平翻转；等轴测菱形坐标里等价于 x / y 互换。
func get_footprint_mirrored(mirrored: bool) -> Vector2i:
	var size := get_footprint()
	return Vector2i(size.y, size.x) if mirrored else size

# 以锚点（后角）为起点，返回整个占地范围的所有格子
func footprint_cells(anchor: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var size := get_footprint()
	for dx in range(size.x):
		for dy in range(size.y):
			cells.append(anchor + Vector2i(dx, dy))
	return cells

func footprint_cells_mirrored(anchor: Vector2i, mirrored: bool) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var size := get_footprint_mirrored(mirrored)
	for dx in range(size.x):
		for dy in range(size.y):
			cells.append(anchor + Vector2i(dx, dy))
	return cells

# 占地范围的前角格（屏幕上最靠前的一格），用于对齐贴图
func front_cell(anchor: Vector2i) -> Vector2i:
	return anchor + get_footprint() - Vector2i.ONE

func front_cell_mirrored(anchor: Vector2i, mirrored: bool) -> Vector2i:
	return anchor + get_footprint_mirrored(mirrored) - Vector2i.ONE
