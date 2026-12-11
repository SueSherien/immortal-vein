# hot_bar_ui.gd
# 快捷栏 UI - 显示前 10 个 Slot，处理数字键切换
extends Control

signal selectorMoved(newIndex: int)
# 快捷栏物品被拖到 UI 外：交给玩家从库存扣除并丢到地面
signal worldDropRequested(item: ItemData, count: int, slotIndex: int)

const HOT_BAR_SLOT_COUNT = 10

@onready var hotBarSlots: Array = $PanelContainer/MarginContainer/HBoxContainer.get_children()
@onready var selector: TextureRect = $Selector
@onready var _panel: PanelContainer = $PanelContainer

var hotBarInventory: Inventory = null
var selectedIndex: int = 0

# ==================== 初始化 ====================
func hotBarReady():
	if not hotBarInventory:
		return

	hotBarInventory.ensureSlotCount(HOT_BAR_SLOT_COUNT)
	hotBarInventory.sanitizeSlots()

	if not hotBarInventory.inventoryUpdated.is_connected(refreshHotBar):
		hotBarInventory.inventoryUpdated.connect(refreshHotBar)

	for i in range(hotBarSlots.size()):
		hotBarSlots[i].slotIndex = i
		if not hotBarSlots[i].dragDroppedOutside.is_connected(_on_slot_drag_dropped):
			hotBarSlots[i].dragDroppedOutside.connect(_on_slot_drag_dropped)

	refreshHotBar()

func refreshHotBar():
	if not hotBarInventory:
		return

	hotBarInventory.ensureSlotCount(hotBarSlots.size())

	for i in range(hotBarSlots.size()):
		var slot: Slot = hotBarInventory.getSlot(i)
		hotBarSlots[i].updateToSlot(slot)

# ==================== 拖拽丢弃 ====================
func _on_slot_drag_dropped(item: ItemData, count: int, slot_index: int) -> void:
	if item == null or count <= 0:
		return
	# 鼠标仍在快捷栏面板上时不丢弃
	if _panel.get_global_rect().has_point(get_global_mouse_position()):
		return
	worldDropRequested.emit(item, count, slot_index)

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
