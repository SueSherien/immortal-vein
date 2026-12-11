# hot_slot_button.gd
# 快捷栏格子 - 显示 + 支持把整组物品拖到 UI 外丢弃
extends Button

signal dragDroppedOutside(item: ItemData, count: int, slotIndex: int)

@onready var slotBackground: ColorRect = $SlotBackGround
@onready var slotItem: SlotItem = $SlotBackGround/CenterContainer/SlotItem

const SLOT_EMPTY_COLOR = Color(0.961, 0.945, 0.902, 0.0)
const SLOT_FILLED_COLOR = Color(0.961, 0.945, 0.902, 1.0)

var slotIndex: int = -1
var slotData: Slot = null

func updateToSlot(hotSlot: Slot) -> void:
	slotData = hotSlot
	if not hotSlot or hotSlot.isEmpty():
		slotItem.visible = false
		slotBackground.color = SLOT_EMPTY_COLOR
		return

	slotItem.slotData = hotSlot
	slotItem.updateDisplay()
	slotItem.visible = true
	slotBackground.color = SLOT_FILLED_COLOR

# ==================== 拖拽 ====================
func _get_drag_data(_at_position: Vector2):
	if slotData == null or slotData.isEmpty():
		return null
	var preview := TextureRect.new()
	preview.texture = slotData.item.itemTexture
	preview.custom_minimum_size = Vector2(32, 32)
	preview.size = Vector2(32, 32)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_drag_preview(preview)
	return {
		"item": slotData.item,
		"count": slotData.count,
		"slot_index": slotIndex,
	}

func _notification(what: int) -> void:
	if what != NOTIFICATION_DRAG_END:
		return
	if get_viewport().gui_is_drag_successful():
		return
	# 拖拽被 Esc 取消时鼠标左键仍按着，不视为丢弃
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	if slotData == null or slotData.isEmpty():
		return
	# 只有落在任何 UI 之外才丢弃，避免拖到面板空白处误丢
	if get_viewport().gui_get_hovered_control() != null:
		return
	dragDroppedOutside.emit(slotData.item, slotData.count, slotIndex)
