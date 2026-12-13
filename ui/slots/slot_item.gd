# slot_item.gd
# 格子物品显示 - 显示物品图标和数量
extends Control
class_name SlotItem

@onready var itemTexture: TextureRect = $ItemTexture
@onready var amountLabel: Label = $AmountLabel

var slotData: Slot

func updateDisplay():
	if not is_node_ready():
		await ready
	if itemTexture == null or amountLabel == null:
		return
	if not slotData or not slotData.item:
		itemTexture.visible = false
		amountLabel.visible = false
		return

	itemTexture.visible = true
	itemTexture.texture = slotData.item.itemTexture

	if slotData.count > 99:
		amountLabel.visible = true
		amountLabel.text = "99+"
	elif slotData.count > 1:
		amountLabel.visible = true
		amountLabel.text = str(slotData.count)
	else:
		amountLabel.visible = false
