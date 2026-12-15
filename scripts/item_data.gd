# item_data.gd
# 全局物品基础类（食材、菜品、工具、种子、可放置物等）。
# 非放置类物品直接使用 ItemData；可放置类物品使用 PlaceableData（继承 ItemData），
# 见 resources/objects_placeables/placeable_data.gd。
extends Resource
class_name ItemData

enum ItemKind {
	MISC,           # 杂项
	FOOD,           # 食物 / 果实 / 成品菜
	TOOL,           # 工具
	SEED,           # 种子
	MATERIAL,       # 材料
	FOOD_MATERIALS, # 烹饪原材料（葱姜蒜、肉、调味料等）
	SEMI_FINISHED,  # 半成品（高汤等：烹饪产物，也可继续作为菜谱材料，不是直接售卖的菜品）
}

# ==================== 基础属性 ====================
@export var itemId: int
@export var itemName: String
@export var itemTexture: Texture2D
@export var maxStack: int = 99
@export var description: String = ""
@export var kind: ItemKind = ItemKind.MISC
# 物品价值（用于菜谱「价值 = 原材料价值总和」等计算，手动填写）
@export var value: int = 0

# ==================== 扩展引用 ====================
@export var plantData: PlantData = null

# 是否可作为烹饪材料使用：基础食材 + 半成品都允许进入材料列表；
# 成品菜（FOOD）不直接作为生料显示，具体菜谱仍通过 RecipeIngredient.is_allowed 精确匹配。
func is_cooking_ingredient() -> bool:
	return kind == ItemKind.FOOD_MATERIALS or kind == ItemKind.SEMI_FINISHED
