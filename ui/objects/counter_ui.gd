# counter_ui.gd
# 柜台点菜单 UI：
# - 节点树负责全部布局与图形（MenuPanel / EditSide / BottomBar / 分类区块 / MenuSlot）
# - “全部”标签下按类别顺序显示，每类独立成行并带分类 label，不与其他类别混排
# - 每行最多 6 个栏位，每页最多 3 行（含分类标签行，保证 960×540 下完整显示）；未来栏位增多时自动按行分页
# - 售价/声望排序只在各自类别内部生效，类别顺序始终为主排序
# - 招牌栏位可以放任意分类菜谱；放入招牌时会从原分类移除
# - 查看模式只显示已有菜品；编辑模式保留空栏位用于放置
# - 营业中保存写入明日菜谱，未营业保存同时更新今日与明日
class_name CounterUi
extends Control

signal closed

const SLOT_BUTTON_SCENE: PackedScene = preload("res://ui/slots/slot_button.tscn")
const INVALID_SLOT: Vector2i = Vector2i(-1, -1)
const TAB_ALL: int = -1
const PAGE_COLUMNS: int = 6
const PAGE_ROWS: int = 3

enum SortKey {
	NONE,
	PRICE,
	REPUTATION,
}

@onready var _menu_page_list: VBoxContainer = $Center/Content/MainRow/MenuPanel/VBoxContainer/MenuPageArea/MenuPageList
@onready var _edit_side: VBoxContainer = $Center/Content/MainRow/EditSide
@onready var _recipe_grid: GridContainer = $Center/Content/MainRow/EditSide/RecipePanel/Margin/RecipeScroll/RecipeGrid
@onready var _search_edit: LineEdit = $Center/Content/MainRow/EditSide/SearchPanel/Margin/HBox/SearchEdit
@onready var _bottom_bar: PanelContainer = $Center/Content/BottomCenter/BottomBar
@onready var _edit_button: Button = $Center/Content/BottomCenter/BottomBar/Margin/HBox/EditButton
@onready var _save_button: Button = $Center/Content/BottomCenter/BottomBar/Margin/HBox/SaveButton
@onready var _exit_button: Button = $Center/Content/BottomCenter/BottomBar/Margin/HBox/ExitButton
@onready var _today_button: Button = $Center/Content/BottomCenter/BottomBar/Margin/HBox/Button
@onready var _tomorrow_button: Button = $Center/Content/BottomCenter/BottomBar/Margin/HBox/Button2
@onready var _exit_dialog: ConfirmationDialog = $ExitDialog
@onready var _all_tab_button: Button = $Center/Content/MainRow/MenuPanel/VBoxContainer/CategoryTabs/AllButton
@onready var _signature_tab_button: Button = $Center/Content/MainRow/MenuPanel/VBoxContainer/CategoryTabs/SignatureButton
@onready var _dish_tab_button: Button = $Center/Content/MainRow/MenuPanel/VBoxContainer/CategoryTabs/DishButton
@onready var _staple_tab_button: Button = $Center/Content/MainRow/MenuPanel/VBoxContainer/CategoryTabs/StapleButton
@onready var _dim_sum_tab_button: Button = $Center/Content/MainRow/MenuPanel/VBoxContainer/CategoryTabs/DimSumButton
@onready var _beverage_tab_button: Button = $Center/Content/MainRow/MenuPanel/VBoxContainer/CategoryTabs/BeverageButton
@onready var _price_sort_button: Button = $Center/Content/MainRow/MenuPanel/VBoxContainer/CategoryTabs/PriceButton
@onready var _reputation_sort_button: Button = $Center/Content/MainRow/MenuPanel/VBoxContainer/CategoryTabs/ReputationButton
@onready var _prev_page_button: Button = $Center/Content/MainRow/MenuPanel/VBoxContainer/MenuPageArea/PageBar/PrevButton
@onready var _next_page_button: Button = $Center/Content/MainRow/MenuPanel/VBoxContainer/MenuPageArea/PageBar/NextButton
@onready var _page_label: Label = $Center/Content/MainRow/MenuPanel/VBoxContainer/MenuPageArea/PageBar/PageLabel

var _category_tab_buttons: Dictionary = {}
var _menu_slots: Dictionary = {}
var _all_menu_slots: Array[MenuSlot] = []
var _section_nodes: Dictionary = {}
var _section_labels: Dictionary = {}
var _section_grids: Dictionary = {}

