# stove_ui.gd
# 灶台 UI：菜谱选择、材料汇总、烹饪与取消、保存替换方案。
# 菜谱 / 进度 / 掉落物的持久化由 CookingManager 负责；本脚本只处理界面与扣除材料。
extends Control

signal closed
# 取消制作时把被扣除的材料交给场景生成掉落物
signal cooking_cancelled(anchor: Vector2i, deducted: Array)

const SLOT_SCENE: PackedScene = preload("res://ui/slots/slot_button.tscn")
const DISPLAY_MAX: int = 99
const COOK_SLOTS_PER_ROW: int = 8

@onready var _icon: TextureRect = $IfoPanel/Margin/HBox/IconColumn/IconCenter/Icon
@onready var _encyclopedia_button: Button = $IfoPanel/Margin/HBox/IconColumn/EncyclopediaButton
@onready var _basic_button: Button = $IfoPanel/Margin/HBox/InfoVBox/TabHBox/BasicButton
@onready var _effect_button: Button = $IfoPanel/Margin/HBox/InfoVBox/TabHBox/EffectButton
@onready var _info_label: Label = $IfoPanel/Margin/HBox/InfoVBox/InfoScroll/InfoLabel
@onready var _search_edit: LineEdit = $SearchPanel/Margin/HBox/SearchEdit
@onready var _recipe_grid: GridContainer = $RecipePanel/Margin/RecipeScroll/RecipeGrid
@onready var _inventory_title: Label = $InventoryPanel/Margin/VBox/InvTitle
@onready var _inventory_grid: GridContainer = $InventoryPanel/Margin/VBox/InvScroll/InvGrid
@onready var _countdown_label: Label = $BottomBar/Margin/HBox/StatusVBox/CountdownLabel
@onready var _x10_button: Button = $BottomBar/Margin/HBox/StatusVBox/MultiplierHBox/X10
@onready var _x20_button: Button = $BottomBar/Margin/HBox/StatusVBox/MultiplierHBox/X20
@onready var _start_button: Button = $BottomBar/Margin/HBox/StartButton
@onready var _save_button: Button = $BottomBar/Margin/HBox/SaveButton
@onready var _exit_button: Button = $BottomBar/Margin/HBox/ExitButton
@onready var _popup: PanelContainer = $EncyclopediaPopup
@onready var _popup_title: Label = $EncyclopediaPopup/Margin/VBox/TitleLabel
@onready var _popup_content: Label = $EncyclopediaPopup/Margin/VBox/Scroll/ContentLabel
@onready var _popup_close: Button = $EncyclopediaPopup/Margin/VBox/CloseButton

@onready var _cook_group_boxes: Array = [
	$CookPanel/Margin/VBox/RowMain/Slots,
	$CookPanel/Margin/VBox/RowSide/Slots,
	$CookPanel/Margin/VBox/RowSeasoning/Slots,
	$CookPanel/Margin/VBox/RowMisc/Slots,
]

var _anchor: Vector2i = Vector2i.ZERO
var _cooking_tool: int = CookingTool.Kind.STOVE
var _storages: Array[Inventory] = []
var _player_inventory: Inventory = null
var _selected_recipe: RecipeData = null
var _multiplier: int = 1
var _info_tab: int = 0
var _chosen: Dictionary = {}
var _selected_inventory_item: ItemData = null
var _selected_inventory_index: int = -1

var _recipe_buttons: Array[Button] = []
var _inventory_buttons: Array[Button] = []
var _cook_buttons: Array[Button] = []
var _inventory_entries: Array = []

# 短暂提示（保存菜谱等），避免被每帧倒计时刷新覆盖
var _status_message: String = ""
var _status_until: int = 0

