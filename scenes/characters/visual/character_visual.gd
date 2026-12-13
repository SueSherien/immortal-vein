# character_visual.gd
# 四部件角色外观：cloth / head / hair / eyes。
# 只负责显示、方向、locomotion 动画；移动/背包/交互由外层控制。
@tool
class_name CharacterVisual
extends Node2D

signal action_finished(animation_name: StringName)

const DIRECTIONS: Array[String] = ["s", "sw", "w", "nw", "n", "ne", "e", "se"]

@export var appearance: CharacterAppearance:
	set(value):
		appearance = value
		if is_node_ready() and not _applying:
			apply_appearance(value)

@export_group("Editor Preview")
@export_enum("s", "sw", "w", "nw", "n", "ne", "e", "se") var preview_direction: String = "s":
	set(value):
		preview_direction = value
		if Engine.is_editor_hint() and is_node_ready():
			set_direction(StringName(value))
@export var preview_moving: bool = false:
	set(value):
		preview_moving = value
		if Engine.is_editor_hint() and is_node_ready():
			set_moving(value)
@export var preview_sitting: bool = false:
	set(value):
		preview_sitting = value
		if Engine.is_editor_hint() and is_node_ready():
			set_sitting(value)

@onready var shadow: Sprite2D = $Shadow
@onready var cloth: AnimatedSprite2D = $Cloth
@onready var head: AnimatedSprite2D = $Head
@onready var eyes: AnimatedSprite2D = $Eyes
@onready var hair: AnimatedSprite2D = $Hair
@onready var sit_root: Node2D = get_node_or_null("SitRig") as Node2D

var _direction: StringName = &"s"
var _moving: bool = false
var _sitting: bool = false
var _holding: bool = false
var _parts: Dictionary = {}
var _rig_positions: Dictionary = {}
var _rig_offsets: Dictionary = {}
var _applying: bool = false

func _ready() -> void:
	_capture_rig_defaults()
	for sprite in [cloth, head, eyes, hair]:
		sprite.animation_finished.connect(_on_animation_finished.bind(sprite))
	apply_appearance(appearance)
	if Engine.is_editor_hint():
		set_direction(StringName(preview_direction))
		set_moving(preview_moving)
		set_sitting(preview_sitting)

# 记录 CharacterVisual 场景中四个 Rig 节点的默认装配位置。
func _capture_rig_defaults() -> void:
	for slot in [
		CharacterPartData.PartSlot.CLOTH,
		CharacterPartData.PartSlot.HEAD,
		CharacterPartData.PartSlot.EYES,
		CharacterPartData.PartSlot.HAIR,
	]:
		var sprite := get_layer(slot)
		if sprite != null:
			_rig_positions[slot] = sprite.position
			_rig_offsets[slot] = sprite.offset

func apply_appearance(value: CharacterAppearance) -> void:
	if _applying:
		return
	_applying = true
	appearance = value
	_parts.clear()
	if appearance == null:
		for sprite in [cloth, head, eyes, hair]:
			sprite.visible = false
			sprite.sprite_frames = null
		_applying = false
		return

	scale = appearance.scale
	_apply_part(CharacterPartData.PartSlot.CLOTH, cloth)
	_apply_part(CharacterPartData.PartSlot.HEAD, head)
	_apply_part(CharacterPartData.PartSlot.EYES, eyes)
	_apply_part(CharacterPartData.PartSlot.HAIR, hair)
	set_direction(_direction)
	_refresh_locomotion()
	_applying = false

func _apply_part(slot: CharacterPartData.PartSlot, sprite: AnimatedSprite2D) -> void:
	var part: CharacterPartData = appearance.get_part(slot)
	_parts[slot] = part
	if part == null:
		sprite.visible = false
		sprite.sprite_frames = null
		return
	sprite.sprite_frames = CharacterFrameBuilder.get_frames(part)
	_apply_rig_position(slot, sprite, part)
	sprite.modulate = part.tint * appearance.tint
	sprite.z_index = part.z_index
	sprite.visible = part.supports_direction(_direction)

func _apply_rig_position(slot: CharacterPartData.PartSlot, sprite: AnimatedSprite2D, part: CharacterPartData, restore_stand: bool = false) -> void:
	if part != null and part.use_position_override:
		sprite.position = part.sprite_position
		sprite.offset = part.sprite_offset
		return
	var marker := _get_sit_marker(slot) if _sitting else null
	if marker != null:
		# 坐姿时读取 SitRig 里实时 Marker 位置，编辑器里拖动即可立即生效。
		sprite.position = marker.position
		sprite.offset = _rig_offsets.get(slot, sprite.offset)
	elif restore_stand:
		# 离开坐姿时恢复到站立 Rig 位置。
		sprite.position = _rig_positions.get(slot, sprite.position)
		sprite.offset = _rig_offsets.get(slot, sprite.offset)

