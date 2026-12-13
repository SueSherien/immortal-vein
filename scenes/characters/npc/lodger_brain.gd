# lodger_brain.gd
# 临时住客：占位为停留更长一段时间后离开，后续接入入住/住宿流程。
class_name LodgerBrain
extends NpcBrain

@export var stay_seconds: float = 180.0

var _timer: float = 0.0

func setup(p_actor: CharacterBody2D, p_profile: NpcProfile = null, p_host: Node2D = null) -> void:
	super.setup(p_actor, p_profile, p_host)
	_timer = stay_seconds

func tick(delta: float) -> void:
	move_intent = Vector2.ZERO
	_timer -= delta
	if _timer <= 0.0:
		wants_despawn = true