var _recipe_buttons: Array[Button] = []
var _recipe_list: Array[RecipeData] = []
var _selected_recipe: RecipeData = null
var _active_slot: Vector2i = INVALID_SLOT

var _active_tab: int = TAB_ALL
var _sort_key: int = SortKey.NONE
var _sort_ascending: bool = true
var _page: int = 1
var _total_pages: int = 1

var _editing: bool = false
var _edit_is_tomorrow: bool = false
var _view_is_tomorrow: bool = false
var _working_menu: Dictionary = {}
var _saved_menu: Dictionary = {}

func _ready() -> void:
	_collect_sections()
	_collect_menu_slots()
	_collect_tab_buttons()

	_exit_dialog.confirmed.connect(_on_exit_save_confirmed)
	_exit_dialog.canceled.connect(_on_exit_discard_confirmed)
	_edit_button.pressed.connect(_on_edit_pressed)
	_save_button.pressed.connect(_on_save_pressed)
	_exit_button.pressed.connect(_on_exit_pressed)
	_today_button.pressed.connect(_on_today_pressed)
	_tomorrow_button.pressed.connect(_on_tomorrow_pressed)
	_search_edit.text_changed.connect(_on_search_changed)
	_price_sort_button.pressed.connect(_on_price_sort_pressed)
	_reputation_sort_button.pressed.connect(_on_reputation_sort_pressed)
	_prev_page_button.pressed.connect(_on_prev_page_pressed)
	_next_page_button.pressed.connect(_on_next_page_pressed)
	_today_button.toggle_mode = true
	_tomorrow_button.toggle_mode = true
	for tab in _category_tab_buttons.keys():
		var button: Button = _category_tab_buttons[tab]
		button.toggle_mode = true
		button.pressed.connect(_on_category_tab_pressed.bind(int(tab)))

	_edit_side.visible = false
	_save_button.visible = false
	_apply_mode_ui()
	hide()

func open() -> void:
	_editing = false
	_view_is_tomorrow = false
	_active_tab = TAB_ALL
	_sort_key = SortKey.NONE
	_sort_ascending = true
	_page = 1
	_selected_recipe = null
	_active_slot = INVALID_SLOT
	_working_menu = {}
	_saved_menu = {}
	_refresh_recipe_list()
	_apply_mode_ui()
	show()

func close() -> void:
	if _exit_dialog != null:
		_exit_dialog.hide()
	_editing = false
	_selected_recipe = null
	_active_slot = INVALID_SLOT
	hide()
	closed.emit()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _exit_dialog != null and _exit_dialog.visible:
			_exit_dialog.hide()
		else:
			_on_exit_pressed()

# ==================== 节点收集 ====================
func _collect_sections() -> void:
	var section_paths: Dictionary = {
		RecipeData.MenuCategory.SIGNATURE: "SignatureSection",
		RecipeData.MenuCategory.DISH: "UsualSection",
		RecipeData.MenuCategory.STAPLE: "StapleSection",
		RecipeData.MenuCategory.DIM_SUM: "DimSumSection",
		RecipeData.MenuCategory.BEVERAGE: "BeverageSection",
	}
	for category in MenuManager.MENU_CATEGORIES:
		var section := _menu_page_list.get_node_or_null(String(section_paths.get(category, ""))) as Control
		if section == null:
			continue
		_section_nodes[category] = section
		_section_labels[category] = section.get_node_or_null("CategoryLabel") as Label
		_section_grids[category] = section.get_node_or_null("SlotGrid") as GridContainer

func _collect_menu_slots() -> void:
	for category in MenuManager.MENU_CATEGORIES:
		_menu_slots[category] = []
	for child in _menu_page_list.find_children("*", "", true, false):
		var slot := child as MenuSlot
		if slot == null:
			continue
		_all_menu_slots.append(slot)
		var category := int(slot.category)
		if not _menu_slots.has(category):
			_menu_slots[category] = []
		(_menu_slots[category] as Array).append(slot)
		slot.slot_clicked.connect(_on_slot_clicked)
		slot.recipe_dropped.connect(_on_recipe_dropped)
		slot.delete_requested.connect(_on_slot_delete_requested)
	for category in _menu_slots.keys():
		var slots: Array = _menu_slots[category]
		slots.sort_custom(func(a, b): return (a as MenuSlot).slot_index < (b as MenuSlot).slot_index)
		_menu_slots[category] = slots

