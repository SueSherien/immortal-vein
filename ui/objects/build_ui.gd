# build_ui.gd
# 客栈建造面板：只负责分类、子类别、工具卡片和选中项，不直接修改场景。
# 真正的放置逻辑由 inside_inn.gd 读取 get_mode() / get_floor_style() /
# get_zone_type() / get_selected_equipment() 后执行。
class_name BuildUi
extends Control

signal selection_changed(mode: int, wall_variant: int)
signal save_requested
signal restore_requested
signal exit_requested
signal move_remove_requested
signal zones_cleared

enum Category { LAYOUT, APPEARANCE, EQUIPMENT, DECORATION }
enum PlaceMode { NONE, FLOOR, FLOOR_APPEARANCE, WALL, ZONE, ZONE_ERASE, OBJECT }
enum WallVariant { TALL, SHORT }
enum GroundSub { ALL, FLOOR, WALL }
enum FacilitySub { ALL, KITCHEN, OPERATING, USUAL }
enum DecorationSub { ALL, FLOOR, WALL, TABLETOP }

const ITEM_COLUMNS: int = 10
const ITEM_ROWS: int = 1
const ITEM_PAGE_SIZE: int = ITEM_COLUMNS * ITEM_ROWS
const CARD_BUTTON_SIZE := Vector2(58, 58)

const WALL_ATLAS: Texture2D = preload("res://assets/tilesets/tile_insidewall_type1.png")
const FLOOR_ATLAS: Texture2D = preload("res://assets/tilesets/tile_ground_wood1.png")
const EARTH_FLOOR_ATLAS: Texture2D = preload("res://assets/tilesets/tile_ground_earth1.png")
const STONE_FLOOR_ATLAS: Texture2D = preload("res://assets/tilesets/tile_ground_stone1.png")
const FONT: FontFile = preload("res://assets/ui/fonts/ChangBanDianSong-16.ttf")

@onready var _category_panel: PanelContainer = $CategoryPanel
@onready var _layout_category_button: Button = $CategoryPanel/MarginContainer/VBox/CategoryGrid/LayoutButton
@onready var _appearance_category_button: Button = $CategoryPanel/MarginContainer/VBox/CategoryGrid/WallButton
@onready var _equipment_category_button: Button = $CategoryPanel/MarginContainer/VBox/CategoryGrid/EquipmentButton
@onready var _decoration_category_button: Button = $CategoryPanel/MarginContainer/VBox/CategoryGrid/DecorationButton
@onready var _save_button: Button = $CategoryPanel/MarginContainer/VBox/SaveButton
@onready var _restore_button: Button = $CategoryPanel/MarginContainer/VBox/RestoreButton
@onready var _exit_button: Button = $CategoryPanel/MarginContainer/VBox/ExitButton

@onready var _remaining_label: Label = $TopLeftInfo/RemainingLabel
@onready var _instructions_label: Label = $TopLeftInfo/InstructionsLabel
@onready var _hint_label: Label = $TopLeftInfo/HintLabel
@onready var _status_label: Label = $TopLeftInfo/StatusLabel

