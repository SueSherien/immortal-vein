# npc_actor.gd
# 可复用 NPC 角色根节点：外观 + 运动 + 状态机 + Brain。
class_name NpcActor
extends CharacterBody2D

signal despawn_requested(actor: NpcActor)

@export var profile: NpcProfile
@export var appearance: CharacterAppearance
@export var host_actor: Node2D
@export var visual_scale: Vector2 = Vector2.ONE

@onready var visual: CharacterAnimator = $VisualRoot
@onready var motor: CharacterMotor = $CharacterMotor
@onready var state_machine: CharacterStateMachine = $CharacterStateMachine

var brain: NpcBrain = null

func _ready() -> void:
	var resolved_appearance := appearance
	if resolved_appearance == null and profile != null:
		resolved_appearance = profile.appearance
	if resolved_appearance != null:
		visual.apply_appearance(resolved_appearance)
	visual.scale = visual_scale

	motor.setup(self)
	var context := CharacterContext.new()
	context.actor = self
	context.body = self
	context.motor = motor
	context.visual = visual
	state_machine.setup(context)
	_create_brain()

func _physics_process(delta: float) -> void:
	if brain != null:
		brain.tick(delta)
		if brain.wants_despawn:
			despawn_requested.emit(self)
			return
		motor.set_move_intent(brain.move_intent)
	state_machine.tick(delta)

func _create_brain() -> void:
	if brain != null:
		brain.queue_free()
		brain = null
	brain = NpcBrainFactory.create(profile)
	brain.name = "NpcBrain"
	add_child(brain)
	brain.setup(self, profile, host_actor)

func set_profile(value: NpcProfile, host: Node2D = null) -> void:
	profile = value
	host_actor = host
	if profile != null and profile.appearance != null:
		appearance = profile.appearance
	if is_inside_tree():
		if appearance != null:
			visual.apply_appearance(appearance)
			visual.scale = visual_scale
		_create_brain()

func set_appearance(value: CharacterAppearance) -> void:
	appearance = value
	if visual != null:
		visual.apply_appearance(value)
		visual.scale = visual_scale

func set_eating(eating: bool) -> void:
	if visual != null:
		visual.set_eating(eating)

func get_display_name() -> String:
	return profile.display_name if profile != null else ""

# 后续玩家互动满足条件时调用：把随行/其他持久 NPC 转为员工。
# 关系、职位、任务数据由后续 Player/NPC 关系系统补充。
func promote_to_worker() -> bool:
	if profile == null or not profile.can_become_worker:
		return false
	profile.kind = NpcProfile.Kind.WORKER
	profile.persistent = true
	profile.follows_diner = false
	profile.host_npc_id = &""
	profile.can_become_worker = false
	if is_inside_tree():
		_create_brain()
	return true
