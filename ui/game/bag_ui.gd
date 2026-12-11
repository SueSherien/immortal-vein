# bag_ui.gd
# 背包 UI - 显示 60 个 Slot（前 10 快捷栏 + 后 50 背包），鼠标交互通过 Inventory API
extends Control

signal bagClosed
# 把手中整组物品丢到 UI 外的地面
signal worldDropRequested(item: ItemData, count: int)

const SLOT_SCENE: PackedScene = preload("res://ui/slots/slot_button.tscn")
const PLAYER_SLOT_COUNT: int = 60
const HOTBAR_SLOT_COUNT: int = 10

@onready var hotSlotContainer: HBoxContainer = $HotBarPanel/MarginContainer/HotSlotContainer
@onready var bagSlotContainer: GridContainer = $BagPanel/MarginContainer/BagSlotContainer
@onready var _hotbar_panel: PanelContainer = $HotBarPanel
@onready var _bag_panel: PanelContainer = $BagPanel
@onready var slotItemScene: PackedScene = preload("res://ui/slots/slot_item.tscn")

var allSlots: Array = []
var bagInventory: Inventory
var mouseHeldItem: SlotItem = null

# ==================== 生命周期 ====================
func _ready():
	_ensure_slot_buttons()
	_connectSlotSignals()
	closeBag()
	for i in range(allSlots.size()):
		allSlots[i].slotIndex = i

func _process(_delta):
	# 每帧同步手持物品位置，彻底解决漂移
	if mouseHeldItem and is_instance_valid(mouseHeldItem):
		mouseHeldItem.global_position = get_global_mouse_position()

# 补足背包槽位：前 10 格快捷栏 + 50 格背包 = 与玩家库存的 60 格一致
func _ensure_slot_buttons() -> void:
	var bag_count := maxi(0, PLAYER_SLOT_COUNT - HOTBAR_SLOT_COUNT)
	while bagSlotContainer.get_child_count() < bag_count:
		var button: Button = SLOT_SCENE.instantiate()
		bagSlotContainer.add_child(button)
	allSlots = hotSlotContainer.get_children() + bagSlotContainer.get_children()

func _connectSlotSignals():
	for slotButton in allSlots:
		slotButton.mouseLeftPressed.connect(_onSlotLeftPressed)
		slotButton.mouseRightPressed.connect(_onSlotRightPressed)

# ==================== 刷新 ====================
func refreshBag():
	if not bagInventory:
		return

	bagInventory.ensureSlotCount(allSlots.size())
	bagInventory.sanitizeSlots()

	for i in range(allSlots.size()):
		var slot: Slot = bagInventory.getSlot(i)
		allSlots[i].displaySlot(slot)

func setPlayerInventory(playerInventory: Inventory):
	bagInventory = playerInventory
	if bagInventory:
		refreshBag()

func openBag(playerInventory: Inventory):
	setPlayerInventory(playerInventory)

	if not bagInventory:
		return

	if bagInventory.inventoryUpdated.is_connected(refreshBag):
		bagInventory.inventoryUpdated.disconnect(refreshBag)
	bagInventory.inventoryUpdated.connect(refreshBag)

	bagInventory.ensureSlotCount(allSlots.size())
	bagInventory.sanitizeSlots()

	refreshBag()
	show()

func closeBag():
	_returnHeldItem()
	hide()
	bagClosed.emit()

# ==================== 鼠标交互 ====================
func _onSlotLeftPressed(slotIndex: int):
	if not bagInventory:
		return

	var slot = bagInventory.getSlot(slotIndex)
	var slotEmpty = slot == null or slot.isEmpty()

	if slotEmpty and mouseHeldItem:
		_placeHeldItemToSlot(slotIndex)
	elif not slotEmpty and not mouseHeldItem:
		_takeItemFromSlot(slotIndex)
	elif not slotEmpty and mouseHeldItem:
		var slotItem = slot.item
		var heldItem = mouseHeldItem.slotData.item
		if slotItem.itemId != heldItem.itemId:
			_swapWithSlot(slotIndex)
		elif slotItem.maxStack == 1:
			_swapWithSlot(slotIndex)
		else:
			_stackToSlot(slotIndex)

func _onSlotRightPressed(slotIndex: int):
	if not bagInventory:
		return

	var slot = bagInventory.getSlot(slotIndex)
	var slotEmpty = slot == null or slot.isEmpty()

	if not slotEmpty and mouseHeldItem:
		var slotItem = slot.item
		var heldItem = mouseHeldItem.slotData.item
		if slotItem.itemId != heldItem.itemId:
			_swapWithSlot(slotIndex)
		else:
			_putOneToSlot(slotIndex)
	elif not slotEmpty and not mouseHeldItem:
		_takeHalfFromSlot(slotIndex)
	elif slotEmpty and mouseHeldItem:
		_putOneToSlot(slotIndex)