@onready var _details_panel: PanelContainer = $DetailsPanel
@onready var _title_label: Label = $DetailsPanel/MarginContainer/VBox/HeaderRow/TitleLabel
@onready var _subcategory_bar: HBoxContainer = $DetailsPanel/MarginContainer/VBox/HeaderRow/SubcategoryBar
@onready var _content_row: HBoxContainer = $DetailsPanel/MarginContainer/VBox/ContentRow
@onready var _item_grid: GridContainer = $DetailsPanel/MarginContainer/VBox/ContentRow/ItemGrid
@onready var _prev_page_button: Button = $DetailsPanel/MarginContainer/VBox/ContentRow/PageBar/PrevButton
@onready var _page_label: Label = $DetailsPanel/MarginContainer/VBox/ContentRow/PageBar/PageLabel
@onready var _next_page_button: Button = $DetailsPanel/MarginContainer/VBox/ContentRow/PageBar/NextButton
@onready var _footer_row: HBoxContainer = $DetailsPanel/MarginContainer/VBox/FooterRow
@onready var _brush_box: HBoxContainer = $DetailsPanel/MarginContainer/VBox/FooterRow/BrushBox
@onready var _brush_label: Label = $DetailsPanel/MarginContainer/VBox/FooterRow/BrushBox/BrushLabel
@onready var _brush_grid: HBoxContainer = $DetailsPanel/MarginContainer/VBox/FooterRow/BrushBox/BrushGrid
@onready var _brush_1_button: Button = $DetailsPanel/MarginContainer/VBox/FooterRow/BrushBox/BrushGrid/Brush1Button
@onready var _brush_2_button: Button = $DetailsPanel/MarginContainer/VBox/FooterRow/BrushBox/BrushGrid/Brush2Button
@onready var _brush_4_button: Button = $DetailsPanel/MarginContainer/VBox/FooterRow/BrushBox/BrushGrid/Brush4Button
@onready var _delete_button: Button = $DetailsPanel/MarginContainer/VBox/FooterRow/DeleteButton
@onready var _move_grid: HBoxContainer = $DetailsPanel/MarginContainer/VBox/FooterRow/MoveGrid
@onready var _store_button: Button = $DetailsPanel/MarginContainer/VBox/FooterRow/MoveGrid/StoreButton
@onready var _remove_button: Button = $DetailsPanel/MarginContainer/VBox/FooterRow/MoveGrid/RemoveButton

var _category: int = Category.LAYOUT
var _place_mode: int = PlaceMode.NONE
var _wall_variant: int = WallVariant.SHORT
var _zone_type: int = InnManager.Zone.KITCHEN
var _brush_size: int = 1
var _floor_style: int = InnManager.FLOOR_STYLE_EARTH
var _delete_mode: bool = false
var _move_mode: bool = false
var _selected_equipment: int = 0
var _updating: bool = false
var _status_generation: int = 0

var _ground_sub: int = GroundSub.ALL
var _facility_sub: int = FacilitySub.ALL
var _decoration_sub: int = DecorationSub.ALL

var _page: int = 1
var _total_pages: int = 1
var _all_cards: Array = []
var _visible_cards: Array = []
var _cards_by_category: Dictionary = {}
var _subcategory_buttons: Array[Button] = []

var _layout_group: ButtonGroup = null
var _appearance_group: ButtonGroup = null
var _facility_group: ButtonGroup = null
var _decoration_group: ButtonGroup = null

# ==================== 生命周期 ====================
func _ready() -> void:
	_layout_category_button.pressed.connect(_on_layout_category_pressed)
	_appearance_category_button.pressed.connect(_on_appearance_category_pressed)
	_equipment_category_button.pressed.connect(_on_equipment_category_pressed)
	_decoration_category_button.pressed.connect(_on_decoration_category_pressed)

	_save_button.pressed.connect(func(): save_requested.emit())
	_restore_button.pressed.connect(func(): restore_requested.emit())
	_exit_button.pressed.connect(func(): exit_requested.emit())
	_save_button.tooltip_text = "保存客栈布局"

	_prev_page_button.pressed.connect(_on_prev_page_pressed)
	_next_page_button.pressed.connect(_on_next_page_pressed)

	_brush_1_button.pressed.connect(_on_brush_pressed.bind(1))
	_brush_2_button.pressed.connect(_on_brush_pressed.bind(2))
	_brush_4_button.pressed.connect(_on_brush_pressed.bind(4))
	_delete_button.toggled.connect(_on_delete_toggled)
	_remove_button.pressed.connect(func(): move_remove_requested.emit())

	_item_grid.columns = ITEM_COLUMNS
	_build_all_cards()
	_lock_item_grid_height()
	visible = false
	_apply_category(Category.LAYOUT)

func open() -> void:
	visible = true
	_schedule_fit_panels()

