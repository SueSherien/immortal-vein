# character_frame_builder.gd
# 根据 CharacterPartData 的标准切图约定构建 SpriteFrames。
# 新系统只支持标准切图：
#   - suit / head / hair / back hair: 7 列 × 8 行，第 1 列 idle，后续列 walk
#   - eyes: 6 列 × 10 行，前 5 行 idle，后 5 行 walk
#   - suit sit: 5 列 × 4 行，第 1 列 sit_idle，2~4 列 sit_eat，第 5 列 sit_lower
@tool
class_name CharacterFrameBuilder
extends RefCounted

# ==================== 标准切图 ====================
# stand 图：suit/head/hair/back hair = 第 1 列 idle，后续列 walk；eyes 上下两半。
static func build_standard_stand(part: CharacterPartData) -> SpriteFrames:
	if part == null or part.stand_texture == null:
		return null
	var columns := maxi(1, part.get_stand_columns())
	var rows := maxi(1, part.get_stand_rows())
	var texture_size := part.stand_texture.get_size()
	var frame_size := Vector2(texture_size.x / float(columns), texture_size.y / float(rows))
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	if part.slot == CharacterPartData.PartSlot.EYES:
		_build_standard_eyes(frames, part, frame_size, columns)
	else:
		_build_standard_body(frames, part, frame_size, columns, rows)
	return frames

static func _build_standard_body(frames: SpriteFrames, part: CharacterPartData, frame_size: Vector2, columns: int, rows: int) -> void:
	for i in range(mini(CharacterPartData.DIRECTIONS_8.size(), rows)):
		var direction := CharacterPartData.DIRECTIONS_8[i]
		var idle := StringName("idle_" + direction)
		frames.add_animation(idle)
		frames.set_animation_speed(idle, part.idle_speed)
		frames.set_animation_loop(idle, true)
		_add_standard_frame(frames, idle, part.stand_texture, frame_size, 0, i, part)

		var walk := StringName("walk_" + direction)
		frames.add_animation(walk)
		frames.set_animation_speed(walk, part.walk_speed)
		frames.set_animation_loop(walk, true)
		for column in range(1, columns):
			_add_standard_frame(frames, walk, part.stand_texture, frame_size, column, i, part)
		_copy_animation(frames, walk, StringName("holding_walk_" + direction))

static func _build_standard_eyes(frames: SpriteFrames, part: CharacterPartData, frame_size: Vector2, columns: int) -> void:
	for i in range(CharacterPartData.DIRECTIONS_5_EYES.size()):
		var direction := CharacterPartData.DIRECTIONS_5_EYES[i]
		var idle := StringName("idle_" + direction)
		frames.add_animation(idle)
		frames.set_animation_speed(idle, part.idle_speed)
		frames.set_animation_loop(idle, true)
		for column in range(columns):
			_add_standard_frame(frames, idle, part.stand_texture, frame_size, column, i, part)

		var walk := StringName("walk_" + direction)
		frames.add_animation(walk)
		frames.set_animation_speed(walk, part.walk_speed)
		frames.set_animation_loop(walk, true)
		for column in range(columns):
			_add_standard_frame(frames, walk, part.stand_texture, frame_size, column, 5 + i, part)
		_copy_animation(frames, walk, StringName("holding_walk_" + direction))

# suit sit 图：第 1 列 sit_idle，第 2~4 列 sit_eat，第 5 列 sit_lower。
static func build_standard_sit_upper(part: CharacterPartData) -> SpriteFrames:
	if part == null or part.sit_texture == null:
		return null
	var columns := maxi(1, part.get_sit_columns())
	var rows := maxi(1, part.get_sit_rows())
	var texture_size := part.sit_texture.get_size()
	var frame_size := Vector2(texture_size.x / float(columns), texture_size.y / float(rows))
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	for i in range(mini(CharacterPartData.DIRECTIONS_4_SIT.size(), rows)):
		var direction := CharacterPartData.DIRECTIONS_4_SIT[i]
		var sit_idle := StringName("sit_idle_" + direction)
		frames.add_animation(sit_idle)
		frames.set_animation_speed(sit_idle, 1.0)
		frames.set_animation_loop(sit_idle, true)
		_add_standard_frame(frames, sit_idle, part.sit_texture, frame_size, 0, i, part)
		_copy_animation(frames, sit_idle, StringName("sit_" + direction))

		var sit_eat := StringName("sit_eat_" + direction)
		frames.add_animation(sit_eat)
		frames.set_animation_speed(sit_eat, 6.0)
		frames.set_animation_loop(sit_eat, true)
		for column in range(1, mini(columns - 1, 4)):
			_add_standard_frame(frames, sit_eat, part.sit_texture, frame_size, column, i, part)
	return frames

static func build_standard_sit_lower(part: CharacterPartData) -> SpriteFrames:
	if part == null or part.sit_texture == null:
		return null
	var columns := maxi(1, part.get_sit_columns())
	var rows := maxi(1, part.get_sit_rows())
	var texture_size := part.sit_texture.get_size()
	var frame_size := Vector2(texture_size.x / float(columns), texture_size.y / float(rows))
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	for i in range(mini(CharacterPartData.DIRECTIONS_4_SIT.size(), rows)):
		var direction := CharacterPartData.DIRECTIONS_4_SIT[i]
		var anim := StringName("sit_lower_" + direction)
		frames.add_animation(anim)
		frames.set_animation_speed(anim, 1.0)
		frames.set_animation_loop(anim, false)
		_add_standard_frame(frames, anim, part.sit_texture, frame_size, columns - 1, i, part)
	return frames

static func _add_standard_frame(frames: SpriteFrames, anim: StringName, texture: Texture2D, frame_size: Vector2, column: int, row: int, part: CharacterPartData) -> void:
	var region := Rect2(
		float(column) * frame_size.x,
		float(row) * frame_size.y,
		frame_size.x,
		frame_size.y
	)
	var tex := _make_atlas(texture, region, part)
	if tex != null:
		frames.add_frame(anim, tex)

static func _copy_animation(frames: SpriteFrames, source: StringName, target: StringName) -> void:
	if not frames.has_animation(source):
		return
	frames.add_animation(target)
	frames.set_animation_speed(target, frames.get_animation_speed(source))
	frames.set_animation_loop(target, frames.get_animation_loop(source))
	for i in range(frames.get_frame_count(source)):
		frames.add_frame(target, frames.get_frame_texture(source, i), frames.get_frame_duration(source, i))

static func _make_atlas(texture: Texture2D, region: Rect2, part: CharacterPartData) -> AtlasTexture:
	if texture == null:
		return null
	if region.position.x < 0 or region.position.y < 0 \
			or region.end.x > texture.get_width() or region.end.y > texture.get_height():
		push_warning("CharacterFrameBuilder: 部件 %s 的帧区域超出贴图: %s" % [part.part_id, region])
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = region
	return atlas
