# order_ui.gd
# 左上角订单 HUD：
# - 每张有未上菜订单的桌子一行：编号 Label(甲/乙/…) + 若干可点击的 slot_button
# - 默认只显示一桌；点 UnfoldButton 展开显示全部；展开后只显示 ContractionButton
# - slot_button 仅在靠近柜台时可点击，点击后发出 order_pressed 供场景取菜
class_name OrderUI
extends Control

signal order_pressed(order: Dictionary)

const SLOT_BUTTON_SCENE: PackedScene = preload("res://ui/slots/slot_button.tscn")
const MAX_ORDERS_PER_TABLE: int = 8

@onready var _layout: VBoxContainer = $Layout
@onready var _panel: PanelContainer = $Layout/Panel
@onready var _rows: VBoxContainer = $Layout/Panel/Margin/Rows
@onready var _unfold_button: Button = $Layout/Buttons/UnfoldButton
@onready var _contraction_button: Button = $Layout/Buttons/ContractionButton
@onready var _status_label: Label = $Status
@onready var _hint_label: Label = $Hint

var _groups: Array = []          # [{table_key, temp_id, orders: Array}]
var _slot_buttons: Array = []    # [{button: Button, order: Dictionary}]
var _near_counter: bool = false
var _active: bool = false
var _expanded: bool = false
var _status_left: float = 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_unfold_button.pressed.connect(_on_unfold_pressed)
	_contraction_button.pressed.connect(_on_contraction_pressed)
	_rebuild()

func set_active(active: bool) -> void:
	_active = active
	visible = active
	if not active:
		_expanded = false
	_rebuild()

func is_active() -> bool:
	return _active

func set_orders(orders: Array) -> void:
	_groups = _group_orders(orders)
	# 只剩一桌时自动收起，避免出现无意义的“收起”
	if _groups.size() <= 1:
		_expanded = false
	_rebuild()

func set_near_counter(near: bool) -> void:
	if _near_counter == near:
		return
	_near_counter = near
	for entry in _slot_buttons:
		var button: Button = entry.get("button")
		if is_instance_valid(button):
			button.disabled = not _near_counter
	_update_hint()

func flash(text: String, duration: float = 2.0) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.visible = true
	_status_left = duration

func _process(delta: float) -> void:
	if _status_left > 0.0:
		_status_left -= delta
		if _status_left <= 0.0 and _status_label != null:
			_status_label.visible = false

# ==================== 数据 ====================
func _group_orders(orders: Array) -> Array:
	var groups: Array = []
	var index_by_key: Dictionary = {}
	for order in orders:
		var key := String(order.get("table_key", ""))
		if not index_by_key.has(key):
			index_by_key[key] = groups.size()
			groups.append({
				"table_key": key,
				"temp_id": String(order.get("temp_id", "")),
				"orders": [],
			})
		var group: Dictionary = groups[int(index_by_key[key])]
		var list: Array = group["orders"]
		if list.size() < MAX_ORDERS_PER_TABLE:
			list.append(order)
	return groups

func _visible_groups() -> Array:
	if _expanded:
		return _groups
	if _groups.is_empty():
		return []
	return [_groups[0]]

# ==================== 渲染 ====================
func _rebuild() -> void:
	if not is_node_ready():
		return
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_slot_buttons.clear()

	var shown := _visible_groups()
	for group in shown:
		_add_row(group)

	_panel.visible = not shown.is_empty()
	_update_buttons()
	_update_hint()
	_layout.reset_size()

func _add_row(group: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	_rows.add_child(row)

	var label := Label.new()
	label.text = String(group.get("temp_id", ""))
	label.custom_minimum_size = Vector2(22, 36)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 3)
	row.add_child(label)

	var orders: Array = group.get("orders", [])
	for order in orders:
		var dish: DishData = order.get("dish")
		if dish == null:
			continue
		var button = SLOT_BUTTON_SCENE.instantiate()
		row.add_child(button)
		var slot := Slot.new()
		slot.setContent(dish, 1)
		button.displaySlot(slot)
		button.tooltip_text = dish.itemName
		button.disabled = not _near_counter
		button.pressed.connect(_on_slot_pressed.bind(order))
		_slot_buttons.append({"button": button, "order": order})

func _update_buttons() -> void:
	var has_multiple := _groups.size() > 1
	_unfold_button.visible = has_multiple and not _expanded
	_contraction_button.visible = has_multiple and _expanded

func _update_hint() -> void:
	if _hint_label == null:
		return
	var has_orders := not _groups.is_empty()
	_hint_label.visible = _active and has_orders and not _near_counter

# ==================== 输入 ====================
func _on_slot_pressed(order: Dictionary) -> void:
	if not _near_counter:
		return
	order_pressed.emit(order)

func _on_unfold_pressed() -> void:
	_expanded = true
	_rebuild()

func _on_contraction_pressed() -> void:
	_expanded = false
	_rebuild()
