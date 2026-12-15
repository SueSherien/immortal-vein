# custom_appearance.gd
# 衣柜自定义外观页面：五部件切换（头/前发/后发/眼睛/服装）+ 实时预览。
# 只修改玩家外观数据，不直接修改场景/贴图资源。
class_name CustomAppearanceUi
extends Control

signal closed

const SLOT_LABELS: Dictionary = {
	CharacterPartData.PartSlot.HEAD: "头部",
	CharacterPartData.PartSlot.HAIR: "前发",
	CharacterPartData.PartSlot.BACK_HAIR: "后发",
	CharacterPartData.PartSlot.EYES: "眼睛",
	CharacterPartData.PartSlot.SUIT: "服装",
}
const SLOT_ORDER: Array[int] = [
	CharacterPartData.PartSlot.HEAD,
	CharacterPartData.PartSlot.HAIR,
	CharacterPartData.PartSlot.BACK_HAIR,
	CharacterPartData.PartSlot.EYES,
	CharacterPartData.PartSlot.SUIT,
]
const DIRECTIONS: Array[String] = ["s", "sw", "w", "nw", "n", "ne", "e", "se"]
const PREVIEW_SCALE: float = 2.2

@onready var _preview: CharacterAnimator = $Center/Panel/Margin/VBox/Main/PreviewPanel/PreviewControl/VisualRoot
@onready var _options: VBoxContainer = $Center/Panel/Margin/VBox/Main/OptionsScroll/Options
@onready var _random_button: Button = $Center/Panel/Margin/VBox/Footer/RandomButton
@onready var _turn_button: Button = $Center/Panel/Margin/VBox/Footer/TurnButton
@onready var _save_button: Button = $Center/Panel/Margin/VBox/Footer/SaveButton
@onready var _exit_button: Button = $Center/Panel/Margin/VBox/Footer/ExitButton

var _player: Player = null
var _working: CharacterAppearance = null
var _rows: Dictionary = {}
var _direction_index: int = 0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	hide()
	_rng.randomize()
	_build_option_rows()
	_random_button.pressed.connect(_on_random_pressed)
	_turn_button.pressed.connect(_on_turn_pressed)
	_save_button.pressed.connect(_on_save_pressed)
	_exit_button.pressed.connect(close)

func open(player: Player) -> void:
	_player = player
	_direction_index = 0
	var current: CharacterAppearance = null
	if _player != null:
		current = _player.get_character_appearance()
	if current == null:
		current = load("res://resources/characters/appearances/player_default.tres") as CharacterAppearance
	if current == null:
		return
	_working = current.duplicate() as CharacterAppearance
	_refresh_preview()
	_refresh_rows()
	show()

func close() -> void:
	if not visible:
		return
	hide()
	_player = null
	_working = null
	closed.emit()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()

# ==================== UI 构建 ====================
func _build_option_rows() -> void:
	for child in _options.get_children():
		child.queue_free()
	_rows.clear()
	for slot in SLOT_ORDER:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var label := Label.new()
		label.text = SLOT_LABELS.get(slot, "部件")
		label.custom_minimum_size = Vector2(52, 0)
		row.add_child(label)

		var prev_button := Button.new()
		prev_button.text = "◀"
		prev_button.custom_minimum_size = Vector2(36, 32)
		prev_button.pressed.connect(_cycle_slot.bind(slot, -1))
		row.add_child(prev_button)

		var value_label := Label.new()
		value_label.custom_minimum_size = Vector2(118, 0)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(value_label)

		var next_button := Button.new()
		next_button.text = "▶"
		next_button.custom_minimum_size = Vector2(36, 32)
		next_button.pressed.connect(_cycle_slot.bind(slot, 1))
		row.add_child(next_button)

		_options.add_child(row)
		_rows[slot] = {"value": value_label, "prev": prev_button, "next": next_button}

func _refresh_rows() -> void:
	if _working == null:
		return
	for slot in SLOT_ORDER:
		var part := _working.get_part(slot)
		var row_data: Dictionary = _rows.get(slot, {})
		var value_label: Label = row_data.get("value", null)
		if value_label == null:
			continue
		var hidden_by_set := _working.hides_slot(slot)
		if hidden_by_set:
			value_label.text = "套装隐藏"
		elif part == null:
			value_label.text = "无"
		elif not part.display_name.is_empty():
			value_label.text = part.display_name
		else:
			value_label.text = String(part.part_id)

		var parts := CharacterPartCatalog.get_parts(slot)
		var has_choices := parts.size() > 1 and not hidden_by_set
		var prev_button: Button = row_data.get("prev", null)
		var next_button: Button = row_data.get("next", null)
		if prev_button != null:
			prev_button.disabled = not has_choices
		if next_button != null:
			next_button.disabled = not has_choices

func _refresh_preview() -> void:
	if _working == null or _preview == null:
		return
	_preview.apply_appearance(_working)
	_preview.scale = Vector2.ONE * PREVIEW_SCALE
	_preview.set_direction(StringName(DIRECTIONS[_direction_index]))
	_preview.set_moving(false)

# ==================== 部件切换 ====================
func _part_index(parts: Array[CharacterPartData], current: CharacterPartData) -> int:
	if current == null:
		return 0
	for i in range(parts.size()):
		if parts[i] == current or parts[i].part_id == current.part_id:
			return i
	return 0

func _cycle_slot(slot: CharacterPartData.PartSlot, delta: int) -> void:
	if _working == null:
		return
	if _working.hides_slot(slot):
		return
	var parts := CharacterPartCatalog.get_parts(slot)
	if parts.is_empty():
		return
	var current := _working.get_part(slot)
	var index := _part_index(parts, current)
	index = posmod(index + delta, parts.size())
	_set_slot_part(slot, parts[index])
	_refresh_preview()
	_refresh_rows()

func _set_slot_part(slot: CharacterPartData.PartSlot, part: CharacterPartData) -> void:
	if _working == null or part == null:
		return
	match slot:
		CharacterPartData.PartSlot.HEAD:
			_working.head = part
		CharacterPartData.PartSlot.HAIR:
			_working.hair = part
		CharacterPartData.PartSlot.BACK_HAIR:
			_working.back_hair = part
		CharacterPartData.PartSlot.EYES:
			_working.eyes = part
		CharacterPartData.PartSlot.SUIT:
			_working.suit = part

func _on_random_pressed() -> void:
	if _working == null:
		return
	for slot in SLOT_ORDER:
		if _working.hides_slot(slot):
			continue
		var parts := CharacterPartCatalog.get_parts(slot)
		if parts.is_empty():
			continue
		_set_slot_part(slot, parts[_rng.randi_range(0, parts.size() - 1)])
	_refresh_preview()
	_refresh_rows()

func _on_turn_pressed() -> void:
	_direction_index = (_direction_index + 1) % DIRECTIONS.size()
	if _preview != null:
		_preview.set_direction(StringName(DIRECTIONS[_direction_index]))

# ==================== 保存 / 退出 ====================
func _on_save_pressed() -> void:
	if _player != null and _working != null:
		_player.apply_character_appearance(_working)
	close()
