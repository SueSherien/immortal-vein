# character_frame_builder.gd
# 根据 CharacterPartData 的图集约定构建 SpriteFrames，并按部件缓存。
# Player / NPC / 预览场景共享同一份动画资源，避免每个实例重复构建。
@tool
class_name CharacterFrameBuilder
extends RefCounted

static var _cache: Dictionary = {}

static func get_frames(part: CharacterPartData) -> SpriteFrames:
	if part == null:
		return null
	var key: String = part.resource_path
	if key.is_empty():
		key = "instance_%d" % part.get_instance_id()
	if _cache.has(key):
		return _cache[key]
	var frames := _build(part)
	_cache[key] = frames
	return frames

static func clear_cache() -> void:
	_cache.clear()

static func _build(part: CharacterPartData) -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")

	_build_idle(frames, part)
	_build_walk(frames, part)
	_build_holding_walk(frames, part)
	_build_sit(frames, part)
	return frames

static func _build_idle(frames: SpriteFrames, part: CharacterPartData) -> void:
	if part.idle_texture == null:
		return
	for i in range(part.idle_direction_order.size()):
		var direction := String(part.idle_direction_order[i])
		var region := Rect2(
			float(i * part.idle_frame_size.x),
			float(part.idle_row * part.idle_frame_size.y),
			float(part.idle_frame_size.x),
			float(part.idle_frame_size.y)
		)
		var tex := _make_atlas(part.idle_texture, region, part)
		if tex == null:
			continue
		var anim := StringName("idle_" + direction)
		frames.add_animation(anim)
		frames.set_animation_speed(anim, part.idle_speed)
		frames.set_animation_loop(anim, true)
		frames.add_frame(anim, tex)

static func _build_walk(frames: SpriteFrames, part: CharacterPartData) -> void:
	for direction in part.supported_directions:
		var dir_name := String(direction)
		var row := part.get_walk_row(StringName(dir_name))
		if part.walk_texture != null and row >= 0:
			var anim := StringName("walk_" + dir_name)
			frames.add_animation(anim)
			frames.set_animation_speed(anim, part.walk_speed)
			frames.set_animation_loop(anim, true)
			for i in range(maxi(1, part.walk_frame_count)):
				var region := Rect2(
					float(i * part.walk_frame_size.x),
					float(row * part.walk_frame_size.y),
					float(part.walk_frame_size.x),
					float(part.walk_frame_size.y)
				)
				var tex := _make_atlas(part.walk_texture, region, part)
				if tex != null:
					frames.add_frame(anim, tex)
			continue

		# 素材没有该方向的 walk 帧时，沿用该方向的 idle 单帧
		var idle_anim := StringName("idle_" + dir_name)
		if not frames.has_animation(idle_anim):
			continue
		var fallback := StringName("walk_" + dir_name)
		frames.add_animation(fallback)
		frames.set_animation_speed(fallback, part.idle_speed)
		frames.set_animation_loop(fallback, true)
		var idle_tex := frames.get_frame_texture(idle_anim, 0)
		if idle_tex != null:
			frames.add_frame(fallback, idle_tex)

static func _build_holding_walk(frames: SpriteFrames, part: CharacterPartData) -> void:
	# 先占好 holding_walk_<direction> 动画槽；当前直接用 walk 帧填充，
	# 后续替换为真正的持菜行走素材时不用改角色逻辑。
	for direction in part.supported_directions:
		var dir_name := String(direction)
		var walk_name := StringName("walk_" + dir_name)
		if not frames.has_animation(walk_name):
			continue
		var anim := StringName("holding_walk_" + dir_name)
		frames.add_animation(anim)
		frames.set_animation_speed(anim, frames.get_animation_speed(walk_name))
		frames.set_animation_loop(anim, frames.get_animation_loop(walk_name))
		var count := frames.get_frame_count(walk_name)
		for i in range(count):
			var tex := frames.get_frame_texture(walk_name, i)
			if tex != null:
				frames.add_frame(anim, tex, frames.get_frame_duration(walk_name, i))

static func _build_sit(frames: SpriteFrames, part: CharacterPartData) -> void:
	if part.sit_texture == null:
		return
	var frame_count := maxi(1, part.sit_frame_count)
	for direction in CharacterPartData.SIT_DIRECTIONS:
		var column := part.get_sit_column(StringName(direction))
		if column < 0:
			continue
		_build_sit_animation(
			frames,
			part,
			StringName("sit_" + direction),
			part.sit_row,
			column,
			frame_count
		)

static func _build_sit_animation(
		frames: SpriteFrames,
		part: CharacterPartData,
		anim: StringName,
		row: int,
		start_column: int,
		frame_count: int
) -> void:
	frames.add_animation(anim)
	frames.set_animation_speed(anim, 1.0)
	frames.set_animation_loop(anim, frame_count > 1)
	for i in range(frame_count):
		var region := Rect2(
			float((start_column + i) * part.sit_frame_size.x),
			float(row * part.sit_frame_size.y),
			float(part.sit_frame_size.x),
			float(part.sit_frame_size.y)
		)
		var tex := _make_atlas(part.sit_texture, region, part)
		if tex != null:
			frames.add_frame(anim, tex)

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
