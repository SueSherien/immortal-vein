# character_motor.gd
# 角色移动组件：只负责速度、朝向和 move_and_slide。
# 状态机通过 set_move_intent() 驱动，不直接读输入。
class_name CharacterMotor
extends Node

const DIRECTION_SUFFIXES: Array[String] = ["e", "se", "s", "sw", "w", "nw", "n", "ne"]

@export var speed: float = 150.0

var move_intent: Vector2 = Vector2.ZERO
var _body: CharacterBody2D = null
var _facing_suffix: StringName = &"s"

func setup(body: CharacterBody2D) -> void:
	_body = body

func set_move_intent(direction: Vector2) -> void:
	move_intent = direction
	if direction.length_squared() > 0.0001:
		_facing_suffix = _direction_to_suffix(direction.normalized())

func clear_intent() -> void:
	move_intent = Vector2.ZERO

func stop() -> void:
	clear_intent()
	halt()

# 只停止当前速度，保留移动意图；动作结束后仍可继续按住方向移动
func halt() -> void:
	if _body != null:
		_body.velocity = Vector2.ZERO

func has_move_intent() -> bool:
	return move_intent.length_squared() > 0.0001

func tick(_delta: float) -> void:
	if _body == null:
		return
	if not has_move_intent():
		_body.velocity = Vector2.ZERO
		return
	_body.velocity = move_intent.normalized() * speed
	_body.move_and_slide()

func get_facing_suffix() -> StringName:
	return _facing_suffix

func set_facing_suffix(suffix: StringName) -> void:
	if DIRECTION_SUFFIXES.has(String(suffix)):
		_facing_suffix = suffix

func _direction_to_suffix(direction: Vector2) -> StringName:
	var angle := rad_to_deg(direction.angle())
	var index := int(round(angle / 45.0))
	index = posmod(index, 8)
	return StringName(DIRECTION_SUFFIXES[index])