func _collect_tab_buttons() -> void:
	_category_tab_buttons = {
		TAB_ALL: _all_tab_button,
		RecipeData.MenuCategory.SIGNATURE: _signature_tab_button,
		RecipeData.MenuCategory.DISH: _dish_tab_button,
		RecipeData.MenuCategory.STAPLE: _staple_tab_button,
		RecipeData.MenuCategory.DIM_SUM: _dim_sum_tab_button,
		RecipeData.MenuCategory.BEVERAGE: _beverage_tab_button,
	}

func _current_menu() -> Dictionary:
	if _editing:
		return _working_menu
	return MenuManager.get_menu(_view_is_tomorrow)

# ==================== 菜单显示 ====================
func _refresh_menu_slots() -> void:
	var menu := _current_menu()

	# 1. 更新每个栏位的数据、选中/删除角标状态
	for category in MenuManager.MENU_CATEGORIES:
		for slot_value in _menu_slots.get(category, []):
			var slot: MenuSlot = slot_value
			var recipe := MenuManager.get_recipe_at(menu, int(category), slot.slot_index)
			slot.set_recipe(recipe, _editing)
			slot.set_highlighted(recipe != null and _selected_recipe != null and recipe == _selected_recipe)
			slot.set_delete_visible(
				_editing and recipe != null and _active_slot == Vector2i(int(category), slot.slot_index)
			)
			slot.visible = false

	# 2. 按类别顺序生成每个类别的显示条目，并在类别内部排序
	var categories: Array = MenuManager.MENU_CATEGORIES
	if _active_tab != TAB_ALL:
		categories = [_active_tab]

	var category_entries: Dictionary = {}
	var row_plan: Array = []
	for category in categories:
		var entries := _build_category_entries(menu, int(category))
		category_entries[category] = entries
		_reorder_category_slots(category, entries)
		var row_count := ceili(float(entries.size()) / float(PAGE_COLUMNS))
		for r in range(row_count):
			row_plan.append({"category": int(category), "row": r})

	# 3. 按“每页最多 3 行”切页（分类标签占一行高度，避免在 540 高度下被裁切）
	_total_pages = maxi(1, ceili(float(row_plan.size()) / float(PAGE_ROWS)))
	_page = clampi(_page, 1, _total_pages)
	var row_start := (_page - 1) * PAGE_ROWS
	var row_end := mini(row_start + PAGE_ROWS, row_plan.size())

	var visible_slots: Dictionary = {}
	var visible_categories: Dictionary = {}
	var first_row_visible: Dictionary = {}
	for i in range(row_start, row_end):
		var row_info: Dictionary = row_plan[i]
		var category := int(row_info["category"])
		var row_index := int(row_info["row"])
		var entries: Array = category_entries.get(category, [])
		visible_categories[category] = true
		if row_index == 0:
			first_row_visible[category] = true
		var start := row_index * PAGE_COLUMNS
		var end := mini(start + PAGE_COLUMNS, entries.size())
		for j in range(start, end):
			visible_slots[entries[j]["slot"]] = true

	# 4. 更新分类区块显隐、分类 label（只在类别第一行所在页显示）和栏位显隐
	for category in MenuManager.MENU_CATEGORIES:
		var section: Control = _section_nodes.get(category, null)
		if section != null:
			var shown := visible_categories.has(category)
			section.visible = shown
			var label: Label = _section_labels.get(category, null)
			if label != null:
				label.visible = shown and first_row_visible.has(category)
		for slot_value in _menu_slots.get(category, []):
			var slot: MenuSlot = slot_value
			slot.visible = visible_slots.has(slot)

	_refresh_page_controls()
	_refresh_category_tabs()
	_refresh_sort_buttons()

func _build_category_entries(menu: Dictionary, category: int) -> Array:
	var entries: Array = []
	for slot_value in _menu_slots.get(category, []):
		var slot: MenuSlot = slot_value
		var recipe := MenuManager.get_recipe_at(menu, category, slot.slot_index)
		# 查看模式只显示已有菜品；编辑模式保留空栏位用于放置。
		if not _editing and recipe == null:
			continue
		entries.append({"slot": slot, "recipe": recipe})
	if _sort_key == SortKey.NONE:
		entries.sort_custom(func(a, b):
			return int((a["slot"] as MenuSlot).slot_index) < int((b["slot"] as MenuSlot).slot_index)
		)
	else:
		entries.sort_custom(_compare_recipe_entries)
	return entries

