# cupboard_ui.gd
# 储物柜 UI：参考 main_ui 的 BagUI 样式，左侧（上方）为柜内库存，下方为玩家背包。
# 左键整组移动、右键移动一半；不同柜子之间库存互不互通。
extends Control

signal closed

const SLOT_SCENE: PackedScene = preload("res://ui/slots/slot_button.tscn")

@onready var _title_label: Label = $Panel/Margin/VBox/TitleLabel
@onready var _cupboard_grid: GridContainer = $Panel/Margin/VBox/CupboardGrid
@onready var _player_grid: GridContainer = $Panel/Margin/VBox/PlayerGrid
@onready var _close_button: Button = $Panel/Margin/VBox/CloseButton

var _cupboard_inventory: Inventory = null
var _player_inventory: Inventory = null
var _cupboard_slots: Array[Button] = []
var _player_slots: Array[Button] = []

func _ready() -> void:
	_close_button.pressed.connect(close)
	hide()

func open(cupboard_inventory: Inventory, player_inventory: Inventory, storage_type: String) -> void:
	_cupboard_inventory = cupboard_inventory
	_player_inventory = player_inventory
	_title_label.text = storage_type if not storage_type.is_empty() else "储物柜"

	_disconnect_inventories()
	_build_slots()
	_connect_inventories()
	_refresh()
	show()

func close() -> void:
	hide()
	closed.emit()

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()

# ==================== 构建 / 刷新 ====================
func _build_slots() -> void:
	for button in _cupboard_slots:
		button.queue_free()
	for button in _player_slots:
		button.queue_free()
	_cupboard_slots.clear()
	_player_slots.clear()

	_fill_grid(_cupboard_grid, _cupboard_slots, _cupboard_inventory, true)
	_fill_grid(_player_grid, _player_slots, _player_inventory, false)

func _fill_grid(grid: GridContainer, buttons: Array[Button], inventory: Inventory, is_cupboard: bool) -> void:
	if inventory == null:
		return
	for i in range(inventory.slots.size()):
		var button: Button = SLOT_SCENE.instantiate()
		button.slotIndex = i
		grid.add_child(button)
		buttons.append(button)
		button.mouseLeftPressed.connect(_on_left_pressed.bind(is_cupboard))
		button.mouseRightPressed.connect(_on_right_pressed.bind(is_cupboard))

func _connect_inventories() -> void:
	if _cupboard_inventory and not _cupboard_inventory.inventoryUpdated.is_connected(_refresh):
		_cupboard_inventory.inventoryUpdated.connect(_refresh)
	if _player_inventory and not _player_inventory.inventoryUpdated.is_connected(_refresh):
		_player_inventory.inventoryUpdated.connect(_refresh)

func _disconnect_inventories() -> void:
	if _cupboard_inventory and _cupboard_inventory.inventoryUpdated.is_connected(_refresh):
		_cupboard_inventory.inventoryUpdated.disconnect(_refresh)
	if _player_inventory and _player_inventory.inventoryUpdated.is_connected(_refresh):
		_player_inventory.inventoryUpdated.disconnect(_refresh)

func _refresh() -> void:
	for i in range(_cupboard_slots.size()):
		_cupboard_slots[i].displaySlot(_cupboard_inventory.getSlot(i) if _cupboard_inventory else null)
	for i in range(_player_slots.size()):
		_player_slots[i].displaySlot(_player_inventory.getSlot(i) if _player_inventory else null)

# ==================== 移动物品 ====================
func _on_left_pressed(slot_index: int, from_cupboard: bool) -> void:
	_move(slot_index, from_cupboard, false)

func _on_right_pressed(slot_index: int, from_cupboard: bool) -> void:
	_move(slot_index, from_cupboard, true)

func _move(slot_index: int, from_cupboard: bool, half: bool) -> void:
	var source := _cupboard_inventory if from_cupboard else _player_inventory
	var target := _player_inventory if from_cupboard else _cupboard_inventory
	if source == null or target == null:
		return

	var slot: Slot = source.getSlot(slot_index)
	if slot == null or slot.isEmpty():
		return

	var item: ItemData = slot.item
	var count: int = slot.count
	var amount := int(ceil(count / 2.0)) if half else count
	var capacity := _capacity_for(target, item)
	var move := mini(amount, capacity)
	if move <= 0:
		return

	target.addItem(item, move, maxi(target.slots.size(), 1))
	if count - move <= 0:
		source.clearSlot(slot_index)
	else:
		source.setSlot(slot_index, item, count - move)

func _capacity_for(inventory: Inventory, item: ItemData) -> int:
	var capacity := 0
	for slot in inventory.slots:
		if slot == null or slot.isEmpty():
			capacity += item.maxStack
		elif slot.item.itemId == item.itemId:
			capacity += maxi(0, item.maxStack - slot.count)
	return capacity