func _get_sit_marker(slot: CharacterPartData.PartSlot) -> Marker2D:
	if sit_root == null:
		return null
	var direction_node := sit_root.get_node_or_null(String(_direction))
	if direction_node == null:
		return null
	return direction_node.get_node_or_null(_slot_marker_name(slot)) as Marker2D

func _slot_marker_name(slot: CharacterPartData.PartSlot) -> String:
	match slot:
		CharacterPartData.PartSlot.CLOTH:
			return "Cloth"
		CharacterPartData.PartSlot.HEAD:
			return "Head"
		CharacterPartData.PartSlot.EYES:
			return "Eyes"
		CharacterPartData.PartSlot.HAIR:
			return "Hair"
	return ""

func _apply_rig_positions() -> void:
	var restore_stand := not _sitting
	for slot in _parts.keys():
		var part: CharacterPartData = _parts[slot]
		var sprite := get_layer(slot)
		if sprite == null or part == null:
			continue
		_apply_rig_position(slot, sprite, part, restore_stand)

func set_direction(direction: StringName) -> void:
	var dir := String(direction)
	if not DIRECTIONS.has(dir):
		return
	if _sitting:
		dir = _to_sit_direction(dir)
	_direction = StringName(dir)
	if _sitting:
		_apply_rig_positions()
	_apply_direction_visibility()
	_refresh_locomotion()

# 坐姿只支持等轴测的四个斜方向 sw/nw/ne/se。
# 正方向按顺时针就近吸附：s→sw, w→nw, n→ne, e→se。
func _to_sit_direction(direction: String) -> String:
	match direction:
		"sw", "s":
			return "sw"
		"nw", "w":
			return "nw"
		"ne", "n":
			return "ne"
		"se", "e":
			return "se"
		_:
			return "sw"

func get_direction() -> StringName:
	return _direction

func set_moving(moving: bool) -> void:
	if _moving == moving:
		return
	_moving = moving
	_refresh_locomotion()

func is_moving() -> bool:
	return _moving

func set_holding(holding: bool) -> void:
	if _holding == holding:
		return
	_holding = holding
	_refresh_locomotion()

func is_holding() -> bool:
	return _holding

func set_sitting(sitting: bool, facing: StringName = &"") -> void:
	if _sitting == sitting:
		return
	# 进入坐姿前重新记录当前站立位置，方便编辑器里拖动 Rig 后直接预览。
	if sitting:
		_capture_rig_defaults()
		var sit_facing := String(facing) if not facing.is_empty() else String(_direction)
		_direction = StringName(_to_sit_direction(sit_facing))
	_sitting = sitting
	_apply_direction_visibility()
	_apply_rig_positions()
	_refresh_locomotion()

func is_sitting() -> bool:
	return _sitting

# 动作动画（工具/种植等）供后续状态机使用。
# 返回是否至少有一个部件存在该动画。
func play_action(animation_name: StringName) -> bool:
	var played := false
	for slot in _parts.keys():
		var sprite := get_layer(slot)
		if sprite == null or not sprite.visible:
			continue
		if sprite.sprite_frames and sprite.sprite_frames.has_animation(animation_name):
			sprite.play(animation_name)
			played = true
	return played

func get_layer(slot: CharacterPartData.PartSlot) -> AnimatedSprite2D:
	match slot:
		CharacterPartData.PartSlot.CLOTH:
			return cloth
		CharacterPartData.PartSlot.HEAD:
			return head
		CharacterPartData.PartSlot.EYES:
			return eyes
		CharacterPartData.PartSlot.HAIR:
			return hair
	return null

func get_part(slot: CharacterPartData.PartSlot) -> CharacterPartData:
	return _parts.get(slot, null)

func _apply_direction_visibility() -> void:
	for slot in _parts.keys():
		var part: CharacterPartData = _parts[slot]
		var sprite := get_layer(slot)
		if sprite == null:
			continue
		sprite.visible = part != null and part.supports_direction(_direction)

func _refresh_locomotion() -> void:
	var prefix := "sit_"
	if not _sitting:
		if _moving and _holding:
			prefix = "holding_walk_"
		elif _moving:
			prefix = "walk_"
		else:
			prefix = "idle_"
	var dir := String(_direction)
	var idle_name := StringName("idle_" + dir)
	var desired := StringName(prefix + dir)
	for slot in _parts.keys():
		var part: CharacterPartData = _parts[slot]
		var sprite := get_layer(slot)
		if part == null or sprite == null or not sprite.visible:
			continue
		if sprite.sprite_frames == null:
			continue
		var anim := desired
		if not sprite.sprite_frames.has_animation(anim) and _moving and _holding and not _sitting:
			anim = StringName("walk_" + dir)
		if not sprite.sprite_frames.has_animation(anim):
			anim = idle_name
		if not sprite.sprite_frames.has_animation(anim):
			anim = &"idle_s"
		if not sprite.sprite_frames.has_animation(anim):
			continue
		if sprite.animation != anim or not sprite.is_playing():
			sprite.play(anim)

func _on_animation_finished(sprite: AnimatedSprite2D) -> void:
	action_finished.emit(sprite.animation)