func _reorder_category_slots(category: int, entries: Array) -> void:
	var grid: GridContainer = _section_grids.get(category, null)
	if grid == null:
		return
	var ordered_slots: Array = []
	for entry in entries:
		ordered_slots.append(entry["slot"])
	for slot_value in _menu_slots.get(category, []):
		if not ordered_slots.has(slot_value):
			ordered_slots.append(slot_value)
	for i in range(ordered_slots.size()):
		grid.move_child(ordered_slots[i], i)

func _compare_recipe_entries(a: Dictionary, b: Dictionary) -> bool:
	var recipe_a: RecipeData = a.get("recipe", null)
	var recipe_b: RecipeData = b.get("recipe", null)
	var slot_a: MenuSlot = a["slot"]
	var slot_b: MenuSlot = b["slot"]
	if recipe_a == null and recipe_b == null:
		return slot_a.slot_index < slot_b.slot_index
	if recipe_a == null:
		return false
	if recipe_b == null:
		return true
	var value_a := _sort_value(recipe_a)
	var value_b := _sort_value(recipe_b)
	if value_a != value_b:
		return value_a < value_b if _sort_ascending else value_a > value_b
	return slot_a.slot_index < slot_b.slot_index

func _sort_value(recipe: RecipeData) -> int:
	match _sort_key:
		SortKey.PRICE:
			return recipe.get_unit_price()
		SortKey.REPUTATION:
			return maxi(0, recipe.reputation)
	return 0

func _refresh_page_controls() -> void:
	_page_label.text = "%d / %d" % [_page, _total_pages]
	_prev_page_button.disabled = _page <= 1
	_next_page_button.disabled = _page >= _total_pages

func _refresh_category_tabs() -> void:
	for tab in _category_tab_buttons.keys():
		var button: Button = _category_tab_buttons[tab]
		button.button_pressed = int(tab) == _active_tab

func _refresh_sort_buttons() -> void:
	_price_sort_button.text = _sort_button_text("售价", SortKey.PRICE)
	_reputation_sort_button.text = _sort_button_text("声望", SortKey.REPUTATION)
	_price_sort_button.tooltip_text = "按售价排序：点击切换正序/倒序"
	_reputation_sort_button.tooltip_text = "按声望排序：点击切换正序/倒序"

func _sort_button_text(base: String, key: int) -> String:
	if _sort_key != key:
		return base
	return base + (" ↑" if _sort_ascending else " ↓")

func _apply_mode_ui() -> void:
	if _editing:
		_edit_side.visible = true
		_edit_button.visible = false
		_save_button.visible = true
	else:
		_edit_side.visible = false
		_edit_button.visible = true
		_save_button.visible = false
	_today_button.disabled = _editing
	_tomorrow_button.disabled = _editing
	_refresh_tab_buttons()
	_refresh_menu_slots()

func _refresh_tab_buttons() -> void:
	_today_button.button_pressed = not _view_is_tomorrow
	_tomorrow_button.button_pressed = _view_is_tomorrow

# ==================== 标签 / 排序 / 分页 ====================
func _on_category_tab_pressed(tab: int) -> void:
	_active_tab = tab
	_page = 1
	_selected_recipe = null
	_active_slot = INVALID_SLOT
	_refresh_recipe_highlights()
	_refresh_menu_slots()

func _on_price_sort_pressed() -> void:
	_apply_sort_pressed(SortKey.PRICE)

func _on_reputation_sort_pressed() -> void:
	_apply_sort_pressed(SortKey.REPUTATION)

func _apply_sort_pressed(key: int) -> void:
	if _sort_key == key:
		_sort_ascending = not _sort_ascending
	else:
		_sort_key = key
		_sort_ascending = true
	_active_slot = INVALID_SLOT
	_refresh_menu_slots()

func _on_prev_page_pressed() -> void:
	if _page <= 1:
		return
	_page -= 1
	_active_slot = INVALID_SLOT
	_refresh_menu_slots()

func _on_next_page_pressed() -> void:
	if _page >= _total_pages:
		return
	_page += 1
	_active_slot = INVALID_SLOT
	_refresh_menu_slots()

# ==================== 查看 / 编辑切换 ====================
func _on_today_pressed() -> void:
	if _editing:
		return
	_view_is_tomorrow = false
	_selected_recipe = null
	_active_slot = INVALID_SLOT
	_page = 1
	_refresh_tab_buttons()
	_refresh_recipe_highlights()
	_refresh_menu_slots()

