# character_animator.gd
# 角色外观装配与动画控制（5 槽位版）：
# - 槽位：head / hair(前发) / back_hair(后发) / eyes / suit
# - idle / walk 8 向；sit 4 个斜向
# - suit 坐姿拆成 SuitUpper / SuitLower；suit sit 图提供 sit_idle / sit_eat / sit_lower
# - 姿态层级由 CharacterPosePreset 预设决定
@tool
class_name CharacterAnimator
extends Node2D

signal action_finished(animation_name: StringName)

const DIRECTIONS_8: Array[String] = ["s", "sw", "w", "nw", "n", "ne", "e", "se"]
const DIRECTIONS_4: Array[String] = ["sw", "nw", "ne", "se"]

const NODE_SUIT_UPPER := "SuitUpper"
const NODE_SUIT_LOWER := "SuitLower"
const NODE_BACK_HAIR := "BackHair"
const NODE_HEAD := "Head"
const NODE_EYES := "Eyes"
const NODE_FRONT_HAIR := "FrontHair"

@export var appearance: CharacterAppearance:
	set(value):
		appearance = value
		if is_node_ready() and not _applying:
			apply_appearance(value)

@export_group("Pose Presets")
@export var stand_pose: CharacterPosePreset
@export var sit_front_pose: CharacterPosePreset
@export var sit_back_pose: CharacterPosePreset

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

@export_tool_button("应用姿态 Marker") var apply_markers_button: Callable = _editor_apply_markers

@onready var suit_lower: AnimatedSprite2D = $SuitLower
@onready var back_hair: AnimatedSprite2D = $BackHair
@onready var suit_upper: AnimatedSprite2D = $SuitUpper
@onready var head: AnimatedSprite2D = $Head
@onready var eyes: AnimatedSprite2D = $Eyes
@onready var front_hair: AnimatedSprite2D = $FrontHair
@onready var sit_root: Node2D = get_node_or_null("SitRig") as Node2D
@onready var stand_root: Node2D = get_node_or_null("StandRig") as Node2D

var _direction: StringName = &"s"
var _moving: bool = false
var _sitting: bool = false
var _holding: bool = false
var _eating: bool = false
var _parts: Dictionary = {}
var _rig_positions: Dictionary = {}
var _rig_offsets: Dictionary = {}
var _applying: bool = false
var _current_pose: CharacterPosePreset = null
var _base_child_order: Array[Node] = []
# 坐姿复合层级：由客栈把桌子所在 Y 槽位的 z 传进来。
var _sit_layer_base: int = 0
var _has_sit_layer_base: bool = false

func _ready() -> void:
	_capture_rig_defaults()
	_base_child_order = get_children()
	for sprite in [suit_lower, back_hair, suit_upper, head, eyes, front_hair]:
		sprite.animation_finished.connect(_on_animation_finished.bind(sprite))
	apply_appearance(appearance)
	if Engine.is_editor_hint():
		set_direction(StringName(preview_direction))
		set_moving(preview_moving)
		set_sitting(preview_sitting)

func _process(_delta: float) -> void:
	# 编辑器里拖 StandRig / SitRig 的 Marker 时实时刷新部件位置。
	# 游戏运行时部件位置只由状态切换驱动，不做逐帧处理。
	if Engine.is_editor_hint():
		_apply_rig_positions()

func _editor_apply_markers() -> void:
	_apply_rig_positions()

func _notification(what: int) -> void:
	# 预览会临时改写部件 position；保存前必须恢复成站姿布局，
	# 否则拖坐姿 Marker 时保存场景会把坐姿位置写成站姿默认值。
	if what == NOTIFICATION_EDITOR_PRE_SAVE and Engine.is_editor_hint():
		_restore_stand_positions()
		_restore_base_order()
	elif what == NOTIFICATION_EDITOR_POST_SAVE and Engine.is_editor_hint():
		_apply_pose(_pose_for_state())

func _capture_rig_defaults() -> void:
	for node_name in _node_names():
		var sprite := _node(node_name)
		if sprite != null:
			_rig_positions[node_name] = sprite.position
			_rig_offsets[node_name] = sprite.offset

