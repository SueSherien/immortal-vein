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
signal table_eating_started(table_key: String)
# 用餐结束结算：只包含实际已上的菜，未来接钱包 / 声望使用。
signal table_settled(table_key: String, summary: Dictionary)

enum TableState {
	FREE,
	RESERVED,
	IN_USE,
	EATING,
	DIRTY,
}

const MAX_ORDERS_PER_TABLE: int = 8
const EAT_SECONDS: float = 60.0
# 点完菜后的等待上限：超时后没上的菜取消；上过一部分则强制开始用餐。
const WAIT_SECONDS: float = 60.0
const SPAWN_INTERVAL: float = 2.0
const MAX_ACTIVE_PARTIES: int = 10
const DISH_DIR: String = "res://resources/dishes"
const TABLE_STEMS: Array[String] = ["甲", "乙", "丙", "丁", "戊", "己", "庚", "辛", "壬", "癸"]

var _tables: Dictionary = {}   # table_key -> info
var _dishes: Array[DishData] = []
var _spawn_cooldown: float = 0.0

func _ready() -> void:
	_load_dishes()
	BusinessManager.business_state_changed.connect(_on_business_state_changed)
	call_deferred("refresh_tables")

func _process(delta: float) -> void:
	if not BusinessManager.is_open:
		return

	# 用餐 / 等菜计时属于全局时间，无论在主地图还是客栈都会推进。
	_tick_waiting(delta)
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
			info["wait_left"] = 0.0
			var summary := _build_settlement(info)
			info["settlement"] = summary
			if not (summary.get("dishes", []) as Array).is_empty():
				table_settled.emit(key, summary)
			_clear_party(info)
			_set_state(info, TableState.DIRTY)
			table_order_changed.emit(key)
		else:
			_clear_party(info)
			info["orders"] = []
			info["eating_left"] = 0.0
			info["wait_left"] = 0.0
			info["dirty_bowls"] = false
			info["settlement"] = {}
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

# 把椅子展开成座位：一把大椅子可以提供 2 个座位。
# 先给每把椅子分配第 1 个座位，再分配第 2 个，避免两个人先挤在同一把大椅子上。
func get_seat_slots(info: Dictionary) -> Array:
	var chairs: Array = info.get("chairs", [])
	var max_count := 1
	for chair_anchor in chairs:
		var data := InnManager.get_placeable(int(InnManager.objects.get(chair_anchor, 0)))
		if data != null:
			max_count = maxi(max_count, data.get_seat_count())
	var slots: Array = []
	for seat_index in range(max_count):
		for chair_anchor in chairs:
			var data := InnManager.get_placeable(int(InnManager.objects.get(chair_anchor, 0)))
			var count := data.get_seat_count() if data != null else 1
			if seat_index >= count:
				continue
			slots.append({"chair": chair_anchor, "seat": seat_index})
			if slots.size() >= MAX_ORDERS_PER_TABLE:
				return slots
	return slots

# 一张桌子的客人数量 = 座位总数（大椅子算 2 个座位）。
# maxSeats 用于把人数限制在桌子实际能摆下/能显示菜品的范围内。
func get_party_size(info: Dictionary) -> int:
	var total := mini(get_seat_slots(info).size(), MAX_ORDERS_PER_TABLE)
	var data: PlaceableData = info.get("data")
	if data != null and data.maxSeats > 0:
		total = mini(total, data.maxSeats)
	return total

# 实际会入座/点菜的人数：不能超过今日菜单里的不同菜品数量（同桌不点重复菜）。
func get_order_party_size(info: Dictionary) -> int:
	var seats := get_party_size(info)
	var menu_count := MenuManager.get_today_recipes().size()
	if menu_count <= 0:
		return 0
	return mini(seats, menu_count)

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
		info["wait_left"] = 0.0
		info["settlement"] = {}
		if int(info["state"]) != TableState.DIRTY:
			_set_state(info, TableState.FREE)
	tables_changed.emit()
	orders_changed.emit()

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
		if chairs.size() < 2:
			continue
		# 旧存档可能放了超过 2 把椅子；只让前 capacity 把参与就餐，避免整张桌子失效。
		var dining_chairs: Array = chairs
		if dining_chairs.size() > capacity:
			dining_chairs = dining_chairs.slice(0, capacity)
		if not _table_in_operating_zone(anchor, data, dining_chairs):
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
		var capacity := maxi(2, data.tableCapacity)
		if chairs.size() > capacity:
			chairs = chairs.slice(0, capacity)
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

# 餐桌是否属于经营区：桌子和所有参与就餐的椅子完整占地都必须在经营区内。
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
	# 今日菜单为空时不刷食客。
	if MenuManager.get_today_recipes().is_empty():
		return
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
		info["wait_left"] = 0.0
		info["settlement"] = {}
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
	info["wait_left"] = 0.0
	info["settlement"] = {}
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
	info["wait_left"] = 0.0
	info["settlement"] = {}
	_set_state(info, TableState.FREE)

func diner_seated(anchor: Vector2i) -> void:
	var info := get_table_by_anchor(anchor)
	if info.is_empty():
		return
	if int(info["state"]) == TableState.DIRTY or int(info["state"]) == TableState.FREE:
		return
	info["seated"] = int(info.get("seated", 0)) + 1
	var order_size := get_order_party_size(info)
	if order_size <= 0:
		return
	if (info.get("orders", []) as Array).is_empty() and int(info["seated"]) >= order_size:
		_generate_orders(info)
		_set_state(info, TableState.IN_USE)
		table_order_changed.emit(String(info["key"]))
		orders_changed.emit()

