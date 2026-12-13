# dining_manager.gd
# 客栈餐饮循环数据层：
# - 餐桌注册 / 稳定 key / 临时显示 ID
# - 营业时按每张桌子的椅子数量生成食客和订单（最多 8 道菜）
# - 点单 / 上菜 / 60 秒用餐 / 脏桌 / 清理
# 实际 NPC、桌面试觉、点菜 UI 由 inside_inn.gd 负责。
extends Node

signal tables_changed
signal table_state_changed(table_key: String, state: int)
signal table_order_changed(table_key: String)
signal orders_changed
signal party_spawn_requested(table_key: String)
signal party_despawn_requested(table_key: String, immediate: bool)

enum TableState {
	FREE,
	RESERVED,
	IN_USE,
	EATING,
	DIRTY,
}

const MAX_ORDERS_PER_TABLE: int = 8
const EAT_SECONDS: float = 60.0
const SPAWN_INTERVAL: float = 2.0
const MAX_ACTIVE_PARTIES: int = 10
const DISH_DIR: String = "res://resources/dishes"
const TABLE_STEMS: Array[String] = ["甲", "乙", "丙", "丁", "戊", "己", "庚", "辛", "壬", "癸"]

var _tables: Dictionary = {}   # table_key -> info
var _dishes: Array[DishData] = []
var _spawn_cooldown: float = 0.0
var _debug_stock_seeded: bool = false

func _ready() -> void:
	_load_dishes()
	BusinessManager.business_state_changed.connect(_on_business_state_changed)
	call_deferred("refresh_tables")

func _process(delta: float) -> void:
	if not BusinessManager.is_open:
		return

	# 用餐计时属于全局时间，无论在主地图还是客栈都会推进。
	_tick_eating(delta)

	# 新客人只在实际存在客栈场景时生成；没有客栈场景时没有可生成的 NPC。
	if get_tree().get_first_node_in_group("inn_scene") == null:
		return

	_spawn_cooldown -= delta
	if _spawn_cooldown <= 0.0:
		_spawn_cooldown = SPAWN_INTERVAL
		_try_request_party()

# ==================== 菜品 ====================
func _load_dishes() -> void:
	_dishes.clear()
	var files := DirAccess.get_files_at(DISH_DIR)
	for file_name in files:
		if not file_name.ends_with(".tres"):
			continue
		var resource := load(DISH_DIR + "/" + file_name)
		if resource is DishData:
			_dishes.append(resource as DishData)
	if _dishes.is_empty():
		push_warning("DiningManager: 没有找到任何 DishData")

func get_dishes() -> Array[DishData]:
	return _dishes

func get_random_dish() -> DishData:
	if _dishes.is_empty():
		return null
	return _dishes[randi() % _dishes.size()]

# ==================== 营业状态 ====================
func _on_business_state_changed(is_open: bool) -> void:
	refresh_tables()
	if is_open:
		_spawn_cooldown = 0.8
		if not _debug_stock_seeded:
			_debug_stock_seeded = true
			_debug_seed_counter_stock()
	else:
		_stop_all_parties()

func _stop_all_parties() -> void:
	for info in _tables.values():
		var key := String(info["key"])
		var state := int(info["state"])
		var had_party := _has_valid_party(info)
		if state == TableState.DIRTY:
			_clear_party(info)
			continue
		if state == TableState.IN_USE or state == TableState.EATING:
			# 停业时没吃完的菜保持普通菜贴图，不变成脏碗；桌子标记为 DIRTY。
			var served_orders: Array = []
			for order in info.get("orders", []):
				if bool(order.get("served", false)):
					served_orders.append(order)
			info["orders"] = served_orders
			info["dirty_bowls"] = false
			info["eating_left"] = 0.0
			_clear_party(info)
			_set_state(info, TableState.DIRTY)
			table_order_changed.emit(key)
		else:
			_clear_party(info)
			info["orders"] = []
			info["eating_left"] = 0.0
			info["dirty_bowls"] = false
			_set_state(info, TableState.FREE)
		if had_party:
			# 不原地消失：让食客沿路径走回生成点再 despawn。
			party_despawn_requested.emit(key, false)
	tables_changed.emit()
	orders_changed.emit()