func _node_names() -> Array[String]:
	return [NODE_BACK_HAIR, NODE_SUIT_LOWER, NODE_SUIT_UPPER, NODE_HEAD, NODE_EYES, NODE_FRONT_HAIR]

func _node(node_name: String) -> AnimatedSprite2D:
	match node_name:
		NODE_SUIT_UPPER:
			return suit_upper
		NODE_SUIT_LOWER:
			return suit_lower
		NODE_BACK_HAIR:
			return back_hair
		NODE_HEAD:
			return head
		NODE_EYES:
			return eyes
		NODE_FRONT_HAIR:
			return front_hair
	return null

func _slot_node_name(slot: CharacterPartData.PartSlot) -> String:
	match slot:
		CharacterPartData.PartSlot.SUIT:
			return NODE_SUIT_UPPER
		CharacterPartData.PartSlot.HEAD:
			return NODE_HEAD
		CharacterPartData.PartSlot.HAIR:
			return NODE_FRONT_HAIR
		CharacterPartData.PartSlot.BACK_HAIR:
			return NODE_BACK_HAIR
		CharacterPartData.PartSlot.EYES:
			return NODE_EYES
	return ""

func _all_slots() -> Array:
	return [
		CharacterPartData.PartSlot.HEAD,
		CharacterPartData.PartSlot.HAIR,
		CharacterPartData.PartSlot.BACK_HAIR,
		CharacterPartData.PartSlot.EYES,
		CharacterPartData.PartSlot.SUIT,
	]

# ==================== 外观 ====================
func apply_appearance(value: CharacterAppearance) -> void:
	if _applying:
		return
	_applying = true
	appearance = value
	_parts.clear()

	if appearance == null:
		for sprite in [suit_upper, suit_lower, back_hair, head, eyes, front_hair]:
			sprite.visible = false
			sprite.sprite_frames = null
		_applying = false
		return

	scale = appearance.scale
	for slot in _all_slots():
		var part: CharacterPartData = appearance.get_part(slot)
		_parts[slot] = part
		var node_name := _slot_node_name(slot)
		var sprite := _node(node_name)
		if sprite == null:
			continue
		if part == null:
			sprite.visible = false
			sprite.sprite_frames = null
			continue
		sprite.sprite_frames = part.get_frames()
		sprite.modulate = part.tint * appearance.tint
		# 世界遮挡必须交给父级的 Y-Sort；z_index 会压过 Y-Sort。
		sprite.z_index = 0
		_apply_rig_position(node_name, sprite, part)

	# SuitLower 只在坐姿且 suit 有 sit lower 帧时显示
	suit_lower.visible = false
	suit_lower.sprite_frames = null

	_apply_sit_frames(_sitting)
	_apply_pose(_pose_for_state())
	set_direction(_direction)
	_refresh_locomotion()
	_applying = false

# ==================== 姿态 ====================
func _pose_for_state() -> CharacterPosePreset:
	if not _sitting:
		return stand_pose
	if _direction == &"nw" or _direction == &"ne":
		return sit_back_pose if sit_back_pose != null else sit_front_pose
	return sit_front_pose

func _apply_pose(preset: CharacterPosePreset) -> void:
	_current_pose = preset
	if preset == null:
		return
	# 坐姿已经用绝对 z 分层时，不再改树顺序，减少编辑器里场景顺序被改脏的风险。
	if not (_sitting and _has_sit_layer_base):
		_apply_layer_order(preset.layer_order)
	_apply_visibility()
	_apply_layer_z()
	_apply_rig_positions()

# 部件前后关系用场景树顺序控制（z_index 会压过父级 Y-Sort）。
func _apply_layer_order(order: Array[StringName]) -> void:
	var index := 0
	var shadow := get_node_or_null("Shadow")
	if shadow != null:
		move_child(shadow, index)
		index += 1
	for node_name in order:
		var sprite := _node(String(node_name))
		if sprite == null:
			continue
		sprite.z_index = 0
		move_child(sprite, index)
		index += 1
	for node_name in _node_names():
		var sprite := _node(node_name)
		if sprite != null:
			sprite.z_index = 0

