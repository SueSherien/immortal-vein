# base_character.gd
# 所有角色共用的基础场景：
# - CollisionShape2D
# - VisualRoot（CharacterAnimator + 各部件 AnimatedSprite2D）
# - CharacterMotor / CharacterStateMachine
# Player / NpcActor 各自使用独立场景；BaseCharacter 供测试和组合场景复用。
class_name BaseCharacter
extends CharacterBody2D

signal action_finished(animation_name: StringName)

@export var appearance: CharacterAppearance

@onready var visual: CharacterAnimator = $VisualRoot
@onready var motor: CharacterMotor = $CharacterMotor
@onready var state_machine: CharacterStateMachine = $CharacterStateMachine

func _ready() -> void:
	if appearance != null and visual != null:
		visual.apply_appearance(appearance)

	motor.setup(self)

	var context := CharacterContext.new()
	context.actor = self
	context.body = self
	context.motor = motor
	context.visual = visual
	state_machine.setup(context)

	if visual != null:
		visual.action_finished.connect(_on_visual_action_finished)

func _on_visual_action_finished(animation_name: StringName) -> void:
	action_finished.emit(animation_name)

# ==================== 对外表现接口 ====================
func apply_appearance(value: CharacterAppearance) -> void:
	appearance = value
	if visual != null:
		visual.apply_appearance(value)

func get_character_appearance() -> CharacterAppearance:
	return appearance

func set_character_appearance(value: CharacterAppearance) -> void:
	apply_appearance(value)

func set_direction(direction: StringName) -> void:
	if visual != null:
		visual.set_direction(direction)

func set_moving(moving: bool) -> void:
	if visual != null:
		visual.set_moving(moving)

func set_holding(holding: bool) -> void:
	if visual != null:
		visual.set_holding(holding)

func set_sitting(sitting: bool, facing: StringName = &"") -> void:
	if visual != null:
		visual.set_sitting(sitting, facing)

func set_eating(eating: bool) -> void:
	if visual != null:
		visual.set_eating(eating)

func is_eating() -> bool:
	return visual.is_eating() if visual != null else false

func play_action(animation_name: StringName) -> bool:
	return visual.play_action(animation_name) if visual != null else false

func is_sitting() -> bool:
	return visual.is_sitting() if visual != null else false

func is_moving() -> bool:
	return visual.is_moving() if visual != null else false