func _has_valid_party(info: Dictionary) -> bool:
	for actor in info.get("party", []):
		if is_instance_valid(actor):
			return true
	return false

# 一张桌子的客人数量 = 已放的椅子数量（最多 8 个订单）
func get_party_size(info: Dictionary) -> int:
	var chairs: Array = info.get("chairs", [])
	return mini(chairs.size(), MAX_ORDERS_PER_TABLE)

func get_table_capacity(data: PlaceableData) -> int:
	if data == null:
		return 2
	return maxi(2, data.tableCapacity)

# 重新进入客栈场景时清理旧场景里已经释放的 NPC 引用。
# DIRTY 桌面保留，其余回到 FREE。
func reset_runtime_parties() -> void:
	for info in _tables.values():
		_clear_party(info)
		info["orders"] = []
		info["eating_left"] = 0.0
		if int(info["state"]) != TableState.DIRTY:
			_set_state(info, TableState.FREE)
	tables_changed.emit()
	orders_changed.emit()

# 第一次营业时给柜台补一点菜，方便直接验证整条循环。
# 正常玩法下这些菜应由玩家从灶台做好后放进柜台。
func _debug_seed_counter_stock() -> void:
	var inventory := InnManager.get_counter_inventory()
	if inventory == null or _dishes.is_empty():
		return
	var has_any := false
	for slot in inventory.slots:
		if slot != null and not slot.isEmpty():
			has_any = true
			break
	if has_any:
		return
	for i in range(8):
		inventory.addItem(_dishes[i % _dishes.size()], 1, inventory.slots.size())
	print("DiningManager: 已向柜台补充 %d 道菜（调试用）" % 8)

# ==================== 注册 / 临时ID ====================
func refresh_tables() -> void:
	InnManager.ensure_loaded()
	var old_tables := _tables
	var candidates: Array[Vector2i] = []

	for anchor in InnManager.objects.keys():
		var data := InnManager.get_placeable(int(InnManager.objects[anchor]))
		if not InnManager.is_table(data):
			continue
		var chairs: Array = InnManager.table_chairs.get(anchor, [])
		var capacity := maxi(2, data.tableCapacity)
		if chairs.size() < 2 or chairs.size() > capacity:
			continue
		if not _table_in_operating_zone(anchor, data, chairs):
			continue
		candidates.append(anchor)

	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if a.x == b.x:
			return a.y < b.y
		return a.x < b.x
	)
	if candidates.size() > InnManager.MAX_TABLES:
		candidates.resize(InnManager.MAX_TABLES)

	var new_tables: Dictionary = {}
	for i in range(candidates.size()):
		var anchor := candidates[i]
		var key := _anchor_key(anchor)
		var data := InnManager.get_placeable(int(InnManager.objects[anchor]))
		var chairs: Array = (InnManager.table_chairs.get(anchor, []) as Array).duplicate()
		var temp_id := TABLE_STEMS[i] if i < TABLE_STEMS.size() else "T%d" % (i + 1)
		var info := {
			"key": key,
			"anchor": anchor,
			"chairs": chairs,
			"data": data,
			"mirrored": InnManager.is_object_mirrored(anchor),
			"temp_id": temp_id,
			"number": i + 1,
			"state": TableState.FREE,
			"orders": [],
			"party": [],
			"party_profiles": [],
			"seated": 0,
			"eating_left": 0.0,
			"dirty_bowls": false,
		}
		if old_tables.has(key):
			var previous: Dictionary = old_tables[key]
			for field in ["state", "orders", "party", "party_profiles", "seated", "eating_left", "dirty_bowls"]:
				if previous.has(field):
					info[field] = previous[field]
		new_tables[key] = info

	# 布局变化导致桌子消失时，让对应食客离开
	for key in old_tables.keys():
		if new_tables.has(key):
			continue
		var previous: Dictionary = old_tables[key]
		if not (previous.get("party", []) as Array).is_empty():
			party_despawn_requested.emit(String(key), true)

	_tables = new_tables
	tables_changed.emit()

