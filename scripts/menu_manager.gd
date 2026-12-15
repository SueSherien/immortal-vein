# menu_manager.gd
# 客栈点菜单数据层（Autoload: MenuManager）。
# - 每个分类固定 5 个栏位；未来再接入声望解锁
# - 今日菜单 / 明日菜单
# - 营业中保存只写明日；未营业保存时今日和明日同步
# - 每天寅时结束后把明日滚成今日
extends Node

signal menu_changed
signal today_menu_changed

const SAVE_PATH: String = "user://menu_save.json"
const SAVE_VERSION: int = 1
const SLOTS_PER_CATEGORY: int = 5

const MENU_CATEGORIES: Array[int] = [
	RecipeData.MenuCategory.SIGNATURE,
	RecipeData.MenuCategory.DISH,
	RecipeData.MenuCategory.STAPLE,
	RecipeData.MenuCategory.DIM_SUM,
	RecipeData.MenuCategory.BEVERAGE,
]

var _today: Dictionary = {}
var _tomorrow: Dictionary = {}
var _recipe_cache: Dictionary = {}
var _today_recipes: Array[RecipeData] = []
var _tomorrow_recipes: Array[RecipeData] = []
var _today_recipes_valid: bool = false
var _tomorrow_recipes_valid: bool = false

func _ready() -> void:
	load_data()
	TimeManager.dayEnded.connect(_on_day_ended)

# ==================== 查询 ====================
func get_slot_count(_category: int) -> int:
	# 预留声望解锁入口；当前固定 5 个。
	return SLOTS_PER_CATEGORY

func get_unlocked_slot_count(category: int) -> int:
	# 未来：按酒馆总声望解锁，最多 SLOTS_PER_CATEGORY。
	return get_slot_count(category)

func get_menu(is_tomorrow: bool) -> Dictionary:
	return (_tomorrow if is_tomorrow else _today).duplicate(true)

func get_today_menu() -> Dictionary:
	return get_menu(false)

func get_tomorrow_menu() -> Dictionary:
	return get_menu(true)

# 当前编辑应写入哪一份：营业中写明日，未营业写今日。
func is_editing_tomorrow() -> bool:
	return BusinessManager.is_open

func get_editable_menu() -> Dictionary:
	return get_menu(is_editing_tomorrow())

func get_today_recipes() -> Array[RecipeData]:
	if not _today_recipes_valid:
		_today_recipes = _collect_recipes(_today)
		_today_recipes_valid = true
	return _today_recipes

func get_tomorrow_recipes() -> Array[RecipeData]:
	if not _tomorrow_recipes_valid:
		_tomorrow_recipes = _collect_recipes(_tomorrow)
		_tomorrow_recipes_valid = true
	return _tomorrow_recipes

func get_recipes_for_menu(menu: Dictionary) -> Array[RecipeData]:
	return _collect_recipes(menu)

func get_recipe_at(menu: Dictionary, category: int, slot: int) -> RecipeData:
	var slots: Array = menu.get(category, [])
	if slot < 0 or slot >= slots.size():
		return null
	return _load_recipe(String(slots[slot]))

func get_slot_path(menu: Dictionary, category: int, slot: int) -> String:
	var slots: Array = menu.get(category, [])
	if slot < 0 or slot >= slots.size():
		return ""
	return String(slots[slot])

func find_recipe_slot(menu: Dictionary, recipe_path: String) -> Vector2i:
	if recipe_path.is_empty():
		return Vector2i(-1, -1)
	for category in MENU_CATEGORIES:
		var slots: Array = menu.get(category, [])
		for i in range(slots.size()):
			if String(slots[i]) == recipe_path:
				return Vector2i(category, i)
	return Vector2i(-1, -1)

func has_any_today_dish() -> bool:
	return not get_today_recipes().is_empty()

# ==================== 保存 / 应用 ====================
# working 是 UI 编辑中的完整菜单副本。
func apply_editable_menu(working: Dictionary, is_tomorrow: bool) -> void:
	var sanitized := _sanitize_menu(working)
	if is_tomorrow:
		_tomorrow = sanitized
	else:
		_today = sanitized
		_tomorrow = sanitized.duplicate(true)
	_invalidate_cache()
	save_data()
	menu_changed.emit()
	today_menu_changed.emit()

