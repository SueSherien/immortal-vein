# sitting_occlusion_test.gd
# 坐姿遮挡测试：一张桌子 + 四把椅子 + 四个角色。
# 注意：这是旧的独立测试场景；客栈实际使用 inside_inn 的排序单元 + 组合内部 z 分层。
extends Node2D

const TABLE_SCENE: PackedScene = preload("res://scenes/objects/equipment/operating/table.tscn")
const CHAIR_SCENE: PackedScene = preload("res://scenes/objects/equipment/operating/chair.tscn")
const CHARACTER_SCENE: PackedScene = preload("res://scenes/characters/BaseCharacter/BaseCharacter.tscn")
const DEFAULT_APPEARANCE: CharacterAppearance = preload("res://resources/characters/appearances/player_default.tres")
const THEME: Theme = preload("res://themes/game_ui_theme.tres")
const FONT: FontFile = preload("res://assets/ui/fonts/ChangBanDianSong-16.ttf")

var _characters: Array[BaseCharacter] = []
var _mode_label: Label = null
var _mode: int = 0

func _ready() -> void:
	_build_test()
	_build_ui()
	_apply_mode(0)

func _build_test() -> void:
	var table = TABLE_SCENE.instantiate()
	table.position = Vector2.ZERO
	add_child(table)

	# 四个座位：北/南/西/东；facing 为坐姿朝向（4 个斜向）
	# nw / ne 为背对镜头，会拆分 hips/legs；sw / se 为正面，使用整体 bottom。
	var seats: Array = [
		{"chair": Vector2(0, -40), "pos": Vector2(0, -40), "facing": &"sw"},
		{"chair": Vector2(0, 40), "pos": Vector2(0, 40), "facing": &"nw"},
		{"chair": Vector2(-40, 0), "pos": Vector2(-40, 0), "facing": &"se"},
		{"chair": Vector2(40, 0), "pos": Vector2(40, 0), "facing": &"ne"},
	]

	for seat in seats:
		var chair = CHAIR_SCENE.instantiate()
		chair.position = seat["chair"]
		add_child(chair)

		var character = CHARACTER_SCENE.instantiate() as BaseCharacter
		character.position = seat["pos"]
		add_child(character)
		character.apply_appearance(DEFAULT_APPEARANCE)
		character.visual.set_direction(seat["facing"])
		character.visual.set_sitting(true, seat["facing"])
		_characters.append(character)

	var camera := Camera2D.new()
	camera.position = Vector2(0, -20)
	camera.zoom = Vector2(2.4, 2.4)
	add_child(camera)
	camera.make_current()

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)

	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	var panel := PanelContainer.new()
	panel.theme = THEME
	panel.theme_type_variation = &"PaperPanel"
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = Vector2(16, 16)
	root.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "坐姿遮挡测试"
	title.add_theme_font_override("font", FONT)
	title.add_theme_font_size_override("font_size", 15)
	vbox.add_child(title)

	var ysort_button := _make_button("Y-Sort")
	ysort_button.pressed.connect(_apply_mode.bind(0))
	vbox.add_child(ysort_button)

	var front_button := _make_button("角色在前")
	front_button.pressed.connect(_apply_mode.bind(1))
	vbox.add_child(front_button)

	var behind_button := _make_button("角色在后")
	behind_button.pressed.connect(_apply_mode.bind(2))
	vbox.add_child(behind_button)

	_mode_label = Label.new()
	_mode_label.add_theme_font_override("font", FONT)
	_mode_label.add_theme_font_size_override("font_size", 12)
	vbox.add_child(_mode_label)

	var hint := Label.new()
	hint.text = "用于观察桌子/椅子与角色的前后关系"
	hint.add_theme_font_override("font", FONT)
	hint.add_theme_font_size_override("font_size", 11)
	vbox.add_child(hint)

	panel.reset_size()

func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(150, 30)
	button.theme_type_variation = &"UsualButton"
	button.add_theme_font_override("font", FONT)
	button.add_theme_font_size_override("font_size", 13)
	return button

func _apply_mode(mode: int) -> void:
	_mode = mode
	for character in _characters:
		if not is_instance_valid(character):
			continue
		match mode:
			0:
				character.z_index = 0
			1:
				character.z_index = 100
			2:
				character.z_index = -100
	if _mode_label != null:
		match mode:
			0:
				_mode_label.text = "模式：Y-Sort"
			1:
				_mode_label.text = "模式：角色在前"
			2:
				_mode_label.text = "模式：角色在后"
