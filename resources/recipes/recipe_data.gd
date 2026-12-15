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

# 点菜单分类。菜谱分类是固定属性，菜单栏位只接受同分类菜谱。
enum MenuCategory {
	SIGNATURE, # 招牌
	DISH,      # 菜品（肉菜 / 素菜 / 水产统一归入）
	STAPLE,    # 主食
	DIM_SUM,   # 点心
	BEVERAGE,  # 酒饮
}

# 声望上限（满级后不再增加）与 5 个声望等级（0 = 从未售出，不显示标识）
const REPUTATION_MAX: int = 10000

enum ReputationTier {
	NONE,
	GREEN,
	BLUE,
	PURPLE,
	GOLD,
	ORANGE,
}

# ==================== 基本信息 ====================
@export var recipeName: String = ""
@export_multiline var description: String = ""
@export_multiline var encyclopedia: String = ""
# 做法，例如「炖煮」
@export var method: String = ""
# 分类标签，例如 ["肉菜"]
@export var tags: Array[String] = []
# 制作设备显示文本（保留给说明/旧数据；逻辑判断优先使用 cooking_tool）
@export var equipment: String = "stove"
# 所需烹饪工具（灶台 / 烧锅 / 未来新增工具），与厨房设备的 PlaceableData.cooking_tool 对应
@export var cooking_tool: CookingTool.Kind = CookingTool.Kind.STOVE
# 点菜单分类
@export var menuCategory: MenuCategory = MenuCategory.DISH

# ==================== 材料 ====================
@export var main: Array[RecipeIngredient] = []
@export var side: Array[RecipeIngredient] = []
@export var seasoning: Array[RecipeIngredient] = []
@export var misc: Array[RecipeIngredient] = []

# ==================== 成品 ====================
@export var product: ItemData
# 基础成品数量（x10 对应 baseYield；x20 时翻倍）
@export_range(1, 999, 1) var baseYield: int = 10
# 声望（累计销量；0 = 尚未销售；最高 10000，不再增加）
@export var reputation: int = 0:
	set(value):
		reputation = clampi(value, 0, REPUTATION_MAX)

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

# 按默认材料计算整批材料价值（单位：铜）
func get_batch_value() -> int:
	var total := 0
	for ingredient in get_all_ingredients():
		if ingredient == null:
			continue
		var item := ingredient.get_default_item()
		if item != null:
			total += maxi(0, item.value) * maxi(1, ingredient.count)
	return total

# 兼容旧调用：返回整批默认材料价值
func get_default_value() -> int:
	return get_batch_value()

# 单份售价（单位：铜）= 整批默认材料价值 / 基础产量，向上取整。
# 原料 value 与商店售价无关；x20 时材料数量和产量同时翻倍，单价不变。
func get_unit_price() -> int:
	var batch_value := get_batch_value()
	if batch_value <= 0:
		return 0
	var yield_count := maxi(1, baseYield)
	return ceili(float(batch_value) / float(yield_count))

func get_equipment_name() -> String:
	var tool_name := CookingTool.get_display_name(int(cooking_tool))
	return tool_name if not tool_name.is_empty() else equipment

# 只有成品菜（DishData）可以进入点菜单；半成品菜谱只能在烹饪界面显示。
func is_menu_dish() -> bool:
	return product is DishData

static func get_reputation_tier(value: int) -> int:
	var rep := clampi(value, 0, REPUTATION_MAX)
	if rep <= 0:
		return ReputationTier.NONE
	if rep <= 1000:
		return ReputationTier.GREEN
	if rep <= 3000:
		return ReputationTier.BLUE
	if rep <= 6000:
		return ReputationTier.PURPLE
	if rep < REPUTATION_MAX:
		return ReputationTier.GOLD
	return ReputationTier.ORANGE

static func get_menu_category_name(category: int) -> String:
	match category:
		MenuCategory.SIGNATURE:
			return "招牌"
		MenuCategory.DISH:
			return "菜品"
		MenuCategory.STAPLE:
			return "主食"
		MenuCategory.DIM_SUM:
			return "点心"
		MenuCategory.BEVERAGE:
			return "酒饮"
	return ""

func get_method_text() -> String:
	if tags.is_empty():
		return method
	return "%s / %s" % [method, "、".join(tags)]
