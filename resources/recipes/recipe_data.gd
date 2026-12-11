# recipe_data.gd
# 菜谱数据资源：制作材料、成品、商业 / 养成 / 营地属性等。
extends Resource
class_name RecipeData

enum Group {
	MAIN,      # 主
	SIDE,      # 配
	SEASONING, # 味
	MISC,      # 杂
}

# ==================== 基本信息 ====================
@export var recipeName: String = ""
@export_multiline var description: String = ""
@export_multiline var encyclopedia: String = ""
# 做法，例如「炖煮」
@export var method: String = ""
# 分类标签，例如 ["肉菜"]
@export var tags: Array[String] = []
# 制作设备，例如 "stove"
@export var equipment: String = "stove"

# ==================== 材料 ====================
@export var main: Array[RecipeIngredient] = []
@export var side: Array[RecipeIngredient] = []
@export var seasoning: Array[RecipeIngredient] = []
@export var misc: Array[RecipeIngredient] = []

# ==================== 成品 ====================
@export var product: ItemData
# 基础成品数量（x10 对应 baseYield；x20 时翻倍）
@export_range(1, 999, 1) var baseYield: int = 10
# 声望（累计销量；0 = 尚未销售）
@export var reputation: int = 0

# ==================== 养成 / 营地属性 ====================
# 当前版本暂未开放，仅保留字段结构，后续按做法公式填充。
@export var strengthExp: int = 0
@export var otherExp: int = 0
@export var staminaRecovery: int = 0
@export var mindRecovery: int = 0

# ==================== 掌握状态 ====================
# 首次进入游戏时是否默认已掌握
@export var knownByDefault: bool = false

# ==================== 查询 ====================
func get_group(group: int) -> Array[RecipeIngredient]:
	match group:
		Group.MAIN:
			return main
		Group.SIDE:
			return side
		Group.SEASONING:
			return seasoning
		Group.MISC:
			return misc
	return []

func get_all_ingredients() -> Array[RecipeIngredient]:
	var result: Array[RecipeIngredient] = []
	result.append_array(main)
	result.append_array(side)
	result.append_array(seasoning)
	result.append_array(misc)
	return result

# 按默认材料计算菜谱价值（原材料价值总和）
func get_default_value() -> int:
	var total := 0
	for ingredient in get_all_ingredients():
		var item := ingredient.get_default_item()
		if item != null:
			total += item.value * ingredient.count
	return total

func get_method_text() -> String:
	if tags.is_empty():
		return method
	return "%s / %s" % [method, "、".join(tags)]
