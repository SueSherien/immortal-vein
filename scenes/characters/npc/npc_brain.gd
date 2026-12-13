# npc_brain.gd
# NPC 大脑基类。Brain 只产出 move_intent / 生命周期请求，
# 角色运动、动画仍由 CharacterMotor / CharacterStateMachine 负责。
class_name NpcBrain
extends Node

var actor: CharacterBody2D = null
var profile: NpcProfile = null
var host: Node2D = null
var move_intent: Vector2 = Vector2.ZERO
var wants_despawn: bool = false

func setup(p_actor: CharacterBody2D, p_profile: NpcProfile = null, p_host: Node2D = null) -> void:
	actor = p_actor
	profile = p_profile
	host = p_host

func tick(_delta: float) -> void:
	move_intent = Vector2.ZERO
