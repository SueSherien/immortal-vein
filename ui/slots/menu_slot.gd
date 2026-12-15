# menu_slot.gd
# 点菜单栏位：底图 + 透明菜品图标 + 纵向菜名 + 金银铜售价。
# 点击已占用栏位时显示右上角 DeleteButton，由外部逻辑决定何时显示。
@tool
class_name MenuSlot
extends Control

signal slot_clicked(category: int, slot_index: int)
signal recipe_dropped(category: int, slot_index: int, recipe: RecipeData)
signal delete_requested(category: int, slot_index: int)

@export var category: int = -1
@export var slot_index: int = 0

const NAME_MAX_CHARS: int = 6

@onready var _slot_item: SlotItem = $Margin/VBox/TopRow/IconPanel/IconCenter/SlotItem
@onready var _name_frame: PanelContainer = $Margin/VBox/TopRow/NameFrame
@onready var _name_label: Label = $Margin/VBox/TopRow/NameFrame/CenterContainer/NameLabel
@onready var _price: MoneyDisplay = $Margin/VBox/PriceRow
@onready var _icon_panel: PanelContainer = $Margin/VBox/TopRow/IconPanel
@onready var _delete_button: Button = $DeleteButton
@onready var _reputation_badge: ReputationBadge = $ReputationBadge

var recipe: RecipeData = null
var editing: bool = false

func _ready() -> void:
	if Engine.is_editor_hint():
		# 编辑器里只做字号/行距 -> 高度联动，方便在 2D 窗口里直接调。
		set_process(true)
		_sync_name_layout()
		return
	set_process(false)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_set_children_mouse_ignore(self)
	_delete_button.pressed.connect(_on_delete_pressed)
	_delete_button.hide()
	_sync_name_layout()
	_refresh_display()

func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		_sync_name_layout()

# 菜名固定 NAME_MAX_CHARS 个字，高度由字号、行距自动推导：
#   文字高度 = N * 字体行高 + (N - 1) * 行距
# 名称外框 = 文字高度 + 上下边框
# 栏位根节点 = 名称外框 + 价格行 + 间距/边距
# 这样只需要在 NameLabel 上改字号 / line_spacing，其余高度自动联动。
func _sync_name_layout() -> void:
	if _name_label == null or _name_frame == null or _price == null:
		return
	var font := _name_label.get_theme_font("font")
	if font == null:
		return
	var font_size := _name_label.get_theme_font_size("font_size")
	var line_spacing := _name_label.get_theme_constant("line_spacing")
	var font_height := font.get_height(font_size)
	var text_height := ceili(
		float(NAME_MAX_CHARS) * font_height
		+ float(NAME_MAX_CHARS - 1) * float(line_spacing)
	)
	var border_height := 0
	var panel_style := _name_frame.get_theme_stylebox("panel")
	if panel_style is StyleBoxFlat:
		var flat := panel_style as StyleBoxFlat
		border_height = flat.border_width_top + flat.border_width_bottom
	var frame_height := text_height + border_height

	var margin := $Margin as MarginContainer
	var margin_height := margin.get_theme_constant("margin_top") + margin.get_theme_constant("margin_bottom")
	var vbox := $Margin/VBox as VBoxContainer
	var vbox_separation := vbox.get_theme_constant("separation")
	var price_height := ceili(_price.get_combined_minimum_size().y)
	var slot_height := frame_height + vbox_separation + price_height + margin_height

	_set_min_height(_name_label, text_height)
	_set_min_height(_name_frame, frame_height)
	if int(custom_minimum_size.y) != slot_height:
		custom_minimum_size = Vector2(custom_minimum_size.x, slot_height)

func _set_min_height(control: Control, value: int) -> void:
	if control == null:
		return
	if int(control.custom_minimum_size.y) != value:
		control.custom_minimum_size = Vector2(control.custom_minimum_size.x, value)

func set_recipe(new_recipe: RecipeData, is_editing: bool) -> void:
	recipe = new_recipe
	editing = is_editing
	if is_node_ready():
		_refresh_display()
	else:
		call_deferred("_refresh_display")

func set_editing(value: bool) -> void:
	editing = value
	if is_node_ready():
		_refresh_display()

func set_delete_visible(value: bool) -> void:
	if _delete_button == null:
		return
	_delete_button.visible = value and recipe != null and editing

func set_highlighted(value: bool) -> void:
	if _icon_panel == null:
		return
	_icon_panel.modulate = Color(1.0, 0.86, 0.45, 1.0) if value else Color.WHITE

func _refresh_display() -> void:
	if _slot_item == null or _name_label == null or _price == null:
		return
	var product := _get_product()
	if product == null:
		var empty_slot := Slot.new()
		_slot_item.slotData = empty_slot
		_slot_item.updateDisplay()
		# 空栏位也保留固定 6 字的外框，方便看出栏位长度。
		_name_label.text = ""
		_name_label.visible = true
		_price.visible = false
		if _reputation_badge != null:
			_reputation_badge.set_reputation(0)
		tooltip_text = ""
		visible = editing
		if _delete_button != null:
			_delete_button.hide()
		return

	var slot := Slot.new()
	slot.setContent(product, 1)
	_slot_item.slotData = slot
	_slot_item.updateDisplay()
	var display_name := product.itemName if not product.itemName.is_empty() else recipe.recipeName
	_name_label.text = display_name.substr(0, NAME_MAX_CHARS)
	_name_label.visible = true
	_price.set_amount(recipe.get_unit_price())
	_price.visible = true
	if _reputation_badge != null:
		_reputation_badge.set_reputation(recipe.reputation)
	tooltip_text = "%s\n售价：%s" % [recipe.recipeName, MoneyUtils.format_text(recipe.get_unit_price())]
	visible = true

func _get_product() -> ItemData:
	if recipe == null:
		return null
	return recipe.product

# 让栏位根节点统一接收点击和拖放，子控件不拦截鼠标；DeleteButton 除外。
func _set_children_mouse_ignore(node: Node) -> void:
	for child in node.get_children():
		if child is Control and child != self and child != _delete_button:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_set_children_mouse_ignore(child)

func _gui_input(event: InputEvent) -> void:
	if not editing:
		return
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if not mouse_event.pressed:
		return
	if mouse_event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		slot_clicked.emit(category, slot_index)

func _on_delete_pressed() -> void:
	if not editing or recipe == null:
		return
	accept_event()
	delete_requested.emit(category, slot_index)

func _get_drag_data(_at_position: Vector2) -> Variant:
	if not editing or recipe == null:
		return null
	var product := _get_product()
	if product == null:
		return null
	var preview := TextureRect.new()
	preview.texture = product.itemTexture
	preview.custom_minimum_size = Vector2(32, 32)
	preview.size = Vector2(32, 32)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_drag_preview(preview)
	return {
		"menu_slot": true,
		"category": category,
		"slot": slot_index,
		"recipe": recipe,
	}

func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if not editing:
		return false
	if not (data is Dictionary):
		return false
	var incoming: RecipeData = data.get("recipe", null)
	if incoming == null:
		return false
	# 招牌栏位可以放任意分类的菜谱；其他分类必须与菜谱固定分类一致。
	return category == RecipeData.MenuCategory.SIGNATURE or int(incoming.menuCategory) == category

func _drop_data(_at_position: Vector2, data: Variant) -> void:
	if not _can_drop_data(_at_position, data):
		return
	var incoming: RecipeData = data.get("recipe", null)
	if incoming == null:
		return
	accept_event()
	recipe_dropped.emit(category, slot_index, incoming)
