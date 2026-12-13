# idle_state.gd
class_name IdleState
extends CharacterState

func enter() -> void:
	context.motor.halt()
	if context.visual != null:
		context.visual.set_direction(context.motor.get_facing_suffix())
		context.visual.set_moving(false)

func physics_update(_delta: float) -> void:
	if context.motor.has_move_intent():
		machine.change_state(&"move")
