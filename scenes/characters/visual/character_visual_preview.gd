# character_visual_preview.gd
# 四部件外观调试场景：方向、idle/walk、各部件显隐。
extends Control

const DIRECTIONS: Array[String] = ["s", "sw", "w", "nw", "n", "ne", "e", "se"]
const DIRECTION_LABELS: Array[String] = ["S", "SW", "W", "NW", "N", "NE", "E", "SE"]

@onready var character: CharacterVisual = $CharacterVisual

const PREVIEW_SCALE: float = 3.0

var _direction_index: int = 0
var _layer_enabled: Dictionary = {}
var _status_label: Label
var _walk_button: Button
var _sit_button: Button

func _ready() -> void:
	character.scale = Vector2.ONE * PREVIEW_SCALE
	for slot in [
		CharacterPartData.PartSlot.HEAD,
		CharacterPartData.PartSlot.HAIR,
		CharacterPartData.PartSlot.EYES,
		CharacterPartData.PartSlot.CLOTH,
	]:
		_layer_enabled[slot] = true
	_build_ui()
	character.set_direction(&"s")
	character.set_moving(false)
	_apply_layer_toggles()
	_update_status()

func _build_ui() -> void:
	var title := Label.new()
	title.position = Vector2(16, 12)
	title.text = "CharacterVisual Preview - 四部件外观"
	add_child(title)

	_status_label = Label.new()
	_status_label.position = Vector2(16, 38)
	add_child(_status_label)

	var dir_row := HBoxContainer.new()
	dir_row.position = Vector2(16, 430)
	add_child(dir_row)
	for i in range(DIRECTIONS.size()):
		var button := Button.new()
		button.text = DIRECTION_LABELS[i]
		button.custom_minimum_size = Vector2(52, 32)
		button.pressed.connect(_on_direction_pressed.bind(i))
		dir_row.add_child(button)

	var layer_row := HBoxContainer.new()
	layer_row.position = Vector2(16, 470)
	add_child(layer_row)
	for entry in [
		["Head", CharacterPartData.PartSlot.HEAD],
		["Hair", CharacterPartData.PartSlot.HAIR],
		["Eyes", CharacterPartData.PartSlot.EYES],
		["Cloth", CharacterPartData.PartSlot.CLOTH],
	]:
		var button := Button.new()
		button.text = entry[0]
		button.toggle_mode = true
		button.button_pressed = true
		button.custom_minimum_size = Vector2(72, 32)
		button.toggled.connect(_on_layer_toggled.bind(entry[1]))
		layer_row.add_child(button)

	_walk_button = Button.new()
	_walk_button.text = "Walk"
	_walk_button.toggle_mode = true
	_walk_button.custom_minimum_size = Vector2(72, 32)
	_walk_button.position = Vector2(330, 470)
	_walk_button.toggled.connect(_on_walk_toggled)
	add_child(_walk_button)

	_sit_button = Button.new()
	_sit_button.text = "Sit"
	_sit_button.toggle_mode = true
	_sit_button.custom_minimum_size = Vector2(72, 32)
	_sit_button.position = Vector2(420, 470)
	_sit_button.toggled.connect(_on_sit_toggled)
	add_child(_sit_button)

	var reset_button := Button.new()
	reset_button.text = "Reset"
	reset_button.custom_minimum_size = Vector2(72, 32)
	reset_button.position = Vector2(510, 470)
	reset_button.pressed.connect(_on_reset_pressed)
	add_child(reset_button)

func _on_direction_pressed(index: int) -> void:
	_direction_index = index
	character.set_direction(StringName(DIRECTIONS[index]))
	_apply_layer_toggles()
	_update_status()

func _on_layer_toggled(pressed: bool, slot: CharacterPartData.PartSlot) -> void:
	_layer_enabled[slot] = pressed
	_apply_layer_toggles()
	_update_status()

func _on_walk_toggled(pressed: bool) -> void:
	character.set_moving(pressed)
	_update_status()

func _on_sit_toggled(pressed: bool) -> void:
	character.set_sitting(pressed)
	_apply_layer_toggles()
	_update_status()

func _on_reset_pressed() -> void:
	_direction_index = 0
	character.set_direction(&"s")
	character.set_moving(false)
	character.set_sitting(false)
	_walk_button.button_pressed = false
	_sit_button.button_pressed = false
	for slot in _layer_enabled.keys():
		_layer_enabled[slot] = true
	_apply_layer_toggles()
	_update_status()

func _apply_layer_toggles() -> void:
	var direction := character.get_direction()
	for slot in _layer_enabled.keys():
		var part: CharacterPartData = character.get_part(slot)
		var sprite := character.get_layer(slot)
		if sprite == null:
			continue
		sprite.visible = bool(_layer_enabled[slot]) \
			and part != null \
			and part.supports_direction(direction)

func _update_status() -> void:
	var direction := String(character.get_direction())
	var eyes_visible := bool(_layer_enabled[CharacterPartData.PartSlot.EYES]) \
		and character.get_part(CharacterPartData.PartSlot.EYES) != null \
		and direction not in ["n", "ne", "nw"]
	_status_label.text = "direction=%s  moving=%s  sitting=%s  eyes=%s  (eyes auto-hidden on n/ne/nw)" % [
		direction.to_upper(),
		"yes" if character.is_moving() else "no",
		"yes" if character.is_sitting() else "no",
		"visible" if eyes_visible else "hidden",
	]