func close() -> void:
	visible = false

# ==================== 卡片构建 ====================
func _build_all_cards() -> void:
	_cards_by_category = {
		Category.LAYOUT: [],
		Category.APPEARANCE: [],
		Category.EQUIPMENT: [],
		Category.DECORATION: [],
	}
	_all_cards.clear()
	_layout_group = ButtonGroup.new()
	_appearance_group = ButtonGroup.new()
	_facility_group = ButtonGroup.new()
	_decoration_group = ButtonGroup.new()

	_add_layout_cards()
	_add_appearance_cards()
	_add_equipment_cards()
	_add_decoration_cards()

func _add_layout_cards() -> void:
	_add_item_card(
		Category.LAYOUT, 0, _layout_group, "layout_ground", 0,
		"夯土地面", _make_icon(EARTH_FLOOR_ATLAS, Rect2(0, 0, 32, 32)),
		_on_layout_ground_pressed
	)
	_add_item_card(
		Category.LAYOUT, 0, _layout_group, "layout_wall", 0,
		"夯土墙体", _make_icon(WALL_ATLAS, Rect2(32, 208, 30, 32)),
		_on_layout_wall_pressed
	)
	_add_item_card(
		Category.LAYOUT, 0, _layout_group, "zone_kitchen", 0,
		"厨房区", _make_color_icon(Color(0.20, 0.45, 0.95, 0.95), Color(0.10, 0.24, 0.55, 1.0), false),
		_on_kitchen_zone_pressed
	)
	_add_item_card(
		Category.LAYOUT, 0, _layout_group, "zone_operating", 0,
		"经营区", _make_color_icon(Color(1.0, 0.55, 0.15, 0.95), Color(0.55, 0.27, 0.05, 1.0), false),
		_on_operating_zone_pressed
	)
	_add_item_card(
		Category.LAYOUT, 0, _layout_group, "zone_erase", 0,
		"擦除区域", _make_color_icon(Color(0.32, 0.27, 0.25, 0.95), Color(0.72, 0.14, 0.10, 1.0), true),
		_on_erase_zone_pressed
	)

func _add_appearance_cards() -> void:
	_add_item_card(
		Category.APPEARANCE, GroundSub.FLOOR, _appearance_group, "floor_appearance", InnManager.FLOOR_STYLE_EARTH,
		"夯土地面", _make_icon(EARTH_FLOOR_ATLAS, Rect2(0, 0, 32, 32)),
		_on_appearance_floor_pressed.bind(InnManager.FLOOR_STYLE_EARTH)
	)
	_add_item_card(
		Category.APPEARANCE, GroundSub.FLOOR, _appearance_group, "floor_appearance", InnManager.FLOOR_STYLE_WOOD,
		"木地板", _make_icon(FLOOR_ATLAS, Rect2(0, 0, 32, 32)),
		_on_appearance_floor_pressed.bind(InnManager.FLOOR_STYLE_WOOD)
	)
	_add_item_card(
		Category.APPEARANCE, GroundSub.FLOOR, _appearance_group, "floor_appearance", InnManager.FLOOR_STYLE_STONE,
		"石板", _make_icon(STONE_FLOOR_ATLAS, Rect2(0, 0, 32, 32)),
		_on_appearance_floor_pressed.bind(InnManager.FLOOR_STYLE_STONE)
	)

func _add_equipment_cards() -> void:
	var seen := {}
	for category in [PlaceableData.Category.KITCHEN, PlaceableData.Category.OPERATING, PlaceableData.Category.EQUIPMENT]:
		for data in InnManager.get_placeable_list(category):
			if seen.has(data.itemId):
				continue
			seen[data.itemId] = true
			var sub := FacilitySub.USUAL
			match data.category:
				PlaceableData.Category.KITCHEN:
					sub = FacilitySub.KITCHEN
				PlaceableData.Category.OPERATING:
					sub = FacilitySub.OPERATING
				_:
					sub = FacilitySub.USUAL
			_add_item_card(
				Category.EQUIPMENT, sub, _facility_group, "equipment", data.itemId,
				data.itemName, data.itemTexture, _on_equipment_card_pressed.bind(data.itemId)
			)

