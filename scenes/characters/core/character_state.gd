# character_state.gd
# 角色状态基类。状态节点不自行 process，由 CharacterStateMachine.tick() 驱动。
class_name CharacterState
extends Node

var machine: CharacterStateMachine = null
var context: CharacterContext = null

func setup(p_machine: CharacterStateMachine, p_context: CharacterContext) -> void:
	machine = p_machine
	context = p_context

func enter() -> void:
	pass

func exit() -> void:
	pass

func physics_update(_delta: float) -> void:
	pass
