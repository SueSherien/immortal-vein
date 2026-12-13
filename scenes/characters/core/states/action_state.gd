# action_state.gd
# 工具/动作状态：锁定移动，播放动作动画，结束后回到 idle/move。
class_name ActionState
extends CharacterState

var _elapsed: float = 0.0
var _duration: float = 0.0
var _animation: StringName = &""
var _callback: Callable = Callable()

func enter() -> void:
	_elapsed = 0.0
	_duration = maxf(0.01, machine.action_duration)
	_animation = machine.action_animation
	_callback = machine.action_callback
	machine.action_callback = Callable()
	context.motor.halt()
	if context.visual != null:
		context.visual.set_direction(context.motor.get_facing_suffix())
		context.visual.set_moving(false)
		if not _animation.is_empty():
			context.visual.play_action(_animation)
	if _callback.is_valid():
		_callback.call()

func physics_update(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= _duration:
		if context.motor.has_move_intent():
			machine.change_state(&"move")
		else:
			machine.change_state(&"idle")