# ==================== 生命周期 ====================
func _ready() -> void:
	_build_cook_buttons()
	_exit_button.pressed.connect(close)
	_basic_button.pressed.connect(_on_tab_pressed.bind(0))
	_effect_button.pressed.connect(_on_tab_pressed.bind(1))
	_encyclopedia_button.pressed.connect(_show_encyclopedia)
	_popup_close.pressed.connect(_popup.hide)
	_search_edit.text_changed.connect(_on_search_changed)
	_x10_button.pressed.connect(_on_multiplier_pressed.bind(1))
	_x20_button.pressed.connect(_on_multiplier_pressed.bind(2))
	_start_button.pressed.connect(_on_start_pressed)
	_save_button.pressed.connect(_on_save_pressed)
	CookingManager.stove_state_changed.connect(_on_stove_state_changed)
	_popup.hide()
	hide()

func open(anchor: Vector2i, inventories: Array, player_inventory: Inventory, cooking_tool: int = CookingTool.Kind.STOVE) -> void:
	_anchor = anchor
	_cooking_tool = cooking_tool
	_storages.clear()
	for inv in inventories:
		if inv is Inventory:
			_storages.append(inv)
	_player_inventory = player_inventory

	_selected_inventory_item = null
	_selected_inventory_index = -1
	_popup.hide()

	# 同一套 UI 服务不同厨房工具：切换工具时清掉不属于当前工具的已选菜谱。
	if _selected_recipe != null and int(_selected_recipe.cooking_tool) != _cooking_tool:
		_selected_recipe = null
	_refresh_recipe_list()
	var known := _get_filtered_known_recipes()
	if _selected_recipe == null or not CookingManager.is_recipe_known(_selected_recipe) or int(_selected_recipe.cooking_tool) != _cooking_tool:
		_selected_recipe = null
		if not known.is_empty():
			_select_recipe(known[0])
	else:
		_select_recipe(_selected_recipe)
	if _selected_recipe == null:
		_icon.texture = null
		_info_label.text = "暂无可使用菜谱"
		_refresh_cook_panel()
		_refresh_inventory_panel()
		_refresh_recipe_highlights()
		_refresh_state()
	show()

func close() -> void:
	_popup.hide()
	hide()
	closed.emit()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _popup.visible:
			_popup.hide()
		else:
			close()

func _process(_delta: float) -> void:
	if not visible:
		return
	_update_countdown_text()

# ==================== 菜谱 ====================
func _get_filtered_known_recipes() -> Array[RecipeData]:
	var result: Array[RecipeData] = []
	var keyword := _search_edit.text.strip_edges()
	for recipe in CookingManager.get_recipes():
		if not CookingManager.is_recipe_known(recipe):
			continue
		if int(recipe.cooking_tool) != _cooking_tool:
			continue
		if not keyword.is_empty() and not recipe.recipeName.contains(keyword):
			continue
		result.append(recipe)
	return result

func _refresh_recipe_list() -> void:
	for button in _recipe_buttons:
		button.queue_free()
	_recipe_buttons.clear()

	var recipes := _get_filtered_known_recipes()
	for i in range(recipes.size()):
		var recipe := recipes[i]
		var button: Button = SLOT_SCENE.instantiate()
		button.slotIndex = i
		button.tooltip_text = recipe.recipeName
		_recipe_grid.add_child(button)
		_recipe_buttons.append(button)
		var slot := Slot.new()
		slot.item = recipe.product
		slot.count = 1
		button.displaySlot(slot)
		button.set_reputation(recipe.reputation)
		button.pressed.connect(_on_recipe_pressed.bind(recipe))
	_refresh_recipe_highlights()

func _on_recipe_pressed(recipe: RecipeData) -> void:
	if _cooking_locked():
		return
	_select_recipe(recipe)

func _select_recipe(recipe: RecipeData) -> void:
	_selected_recipe = recipe
	_chosen.clear()
	_selected_inventory_item = null
	_selected_inventory_index = -1
	if recipe != null:
		_icon.texture = recipe.product.itemTexture if recipe.product != null else null
		var ingredients := recipe.get_all_ingredients()
		for i in range(ingredients.size()):
			_chosen[i] = CookingManager.get_chosen_item(recipe, i)
	_refresh_info()
	_refresh_cook_panel()
	_refresh_inventory_panel()
	_refresh_recipe_highlights()
	_refresh_state()

