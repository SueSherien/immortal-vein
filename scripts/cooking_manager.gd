# cooking_manager.gd
# 烹饪系统全局管理器（Autoload: CookingManager）
# - 扫描菜谱、维护已掌握菜谱与「保存菜谱」替换方案
# - 管理每座灶台的烹饪状态（真实时间 30 秒）
# - 地面掉落物由 GroundItemManager 统一管理
# - 全部状态持久化到 user://cooking_save.json
extends Node

signal stove_state_changed(anchor: Vector2i)

const SAVE_PATH: String = "user://cooking_save.json"
const SAVE_VERSION: int = 1
const RECIPE_DIR: String = "res://resources/recipes"
const COOK_SECONDS: float = 30.0

var _recipes: Array[RecipeData] = []
var _recipes_loaded: bool = false
var _loaded: bool = false

# recipe resource_path -> true
var _known_recipes: Dictionary = {}
# recipe resource_path -> Array[String] (item resource paths, 与菜谱材料顺序一致)
var _saved_choices: Dictionary = {}
# "x,y" -> cooking state Dictionary
var _stove_states: Dictionary = {}
var _item_cache: Dictionary = {}

# ==================== 生命周期 ====================
func _ready() -> void:
	load_data()
	set_process(true)

func _process(_delta: float) -> void:
	if not _loaded:
		return
	var now := Time.get_unix_time_from_system()
	var changed := false
	for key in _stove_states.keys():
		var state: Dictionary = _stove_states[key]
		if String(state.get("state", "")) != "cooking":
			continue
		if now >= float(state.get("ready_at", 0.0)):
			state["state"] = "ready"
			_stove_states[key] = state
			stove_state_changed.emit(_key_to_anchor(String(key)))
			changed = true
	if changed:
		save_data()

# ==================== 菜谱 ====================
func get_recipes() -> Array[RecipeData]:
	_ensure_recipes_loaded()
	return _recipes

func _ensure_recipes_loaded() -> void:
	if _recipes_loaded:
		return
	_recipes_loaded = true
	var dir := DirAccess.open(RECIPE_DIR)
	if dir == null:
		push_warning("CookingManager: 无法读取菜谱目录 %s" % RECIPE_DIR)
		return
	dir.list_dir_begin()
	var file := dir.get_next()
	while file != "":
		if not dir.current_is_dir() and file.ends_with(".tres"):
			var res := load(RECIPE_DIR + "/" + file)
			if res is RecipeData:
				_recipes.append(res)
		file = dir.get_next()
	dir.list_dir_end()
	_recipes.sort_custom(func(a: RecipeData, b: RecipeData) -> bool:
		return a.recipeName < b.recipeName)

func is_recipe_known(recipe: RecipeData) -> bool:
	if recipe == null or recipe.resource_path.is_empty():
		return false
	return _known_recipes.has(recipe.resource_path)

func set_recipe_known(recipe: RecipeData, known: bool) -> void:
	if recipe == null or recipe.resource_path.is_empty():
		return
	if known:
		_known_recipes[recipe.resource_path] = true
	else:
		_known_recipes.erase(recipe.resource_path)
	save_data()

# 返回某个材料槽当前选择的物品（优先「保存菜谱」里的方案）
func get_chosen_item(recipe: RecipeData, slot_index: int) -> ItemData:
	if recipe == null:
		return null
	var ingredients := recipe.get_all_ingredients()
	if slot_index < 0 or slot_index >= ingredients.size():
		return null
	var ingredient := ingredients[slot_index]
	var saved: Array = _saved_choices.get(recipe.resource_path, [])
	if slot_index < saved.size():
		var item := _load_item(String(saved[slot_index]))
		if ingredient.is_allowed(item):
			return item
	return ingredient.get_default_item()

func save_recipe_choices(recipe: RecipeData, items: Array[ItemData]) -> void:
	if recipe == null or recipe.resource_path.is_empty():
		return
	var paths: Array[String] = []
	for item in items:
		paths.append(item.resource_path if item != null else "")
	_saved_choices[recipe.resource_path] = paths
	save_data()

# ==================== 灶台烹饪状态 ====================
func get_stove_state(anchor: Vector2i) -> Dictionary:
	return _stove_states.get(_anchor_key(anchor), {})

func is_stove_cooking(anchor: Vector2i) -> bool:
	var state := get_stove_state(anchor)
	return String(state.get("state", "")) == "cooking"

func is_stove_ready(anchor: Vector2i) -> bool:
	var state := get_stove_state(anchor)
	return String(state.get("state", "")) == "ready"

