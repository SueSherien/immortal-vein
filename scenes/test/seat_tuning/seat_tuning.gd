# seat_tuning.gd
# 椅子坐姿落点调校场景（按 4 个坐姿方向分别调；大椅子有 2 个座位）。
# 黄十字 = 椅子 Seat / SeatMirrored / Seat1 / Seat1Mirrored 原始位置
# 绿十字 = 应用当前方向偏移后的角色根节点位置
@tool
extends Node2D

const VISUAL_SCENE: PackedScene = preload("res://scenes/characters/BaseCharacter/VisualRoot.tscn")
const DEFAULT_APPEARANCE: CharacterAppearance = preload("res://resources/characters/appearances/player_default.tres")
const DIRECTIONS: Array[String] = ["sw", "nw", "ne", "se"]

var small_chair_data: PlaceableData = preload("res://resources/objects_placeables/small_chair.tres")
var big_chair_data: PlaceableData = preload("res://resources/objects_placeables/big_chair.tres")

@export var appearance: CharacterAppearance = DEFAULT_APPEARANCE

@export_group("Small Chair Seat 1 Offsets")
@export var small_offset_sw: Vector2 = Vector2.ZERO
@export var small_offset_nw: Vector2 = Vector2.ZERO
@export var small_offset_ne: Vector2 = Vector2.ZERO
@export var small_offset_se: Vector2 = Vector2.ZERO

@export_group("Big Chair Seat 1 Offsets")
@export var big_offset_sw: Vector2 = Vector2.ZERO
@export var big_offset_nw: Vector2 = Vector2.ZERO
@export var big_offset_ne: Vector2 = Vector2.ZERO
@export var big_offset_se: Vector2 = Vector2.ZERO

@export_group("Big Chair Seat 2 Offsets")
@export var big_offset_2_sw: Vector2 = Vector2.ZERO
@export var big_offset_2_nw: Vector2 = Vector2.ZERO
@export var big_offset_2_ne: Vector2 = Vector2.ZERO
@export var big_offset_2_se: Vector2 = Vector2.ZERO

@export_group("Chair Art Mirror")
@export var mirror_sw: bool = false
@export var mirror_nw: bool = true
@export var mirror_ne: bool = false
@export var mirror_se: bool = true

@export_tool_button("从资源读取偏移") var load_button: Callable = _load_offsets
@export_tool_button("写入椅子资源") var save_button: Callable = _save_offsets
@export_tool_button("刷新预览") var refresh_button: Callable = _rebuild

var _stations: Array = []
var _preview_root: Node2D = null
var _overlay: Node2D = null
var _last_signature: String = ""

func _ready() -> void:
	_load_offsets()
	_overlay = Node2D.new()
	_overlay.name = "Overlay"
	_overlay.z_index = 200
	add_child(_overlay)
	_overlay.draw.connect(_draw_overlay)
	_rebuild()

func _process(_delta: float) -> void:
	if _signature() != _last_signature:
		_rebuild()
	for station in _stations:
		var marker: Marker2D = station["marker"]
		var visual: CharacterAnimator = station["visual"]
		if is_instance_valid(marker) and is_instance_valid(visual):
			visual.global_position = marker.global_position + _offset_for(station)
			var seat_label: Label = station.get("seat_label", null)
			if seat_label != null and is_instance_valid(seat_label):
				seat_label.global_position = visual.global_position + Vector2(-8, -46)
	if _overlay != null:
		_overlay.queue_redraw()

func _signature() -> String:
	return "%s|%s|%s|%s|%s|%s|%s" % [
		mirror_sw, mirror_nw, mirror_ne, mirror_se, appearance,
		small_chair_data.seat_count, big_chair_data.seat_count
	]

func _load_offsets() -> void:
	small_offset_sw = small_chair_data.seat_offset_sw
	small_offset_nw = small_chair_data.seat_offset_nw
	small_offset_ne = small_chair_data.seat_offset_ne
	small_offset_se = small_chair_data.seat_offset_se
	big_offset_sw = big_chair_data.seat_offset_sw
	big_offset_nw = big_chair_data.seat_offset_nw
	big_offset_ne = big_chair_data.seat_offset_ne
	big_offset_se = big_chair_data.seat_offset_se
	big_offset_2_sw = big_chair_data.seat_offset_2_sw
	big_offset_2_nw = big_chair_data.seat_offset_2_nw
	big_offset_2_ne = big_chair_data.seat_offset_2_ne
	big_offset_2_se = big_chair_data.seat_offset_2_se

func _save_offsets() -> void:
	small_chair_data.seat_offset_sw = small_offset_sw
	small_chair_data.seat_offset_nw = small_offset_nw
	small_chair_data.seat_offset_ne = small_offset_ne
	small_chair_data.seat_offset_se = small_offset_se
	big_chair_data.seat_offset_sw = big_offset_sw
	big_chair_data.seat_offset_nw = big_offset_nw
	big_chair_data.seat_offset_ne = big_offset_ne
	big_chair_data.seat_offset_se = big_offset_se
	big_chair_data.seat_offset_2_sw = big_offset_2_sw
	big_chair_data.seat_offset_2_nw = big_offset_2_nw
	big_chair_data.seat_offset_2_ne = big_offset_2_ne
	big_chair_data.seat_offset_2_se = big_offset_2_se
	for data in [small_chair_data, big_chair_data]:
		var err := ResourceSaver.save(data, data.resource_path)
		if err != OK:
			push_error("seat_tuning: 保存 %s 失败 (%d)" % [data.resource_path, err])
		else:
			print("seat_tuning: 已写入 ", data.resource_path)
	_rebuild()