func _refresh_recipe_highlights() -> void:
	var recipes := _get_filtered_known_recipes()
	for i in range(_recipe_buttons.size()):
		var button := _recipe_buttons[i]
		var recipe: RecipeData = recipes[i] if i < recipes.size() else null
		button.setHighlighted(recipe != null and recipe == _selected_recipe)

func _on_search_changed(_text: String) -> void:
	_refresh_recipe_list()
	_refresh_state()

# ==================== 说明框 ====================
func _on_tab_pressed(tab: int) -> void:
	_info_tab = tab
	_refresh_info()

func _refresh_info() -> void:
	_basic_button.modulate = Color(1, 1, 1, 1) if _info_tab == 0 else Color(0.7, 0.7, 0.7, 1)
	_effect_button.modulate = Color(1, 1, 1, 1) if _info_tab == 1 else Color(0.7, 0.7, 0.7, 1)

	if _selected_recipe == null:
		_info_label.text = "暂无可使用菜谱"
		return

	var recipe := _selected_recipe
	if _info_tab == 0:
		var lines := PackedStringArray()
		lines.append("名称：%s" % recipe.recipeName)
		lines.append("简介：%s" % (recipe.description if not recipe.description.is_empty() else "暂无"))
		lines.append("做法：%s" % recipe.get_method_text())
		lines.append("设备：%s" % recipe.get_equipment_name())
		lines.append("")
		lines.append("【材料】")
		lines.append("主：" + _format_group(recipe.main))
		lines.append("配：" + _format_group(recipe.side))
		lines.append("味：" + _format_group(recipe.seasoning))
		lines.append("杂：" + _format_group(recipe.misc))
		lines.append("")
		lines.append("【商业属性】")
		lines.append("售价：%s / 份" % MoneyUtils.format_text(recipe.get_unit_price()))
		lines.append("整批成本：%s（%d 份）" % [
			MoneyUtils.format_text(recipe.get_batch_value()),
			maxi(1, recipe.baseYield),
		])
		lines.append("声望：%d（累计销量）" % recipe.reputation)
		lines.append("产量：%d / 次（x20 翻倍）" % recipe.baseYield)
		_info_label.text = "\n".join(lines)
	else:
		var lines := PackedStringArray()
		lines.append("【养成属性】")
		lines.append("力量经验：暂未开放")
		lines.append("")
		lines.append("【营地属性】")
		lines.append("精力恢复：暂未开放")
		lines.append("心智恢复：暂未开放")
		_info_label.text = "\n".join(lines)

func _format_group(ingredients: Array) -> String:
	if ingredients.is_empty():
		return "无"
	var parts := PackedStringArray()
	for ingredient in ingredients:
		parts.append(_format_ingredient(ingredient))
	return "、".join(parts)

func _format_ingredient(ingredient: RecipeIngredient) -> String:
	if ingredient == null or ingredient.options.is_empty():
		return "无"
	var names := PackedStringArray()
	for option in ingredient.options:
		if option != null:
			names.append(option.itemName)
	return "%s ×%d" % [" / ".join(names), ingredient.count]

func _show_encyclopedia() -> void:
	if _selected_recipe == null:
		return
	_popup_title.text = "%s · 百科" % _selected_recipe.recipeName
	var content := _selected_recipe.encyclopedia.strip_edges()
	_popup_content.text = content if not content.is_empty() else "暂无百科资料"
	_popup.show()
	_popup.move_to_front()

# ==================== 材料面板 ====================
func _all_inventories() -> Array[Inventory]:
	var result: Array[Inventory] = []
	if _player_inventory != null:
		result.append(_player_inventory)
	for inv in _storages:
		if inv != null and not result.has(inv):
			result.append(inv)
	return result