func get_remaining(anchor: Vector2i) -> float:
	var state := get_stove_state(anchor)
	if String(state.get("state", "")) != "cooking":
		return 0.0
	return maxf(0.0, float(state.get("ready_at", 0.0)) - Time.get_unix_time_from_system())

# deducted: Array[{ "item": String path, "count": int }]
func start_cooking(anchor: Vector2i, recipe: RecipeData, multiplier: int, deducted: Array) -> bool:
	if recipe == null or recipe.product == null:
		return false
	if not get_stove_state(anchor).is_empty():
		return false
	var state := {
		"recipe": recipe.resource_path,
		"multiplier": maxi(1, multiplier),
		"ready_at": Time.get_unix_time_from_system() + COOK_SECONDS,
		"state": "cooking",
		"deducted": deducted,
		"dish": recipe.product.resource_path,
		"count": recipe.baseYield * maxi(1, multiplier),
	}
	_stove_states[_anchor_key(anchor)] = state
	save_data()
	stove_state_changed.emit(anchor)
	return true

# 取消烹饪：清除状态并返回被扣除的材料列表，由场景负责生成掉落物
func cancel_cooking(anchor: Vector2i) -> Array:
	var key := _anchor_key(anchor)
	var state: Dictionary = _stove_states.get(key, {})
	if state.is_empty():
		return []
	_stove_states.erase(key)
	save_data()
	stove_state_changed.emit(anchor)
	return state.get("deducted", [])

# 收获成品：清除状态并返回 { item: ItemData, count: int }
func collect_cooking(anchor: Vector2i) -> Dictionary:
	var key := _anchor_key(anchor)
	var state: Dictionary = _stove_states.get(key, {})
	if String(state.get("state", "")) != "ready":
		return {}
	var item := _load_item(String(state.get("dish", "")))
	if item == null:
		return {}
	var count := maxi(1, int(state.get("count", 1)))
	_stove_states.erase(key)
	save_data()
	stove_state_changed.emit(anchor)
	return {"item": item, "count": count}

# ==================== 存档 ====================
func save_data() -> bool:
	_ensure_recipes_loaded()
	var stoves: Dictionary = {}
	for key in _stove_states.keys():
		stoves[key] = _stove_states[key]
	var data := {
		"version": SAVE_VERSION,
		"known": _known_recipes.keys(),
		"choices": _saved_choices,
		"stoves": stoves,
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("CookingManager: 无法写入 %s" % SAVE_PATH)
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return true

func load_data() -> void:
	_loaded = false
	_ensure_recipes_loaded()
	_known_recipes.clear()
	_saved_choices.clear()
	_stove_states.clear()

	if FileAccess.file_exists(SAVE_PATH):
		var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if file != null:
			var text := file.get_as_text()
			file.close()
			var parsed = JSON.parse_string(text)
			if typeof(parsed) == TYPE_DICTIONARY:
				for path in parsed.get("known", []):
					_known_recipes[String(path)] = true
				var choices = parsed.get("choices", {})
				if typeof(choices) == TYPE_DICTIONARY:
					for recipe_path in choices.keys():
						var arr = choices[recipe_path]
						if arr is Array:
							_saved_choices[String(recipe_path)] = arr
				var stoves = parsed.get("stoves", {})
				if typeof(stoves) == TYPE_DICTIONARY:
					for key in stoves.keys():
						var state = stoves[key]
						if state is Dictionary:
							_stove_states[String(key)] = state

	# 默认已掌握的菜谱始终保留
	for recipe in _recipes:
		if recipe.knownByDefault and not recipe.resource_path.is_empty():
			_known_recipes[recipe.resource_path] = true

	_loaded = true

func reset() -> void:
	_ensure_recipes_loaded()
	_known_recipes.clear()
	_saved_choices.clear()
	_stove_states.clear()
	for recipe in _recipes:
		if recipe.knownByDefault and not recipe.resource_path.is_empty():
			_known_recipes[recipe.resource_path] = true
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	save_data()

# ==================== 工具 ====================
func _load_item(path: String) -> ItemData:
	if path.is_empty():
		return null
	if _item_cache.has(path):
		return _item_cache[path]
	var item := load(path) as ItemData
	if item != null:
		_item_cache[path] = item
	return item

func _anchor_key(anchor: Vector2i) -> String:
	return "%d,%d" % [anchor.x, anchor.y]

func _key_to_anchor(key: String) -> Vector2i:
	var parts := key.split(",")
	if parts.size() != 2:
		return Vector2i.ZERO
	return Vector2i(int(parts[0]), int(parts[1]))