func _on_tomorrow_pressed() -> void:
	if _editing:
		return
	_view_is_tomorrow = true
	_selected_recipe = null
	_active_slot = INVALID_SLOT
	_page = 1
	_refresh_tab_buttons()
	_refresh_recipe_highlights()
	_refresh_menu_slots()

func _on_edit_pressed() -> void:
	if _editing:
		return
	_edit_is_tomorrow = MenuManager.is_editing_tomorrow()
	_working_menu = MenuManager.get_menu(_edit_is_tomorrow)
	_saved_menu = _working_menu.duplicate(true)
	_editing = true
	_view_is_tomorrow = _edit_is_tomorrow
	_selected_recipe = null
	_active_slot = INVALID_SLOT
	_page = 1
	_refresh_recipe_list()
	_apply_mode_ui()

func _on_save_pressed() -> void:
	if not _editing:
		return
	MenuManager.apply_editable_menu(_working_menu, _edit_is_tomorrow)
	_editing = false
	_selected_recipe = null
	_active_slot = INVALID_SLOT
	# 保存后回到初始状态：显示今日菜谱（营业中保存只改明日，今日仍为当前营业菜单）
	_view_is_tomorrow = false
	_active_tab = TAB_ALL
	_sort_key = SortKey.NONE
	_sort_ascending = true
	_page = 1
	_working_menu = {}
	_saved_menu = {}
	_apply_mode_ui()

func _on_exit_pressed() -> void:
	if _editing and _is_dirty():
		_show_exit_dialog()
		return
	close()

func _show_exit_dialog() -> void:
	_exit_dialog.popup_centered(Vector2i(440, 160))

func _on_exit_save_confirmed() -> void:
	if _editing:
		MenuManager.apply_editable_menu(_working_menu, _edit_is_tomorrow)
	close()

func _on_exit_discard_confirmed() -> void:
	close()

func _is_dirty() -> bool:
	if not _editing:
		return false
	return not _menus_equal(_working_menu, _saved_menu)

func _menus_equal(a: Dictionary, b: Dictionary) -> bool:
	for category in MenuManager.MENU_CATEGORIES:
		var slots_a: Array = a.get(category, [])
		var slots_b: Array = b.get(category, [])
		for i in range(MenuManager.SLOTS_PER_CATEGORY):
			var path_a := String(slots_a[i]) if i < slots_a.size() else ""
			var path_b := String(slots_b[i]) if i < slots_b.size() else ""
			if path_a != path_b:
				return false
	return true

# ==================== 菜谱面板 ====================
func _get_filtered_known_recipes() -> Array[RecipeData]:
	var result: Array[RecipeData] = []
	var keyword := _search_edit.text.strip_edges()
	for recipe in CookingManager.get_recipes():
		if recipe == null or not CookingManager.is_recipe_known(recipe):
			continue
		# 半成品菜谱（如高汤）只在烹饪界面出现，不能进入点菜单。
		if not recipe.is_menu_dish():
			continue
		if not keyword.is_empty():
			var product_name := recipe.product.itemName if recipe.product != null else ""
			if not recipe.recipeName.contains(keyword) and not product_name.contains(keyword):
				continue
		result.append(recipe)
	return result

func _refresh_recipe_list() -> void:
	for button in _recipe_buttons:
		if is_instance_valid(button):
			if button.get_parent() != null:
				button.get_parent().remove_child(button)
			button.queue_free()
	_recipe_buttons.clear()
	_recipe_list = _get_filtered_known_recipes()

	for i in range(_recipe_list.size()):
		var recipe := _recipe_list[i]
		var button: Button = SLOT_BUTTON_SCENE.instantiate()
		button.slotIndex = i
		button.tooltip_text = "%s\n%s · 售价：%s" % [
			recipe.recipeName,
			RecipeData.get_menu_category_name(int(recipe.menuCategory)),
			MoneyUtils.format_text(recipe.get_unit_price()),
		]
		_recipe_grid.add_child(button)
		_recipe_buttons.append(button)
		var slot := Slot.new()
		slot.setContent(recipe.product, 1)
		button.displaySlot(slot)
		button.set_reputation(recipe.reputation)
		button.dragData = {
			"recipe": recipe,
			"preview": recipe.product.itemTexture if recipe.product != null else null,
		}
		button.pressed.connect(_on_recipe_pressed.bind(recipe))
	_refresh_recipe_highlights()

