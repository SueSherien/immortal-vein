# player_input_source.gd
# 玩家原始输入 -> 语义信号/移动意图。
# 不直接操作角色；Player 负责把信号转成状态机和游戏行为。
class_name PlayerInputSource
extends Node

signal bag_toggled
signal primary_pressed
signal primary_released
signal mouse_moved
signal hotbar_key(keycode: int)
signal skip_steps
signal skip_day

func get_move_intent() -> Vector2:
	return Vector2(
		int(Input.is_action_pressed("walk_right")) - int(Input.is_action_pressed("walk_left")),
		(int(Input.is_action_pressed("walk_down")) - int(Input.is_action_pressed("walk_up"))) / 2.0
	)

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_bag"):
		bag_toggled.emit()

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			primary_pressed.emit()
		else:
			primary_released.emit()
	elif event is InputEventMouseMotion:
		mouse_moved.emit()
	elif event is InputEventKey and event.pressed and not event.echo:
		hotbar_key.emit(event.keycode)
		if event.keycode == KEY_K:
			skip_steps.emit()
		elif event.keycode == KEY_L:
			skip_day.emit()
