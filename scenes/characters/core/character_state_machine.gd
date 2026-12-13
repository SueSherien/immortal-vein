# character_state_machine.gd
# 角色状态机：由外层（Player / NPC）每帧 tick，节点本身不自动 process。
class_name CharacterStateMachine
extends Node

signal state_changed(previous: StringName, current: StringName)

var context: CharacterContext = null
var current_state: CharacterState = null
var current_state_id: StringName = &""
var states: Dictionary = {}

# ActionState 使用的临时请求
var action_animation: StringName = &""
var action_duration: float = 0.0
var action_callback: Callable = Callable()

func setup(p_context: CharacterContext) -> void:
	context = p_context
	states.clear()
	for child in get_children():
		if child is CharacterState:
			var state := child as CharacterState
			state.setup(self, context)
			states[StringName(String(child.name).to_lower())] = state
	change_state(&"idle")

func tick(delta: float) -> void:
	if current_state != null:
		current_state.physics_update(delta)

func change_state(state_id: StringName) -> void:
	if not states.has(state_id):
		push_warning("CharacterStateMachine: 未找到状态 %s" % state_id)
		return
	if current_state_id == state_id and current_state != null:
		return
	var previous := current_state_id
	if current_state != null:
		current_state.exit()
	current_state = states[state_id]
	current_state_id = state_id
	current_state.enter()
	state_changed.emit(previous, current_state_id)

func play_action(animation: StringName, duration: float, callback: Callable = Callable()) -> void:
	# 没有动画也没有持续时间时不进入 Action，直接执行回调
	if animation.is_empty() and duration <= 0.0:
		if callback.is_valid():
			callback.call()
		return
	action_animation = animation
	action_duration = maxf(duration, 0.01)
	action_callback = callback
	change_state(&"action")

func is_action_active() -> bool:
	return current_state_id == &"action"

func get_state_id() -> StringName:
	return current_state_id