func _generate_orders(info: Dictionary) -> void:
	var orders: Array = []
	var slots := get_seat_slots(info)
	var recipes := MenuManager.get_today_recipes()
	if recipes.is_empty():
		return
	var pool: Array = recipes.duplicate()
	pool.shuffle()
	var count := mini(get_order_party_size(info), pool.size())
	for i in range(count):
		var recipe: RecipeData = pool[i]
		if recipe == null or recipe.product == null:
			continue
		var dish := recipe.product as DishData
		if dish == null:
			continue
		var slot: Dictionary = slots[i] if i < slots.size() else {"chair": Vector2i.ZERO, "seat": 0}
		orders.append({
			"index": i,
			"chair": slot["chair"],
			"seat": slot["seat"],
			"dish": dish,
			"recipe": recipe,
			"price": recipe.get_unit_price(),
			"served": false,
		})
	info["orders"] = orders
	info["wait_left"] = WAIT_SECONDS if not orders.is_empty() else 0.0
	info["settlement"] = {}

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
		_start_eating(info)
	table_order_changed.emit(String(info["key"]))
	orders_changed.emit()
	return results

# 点完菜后等 60 秒。全部上齐则直接开始用餐；超时则取消未上的菜，
# 已上过一部分就强制开始用餐（只结算已上的菜）。
func _tick_waiting(delta: float) -> void:
	for info in _tables.values():
		if int(info.get("state", -1)) != TableState.IN_USE:
			continue
		var orders: Array = info.get("orders", [])
		if orders.is_empty():
			continue
		var served := 0
		for order in orders:
			if bool(order.get("served", false)):
				served += 1
		if served >= orders.size():
			_start_eating(info)
			continue
		var left := float(info.get("wait_left", WAIT_SECONDS)) - delta
		info["wait_left"] = left
		if left <= 0.0:
			_on_wait_timeout(info)

func _on_wait_timeout(info: Dictionary) -> void:
	var orders: Array = info.get("orders", [])
	var served_orders: Array = []
	for order in orders:
		if bool(order.get("served", false)):
			served_orders.append(order)
	info["wait_left"] = 0.0
	if served_orders.is_empty():
		# 一道菜都没上：客人直接离场，不产生脏桌。
		info["orders"] = []
		info["eating_left"] = 0.0
		info["dirty_bowls"] = false
		info["settlement"] = {}
		_clear_party(info)
		_set_state(info, TableState.FREE)
		party_despawn_requested.emit(String(info["key"]), false)
		table_order_changed.emit(String(info["key"]))
		orders_changed.emit()
		return
	# 只保留已上的菜，强制开始用餐。
	info["orders"] = served_orders
	_start_eating(info)

func _start_eating(info: Dictionary) -> void:
	if int(info.get("state", -1)) == TableState.EATING:
		return
	info["wait_left"] = 0.0
	info["eating_left"] = EAT_SECONDS
	_set_state(info, TableState.EATING)
	table_eating_started.emit(String(info["key"]))
	table_order_changed.emit(String(info["key"]))
	orders_changed.emit()

func get_wait_left(anchor: Vector2i) -> float:
	var info := get_table_by_anchor(anchor)
	return maxf(0.0, float(info.get("wait_left", 0.0)))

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
	info["wait_left"] = 0.0
	info["dirty_bowls"] = true
	var summary := _build_settlement(info)
	info["settlement"] = summary
	_set_state(info, TableState.DIRTY)
	table_order_changed.emit(String(info["key"]))
	orders_changed.emit()
	table_settled.emit(String(info["key"]), summary)
	party_despawn_requested.emit(String(info["key"]), false)

# 结算只统计 served = true 的订单：未上的菜不计钱也不计声望。
func _build_settlement(info: Dictionary) -> Dictionary:
	var dishes: Array = []
	var total_price := 0
	var total_reputation := 0
	for order in info.get("orders", []):
		if not bool(order.get("served", false)):
			continue
		var dish: DishData = order.get("dish")
		if dish != null:
			dishes.append(dish)
		total_price += int(order.get("price", 0))
		var recipe: RecipeData = order.get("recipe")
		if recipe != null:
			total_reputation += maxi(0, recipe.reputation)
	return {
		"table_key": String(info.get("key", "")),
		"dishes": dishes,
		"price": total_price,
		"reputation": total_reputation,
	}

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
	info["wait_left"] = 0.0
	info["dirty_bowls"] = false
	info["settlement"] = {}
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
	if table_anchor == InnManager.INVALID_CELL:
		return false
	return is_table_dirty(table_anchor)

func table_anchor_for_object_cell(cell: Vector2i) -> Vector2i:
	var object_anchor := InnManager.object_anchor_at(cell)
	if object_anchor == InnManager.INVALID_CELL:
		return InnManager.INVALID_CELL
	var data := InnManager.get_placeable(int(InnManager.objects.get(object_anchor, 0)))
	if InnManager.is_table(data):
		return object_anchor
	if InnManager.is_chair(data):
		var table_anchor: Vector2i = InnManager.chair_tables.get(object_anchor, InnManager.INVALID_CELL)
		return table_anchor
	return InnManager.INVALID_CELL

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