func _add_decoration_cards() -> void:
	for data in InnManager.get_placeable_list(PlaceableData.Category.DECORATION):
		var sub := DecorationSub.ALL
		match data.decoration_layer:
			PlaceableData.DecorationLayer.FLOOR:
				sub = DecorationSub.FLOOR
			PlaceableData.DecorationLayer.WALL:
				sub = DecorationSub.WALL
			PlaceableData.DecorationLayer.TABLETOP:
				sub = DecorationSub.TABLETOP
			_:
				sub = DecorationSub.ALL
		_add_item_card(
			Category.DECORATION, sub, _decoration_group, "decoration", data.itemId,
			data.itemName, data.itemTexture, _on_decoration_card_pressed.bind(data.itemId)
		)

func _add_item_card(
	category: int, sub: int, group: ButtonGroup, kind: String, value: int,
	title: String, icon: Texture2D, callback: Callable
) -> void:
	var card := VBoxContainer.new()
	card.custom_minimum_size = Vector2(CARD_BUTTON_SIZE.x, 0)
	card.add_theme_constant_override("separation", 1)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var button := Button.new()
	button.custom_minimum_size = CARD_BUTTON_SIZE
	button.theme_type_variation = &"UsualButton"
	button.toggle_mode = true
	button.button_group = group
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.tooltip_text = title
	button.pressed.connect(callback)
	card.add_child(button)

	if icon != null:
		var icon_rect := TextureRect.new()
		icon_rect.texture = icon
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		button.add_child(icon_rect)
		icon_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		icon_rect.offset_left = 6
		icon_rect.offset_top = 6
		icon_rect.offset_right = -6
		icon_rect.offset_bottom = -6

	var name_label := Label.new()
	name_label.text = title
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.add_theme_font_override("font", FONT)
	name_label.add_theme_font_size_override("font_size", 12)
	name_label.add_theme_color_override("font_color", Color(0.15, 0.08, 0.03, 1))
	card.add_child(name_label)
	_item_grid.add_child(card)

	var entry := {
		"category": category,
		"sub": sub,
		"kind": kind,
		"value": value,
		"node": card,
		"button": button,
		"label": name_label,
	}
	(_cards_by_category[category] as Array).append(entry)
	_all_cards.append(entry)

# 显示容量锁定为 1 行：即使当前页/分类卡片不足 4 个，也保留同样的网格宽高。
func _lock_item_grid_height() -> void:
	if _all_cards.is_empty():
		return
	var sample: Control = _all_cards[0]["node"]
	var card_height := sample.get_combined_minimum_size().y
	if card_height <= 0.0:
		card_height = CARD_BUTTON_SIZE.y + 18.0
	var v_sep := _item_grid.get_theme_constant("v_separation")
	var h_sep := _item_grid.get_theme_constant("h_separation")
	_item_grid.custom_minimum_size = Vector2(
		CARD_BUTTON_SIZE.x * ITEM_COLUMNS + h_sep * maxi(0, ITEM_COLUMNS - 1),
		card_height * ITEM_ROWS + v_sep * maxi(0, ITEM_ROWS - 1)
	)

func _make_icon(atlas: Texture2D, region: Rect2) -> AtlasTexture:
	var texture := AtlasTexture.new()
	texture.atlas = atlas
	texture.region = region
	return texture

func _make_color_icon(fill: Color, border: Color, cross: bool) -> ImageTexture:
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(border)
	img.fill_rect(Rect2i(3, 3, 26, 26), fill)
	if cross:
		var mark := border.lightened(0.5)
		for i in range(7, 25):
			for t in range(-1, 2):
				img.set_pixel(clampi(i + t, 0, 31), i, mark)
				img.set_pixel(clampi(31 - i + t, 0, 31), i, mark)
	return ImageTexture.create_from_image(img)

