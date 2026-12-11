# recipe_ingredient.gd
# 菜谱中的一条材料需求：可在多个候选物品中选一个，并指定所需数量。
extends Resource
class_name RecipeIngredient

# 允许的物品（例如 [猪肉, 五花肉]）；UI 默认使用第一个
@export var options: Array[ItemData] = []
@export_range(1, 99, 1) var count: int = 1

func get_default_item() -> ItemData:
	return options[0] if not options.is_empty() else null

func is_allowed(item: ItemData) -> bool:
	if item == null:
		return false
	var item_path := item.resource_path
	for option in options:
		if option == item:
			return true
		if not item_path.is_empty() and option != null and option.resource_path == item_path:
			return true
	return false
