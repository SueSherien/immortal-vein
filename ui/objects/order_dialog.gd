# order_dialog.gd
# 每张餐桌头顶的对话气泡（UI 场景）：
# - 非交互，只显示该桌尚未上菜的菜品
# - 使用 DishData.realTexture，按原始像素大小显示（不做任何缩放）
# - 最多 8 个，按 4×2 网格排列；最前面显示桌号（甲/乙/…）
class_name OrderDialog
extends Control

const MAX_DISHES: int = 8
const DISH_COLUMNS: int = 4

@onready var _bubble: PanelContainer = $Bubble
@onready var _table_label: Label = $Bubble/MarginContainer/Content/TableLabel
@onready var _dish_grid: GridContainer = $Bubble/MarginContainer/Content/DishGrid

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

# orders: [{dish: DishData, ...}]
# table_id: 桌号（甲/乙/…）；为空时尝试从订单里取 temp_id
func show_orders(orders: Array, table_id: String = "") -> void:
	_clear_dishes()

	visible = not orders.is_empty()
	if orders.is_empty():
		return

	var resolved_table_id := table_id
	var dishes: Array[DishData] = []
	for order in orders:
		if resolved_table_id.is_empty():
			resolved_table_id = String(order.get("temp_id", ""))
		var dish: DishData = order.get("dish")
		if dish != null and dishes.size() < MAX_DISHES:
			dishes.append(dish)

	_table_label.text = resolved_table_id
	_table_label.visible = not resolved_table_id.is_empty()
	_dish_grid.columns = DISH_COLUMNS

	for dish in dishes:
		var texture: Texture2D = dish.realTexture
		if texture == null:
			# 兜底：没有实物贴图时退回图标，避免气泡出现空槽
			texture = dish.itemTexture
		var icon := TextureRect.new()
		icon.texture = texture
		# 关键：保持纹理原始大小，不做拉伸/缩放
		icon.stretch_mode = TextureRect.STRETCH_KEEP
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dish_grid.add_child(icon)

	call_deferred("_recenter_bubble")

# 让气泡整体（含桌号）在桌子中心线上水平居中；高度由 table.gd 的锚点控制。
func _recenter_bubble() -> void:
	if not is_instance_valid(_bubble):
		return
	_bubble.reset_size()
	_bubble.position.x = -_bubble.size.x * 0.5

func _clear_dishes() -> void:
	if _dish_grid == null:
		return
	for child in _dish_grid.get_children():
		_dish_grid.remove_child(child)
		child.queue_free()
