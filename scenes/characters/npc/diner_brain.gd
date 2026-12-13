# diner_brain.gd
# 临时食客：入口 → 椅子 → 坐下 → 点餐 → 等菜 → 用餐 → 离开。
# 路径和世界坐标由客栈场景（host）提供；这里只产出移动意图与阶段切换。
class_name DinerBrain
extends NpcBrain

enum Phase {
	WALK_TO_SEAT,
	SEATED,
	LEAVING,
	DONE,
}

const ARRIVE_DISTANCE: float = 5.0
const SEAT_TIMEOUT: float = 14.0
const STUCK_REPATH_TIME: float = 2.0

var table_key: String = ""
var seat_index: int = -1
var chair_anchor: Vector2i = Vector2i.ZERO
var seat_position: Vector2 = Vector2.ZERO
var sit_facing: StringName = &"s"
var approach_cell: Vector2i = Vector2i.ZERO

var _phase: Phase = Phase.WALK_TO_SEAT
var _path_points: Array[Vector2] = []
var _path_index: int = 0
var _goal_cell: Vector2i = Vector2i.ZERO
var _goal_position: Vector2 = Vector2.ZERO
var _stuck_time: float = 0.0
var _walk_time: float = 0.0
var _leave_immediate: bool = false
var _reported_seated: bool = false
var _assigned: bool = false

func assign_dining(
		p_table_key: String,
		p_seat_index: int,
		p_chair_anchor: Vector2i,
		p_seat_position: Vector2,
		p_sit_facing: StringName,
		p_approach_cell: Vector2i,
		p_restore_seated: bool = false
) -> void:
	table_key = p_table_key
	seat_index = p_seat_index
	chair_anchor = p_chair_anchor
	seat_position = p_seat_position
	sit_facing = p_sit_facing
	approach_cell = p_approach_cell
	_assigned = true
	if p_restore_seated and actor != null:
		_phase = Phase.SEATED
		_reported_seated = true
		actor.global_position = seat_position
		actor.motor.set_facing_suffix(sit_facing)
		actor.motor.halt()
		if actor.state_machine != null:
			actor.state_machine.change_state(&"sit")
		return
	_phase = Phase.WALK_TO_SEAT
	_goal_cell = p_approach_cell
	_goal_position = _cell_center(p_approach_cell)
	_build_path(_goal_cell)

func tick(delta: float) -> void:
	move_intent = Vector2.ZERO
	match _phase:
		Phase.WALK_TO_SEAT:
			_walk_time += delta
			_follow_path(delta)
			if _path_finished() or _walk_time >= SEAT_TIMEOUT:
				_sit_down()
		Phase.SEATED:
			_update_seated()
		Phase.LEAVING:
			_follow_path(delta)
			if _path_finished():
				_finish_leave()
		Phase.DONE:
			pass

func request_leave(immediate: bool) -> void:
	if _phase == Phase.DONE or _phase == Phase.LEAVING:
		if immediate:
			_phase = Phase.DONE
			wants_despawn = true
		return
	if immediate:
		_phase = Phase.DONE
		move_intent = Vector2.ZERO
		wants_despawn = true
		return
	_leave_immediate = false
	_begin_leaving()

func get_dining_table_key() -> String:
	return table_key

func debug_state() -> Dictionary:
	return {
		"phase": int(_phase),
		"path_size": _path_points.size(),
		"path_index": _path_index,
		"goal_cell": _goal_cell,
		"walk_time": _walk_time,
		"assigned": _assigned,
		"pos": actor.global_position if actor != null else Vector2.ZERO,
	}

# ==================== 行走 ====================
func _begin_leaving() -> void:
	_phase = Phase.LEAVING
	if actor != null:
		if actor.state_machine != null:
			actor.state_machine.change_state(&"idle")
		if actor.motor != null:
			actor.motor.halt()
		# 从椅子上直接落到外侧过道，避免被椅子碰撞卡住
		if _reported_seated:
			var approach_position := _cell_center(approach_cell)
			if approach_position != Vector2.ZERO:
				actor.global_position = approach_position
	var spawn_cell := _spawn_cell()
	_goal_cell = spawn_cell
	_goal_position = _cell_center(spawn_cell)
	_build_path(_goal_cell)
	_walk_time = 0.0

func _sit_down() -> void:
	if _phase == Phase.DONE:
		return
	_phase = Phase.SEATED
	_walk_time = 0.0
	move_intent = Vector2.ZERO
	if actor == null:
		return
	actor.global_position = seat_position
	actor.motor.set_facing_suffix(sit_facing)
	actor.motor.halt()
	if actor.state_machine != null:
		actor.state_machine.change_state(&"sit")
	if not _reported_seated:
		_reported_seated = true
		var info := DiningManager.get_table_by_key(table_key)
		if not info.is_empty():
			DiningManager.diner_seated(info["anchor"])

func _update_seated() -> void:
	move_intent = Vector2.ZERO
	var info := DiningManager.get_table_by_key(table_key)
	if info.is_empty():
		_begin_leaving()
		return
	var state := int(info.get("state", DiningManager.TableState.FREE))
	if state == DiningManager.TableState.DIRTY or state == DiningManager.TableState.FREE:
		_begin_leaving()

func _finish_leave() -> void:
	_phase = Phase.DONE
	move_intent = Vector2.ZERO
	wants_despawn = true

func _follow_path(delta: float) -> void:
	if _path_points.is_empty():
		_move_toward(_goal_position, delta)
		return

	var index := clampi(_path_index, 0, _path_points.size() - 1)
	var target := _path_points[index]
	var offset := target - actor.global_position
	var arrive := ARRIVE_DISTANCE
	if actor != null:
		arrive = maxf(arrive, actor.velocity.length() * delta + 2.0)
	if offset.length() <= arrive:
		_path_index += 1
		if _path_index >= _path_points.size():
			_move_toward(_goal_position, delta)
			return
		target = _path_points[_path_index]
		offset = target - actor.global_position
	move_intent = offset.normalized() if offset.length() > 0.001 else Vector2.ZERO

	if move_intent != Vector2.ZERO and actor.velocity.length() < 2.0:
		_stuck_time += delta
		if _stuck_time >= STUCK_REPATH_TIME:
			_stuck_time = 0.0
			_build_path(_goal_cell)
	else:
		_stuck_time = 0.0

func _move_toward(target: Vector2, _delta: float) -> void:
	var offset := target - actor.global_position
	if offset.length() <= ARRIVE_DISTANCE:
		move_intent = Vector2.ZERO
		_path_index = _path_points.size()
		return
	move_intent = offset.normalized()

func _path_finished() -> bool:
	return _path_index >= _path_points.size() and actor.global_position.distance_to(_goal_position) <= ARRIVE_DISTANCE

func _build_path(target_cell: Vector2i) -> void:
	_path_points.clear()
	_path_index = 0
	_stuck_time = 0.0
	if actor == null:
		return
	if host != null and host.has_method("find_diner_path"):
		var cells: Array = host.find_diner_path(actor.global_position, target_cell)
		for cell in cells:
			_path_points.append(_cell_center(cell))
	if _path_points.is_empty():
		_goal_position = _cell_center(target_cell)
		_path_points.append(_goal_position)

func _cell_center(cell: Vector2i) -> Vector2:
	if host != null and host.has_method("cell_center"):
		return host.cell_center(cell) as Vector2
	return Vector2.ZERO

func _spawn_cell() -> Vector2i:
	if host != null and host.has_method("get_diner_spawn_cell"):
		return host.get_diner_spawn_cell() as Vector2i
	return approach_cell