# ==================== 对外接口 ====================
func get_mode() -> int:
	return _place_mode

func get_wall_variant() -> int:
	return _wall_variant

func get_category() -> int:
	return _category

func get_facility_subcategory() -> int:
	return _facility_sub

func get_zone_type() -> int:
	return _zone_type

func get_brush_size() -> int:
	return _brush_size

func get_floor_style() -> int:
	return _floor_style

func get_delete_mode() -> bool:
	return _delete_mode

func is_move_mode() -> bool:
	return _move_mode

func get_selected_equipment() -> int:
	return _selected_equipment

# 进入物品移动状态：DetailsPanel 只保留“收纳 / 拆除”
func enter_move_mode() -> void:
	_move_mode = true
	_place_mode = PlaceMode.NONE
	_delete_mode = false
	_updating = true
	_delete_button.set_pressed_no_signal(false)
	_updating = false
	_set_category_buttons_disabled(true)
	_title_label.text = "移动物品"
	_subcategory_bar.visible = false
	_content_row.visible = false
	_brush_box.visible = false
	_delete_button.visible = false
	_move_grid.visible = true
	_footer_row.visible = true
	_sync_card_states()
	_update_instructions()
	_schedule_fit_panels()

func exit_move_mode() -> void:
	_move_mode = false
	_move_grid.visible = false
	_set_category_buttons_disabled(false)
	_apply_category(_category, -1, false)

func _set_category_buttons_disabled(disabled: bool) -> void:
	for button in [
		_layout_category_button, _appearance_category_button,
		_equipment_category_button, _decoration_category_button,
	]:
		button.disabled = disabled

# 右键取消当前物品/墙体/地板/区域选择，回到纯鼠标状态
func cancel_selection() -> void:
	if _move_mode:
		return
	_apply_category(_category, -1, false)

# 进入编辑模式时调用：清空选择，鼠标保持空指针。
func enter_neutral_state() -> void:
	_move_mode = false
	_apply_category(Category.LAYOUT)

func set_remaining_count(count: int) -> void:
	if _remaining_label:
		_remaining_label.text = "剩余可放置地板：%d / %d" % [count, InnManager.MAX_PLACED_FLOORS]

func flash_status(text: String) -> void:
	_status_generation += 1
	var generation := _status_generation
	if _status_label:
		_status_label.text = text
	await get_tree().create_timer(1.6).timeout
	if generation == _status_generation and _status_label:
		_status_label.text = ""

# ==================== 分类 ====================
func _on_layout_category_pressed() -> void:
	_apply_category(Category.LAYOUT)

func _on_appearance_category_pressed() -> void:
	_apply_category(Category.APPEARANCE)

func _on_equipment_category_pressed() -> void:
	_apply_category(Category.EQUIPMENT)

func _on_decoration_category_pressed() -> void:
	_apply_category(Category.DECORATION)

func _apply_category(category: int, tool_mode: int = -1, reset_sub: bool = true) -> void:
	if _move_mode:
		return
	if reset_sub and category != _category:
		_ground_sub = GroundSub.ALL
		_facility_sub = FacilitySub.ALL
		_decoration_sub = DecorationSub.ALL
	_category = category
	_place_mode = tool_mode if tool_mode >= 0 else PlaceMode.NONE
	_selected_equipment = 0
	_delete_mode = false
	_page = 1
	_updating = true
	_delete_button.set_pressed_no_signal(false)
	_layout_category_button.set_pressed_no_signal(category == Category.LAYOUT)
	_appearance_category_button.set_pressed_no_signal(category == Category.APPEARANCE)
	_equipment_category_button.set_pressed_no_signal(category == Category.EQUIPMENT)
	_decoration_category_button.set_pressed_no_signal(category == Category.DECORATION)
	_rebuild_subcategories(category)
	_updating = false
	_refresh_panel_state()
	selection_changed.emit(_place_mode, _wall_variant)