# 鼠标在 UI 外松开：把手持整组物品丢到地上
func _unhandled_input(event: InputEvent):
	if not visible:
		return
	if event is InputEventMouseButton \
			and event.button_index == MOUSE_BUTTON_LEFT \
			and not event.pressed \
			and mouseHeldItem != null \
			and not _is_point_over_panels(get_global_mouse_position()):
		get_viewport().set_input_as_handled()
		_dropHeldItem()

func _is_point_over_panels(global_point: Vector2) -> bool:
	return _hotbar_panel.get_global_rect().has_point(global_point) \
		or _bag_panel.get_global_rect().has_point(global_point)

# ==================== 物品操作 ====================
func _placeHeldItemToSlot(slotIndex: int):
	var held = mouseHeldItem.slotData
	bagInventory.setSlot(slotIndex, held.item, held.count)
	_clearHeldItem()

func _takeItemFromSlot(slotIndex: int):
	var slot = bagInventory.getSlot(slotIndex)
	if not slot or slot.isEmpty():
		return

	var item = slot.item
	var count = slot.count
	bagInventory.clearSlot(slotIndex)

	mouseHeldItem = _createHeldItem(item, count)

func _takeHalfFromSlot(slotIndex: int):
	var slot = bagInventory.getSlot(slotIndex)
	if not slot or slot.isEmpty():
		return

	if slot.count == 1:
		_takeItemFromSlot(slotIndex)
		return

	var item = slot.item
	var originalCount = slot.count
	var takeCount = int(ceil(originalCount / 2.0))

	bagInventory.setSlot(slotIndex, item, originalCount - takeCount)
	mouseHeldItem = _createHeldItem(item, takeCount)

func _putOneToSlot(slotIndex: int):
	if not mouseHeldItem:
		return

	var slot = bagInventory.getSlot(slotIndex)
	var held = mouseHeldItem.slotData

	if slot == null or slot.isEmpty():
		bagInventory.setSlot(slotIndex, held.item, 1)
	else:
		if slot.item.itemId != held.item.itemId or slot.count >= slot.item.maxStack:
			return
		bagInventory.setSlot(slotIndex, slot.item, slot.count + 1)

	held.count -= 1
	if held.count <= 0:
		_clearHeldItem()
	else:
		mouseHeldItem.updateDisplay()

func _swapWithSlot(slotIndex: int):
	var slot = bagInventory.getSlot(slotIndex)
	if not slot:
		return

	var slotItem = slot.item
	var slotCount = slot.count
	var held = mouseHeldItem.slotData

	bagInventory.setSlot(slotIndex, held.item, held.count)
	mouseHeldItem.slotData.item = slotItem
	mouseHeldItem.slotData.count = slotCount
	mouseHeldItem.updateDisplay()

func _stackToSlot(slotIndex: int):
	var slot = bagInventory.getSlot(slotIndex)
	if not slot or not mouseHeldItem:
		return

	var held = mouseHeldItem.slotData
	var maxStack = slot.item.maxStack
	var total = slot.count + held.count

	if total <= maxStack:
		bagInventory.setSlot(slotIndex, slot.item, total)
		_clearHeldItem()
	else:
		bagInventory.setSlot(slotIndex, slot.item, maxStack)
		held.count = total - maxStack
		mouseHeldItem.updateDisplay()

# ==================== 手持物品管理 ====================
func _createHeldItem(item: ItemData, count: int) -> SlotItem:
	var itemNode = slotItemScene.instantiate()
	var heldSlot = Slot.new()
	heldSlot.item = item
	heldSlot.count = count
	itemNode.slotData = heldSlot
	itemNode.top_level = true
	itemNode.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(itemNode)
	itemNode.updateDisplay()

	# 立即定位一次（首次），后续由 _process 每帧同步
	itemNode.global_position = get_global_mouse_position()
	itemNode.call_deferred("set_global_position", get_global_mouse_position())
	return itemNode

func _dropHeldItem():
	if not mouseHeldItem:
		return
	var held = mouseHeldItem.slotData
	var item = held.item
	var count = held.count
	_clearHeldItem()
	worldDropRequested.emit(item, count)

func _returnHeldItem():
	if not mouseHeldItem:
		return
	var held = mouseHeldItem.slotData
	if bagInventory and bagInventory.canAddItem(held.item, held.count):
		bagInventory.addItem(held.item, held.count)
	else:
		worldDropRequested.emit(held.item, held.count)
	_clearHeldItem()

func _clearHeldItem():
	if not mouseHeldItem:
		return
	remove_child(mouseHeldItem)
	mouseHeldItem.queue_free()
	mouseHeldItem = null
