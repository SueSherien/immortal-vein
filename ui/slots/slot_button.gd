# slot_button.gd
# 背包格子按钮 - 纯显示 + 发信号，不直接改数据
extends Button

signal mouseLeftPressed(slotIndex: int)
signal mouseRightPressed(slotIndex: int)
# 有物品被拖拽到本格时发出（烹饪原料槽用来接收「五花肉替换猪肉」等操作）
signal itemDropped(slotIndex: int, item: ItemData)

@onready var slotBackground: ColorRect = $SlotBackGround
@onready var centerContainer: CenterContainer = $SlotBackGround/CenterContainer
@onready var reputationBadge: ReputationBadge = $SlotBackGround/ReputationBadge

var slotIndex: int = -1
var slotItemNode: SlotItem = null
# 允许拖拽出去的物品（库存格由 UI 赋值；菜谱 / 原料槽留空）
var dragItem: ItemData = null
# 通用拖拽数据（例如点菜单的 RecipeData）。非空时优先于 dragItem。
var dragData: Dictionary = {}

const SLOT_EMPTY_COLOR = Color(0.961, 0.945, 0.902, 0.0)
const SLOT_FILLED_COLOR = Color(0.961, 0.945, 0.902, 1.0)
const SLOT_MISSING_COLOR = Color(0.86, 0.28, 0.28, 0.95)
const SLOT_HIGHLIGHT_COLOR = Color(0.96, 0.82, 0.35, 1.0)

# ==================== 初始化 ====================
func _ready():
	button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
	_resetColor()
	if reputationBadge != null:
		reputationBadge.set_reputation(0)

func _resetColor():
	slotBackground.color = SLOT_EMPTY_COLOR

# ==================== 显示 ====================
# 用 Slot 数据更新显示（不持有 slotData，只显示）
func displaySlot(slot: Slot):
	if reputationBadge != null:
		reputationBadge.set_reputation(0)
	if not slot or slot.isEmpty():
		clearDisplay()
		return

	if not slotItemNode:
		slotItemNode = preload("res://ui/slots/slot_item.tscn").instantiate()
		centerContainer.add_child(slotItemNode)

	slotItemNode.slotData = slot
	slotItemNode.updateDisplay()
	slotBackground.color = SLOT_FILLED_COLOR

# 烹饪材料槽：显示需要的物品与数量；材料不足时红底并显示实际可用数量
func displayRequirement(item: ItemData, required: int, available: int) -> void:
	clearDisplay()
	if item == null:
		return

	slotItemNode = preload("res://ui/slots/slot_item.tscn").instantiate()
	centerContainer.add_child(slotItemNode)
	slotItemNode.itemTexture.texture = item.itemTexture
	slotItemNode.itemTexture.visible = true
	slotItemNode.amountLabel.visible = true
	slotItemNode.amountLabel.text = str(required if available >= required else available)
	slotBackground.color = SLOT_FILLED_COLOR if available >= required else SLOT_MISSING_COLOR

func set_reputation(value: int) -> void:
	if reputationBadge != null:
		reputationBadge.set_reputation(value)

func setHighlighted(value: bool) -> void:
	if value:
		slotBackground.color = SLOT_HIGHLIGHT_COLOR
		return
	if slotItemNode:
		slotBackground.color = SLOT_FILLED_COLOR
	else:
		_resetColor()

func clearDisplay():
	if reputationBadge != null:
		reputationBadge.set_reputation(0)
	if slotItemNode:
		centerContainer.remove_child(slotItemNode)
		slotItemNode.queue_free()
		slotItemNode = null
	_resetColor()

# ==================== 拖拽 ====================
func _get_drag_data(_at_position: Vector2):
	if not dragData.is_empty():
		var preview_texture: Texture2D = dragData.get("preview", null)
		if preview_texture != null:
			var data_preview := TextureRect.new()
			data_preview.texture = preview_texture
			data_preview.custom_minimum_size = Vector2(32, 32)
			data_preview.size = Vector2(32, 32)
			data_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
			set_drag_preview(data_preview)
		return dragData
	if dragItem == null:
		return null
	var preview := TextureRect.new()
	preview.texture = dragItem.itemTexture
	preview.custom_minimum_size = Vector2(32, 32)
	preview.size = Vector2(32, 32)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_drag_preview(preview)
	return {"item": dragItem}

func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.has("item")

func _drop_data(_at_position: Vector2, data: Variant) -> void:
	if data is Dictionary and data.has("item"):
		itemDropped.emit(slotIndex, data["item"])

# ==================== 输入 ====================
func _on_gui_input(event: InputEvent):
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			mouseLeftPressed.emit(slotIndex)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			mouseRightPressed.emit(slotIndex)
