# character_context.gd
# 状态机/运动/表现共享的上下文。Player 和未来 NPC 都使用同一套。
class_name CharacterContext
extends RefCounted

var actor: Node = null
var body: CharacterBody2D = null
var motor: CharacterMotor = null
var visual: CharacterVisual = null
