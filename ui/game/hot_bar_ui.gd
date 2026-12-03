# hot_bar_ui.gd
# 快捷栏 UI - 显示前 10 个 Slot，处理数字键切换
extends Control

signal selectorMoved(newIndex: int)

const HOT_BAR_SLOT_COUNT = 10

@onready var hotBarInventory: Inventory
@onready var hotBarSlots: Array = $PanelContainer/MarginContainer/HBoxContainer.get_children()
@onready var selector: TextureRect = $Selector

var selectedIndex: int = 0

# ==================== 初始化 ====================
func hotBarReady():
	if not hotBarInventory:
		return

	hotBarInventory.ensureSlotCount(HOT_BAR_SLOT_COUNT)
	hotBarInventory.sanitizeSlots()

	if not hotBarInventory.inventoryUpdated.is_connected(refreshHotBar):
		hotBarInventory.inventoryUpdated.connect(refreshHotBar)

	refreshHotBar()

func refreshHotBar():
	if not hotBarInventory:
		return

	hotBarInventory.ensureSlotCount(hotBarSlots.size())

	for i in range(hotBarSlots.size()):
		var slot: Slot = hotBarInventory.getSlot(i)
		hotBarSlots[i].updateToSlot(slot)

# ==================== 选择切换 ====================
func moveSelector(newSelectorIndex: int):
	if newSelectorIndex < 0 or newSelectorIndex >= hotBarSlots.size():
		return
	selectedIndex = newSelectorIndex
	selector.global_position = hotBarSlots[selectedIndex].global_position + Vector2(-5, -5)
	selectorMoved.emit(selectedIndex)

# ==================== 输入 ====================
func _input(event: InputEvent) -> void:
	if not visible or not hotBarInventory:
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		hotBarInventory.useItem(selectedIndex)

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		hotBarInventory.useTool(selectedIndex)
