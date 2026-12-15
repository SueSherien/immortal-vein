# sit_state.gd
# 坐姿状态：suit 提供 sit_idle / sit_eat / sit_lower；
# 其余部件回退同方向 idle，坐姿位置由 BaseCharacter/VisualRoot.tscn 的 SitRig/<方向> 控制。
class_name SitState
extends CharacterState

func enter() -> void:
	context.motor.halt()
	if context.visual != null:
		context.visual.set_direction(context.motor.get_facing_suffix())
		context.visual.set_moving(false)
		context.visual.set_sitting(true)

func exit() -> void:
	if context.visual != null:
		context.visual.set_sitting(false)