func _refresh_inventory_panel() -> void:
	_inventory_entries = _collect_inventory_entries()
	_inventory_title.text = ("所需材料" if _selected_recipe != null else "全部食材") \
			+ "（背包 + 厨房储物柜）"

	for button in _inventory_buttons:
		button.queue_free()
	_inventory_buttons.clear()

	var count := maxi(_inventory_entries.size(), 16)
	for i in range(count):
		var button: Button = SLOT_SCENE.instantiate()
		button.slotIndex = i
		_inventory_grid.add_child(button)
		_inventory_buttons.append(button)
		button.mouseLeftPressed.connect(_on_inventory_slot_pressed)
		if i < _inventory_entries.size():
			var entry: Dictionary = _inventory_entries[i]
			var item: ItemData = entry["item"]
			var merged := Slot.new()
			merged.item = item
			merged.count = mini(int(entry["count"]), DISPLAY_MAX + 1)
			button.displaySlot(merged)
			button.dragItem = item
			if _selected_inventory_item != null and _same_item(item, _selected_inventory_item):
				button.setHighlighted(true)
	_refresh_inventory_highlight()

func _collect_inventory_entries() -> Array:
	var totals: Dictionary = {}
	var order: Array[String] = []
	for inv in _all_inventories():
		for slot in inv.slots:
			if slot == null or slot.isEmpty():
				continue
			if not _inventory_item_allowed(slot.item):
				continue
			var key := _item_key(slot.item)
			if not totals.has(key):
				totals[key] = {"item": slot.item, "count": 0}
				order.append(key)
			totals[key]["count"] += slot.count

	var result: Array = []
	for key in order:
		result.append(totals[key])
	return result

func _inventory_item_allowed(item: ItemData) -> bool:
	if item == null:
		return false
	if _selected_recipe == null:
		return item.is_cooking_ingredient()
	for ingredient in _selected_recipe.get_all_ingredients():
		if ingredient.is_allowed(item):
			return true
	return false

func _on_inventory_slot_pressed(index: int) -> void:
	if _cooking_locked() or index < 0 or index >= _inventory_entries.size():
		return
	var entry: Dictionary = _inventory_entries[index]
	var item: ItemData = entry["item"]
	if _selected_inventory_item != null and _same_item(item, _selected_inventory_item):
		_selected_inventory_item = null
		_selected_inventory_index = -1
	else:
		_selected_inventory_item = item
		_selected_inventory_index = index
	_refresh_inventory_highlight()

func _refresh_inventory_highlight() -> void:
	for i in range(_inventory_buttons.size()):
		var highlighted := false
		if i < _inventory_entries.size() and _selected_inventory_item != null:
			var entry: Dictionary = _inventory_entries[i]
			highlighted = _same_item(entry["item"], _selected_inventory_item)
		_inventory_buttons[i].setHighlighted(highlighted)

# ==================== 烹饪槽 ====================
func _build_cook_buttons() -> void:
	for box in _cook_group_boxes:
		for i in range(COOK_SLOTS_PER_ROW):
			var button: Button = SLOT_SCENE.instantiate()
			button.slotIndex = -1
			box.add_child(button)
			_cook_buttons.append(button)
			button.mouseLeftPressed.connect(_on_cook_slot_pressed)
			button.itemDropped.connect(_on_cook_item_dropped)

func _refresh_cook_panel() -> void:
	for button in _cook_buttons:
		button.clearDisplay()
		button.slotIndex = -1

	if _selected_recipe == null:
		return
	var offset := 0
	for group in range(4):
		var ingredients := _selected_recipe.get_group(group)
		for j in range(mini(ingredients.size(), COOK_SLOTS_PER_ROW)):
			var index := offset + j
			var ingredient: RecipeIngredient = ingredients[j]
			var item: ItemData = _chosen.get(index, null)
			if item == null:
				item = ingredient.get_default_item()
			if item == null:
				continue
			var required := ingredient.count * _multiplier
			var available := _available_count(item)
			var button: Button = _cook_buttons[group * COOK_SLOTS_PER_ROW + j]
			button.slotIndex = index
			button.displayRequirement(item, required, available)
		offset += ingredients.size()