func _table_in_operating_zone(anchor: Vector2i, data: PlaceableData, chairs: Array) -> bool:
	for cell in data.footprint_cells_mirrored(anchor, InnManager.is_object_mirrored(anchor)):
		if InnManager.zone_at(cell) != InnManager.Zone.OPERATING:
			return false
	for chair_anchor in chairs:
		var chair_data := InnManager.get_placeable(int(InnManager.objects.get(chair_anchor, 0)))
		if chair_data == null:
			return false
		for cell in chair_data.footprint_cells_mirrored(chair_anchor, InnManager.is_object_mirrored(chair_anchor)):
			if InnManager.zone_at(cell) != InnManager.Zone.OPERATING:
				return false
	return true

# ==================== 查询 ====================
func get_tables() -> Array:
	var result: Array = []
	for key in _tables.keys():
		result.append(_tables[key])
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("number", 9999)) < int(b.get("number", 9999))
	)
	return result

func get_available_tables() -> Array:
	var result: Array = []
	for info in get_tables():
		if int(info["state"]) == TableState.FREE:
			result.append(info)
	return result

func get_table_by_key(key: String) -> Dictionary:
	return _tables.get(key, {})

func get_table_by_anchor(anchor: Vector2i) -> Dictionary:
	return _tables.get(_anchor_key(anchor), {})

func get_table_by_temp_id(temp_id: String) -> Dictionary:
	for info in _tables.values():
		if String(info["temp_id"]) == temp_id:
			return info
	return {}

func get_temp_id(anchor: Vector2i) -> String:
	var info := get_table_by_anchor(anchor)
	return String(info.get("temp_id", ""))

func get_state(anchor: Vector2i) -> int:
	var info := get_table_by_anchor(anchor)
	return int(info.get("state", TableState.FREE))

func get_table_state_by_key(key: String) -> int:
	var info := get_table_by_key(key)
	return int(info.get("state", TableState.FREE))

func get_orders(anchor: Vector2i) -> Array:
	var info := get_table_by_anchor(anchor)
	return info.get("orders", [])

func get_party(anchor: Vector2i) -> Array:
	var info := get_table_by_anchor(anchor)
	return info.get("party", [])

# 所有未上菜的订单，供顶部点菜卡展示
func get_outstanding_orders() -> Array:
	var result: Array = []
	for info in get_tables():
		var orders: Array = info.get("orders", [])
		for i in range(orders.size()):
			var order: Dictionary = orders[i]
			if bool(order.get("served", false)):
				continue
			result.append({
				"table_key": String(info["key"]),
				"temp_id": String(info["temp_id"]),
				"anchor": info["anchor"],
				"order_index": i,
				"dish": order.get("dish"),
			})
	return result

# ==================== 订单 / 用餐 ====================
func _try_request_party() -> void:
	var active_count := 0
	for info in _tables.values():
		var state := int(info["state"])
		if state != TableState.FREE and state != TableState.DIRTY:
			active_count += 1
	if active_count >= MAX_ACTIVE_PARTIES:
		return
	for info in get_tables():
		if int(info["state"]) != TableState.FREE:
			continue
		var data: PlaceableData = info.get("data")
		var chairs: Array = info.get("chairs", [])
		var capacity := get_table_capacity(data)
		if chairs.size() < 2 or chairs.size() > capacity:
			continue
		_clear_party(info)
		info["orders"] = []
		info["seated"] = 0
		info["eating_left"] = 0.0
		_set_state(info, TableState.RESERVED)
		party_spawn_requested.emit(String(info["key"]))
		return

func register_party(anchor: Vector2i, actors: Array, profiles: Array = []) -> void:
	var info := get_table_by_anchor(anchor)
	if info.is_empty():
		return
	info["party"] = actors
	info["party_profiles"] = profiles
	info["seated"] = 0
	info["orders"] = []
	_set_state(info, TableState.RESERVED)

