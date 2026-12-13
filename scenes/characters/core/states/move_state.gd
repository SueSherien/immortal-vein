# move_state.gd
class_name MoveState
extends CharacterState

func enter() -> void:
	if context.visual != null:
		context.visual.set_direction(context.motor.get_facing_suffix())
		context.visual.set_moving(true)

func physics_update(delta: float) -> void:
	if not context.motor.has_move_intent():
		machine.change_state(&"idle")
		return
	context.motor.tick(delta)
	if context.visual != null:
		context.visual.set_direction(context.motor.get_facing_suffix())