func _on_cook_slot_pressed(index: int) -> void:
	if _cooking_locked() or _selected_recipe == null or index < 0:
		return
	var ingredients := _selected_recipe.get_all_ingredients()
	if index >= ingredients.size():
		return
	var ingredient: RecipeIngredient = ingredients[index]

	# 已从库存里选中物品：点击原料槽即完成替换
	if _selected_inventory_item != null and ingredient.is_allowed(_selected_inventory_item):
		_chosen[index] = _selected_inventory_item
		_selected_inventory_item = null
		_selected_inventory_index = -1
		_refresh_cook_panel()
		_refresh_inventory_panel()
		_refresh_state()
		return

	# 没有选中物品时，点击可在允许的候选材料之间切换
	_cycle_cook_option(index, ingredient)

func _on_cook_item_dropped(index: int, item: ItemData) -> void:
	if _cooking_locked() or _selected_recipe == null or item == null:
		return
	var ingredients := _selected_recipe.get_all_ingredients()
	if index < 0 or index >= ingredients.size():
		return
	var ingredient: RecipeIngredient = ingredients[index]
	if not ingredient.is_allowed(item):
		return
	_chosen[index] = item
	_selected_inventory_item = null
	_selected_inventory_index = -1
	_refresh_cook_panel()
	_refresh_inventory_panel()
	_refresh_state()

func _cycle_cook_option(index: int, ingredient: RecipeIngredient) -> void:
	if ingredient.options.size() <= 1:
		return
	var current: ItemData = _chosen.get(index, ingredient.get_default_item())
	var start := ingredient.options.find(current)
	for step in range(1, ingredient.options.size() + 1):
		var candidate: ItemData = ingredient.options[(start + step) % ingredient.options.size()]
		if _available_count(candidate) > 0:
			_chosen[index] = candidate
			_refresh_cook_panel()
			_refresh_state()
			return

# ==================== 数量与可用性 ====================
func _available_count(item: ItemData) -> int:
	if item == null:
		return 0
	var total := 0
	for inv in _all_inventories():
		for slot in inv.slots:
			if slot != null and not slot.isEmpty() and _same_item(slot.item, item):
				total += slot.count
	return total

func _can_start() -> bool:
	if _selected_recipe == null:
		return false
	var ingredients := _selected_recipe.get_all_ingredients()
	for i in range(ingredients.size()):
		var ingredient: RecipeIngredient = ingredients[i]
		var item: ItemData = _chosen.get(i, null)
		if item == null:
			item = ingredient.get_default_item()
		if item == null or not ingredient.is_allowed(item):
			return false
		if _available_count(item) < ingredient.count * _multiplier:
			return false
	return true

func _on_multiplier_pressed(multiplier: int) -> void:
	if _cooking_locked():
		return
	_multiplier = multiplier
	_refresh_cook_panel()
	_refresh_state()

# ==================== 开始 / 取消 / 保存 ====================
func _on_start_pressed() -> void:
	if _selected_recipe == null:
		return
	if CookingManager.is_stove_cooking(_anchor):
		_cancel_cooking()
		return
	if _cooking_locked():
		return
	if not _can_start():
		return

	var deducted := _deduct_materials()
	var started := CookingManager.start_cooking(_anchor, _selected_recipe, _multiplier, deducted)
	if started:
		close()
	else:
		_refund(deducted)
		_refresh_state()

func _cancel_cooking() -> void:
	var deducted := CookingManager.cancel_cooking(_anchor)
	cooking_cancelled.emit(_anchor, deducted)
	_refresh_state()

func _on_save_pressed() -> void:
	if _selected_recipe == null or _cooking_locked():
		return
	var ingredients := _selected_recipe.get_all_ingredients()
	var items: Array[ItemData] = []
	for i in range(ingredients.size()):
		var item: ItemData = _chosen.get(i, null)
		if item == null:
			item = ingredients[i].get_default_item()
		items.append(item)
	CookingManager.save_recipe_choices(_selected_recipe, items)
	_set_status("已保存当前材料选择")

func _deduct_materials() -> Array:
	var ingredients := _selected_recipe.get_all_ingredients()
	var totals: Dictionary = {}
	var order: Array[String] = []
	for i in range(ingredients.size()):
		var ingredient: RecipeIngredient = ingredients[i]
		var item: ItemData = _chosen.get(i, null)
		if item == null:
			item = ingredient.get_default_item()
		if item == null:
			continue
		var key := _item_key(item)
		if not totals.has(key):
			totals[key] = {"item": item, "count": 0}
			order.append(key)
		totals[key]["count"] += ingredient.count * _multiplier

	var deducted: Array = []
	for key in order:
		var item: ItemData = totals[key]["item"]
		var need := int(totals[key]["count"])
		var removed := _remove_item(item, need)
		if removed > 0:
			deducted.append({"item": item.resource_path, "count": removed})
	return deducted

