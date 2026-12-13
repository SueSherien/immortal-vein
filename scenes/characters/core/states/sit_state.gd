# sit_state.gd
# 坐姿状态：Cloth 部件提供 sit_sw / sit_nw / sit_ne / sit_se 单帧；
# 其余部件回退同方向 idle，坐姿位置由 character_visual.tscn 的 SitRig/<方向> 控制。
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