func _rebuild_subcategories(category: int) -> void:
	_clear_subcategory_buttons()
	var options: Array = []
	match category:
		Category.APPEARANCE:
			options = [["全部", GroundSub.ALL], ["地面", GroundSub.FLOOR], ["墙", GroundSub.WALL]]
		Category.EQUIPMENT:
			options = [["全部", FacilitySub.ALL], ["厨房", FacilitySub.KITCHEN], ["经营", FacilitySub.OPERATING], ["普通", FacilitySub.USUAL]]
		Category.DECORATION:
			options = [["全部", DecorationSub.ALL], ["地面", DecorationSub.FLOOR], ["墙面", DecorationSub.WALL], ["桌面", DecorationSub.TABLETOP]]
	if options.is_empty():
		return
	var group := ButtonGroup.new()
	var current := _current_subcategory(category)
	for option in options:
		var button := Button.new()
		button.text = String(option[0])
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(46, 24)
		button.theme_type_variation = &"UsualButton"
		button.add_theme_font_override("font", FONT)
		button.add_theme_font_size_override("font_size", 12)
		button.add_theme_color_override("font_color", Color(0, 0, 0, 1))
		button.pressed.connect(_on_subcategory_pressed.bind(int(option[1])))
		_subcategory_bar.add_child(button)
		_subcategory_buttons.append(button)
		if int(option[1]) == current:
			button.set_pressed_no_signal(true)

func _clear_subcategory_buttons() -> void:
	for button in _subcategory_buttons:
		if is_instance_valid(button):
			_subcategory_bar.remove_child(button)
			button.queue_free()
	_subcategory_buttons.clear()

func _current_subcategory(category: int) -> int:
	match category:
		Category.APPEARANCE:
			return _ground_sub
		Category.EQUIPMENT:
			return _facility_sub
		Category.DECORATION:
			return _decoration_sub
	return 0

func _on_subcategory_pressed(id: int) -> void:
	if _updating:
		return
	match _category:
		Category.APPEARANCE:
			_ground_sub = id
		Category.EQUIPMENT:
			_facility_sub = id
		Category.DECORATION:
			_decoration_sub = id
	_apply_category(_category, -1, false)

# ==================== 面板状态刷新 ====================
func _refresh_panel_state() -> void:
	_content_row.visible = true
	_subcategory_bar.visible = not _subcategory_buttons.is_empty()
	match _category:
		Category.LAYOUT:
			_title_label.text = "布局规划"
		Category.APPEARANCE:
			_title_label.text = "地面和墙"
		Category.EQUIPMENT:
			_title_label.text = "功能设施"
		Category.DECORATION:
			_title_label.text = "装饰物品"
	_refresh_cards_view()
	_sync_card_states()
	_refresh_footer_controls()
	_update_instructions()
	_schedule_fit_panels()

func _refresh_footer_controls() -> void:
	var show_brush := _place_mode == PlaceMode.FLOOR or _place_mode == PlaceMode.FLOOR_APPEARANCE \
		or _place_mode == PlaceMode.ZONE or _place_mode == PlaceMode.ZONE_ERASE
	_brush_box.visible = not _move_mode and show_brush
	if show_brush:
		_brush_1_button.set_pressed_no_signal(_brush_size == 1)
		_brush_2_button.set_pressed_no_signal(_brush_size == 2)
		_brush_4_button.set_pressed_no_signal(_brush_size == 4)

	var show_delete := not _move_mode and _place_mode == PlaceMode.FLOOR
	_delete_button.visible = show_delete
	if show_delete:
		_delete_button.text = "删除地面"
		_delete_button.set_pressed_no_signal(_delete_mode)

	_move_grid.visible = _move_mode
	_footer_row.visible = _brush_box.visible or _delete_button.visible or _move_grid.visible

