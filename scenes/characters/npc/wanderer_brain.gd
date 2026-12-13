# wanderer_brain.gd
# 随机路人：在出生点附近随机闲逛。
class_name WandererBrain
extends NpcBrain

@export var wander_radius: float = 64.0
@export var min_wait: float = 0.8
@export var max_wait: float = 2.4
@export var move_chance: float = 0.65

var _home: Vector2 = Vector2.ZERO
var _direction: Vector2 = Vector2.ZERO
var _timer: float = 0.0
var _moving: bool = false
var _rng := RandomNumberGenerator.new()

func setup(p_actor: CharacterBody2D, p_profile: NpcProfile = null, p_host: Node2D = null) -> void:
	super.setup(p_actor, p_profile, p_host)
	_home = p_actor.global_position
	_rng.randomize()
	_pick_next()

func tick(delta: float) -> void:
	if actor == null:
		move_intent = Vector2.ZERO
		return

	_timer -= delta
	if _timer <= 0.0:
		_pick_next()

	if not _moving:
		move_intent = Vector2.ZERO
		return

	var to_home := _home - actor.global_position
	if to_home.length() > wander_radius:
		_direction = to_home.normalized()
	move_intent = _direction

func _pick_next() -> void:
	_timer = _rng.randf_range(min_wait, max_wait)
	_moving = _rng.randf() < move_chance
	if _moving:
		var angle := _rng.randf_range(0.0, TAU)
		_direction = Vector2(cos(angle), sin(angle))
