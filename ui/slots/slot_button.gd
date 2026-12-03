# slot_button.gd
# 背包格子按钮 - 纯显示 + 发信号，不直接改数据
extends Button

signal mouseLeftPressed(slotIndex: int)
signal mouseRightPressed(slotIndex: int)

@onready var slotBackground: ColorRect = $SlotBackGround
@onready var centerContainer: CenterContainer = $SlotBackGround/CenterContainer

var slotIndex: int = -1
var slotItemNode: SlotItem = null

const SLOT_EMPTY_COLOR = Color(0.961, 0.945, 0.902, 0.0)
const SLOT_FILLED_COLOR = Color(0.961, 0.945, 0.902, 1.0)

# ==================== 初始化 ====================
func _ready():
	button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
	_resetColor()

func _resetColor():
	slotBackground.color = SLOT_EMPTY_COLOR

# ==================== 显示 ====================
# 用 Slot 数据更新显示（不持有 slotData，只显示）
func displaySlot(slot: Slot):
	if not slot or slot.isEmpty():
		clearDisplay()
		return

	if not slotItemNode:
		slotItemNode = preload("res://ui/slots/slot_item.tscn").instantiate()
		centerContainer.add_child(slotItemNode)

	slotItemNode.slotData = slot
	slotItemNode.updateDisplay()
	slotBackground.color = SLOT_FILLED_COLOR

func clearDisplay():
	if slotItemNode:
		centerContainer.remove_child(slotItemNode)
		slotItemNode.queue_free()
		slotItemNode = null
	_resetColor()

# ==================== 输入 ====================
func _on_gui_input(event: InputEvent):
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			mouseLeftPressed.emit(slotIndex)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			mouseRightPressed.emit(slotIndex)