func _offset_for(station: Dictionary) -> Vector2:
	var facing: String = station["facing"]
	var seat_index := int(station.get("seat", 0))
	var offset := Vector2.ZERO
	if station["data"] == small_chair_data:
		match facing:
			"sw": offset = small_offset_sw
			"nw": offset = small_offset_nw
			"ne": offset = small_offset_ne
			"se": offset = small_offset_se
	elif seat_index == 1:
		match facing:
			"sw": offset = big_offset_2_sw
			"nw": offset = big_offset_2_nw
			"ne": offset = big_offset_2_ne
			"se": offset = big_offset_2_se
	else:
		match facing:
			"sw": offset = big_offset_sw
			"nw": offset = big_offset_nw
			"ne": offset = big_offset_ne
			"se": offset = big_offset_se
	if bool(station.get("mirrored", false)):
		offset.x = -offset.x
	return offset

func _mirror_for(facing: String) -> bool:
	match facing:
		"sw": return mirror_sw
		"nw": return mirror_nw
		"ne": return mirror_ne
		"se": return mirror_se
	return false

func _rebuild() -> void:
	if _preview_root != null and is_instance_valid(_preview_root):
		_preview_root.queue_free()
	_stations.clear()

	_preview_root = Node2D.new()
	_preview_root.name = "Preview"
	add_child(_preview_root)

	var rows := [
		{"title": "Small", "y": 0.0, "data": small_chair_data},
		{"title": "Big", "y": 240.0, "data": big_chair_data},
	]
	for row in rows:
		for i in range(DIRECTIONS.size()):
			var facing: String = DIRECTIONS[i]
			_build_station(row["data"], String(row["title"]), facing, Vector2(-270.0 + float(i) * 180.0, row["y"]))

	var hint := Label.new()
	hint.text = "黄十字 = 椅子 Seat / SeatMirrored（第 2 座：Seat1 / Seat1Mirrored）\n绿十字 = 角色根节点（应用该方向 Offset 后）\n方向对应桌子边：上=sw 下=ne 左=se 右=nw\n大椅子会同时显示 2 个座位；满意后点「写入椅子资源」"
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", Color(0.85, 0.95, 1.0))
	hint.position = Vector2(-260, -72)
	hint.scale = Vector2(0.5, 0.5)
	hint.z_index = 200
	_preview_root.add_child(hint)

	_last_signature = _signature()

func _build_station(data: PlaceableData, title: String, facing: String, pos: Vector2) -> void:
	var mirrored := _mirror_for(facing)
	var chair: Node2D = data.scene.instantiate() as Node2D
	chair.position = pos
	_preview_root.add_child(chair)

	if mirrored and data.mirroredTexture != null:
		var sprite := chair.get_node_or_null("Sprite") as Sprite2D
		if sprite != null:
			sprite.texture = data.mirroredTexture

	var seat_total := data.get_seat_count()
	for seat_index in range(seat_total):
		var marker := _seat_marker(chair, mirrored, seat_index)
		var visual: CharacterAnimator = VISUAL_SCENE.instantiate() as CharacterAnimator
		_preview_root.add_child(visual)
		if appearance != null:
			visual.apply_appearance(appearance)
		visual.set_direction(StringName(facing))
		visual.set_sitting(true, StringName(facing))

		var station := {
			"chair": chair,
			"visual": visual,
			"marker": marker,
			"data": data,
			"facing": facing,
			"mirrored": mirrored,
			"seat": seat_index,
		}
		_stations.append(station)
		if marker != null:
			visual.global_position = marker.global_position + _offset_for(station)

		if seat_total > 1:
			var seat_label := Label.new()
			seat_label.text = "座%d" % (seat_index + 1)
			seat_label.add_theme_font_size_override("font_size", 12)
			seat_label.add_theme_color_override("font_color", Color(0.7, 1.0, 0.8))
			seat_label.scale = Vector2(0.45, 0.45)
			seat_label.z_index = 200
			_preview_root.add_child(seat_label)
			station["seat_label"] = seat_label
			seat_label.global_position = visual.global_position + Vector2(-8, -46)

	var label := Label.new()
	label.text = "%s  %s%s" % [title, facing, "  (mirror)" if mirrored else ""]
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color(0.95, 0.95, 0.9))
	label.position = pos + Vector2(-55, -95)
	label.scale = Vector2(0.5, 0.5)
	label.z_index = 200
	_preview_root.add_child(label)

func _seat_marker(chair: Node2D, mirrored: bool, seat_index: int) -> Marker2D:
	var base := "Seat" if seat_index == 0 else "Seat%d" % seat_index
	var marker_name := base + ("Mirrored" if mirrored else "")
	var marker := chair.get_node_or_null(marker_name) as Marker2D
	if marker == null:
		marker = chair.get_node_or_null(base) as Marker2D
	if marker == null and seat_index != 0:
		marker = chair.get_node_or_null("SeatMirrored" if mirrored else "Seat") as Marker2D
	return marker

func _draw_overlay() -> void:
	if _overlay == null:
		return
	for station in _stations:
		var marker: Marker2D = station["marker"]
		if not is_instance_valid(marker):
			continue
		var marker_pos := marker.global_position
		var seat := marker_pos + _offset_for(station)
		_draw_cross(marker_pos, Color(1.0, 0.9, 0.2), 7.0)
		_draw_cross(seat, Color(0.2, 1.0, 0.4), 7.0)
		_overlay.draw_line(marker_pos, seat, Color(0.2, 0.9, 1.0), 1.5)

func _draw_cross(center: Vector2, color: Color, radius: float) -> void:
	_overlay.draw_line(center + Vector2(-radius, 0), center + Vector2(radius, 0), color, 1.5)
	_overlay.draw_line(center + Vector2(0, -radius), center + Vector2(0, radius), color, 1.5)