# 客栈在食客入座前调用：传入桌子所在 Y 槽位的 z。
func configure_sit_layers(base_z: int) -> void:
	if _has_sit_layer_base and _sit_layer_base == base_z:
		return
	_sit_layer_base = base_z
	_has_sit_layer_base = true
	if _sitting:
		_apply_layer_z()

# 坐姿时角色部件与桌子/椅子共用同一个 z 基准，再按方向叠层。
func _apply_layer_z() -> void:
	var shadow := get_node_or_null("Shadow") as CanvasItem
	if _sitting and _has_sit_layer_base:
		var back := _direction == &"nw" or _direction == &"ne"
		for node_name in _node_names():
			var sprite := _node(node_name)
			if sprite == null:
				continue
			sprite.z_as_relative = false
			sprite.z_index = WorldSort.with_layer(_sit_layer_base, _sit_layer_offset(node_name, back))
		if shadow != null:
			shadow.z_as_relative = false
			shadow.z_index = WorldSort.with_layer(_sit_layer_base, -5)
	else:
		for node_name in _node_names():
			var sprite := _node(node_name)
			if sprite == null:
				continue
			sprite.z_as_relative = true
			sprite.z_index = 0
		if shadow != null:
			shadow.z_as_relative = true
			shadow.z_index = 0

# 层级顺序（低 -> 高）：
# sw/se: backhair(-4) chair(-3) suitlower(-2) table(0) suitupper(1) head(2) eyes(3) hair(4)
# nw/ne: table(0) suitlower(1) chair(2) head(3) hair(4) suitupper(5) backhair(6)
func _sit_layer_offset(node_name: String, back: bool) -> int:
	if _current_pose != null and _current_pose.layer_z.has(node_name):
		return int(_current_pose.layer_z[node_name])
	if back:
		match node_name:
			NODE_SUIT_LOWER:
				return 1
			NODE_HEAD:
				return 3
			NODE_FRONT_HAIR:
				return 4
			NODE_SUIT_UPPER:
				return 5
			NODE_BACK_HAIR:
				return 6
			NODE_EYES:
				return 3
	else:
		match node_name:
			NODE_BACK_HAIR:
				return -4
			NODE_SUIT_LOWER:
				return -2
			NODE_SUIT_UPPER:
				return 1
			NODE_HEAD:
				return 2
			NODE_EYES:
				return 3
			NODE_FRONT_HAIR:
				return 4
	return 0

func _is_pose_hidden(node_name: String) -> bool:
	if _current_pose == null:
		return false
	return _current_pose.hide_nodes.has(StringName(node_name))

func _apply_visibility() -> void:
	var suit_part: CharacterPartData = _parts.get(CharacterPartData.PartSlot.SUIT, null)
	suit_upper.visible = suit_part != null and not _is_pose_hidden(NODE_SUIT_UPPER)
	suit_lower.visible = _sitting and suit_part != null and suit_part.get_sit_lower_frames() != null and not _is_pose_hidden(NODE_SUIT_LOWER)

	var head_part: CharacterPartData = _parts.get(CharacterPartData.PartSlot.HEAD, null)
	head.visible = head_part != null and head_part.supports_direction(_direction) and not _is_pose_hidden(NODE_HEAD)

	var eyes_part: CharacterPartData = _parts.get(CharacterPartData.PartSlot.EYES, null)
	eyes.visible = eyes_part != null and eyes_part.supports_direction(_direction) and not _is_pose_hidden(NODE_EYES)

	var front_part: CharacterPartData = _parts.get(CharacterPartData.PartSlot.HAIR, null)
	front_hair.visible = front_part != null and front_part.supports_direction(_direction) and not _is_pose_hidden(NODE_FRONT_HAIR)

	var back_part: CharacterPartData = _parts.get(CharacterPartData.PartSlot.BACK_HAIR, null)
	var hair_hidden := appearance != null and appearance.is_hair_full_set()
	back_hair.visible = back_part != null and not hair_hidden and back_part.supports_direction(_direction) and not _is_pose_hidden(NODE_BACK_HAIR)