func _on_day_ended() -> void:
	# 每天寅时强制结束营业（客人离场 / 已上菜订单结算），然后再滚动菜单。
	if BusinessManager.is_open:
		BusinessManager.close_business()
	# 明日 -> 今日，新的明日先与今日保持一致。
	_today = _tomorrow.duplicate(true)
	_tomorrow = _today.duplicate(true)
	_invalidate_cache()
	save_data()
	menu_changed.emit()
	today_menu_changed.emit()

# ==================== 内部 ====================
func _empty_menu() -> Dictionary:
	var menu: Dictionary = {}
	for category in MENU_CATEGORIES:
		menu[category] = _empty_slots()
	return menu

func _empty_slots() -> Array[String]:
	var slots: Array[String] = []
	slots.resize(SLOTS_PER_CATEGORY)
	return slots

func _collect_recipes(menu: Dictionary) -> Array[RecipeData]:
	var result: Array[RecipeData] = []
	var seen: Dictionary = {}
	for category in MENU_CATEGORIES:
		var slots: Array = menu.get(category, [])
		for path_value in slots:
			var path := String(path_value)
			if path.is_empty() or seen.has(path):
				continue
			var recipe := _load_recipe(path)
			if recipe == null:
				continue
			# 半成品菜谱不能进入点菜单。
			if not recipe.is_menu_dish():
				continue
			# 招牌栏位可以放任意分类的菜谱；其他分类必须与菜谱固定分类一致。
			if category != RecipeData.MenuCategory.SIGNATURE and int(recipe.menuCategory) != category:
				continue
			seen[path] = true
			result.append(recipe)
	return result

func _sanitize_menu(menu: Dictionary) -> Dictionary:
	var result := _empty_menu()
	var seen: Dictionary = {}
	for category in MENU_CATEGORIES:
		var source: Array = menu.get(category, [])
		var target: Array[String] = result[category]
		for i in range(mini(source.size(), SLOTS_PER_CATEGORY)):
			var path := String(source[i])
			if path.is_empty() or seen.has(path):
				continue
			var recipe := _load_recipe(path)
			if recipe == null:
				continue
			# 半成品菜谱不能进入点菜单。
			if not recipe.is_menu_dish():
				continue
			# 招牌栏位可以放任意分类的菜谱；其他分类必须与菜谱固定分类一致。
			if category != RecipeData.MenuCategory.SIGNATURE and int(recipe.menuCategory) != category:
				continue
			seen[path] = true
			target[i] = path
		result[category] = target
	return result

func _load_recipe(path: String) -> RecipeData:
	if path.is_empty():
		return null
	if _recipe_cache.has(path):
		return _recipe_cache[path]
	var resource := load(path)
	if resource is RecipeData:
		_recipe_cache[path] = resource
		return resource
	_recipe_cache[path] = null
	return null

func _invalidate_cache() -> void:
	_today_recipes_valid = false
	_tomorrow_recipes_valid = false
	_today_recipes.clear()
	_tomorrow_recipes.clear()

# ==================== 存档 ====================
func save_data() -> bool:
	var data := {
		"version": SAVE_VERSION,
		"today": _menu_to_json(_today),
		"tomorrow": _menu_to_json(_tomorrow),
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("MenuManager: 无法写入 %s" % SAVE_PATH)
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return true

func load_data() -> void:
	_today = _empty_menu()
	_tomorrow = _empty_menu()
	_recipe_cache.clear()
	_invalidate_cache()

	if FileAccess.file_exists(SAVE_PATH):
		var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if file != null:
			var text := file.get_as_text()
			file.close()
			var parsed = JSON.parse_string(text)
			if parsed is Dictionary:
				_today = _menu_from_json(parsed.get("today", {}))
				_tomorrow = _menu_from_json(parsed.get("tomorrow", {}))
	if _today.is_empty():
		_today = _empty_menu()
	if _tomorrow.is_empty():
		_tomorrow = _today.duplicate(true)

func reset() -> void:
	_today = _empty_menu()
	_tomorrow = _empty_menu()
	_invalidate_cache()
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	save_data()
	menu_changed.emit()
	today_menu_changed.emit()

func _menu_to_json(menu: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for category in MENU_CATEGORIES:
		result[str(category)] = menu.get(category, _empty_slots())
	return result

func _menu_from_json(raw: Variant) -> Dictionary:
	var result := _empty_menu()
	if not (raw is Dictionary):
		return result
	for category in MENU_CATEGORIES:
		var source = raw.get(str(category), [])
		if not (source is Array):
			continue
		var target: Array[String] = result[category]
		for i in range(mini(source.size(), SLOTS_PER_CATEGORY)):
			target[i] = String(source[i])
		result[category] = target
	return _sanitize_menu(result)
