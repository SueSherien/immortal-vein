# item_data.gd
# 非放置类物品数据（食材、菜品、工具、种子等），也是所有物品的基础类。
# 可放置类物品使用 PlaceableData（继承 ItemData），见 resources/objects_placeables/placeable_data.gd。
extends Resource
class_name ItemData

enum ItemKind {
	MISC,           # 杂项
	FOOD,           # 食物 / 果实 / 成品菜
	TOOL,           # 工具
	SEED,           # 种子
	MATERIAL,       # 材料
	FOOD_MATERIALS, # 烹饪原材料（葱姜蒜、肉、调味料等）
}

# ==================== 基础属性 ====================
@export var itemId: int
@export var itemName: String
@export var itemTexture: Texture2D
@export var itemQuality: int = 0
@export var maxStack: int = 99
@export var description: String = ""
@export var kind: ItemKind = ItemKind.MISC
# 物品价值（用于菜谱「价值 = 原材料价值总和」等计算，手动填写）
@export var value: int = 0

# ==================== 扩展引用 ====================
@export var plantData: PlantData = null
@export var decorationData: DecorationData = null