func _apply_rig_position(node_name: String, sprite: AnimatedSprite2D, part: CharacterPartData) -> void:
	if part != null and part.use_position_override:
		sprite.position = part.sprite_position
		sprite.offset = part.sprite_offset
		return
	var marker := _get_pose_marker(node_name)
	if marker != null:
		sprite.position = marker.position
	else:
		sprite.position = _rig_positions.get(node_name, sprite.position)
	sprite.offset = _rig_offsets.get(node_name, sprite.offset)

# 站姿用 StandRig 的单个 Marker，坐姿用 SitRig/<方向> 的 Marker。
func _get_pose_marker(node_name: String) -> Marker2D:
	if _sitting:
		if sit_root == null:
			return null
		var direction_node := sit_root.get_node_or_null(String(_direction))
		if direction_node == null:
			return null
		return direction_node.get_node_or_null(node_name) as Marker2D
	return _get_stand_marker(node_name)

func _get_stand_marker(node_name: String) -> Marker2D:
	if stand_root == null:
		return null
	return stand_root.get_node_or_null(node_name) as Marker2D

func _apply_rig_positions() -> void:
	for slot in _parts.keys():
		var part: CharacterPartData = _parts[slot]
		var node_name := _slot_node_name(slot)
		var sprite := _node(node_name)
		if sprite == null or part == null:
			continue
		_apply_rig_position(node_name, sprite, part)

	# SuitLower 不属于任何 PartSlot，单独应用当前姿态的 Marker。
	var lower_marker := _get_pose_marker(NODE_SUIT_LOWER)
	if lower_marker != null:
		suit_lower.position = lower_marker.position
	else:
		suit_lower.position = _rig_positions.get(NODE_SUIT_LOWER, suit_lower.position)
	suit_lower.offset = _rig_offsets.get(NODE_SUIT_LOWER, suit_lower.offset)

# 保存前把部件位置恢复到 StandRig，避免把预览坐姿写进场景默认值。
func _restore_stand_positions() -> void:
	for node_name in _node_names():
		var sprite := _node(node_name)
		if sprite == null:
			continue
		var marker := _get_stand_marker(node_name)
		if marker != null:
			sprite.position = marker.position
		else:
			sprite.position = _rig_positions.get(node_name, sprite.position)
		sprite.offset = _rig_offsets.get(node_name, sprite.offset)

# 保存前恢复原始子节点顺序，避免把预览姿态的层级顺序写进场景。
func _restore_base_order() -> void:
	for i in range(_base_child_order.size()):
		var node := _base_child_order[i]
		if is_instance_valid(node) and node.get_parent() == self:
			move_child(node, i)

# ==================== 方向 ====================
func set_direction(direction: StringName) -> void:
	var dir := String(direction)
	if not DIRECTIONS_8.has(dir):
		return
	if _sitting:
		dir = _to_four_dir(dir)
	_direction = StringName(dir)
	_apply_pose(_pose_for_state())
	_refresh_locomotion()

func _to_four_dir(direction: String) -> String:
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
	if sitting and not _sitting:
		# 只在进入坐姿时记录一次站姿默认值，重复调用不能把坐姿位置当成站姿。
		_capture_rig_defaults()
	if sitting:
		var sit_facing := String(facing) if not facing.is_empty() else String(_direction)
		_direction = StringName(_to_four_dir(sit_facing))
	_sitting = sitting
	_apply_sit_frames(sitting)
	_apply_pose(_pose_for_state())
	_refresh_locomotion()

func is_sitting() -> bool:
	return _sitting

func set_eating(eating: bool) -> void:
	if _eating == eating:
		return
	_eating = eating
	_refresh_locomotion()

func is_eating() -> bool:
	return _eating

func _apply_sit_frames(sitting: bool) -> void:
	var suit_part: CharacterPartData = _parts.get(CharacterPartData.PartSlot.SUIT, null)
	if suit_part == null:
		return
	if sitting:
		suit_upper.sprite_frames = suit_part.get_sit_upper_frames()
		suit_lower.sprite_frames = suit_part.get_sit_lower_frames()
	else:
		suit_upper.sprite_frames = suit_part.get_frames()
		suit_lower.sprite_frames = null
		suit_lower.visible = false

