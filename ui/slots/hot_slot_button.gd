# hot_slot_button.gd
# 快捷栏格子 - 纯显示
extends Button

@onready var slotBackground: ColorRect = $SlotBackGround
@onready var slotItem: SlotItem = $SlotBackGround/CenterContainer/SlotItem

const SLOT_EMPTY_COLOR = Color(0.961, 0.945, 0.902, 0.0)
const SLOT_FILLED_COLOR = Color(0.961, 0.945, 0.902, 1.0)

func updateToSlot(hotSlot: Slot) -> void:
	if not hotSlot or hotSlot.isEmpty():
		slotItem.visible = false
		slotBackground.color = SLOT_EMPTY_COLOR
		return

	slotItem.slotData = hotSlot
	slotItem.updateDisplay()
	slotItem.visible = true
	slotBackground.color = SLOT_FILLED_COLOR