func _refresh_cards_view() -> void:
	_visible_cards.clear()
	if not _move_mode:
		for card in _cards_by_category.get(_category, []):
			if _card_matches_subcategory(card):
				_visible_cards.append(card)
	_total_pages = maxi(1, ceili(float(_visible_cards.size()) / float(ITEM_PAGE_SIZE)))
	_page = clampi(_page, 1, _total_pages)
	for card in _all_cards:
		(card["node"] as Control).visible = false
	var start := (_page - 1) * ITEM_PAGE_SIZE
	var end := mini(start + ITEM_PAGE_SIZE, _visible_cards.size())
	for i in range(start, end):
		(_visible_cards[i]["node"] as Control).visible = true
	_page_label.text = "%d / %d" % [_page, _total_pages]
	_prev_page_button.disabled = _page <= 1
	_next_page_button.disabled = _page >= _total_pages

func _card_matches_subcategory(card: Dictionary) -> bool:
	match _category:
		Category.APPEARANCE:
			if _ground_sub == GroundSub.ALL:
				return true
			return int(card["sub"]) == _ground_sub
		Category.EQUIPMENT:
			return _facility_sub == FacilitySub.ALL or int(card["sub"]) == _facility_sub
		Category.DECORATION:
			return _decoration_sub == DecorationSub.ALL or int(card["sub"]) == _decoration_sub
	return true

func _sync_card_states() -> void:
	for card in _all_cards:
		var pressed := false
		if not _move_mode:
			match String(card["kind"]):
				"layout_ground":
					pressed = _place_mode == PlaceMode.FLOOR
				"layout_wall":
					pressed = _place_mode == PlaceMode.WALL
				"zone_kitchen":
					pressed = _place_mode == PlaceMode.ZONE and _zone_type == InnManager.Zone.KITCHEN
				"zone_operating":
					pressed = _place_mode == PlaceMode.ZONE and _zone_type == InnManager.Zone.OPERATING
				"zone_erase":
					pressed = _place_mode == PlaceMode.ZONE_ERASE
				"floor_appearance":
					pressed = _place_mode == PlaceMode.FLOOR_APPEARANCE and _floor_style == int(card["value"])
				"equipment", "decoration":
					pressed = _place_mode == PlaceMode.OBJECT and _selected_equipment == int(card["value"])
		(card["button"] as Button).set_pressed_no_signal(pressed)

func _update_instructions() -> void:
	if _move_mode:
		_instructions_label.text = "移动物品：点击空地放置，或点击「拆除」移除该物品。中键可翻转。"
		return
	match _category:
		Category.LAYOUT:
			match _place_mode:
				PlaceMode.FLOOR:
					_instructions_label.text = "夯土地面：用 1×1 / 2×2 / 4×4 笔刷铺设，地面形状会直接决定外墙；勾选删除地面后点击可拆除（内部空洞会按规则生成内部墙体）。"
				PlaceMode.WALL:
					_instructions_label.text = "夯土墙体：点击已铺地面放置，按位置自动选择高墙/矮墙；需要拆除时，直接选择「夯土地面」并放置在墙体位置即可，会补回夯土地面。"
				PlaceMode.ZONE:
					_instructions_label.text = "区域设置：选择厨房区或经营区后左键点击/拖动绘制，可用笔刷调整范围。"
				PlaceMode.ZONE_ERASE:
					_instructions_label.text = "擦除区域：左键点击或拖动，按当前笔刷大小擦除已绘制区域。"
				_:
					_instructions_label.text = "布局规划：夯土地面扩展地面并决定外墙，夯土墙体自动高矮，厨房区/经营区用笔刷绘制，「擦除区域」用笔刷擦除。"
		Category.APPEARANCE:
			if _place_mode == PlaceMode.FLOOR_APPEARANCE:
				_instructions_label.text = "地面外观：点击已铺地面替换外观样式，不会新增或删除地面格。"
			else:
				_instructions_label.text = "地面和墙：仅用于修改已有地面的外观（木地板/石板/夯土地面），不会扩展地面；墙体外观编辑暂未开放。"
		Category.EQUIPMENT:
			_instructions_label.text = "功能设施：厨房灶台只能放厨房区，柜台只能放经营区；桌椅和储物柜可放任意区域。"
		Category.DECORATION:
			_instructions_label.text = "装饰物品：按地面 / 墙面 / 桌面筛选，点击物品卡片后在场景中放置。"
		_:
			_instructions_label.text = ""