# 重新进入客栈时恢复已经坐下/用餐的食客，不重置订单和用餐计时。
func register_restored_party(anchor: Vector2i, actors: Array) -> void:
	var info := get_table_by_anchor(anchor)
	if info.is_empty():
		return
	info["party"] = actors

func get_tables_needing_party() -> Array[String]:
	var result: Array[String] = []
	for info in _tables.values():
		var state := int(info.get("state", TableState.FREE))
		if state != TableState.IN_USE and state != TableState.EATING:
			continue
		var party: Array = info.get("party", [])
		var has_valid := false
		for actor in party:
			if is_instance_valid(actor):
				has_valid = true
				break
		if not has_valid:
			result.append(String(info["key"]))
	return result

# 离开客栈场景时保留餐桌状态、订单、用餐计时和食客外观，
# 只断开已经释放的场景 NPC 引用。用餐计时仍按全局时间继续。
func detach_scene() -> void:
	for info in _tables.values():
		var state := int(info["state"])
		if state == TableState.RESERVED and (info.get("orders", []) as Array).is_empty():
			_clear_party(info)
			info["orders"] = []
			info["eating_left"] = 0.0
			info["state"] = TableState.FREE
		else:
			info["party"] = []

func abort_spawn(anchor: Vector2i) -> void:
	var info := get_table_by_anchor(anchor)
	if info.is_empty():
		return
	_clear_party(info)
	info["orders"] = []
	info["seated"] = 0
	_set_state(info, TableState.FREE)

func diner_seated(anchor: Vector2i) -> void:
	var info := get_table_by_anchor(anchor)
	if info.is_empty():
		return
	if int(info["state"]) == TableState.DIRTY or int(info["state"]) == TableState.FREE:
		return
	info["seated"] = int(info.get("seated", 0)) + 1
	if (info.get("orders", []) as Array).is_empty() and int(info["seated"]) >= get_party_size(info):
		_generate_orders(info)
		_set_state(info, TableState.IN_USE)
		table_order_changed.emit(String(info["key"]))
		orders_changed.emit()

func _generate_orders(info: Dictionary) -> void:
	var orders: Array = []
	var chairs: Array = info.get("chairs", [])
	var count := get_party_size(info)
	for i in range(count):
		var dish := get_random_dish()
		if dish == null:
			continue
		orders.append({
			"index": i,
			"chair": chairs[i] if i < chairs.size() else Vector2i.ZERO,
			"dish": dish,
			"served": false,
		})
	info["orders"] = orders

# 返回本次实际上菜的结果：[{order_index, dish}]
func serve_dishes(anchor: Vector2i, dishes: Array) -> Array:
	var info := get_table_by_anchor(anchor)
	var results: Array = []
	if info.is_empty():
		return results
	if int(info["state"]) != TableState.IN_USE:
		return results
	var orders: Array = info.get("orders", [])
	for dish in dishes:
		if dish == null:
			continue
		for i in range(orders.size()):
			var order: Dictionary = orders[i]
			if bool(order.get("served", false)):
				continue
			var order_dish: DishData = order.get("dish")
			if order_dish == null or order_dish.itemId != dish.itemId:
				continue
			order["served"] = true
			results.append({"order_index": i, "dish": dish})
			break

	if results.is_empty():
		return results

	var all_served := true
	for order in orders:
		if not bool(order.get("served", false)):
			all_served = false
			break
	if all_served:
		info["eating_left"] = EAT_SECONDS
		_set_state(info, TableState.EATING)
	table_order_changed.emit(String(info["key"]))
	orders_changed.emit()
	return results

func _tick_eating(delta: float) -> void:
	for info in _tables.values():
		if int(info["state"]) != TableState.EATING:
			continue
		var left := float(info.get("eating_left", 0.0)) - delta
		info["eating_left"] = left
		if left <= 0.0:
			_finish_eating(info)