# ==================== 动画 ====================
func _refresh_locomotion() -> void:
	var actual_dir := String(_direction)
	if _sitting:
		_refresh_sitting(actual_dir)
		return

	var prefix := "idle_"
	if _moving and _holding:
		prefix = "holding_walk_"
	elif _moving:
		prefix = "walk_"
	for slot in _all_slots():
		var part: CharacterPartData = _parts.get(slot, null)
		if part == null:
			continue
		var node_name := _slot_node_name(slot)
		var sprite := _node(node_name)
		if sprite == null or sprite.sprite_frames == null:
			continue
		var anim := StringName(prefix + actual_dir)
		if not sprite.sprite_frames.has_animation(anim) and _moving and _holding:
			anim = StringName("walk_" + actual_dir)
		if not sprite.sprite_frames.has_animation(anim):
			anim = StringName("idle_" + actual_dir)
		if not sprite.sprite_frames.has_animation(anim):
			anim = &"idle_s"
		if not sprite.sprite_frames.has_animation(anim):
			continue
		if sprite.animation != anim or not sprite.is_playing():
			sprite.play(anim)

func _refresh_sitting(actual_dir: String) -> void:
	var dir := _to_four_dir(actual_dir)
	var suit_part: CharacterPartData = _parts.get(CharacterPartData.PartSlot.SUIT, null)
	if suit_part != null and suit_upper.sprite_frames != null:
		var suit_anim := StringName("sit_idle_" + dir)
		if _eating:
			var eat_anim := StringName("sit_eat_" + dir)
			if suit_upper.sprite_frames.has_animation(eat_anim):
				suit_anim = eat_anim
		if not suit_upper.sprite_frames.has_animation(suit_anim):
			suit_anim = StringName("sit_" + dir)
		if not suit_upper.sprite_frames.has_animation(suit_anim):
			suit_anim = StringName("idle_" + dir)
		if suit_upper.sprite_frames.has_animation(suit_anim):
			suit_upper.play(suit_anim)
	if suit_lower.sprite_frames != null:
		var lower_anim := StringName("sit_lower_" + dir)
		if suit_lower.sprite_frames.has_animation(lower_anim):
			suit_lower.play(lower_anim)

	# 其他部件坐姿使用 idle 帧
	for slot in [CharacterPartData.PartSlot.HEAD, CharacterPartData.PartSlot.HAIR, CharacterPartData.PartSlot.BACK_HAIR, CharacterPartData.PartSlot.EYES]:
		var part: CharacterPartData = _parts.get(slot, null)
		if part == null:
			continue
		var sprite := _node(_slot_node_name(slot))
		if sprite == null or sprite.sprite_frames == null:
			continue
		var anim := StringName("idle_" + dir)
		if not sprite.sprite_frames.has_animation(anim):
			anim = &"idle_s"
		if sprite.sprite_frames.has_animation(anim):
			sprite.play(anim)

func play_action(animation_name: StringName) -> bool:
	var played := false
	for slot in _all_slots():
		var part: CharacterPartData = _parts.get(slot, null)
		if part == null:
			continue
		var sprite := _node(_slot_node_name(slot))
		if sprite == null or sprite.sprite_frames == null:
			continue
		var anim := animation_name
		if not sprite.sprite_frames.has_animation(anim):
			anim = StringName(_four_dir_action_name(String(animation_name)))
		if not sprite.sprite_frames.has_animation(anim):
			anim = StringName("idle_" + String(_direction))
		if not sprite.sprite_frames.has_animation(anim):
			anim = &"idle_s"
		if not sprite.sprite_frames.has_animation(anim):
			continue
		sprite.play(anim)
		played = true
	return played

func _four_dir_action_name(animation_name: String) -> String:
	for dir in DIRECTIONS_8:
		var suffix := "_" + dir
		if animation_name.ends_with(suffix):
			var base := animation_name.substr(0, animation_name.length() - suffix.length())
			return base + "_" + _to_four_dir(dir)
	return animation_name

func _on_animation_finished(sprite: AnimatedSprite2D) -> void:
	action_finished.emit(sprite.animation)

# ==================== 查询 ====================
func get_layer(slot: CharacterPartData.PartSlot) -> AnimatedSprite2D:
	return _node(_slot_node_name(slot))

func get_part(slot: CharacterPartData.PartSlot) -> CharacterPartData:
	return _parts.get(slot, null)