func _on_search_changed(_text: String) -> void:
	if not _editing:
		return
	_refresh_recipe_list()

func _on_recipe_pressed(recipe: RecipeData) -> void:
	if not _editing or recipe == null:
		return
	if _selected_recipe == recipe:
		_selected_recipe = null
	else:
		_selected_recipe = recipe
	_active_slot = INVALID_SLOT
	_refresh_recipe_highlights()
	_refresh_menu_slots()

func _refresh_recipe_highlights() -> void:
	for i in range(_recipe_buttons.size()):
		var button := _recipe_buttons[i]
		var recipe: RecipeData = _recipe_list[i] if i < _recipe_list.size() else null
		button.setHighlighted(recipe != null and recipe == _selected_recipe)

# ==================== 栏位交互 ====================
func _on_slot_clicked(category: int, slot_index: int) -> void:
	if not _editing:
		return
	var existing := MenuManager.get_recipe_at(_working_menu, category, slot_index)
	if _selected_recipe != null:
		# 当前选中的是菜单栏位里的已有菜品时，点击另一个已有菜品直接切换选中，
		# 不需要先取消选择；点击空栏位仍可将菜品移动过去。
		if _active_slot != INVALID_SLOT and existing != null and existing != _selected_recipe:
			_selected_recipe = existing
			_active_slot = Vector2i(category, slot_index)
			_refresh_recipe_highlights()
			_refresh_menu_slots()
			return
		_place_recipe(category, slot_index, _selected_recipe)
		return
	if existing == null:
		_selected_recipe = null
		_active_slot = INVALID_SLOT
		_refresh_recipe_highlights()
		_refresh_menu_slots()
		return
	# 没有选中菜谱时，左键点已占用栏位 = 选中该菜品并显示 DeleteButton
	_selected_recipe = existing
	_active_slot = Vector2i(category, slot_index)
	_refresh_recipe_highlights()
	_refresh_menu_slots()

func _on_slot_delete_requested(category: int, slot_index: int) -> void:
	if not _editing:
		return
	var existing := MenuManager.get_recipe_at(_working_menu, category, slot_index)
	if existing == null:
		return
	_working_menu[category][slot_index] = ""
	if _selected_recipe == existing:
		_selected_recipe = null
	if _active_slot == Vector2i(category, slot_index):
		_active_slot = INVALID_SLOT
	_refresh_recipe_highlights()
	_refresh_menu_slots()

func _on_recipe_dropped(category: int, slot_index: int, recipe: RecipeData) -> void:
	if not _editing or recipe == null:
		return
	_selected_recipe = recipe
	_place_recipe(category, slot_index, recipe)

func _place_recipe(category: int, slot_index: int, recipe: RecipeData) -> void:
	if recipe == null:
		return
	if category != RecipeData.MenuCategory.SIGNATURE and int(recipe.menuCategory) != category:
		return
	var path := recipe.resource_path
	if path.is_empty():
		return
	var target := Vector2i(category, slot_index)
	var source := MenuManager.find_recipe_slot(_working_menu, path)
	var target_path := String((_working_menu[category] as Array)[slot_index])
	if source.x >= 0:
		if source == target:
			_selected_recipe = null
			_active_slot = target
			_refresh_recipe_highlights()
			_refresh_menu_slots()
			return
		if source.x == category:
			# 同一分类内部交换栏位
			_working_menu[category][slot_index] = path
			_working_menu[source.x][source.y] = target_path
		elif category == RecipeData.MenuCategory.SIGNATURE:
			# 普通分类 -> 招牌：从原分类移除并放入招牌
			_working_menu[source.x][source.y] = ""
			_working_menu[category][slot_index] = path
		elif source.x == RecipeData.MenuCategory.SIGNATURE:
			# 招牌 -> 普通分类：从招牌移除，原栏位菜品放回招牌
			_working_menu[source.x][source.y] = target_path
			_working_menu[category][slot_index] = path
		else:
			_working_menu[source.x][source.y] = ""
			_working_menu[category][slot_index] = path
	else:
		# 来自右侧菜谱面板：直接放入（覆盖原栏位时原菜品移出菜单）
		_working_menu[category][slot_index] = path
	_selected_recipe = null
	_active_slot = target
	_refresh_recipe_highlights()
	_refresh_menu_slots()