func _finish_eating(info: Dictionary) -> void:
	info["eating_left"] = 0.0
	info["dirty_bowls"] = true
	_set_state(info, TableState.DIRTY)
	table_order_changed.emit(String(info["key"]))
	orders_changed.emit()
	party_despawn_requested.emit(String(info["key"]), false)

func clean_table(anchor: Vector2i) -> bool:
	var info := get_table_by_anchor(anchor)
	if info.is_empty():
		return false
	if int(info["state"]) != TableState.DIRTY:
		return false
	info["orders"] = []
	_clear_party(info)
	info["seated"] = 0
	info["eating_left"] = 0.0
	info["dirty_bowls"] = false
	_set_state(info, TableState.FREE)
	table_order_changed.emit(String(info["key"]))
	orders_changed.emit()
	return true

func remove_party_member(anchor: Vector2i, actor: Node) -> void:
	var info := get_table_by_anchor(anchor)
	if info.is_empty():
		return
	var party: Array = info.get("party", [])
	party.erase(actor)
	info["party"] = party

func request_leave(anchor: Vector2i, immediate: bool) -> void:
	var info := get_table_by_anchor(anchor)
	if info.is_empty():
		return
	party_despawn_requested.emit(String(info["key"]), immediate)

func _clear_party(info: Dictionary) -> void:
	info["party"] = []
	info["party_profiles"] = []
	info["seated"] = 0

func _set_state(info: Dictionary, state: int) -> void:
	if int(info.get("state", -1)) == state:
		return
	info["state"] = state
	table_state_changed.emit(String(info["key"]), state)

# ==================== 状态 ====================
func set_table_state(anchor: Vector2i, state: int) -> void:
	var info := get_table_by_anchor(anchor)
	if info.is_empty():
		return
	_set_state(info, state)

func mark_dirty(anchor: Vector2i) -> void:
	set_table_state(anchor, TableState.DIRTY)

func mark_clean(anchor: Vector2i) -> void:
	set_table_state(anchor, TableState.FREE)

func is_table_dirty(anchor: Vector2i) -> bool:
	return get_state(anchor) == TableState.DIRTY

func is_table_available(anchor: Vector2i) -> bool:
	return get_state(anchor) == TableState.FREE

# 判断点击/移动的对象是否属于脏桌（桌子或椅子）
func is_dirty_object_at(cell: Vector2i) -> bool:
	var table_anchor := table_anchor_for_object_cell(cell)
	if table_anchor.x < 0:
		return false
	return is_table_dirty(table_anchor)

func table_anchor_for_object_cell(cell: Vector2i) -> Vector2i:
	var object_anchor := InnManager.object_anchor_at(cell)
	if object_anchor.x < 0:
		return Vector2i(-1, -1)
	var data := InnManager.get_placeable(int(InnManager.objects.get(object_anchor, 0)))
	if InnManager.is_table(data):
		return object_anchor
	if InnManager.is_chair(data):
		var table_anchor: Vector2i = InnManager.chair_tables.get(object_anchor, Vector2i(-1, -1))
		return table_anchor
	return Vector2i(-1, -1)

# ==================== 柜台取菜 ====================
func counter_has_dish(dish: DishData) -> bool:
	var inventory := InnManager.get_counter_inventory()
	if inventory == null or dish == null:
		return false
	for slot in inventory.slots:
		if slot != null and not slot.isEmpty() and slot.item != null and slot.item.itemId == dish.itemId:
			return slot.count > 0
	return false

func take_dish_from_counter(dish: DishData) -> bool:
	var inventory := InnManager.get_counter_inventory()
	if inventory == null or dish == null:
		return false
	for i in range(inventory.slots.size()):
		var slot := inventory.slots[i]
		if slot != null and not slot.isEmpty() and slot.item != null and slot.item.itemId == dish.itemId:
			inventory.removeItemAt(i, 1)
			return true
	return false

func _anchor_key(anchor: Vector2i) -> String:
	return "%d,%d" % [anchor.x, anchor.y]