func _remove_item(item: ItemData, amount: int) -> int:
	var remaining := amount
	for inv in _all_inventories():
		if remaining <= 0:
			break
		for i in range(inv.slots.size()):
			if remaining <= 0:
				break
			var slot := inv.slots[i]
			if slot == null or slot.isEmpty() or not _same_item(slot.item, item):
				continue
			var take := mini(remaining, slot.count)
			inv.removeItemAt(i, take)
			remaining -= take
	return amount - remaining

func _refund(deducted: Array) -> void:
	for entry in deducted:
		var item := load(String(entry.get("item", ""))) as ItemData
		if item == null:
			continue
		var count := int(entry.get("count", 0))
		for inv in _all_inventories():
			if count <= 0:
				break
			if inv.canAddItem(item, count):
				inv.addItem(item, count)
				count = 0
	_refresh_cook_panel()
	_refresh_inventory_panel()

# ==================== 状态 ====================
func _cooking_locked() -> bool:
	var state := CookingManager.get_stove_state(_anchor)
	return not String(state.get("state", "")).is_empty()

func _on_stove_state_changed(anchor: Vector2i) -> void:
	if visible and anchor == _anchor:
		_refresh_state()

func _refresh_state() -> void:
	var state := CookingManager.get_stove_state(_anchor)
	var phase := String(state.get("state", ""))
	var locked := not phase.is_empty()

	for button in _recipe_buttons:
		button.disabled = locked
	_search_edit.editable = not locked
	_x10_button.disabled = locked
	_x20_button.disabled = locked
	_x10_button.modulate = Color(1, 1, 1, 1) if _multiplier == 1 else Color(0.65, 0.65, 0.65, 1)
	_x20_button.modulate = Color(1, 1, 1, 1) if _multiplier == 2 else Color(0.65, 0.65, 0.65, 1)
	_save_button.disabled = locked or _selected_recipe == null

	if phase == "cooking":
		_start_button.text = "取消制作"
		_start_button.disabled = false
	elif phase == "ready":
		_start_button.text = "已可收获"
		_start_button.disabled = true
	else:
		_start_button.text = "开始制作"
		_start_button.disabled = not _can_start()
	_update_countdown_text()

func _set_status(message: String) -> void:
	_status_message = message
	_status_until = Time.get_ticks_msec() + 1200
	_countdown_label.text = message

func _update_countdown_text() -> void:
	if not visible:
		return
	if Time.get_ticks_msec() < _status_until:
		_countdown_label.text = _status_message
		return
	var state := CookingManager.get_stove_state(_anchor)
	var phase := String(state.get("state", ""))
	if phase == "cooking":
		var seconds := ceili(CookingManager.get_remaining(_anchor))
		_countdown_label.text = "烹饪中：剩余 %d 秒" % seconds
	elif phase == "ready":
		_countdown_label.text = "菜品已完成，靠近灶台按空格收获"
	else:
		if _selected_recipe == null:
			_countdown_label.text = "暂无可使用菜谱"
		elif _can_start():
			_countdown_label.text = "材料充足，可以开始制作"
		else:
			_countdown_label.text = "材料不足，无法开始制作"

# ==================== 工具 ====================
func _item_key(item: ItemData) -> String:
	if item == null:
		return ""
	if not item.resource_path.is_empty():
		return item.resource_path
	return "%d:%s" % [item.itemId, item.itemName]

func _same_item(a: ItemData, b: ItemData) -> bool:
	if a == null or b == null:
		return false
	if a == b:
		return true
	if not a.resource_path.is_empty() and a.resource_path == b.resource_path:
		return true
	return a.itemId == b.itemId and a.itemName == b.itemName
