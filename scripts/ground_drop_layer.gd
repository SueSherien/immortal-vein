# ground_drop_layer.gd
# 地面掉落物显示与吸附拾取。
# 由 Player 创建并挂到场景中，使用 GroundItemManager 的「场景 + 世界坐标」数据。
extends Node

const PICKUP_RANGE: float = 56.0
const RELEASE_RANGE: float = 72.0
const PICKUP_DISTANCE: float = 8.0
const ATTRACT_SPEED: float = 320.0
const RETURN_SPEED: float = 220.0
const SLOT_ITEM_SCENE: PackedScene = preload("res://ui/slots/slot_item.tscn")

# 不写死 Player 类型，避免 Player <-> GroundDropLayer 的循环类依赖
var player: Node = null
var scene_id: String = ""

var _nodes: Dictionary = {}   # id -> Node2D
var _data: Dictionary = {}    # id -> drop data
var _armed: Dictionary = {}   # id -> bool

func setup(p_player: Node, p_scene_id: String) -> void:
	player = p_player
	scene_id = p_scene_id
	if is_inside_tree():
		# Player 的 _ready 期间父节点可能正在添加子节点，延迟一帧再创建掉落物
		call_deferred("_refresh")

func _ready() -> void:
	GroundItemManager.drops_changed.connect(_refresh)
	if not scene_id.is_empty():
		call_deferred("_refresh")

func _exit_tree() -> void:
	for node in _nodes.values():
		if is_instance_valid(node):
			node.queue_free()
	_nodes.clear()
	_data.clear()
	_armed.clear()

# ==================== 显示 ====================
func _refresh() -> void:
	if player == null or not is_instance_valid(player) or scene_id.is_empty():
		return

	var wanted: Dictionary = {}
	for entry in GroundItemManager.get_drops(scene_id):
		var id := int(entry["id"])
		wanted[id] = true
		_data[id] = entry
		if not _nodes.has(id) or not is_instance_valid(_nodes[id]):
			_nodes[id] = _make_drop_node(entry)
			_armed[id] = not bool(entry.get("requires_release", true))
		else:
			_update_drop_node(_nodes[id], entry)

	for id in _nodes.keys().duplicate():
		if wanted.has(id):
			continue
		var node: Node2D = _nodes[id]
		_nodes.erase(id)
		_data.erase(id)
		_armed.erase(id)
		if is_instance_valid(node):
			node.queue_free()

func _make_drop_node(entry: Dictionary) -> Node2D:
	var node := Node2D.new()
	node.name = "GroundDrop_%d" % int(entry["id"])
	node.position = entry["position"]
	_world_parent().add_child(node)

	var slot_item: Control = SLOT_ITEM_SCENE.instantiate()
	slot_item.name = "SlotItem"
	slot_item.position = Vector2(0, -12)
	slot_item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_child(slot_item)
	_update_drop_node(node, entry)
	return node

func _update_drop_node(node: Node2D, entry: Dictionary) -> void:
	var slot_item := node.get_node_or_null("SlotItem") as SlotItem
	if slot_item == null:
		return
	var slot := Slot.new()
	slot.item = entry["item"]
	slot.count = int(entry["count"])
	slot_item.slotData = slot
	slot_item.updateDisplay()

func _world_parent() -> Node:
	if player != null and is_instance_valid(player) and player.get_parent() != null:
		return player.get_parent()
	return get_parent()

# ==================== 吸附 / 拾取 ====================
func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	if not player.visible:
		for node in _nodes.values():
			if is_instance_valid(node):
				node.visible = false
		return

	var inventory = player.get("playerInventory")
	var player_position: Vector2 = player.global_position

	for id in _nodes.keys().duplicate():
		var node: Node2D = _nodes.get(id)
		var entry: Dictionary = _data.get(id)
		if node == null or not is_instance_valid(node) or entry == null:
			continue
		node.visible = true

		var base: Vector2 = entry["position"]
		if not bool(_armed.get(id, false)):
			# 玩家必须先离开释放范围，掉落物才会重新进入可拾取状态
			if player_position.distance_to(base) > RELEASE_RANGE:
				_armed[id] = true
			else:
				node.global_position = node.global_position.move_toward(base, RETURN_SPEED * delta)
				continue

		var distance := node.global_position.distance_to(player_position)
		var can_take: bool = inventory != null and inventory.canAddItem(entry["item"], int(entry["count"]))
		if distance <= PICKUP_RANGE and can_take:
			node.global_position = node.global_position.move_toward(player_position, ATTRACT_SPEED * delta)
			if node.global_position.distance_to(player_position) <= PICKUP_DISTANCE:
				if inventory.addItem(entry["item"], int(entry["count"])):
					GroundItemManager.remove_drop(id, int(entry["count"]))
			continue

		# 玩家离开拾取范围或背包已满：回到掉落点
		node.global_position = node.global_position.move_toward(base, RETURN_SPEED * delta)
