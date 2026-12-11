# tool_shed.gd
# 主地图上的工具棚：玩家靠近后按空格进入客栈
class_name ToolShed
extends StaticBody2D

signal interacted

@onready var _prompt: Control = $Prompt

var _player_in_range: bool = false

func _ready() -> void:
	_prompt.visible = false

func _unhandled_input(event: InputEvent) -> void:
	if not _player_in_range:
		return
	if event.is_action_pressed("ui_accept"):
		# 防止同一次按键同时触发收获提示等其它交互
		get_viewport().set_input_as_handled()
		interacted.emit()

func _on_interact_area_body_entered(body: Node2D) -> void:
	if body is Player:
		_player_in_range = true
		_prompt.visible = true

func _on_interact_area_body_exited(body: Node2D) -> void:
	if body is Player:
		_player_in_range = false
		_prompt.visible = false