# ==================== 工具卡片 ====================
func _after_tool_selected() -> void:
	_delete_mode = false
	_updating = true
	_delete_button.set_pressed_no_signal(false)
	_updating = false
	_refresh_panel_state()
	selection_changed.emit(_place_mode, _wall_variant)

func _on_layout_ground_pressed() -> void:
	if _updating or _move_mode:
		return
	_place_mode = PlaceMode.FLOOR
	_floor_style = InnManager.FLOOR_STYLE_EARTH
	_selected_equipment = 0
	_after_tool_selected()

func _on_layout_wall_pressed() -> void:
	if _updating or _move_mode:
		return
	_place_mode = PlaceMode.WALL
	_selected_equipment = 0
	_after_tool_selected()

func _on_kitchen_zone_pressed() -> void:
	if _updating or _move_mode:
		return
	_zone_type = InnManager.Zone.KITCHEN
	_place_mode = PlaceMode.ZONE
	_selected_equipment = 0
	_after_tool_selected()

func _on_operating_zone_pressed() -> void:
	if _updating or _move_mode:
		return
	_zone_type = InnManager.Zone.OPERATING
	_place_mode = PlaceMode.ZONE
	_selected_equipment = 0
	_after_tool_selected()

func _on_erase_zone_pressed() -> void:
	if _updating or _move_mode:
		return
	_place_mode = PlaceMode.ZONE_ERASE
	_selected_equipment = 0
	_after_tool_selected()

func _on_appearance_floor_pressed(style: int) -> void:
	if _updating or _move_mode:
		return
	_floor_style = style
	_place_mode = PlaceMode.FLOOR_APPEARANCE
	_selected_equipment = 0
	_after_tool_selected()

func _on_equipment_card_pressed(id: int) -> void:
	if _updating or _move_mode:
		return
	_selected_equipment = id
	_place_mode = PlaceMode.OBJECT
	_after_tool_selected()

func _on_decoration_card_pressed(id: int) -> void:
	if _updating or _move_mode:
		return
	_selected_equipment = id
	_place_mode = PlaceMode.OBJECT
	_after_tool_selected()

func _on_delete_toggled(pressed: bool) -> void:
	if _updating:
		return
	_delete_mode = pressed
	_update_instructions()
	selection_changed.emit(_place_mode, _wall_variant)

func _on_brush_pressed(size: int) -> void:
	if _updating or _move_mode:
		return
	_brush_size = size
	_refresh_footer_controls()
	_update_instructions()
	selection_changed.emit(_place_mode, _wall_variant)

func _on_prev_page_pressed() -> void:
	if _page <= 1:
		return
	_page -= 1
	_refresh_cards_view()
	_schedule_fit_panels()

func _on_next_page_pressed() -> void:
	if _page >= _total_pages:
		return
	_page += 1
	_refresh_cards_view()
	_schedule_fit_panels()

# ==================== 面板自适应尺寸 ====================
func _schedule_fit_panels() -> void:
	_fit_panels_deferred.call_deferred()

func _fit_panels_deferred() -> void:
	await get_tree().process_frame
	if not is_inside_tree() or not visible:
		return
	var category_min := _category_panel.get_combined_minimum_size()
	_category_panel.offset_left = 0.0
	_category_panel.offset_right = category_min.x
	_category_panel.offset_top = -category_min.y
	_category_panel.offset_bottom = 0.0
	var details_min := _details_panel.get_combined_minimum_size()
	_details_panel.offset_left = -details_min.x * 0.5
	_details_panel.offset_right = details_min.x * 0.5
	_details_panel.offset_top = -details_min.y
	_details_panel.offset_bottom = 0.0
