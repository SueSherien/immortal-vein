# character_frames_importer.gd
# 一次性工具：按标准切图把 CharacterPartData 转换成 SpriteFrames 资源。
# 运行方式：用 Godot 打开并运行 res://scenes/tools/character_frames_importer.tscn
# 生成结果：resources/characters/sprites/<part_id>_stand.tres / _sit_upper.tres / _sit_lower.tres
# 同时给 part.sprite_frames 等字段赋值并保存原 .tres。
extends Node

const PARTS_ROOT: String = "res://resources/characters/parts"
const OUTPUT_ROOT: String = "res://resources/characters/sprites"

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_ROOT))
	var count := 0
	count = _scan(PARTS_ROOT)
	print("CharacterFramesImporter: 已转换 %d 个部件" % count)
	get_tree().quit(0)

func _scan(path: String) -> int:
	var dir := DirAccess.open(path)
	if dir == null:
		return 0
	var count := 0
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full_path := path.path_join(name)
		if dir.current_is_dir():
			count += _scan(full_path)
		elif name.ends_with(".tres"):
			count += _convert(full_path)
		name = dir.get_next()
	dir.list_dir_end()
	return count

func _convert(path: String) -> int:
	var part := load(path) as CharacterPartData
	if part == null or part.part_id.is_empty():
		return 0
	if not part.uses_standard_stand():
		push_warning("CharacterFramesImporter: %s 没有标准 stand 图，已跳过" % path)
		return 0
	var frames := CharacterFrameBuilder.build_standard_stand(part)
	var suffix := "_stand"
	if frames == null or frames.get_animation_names().is_empty():
		push_warning("CharacterFramesImporter: %s 没有可转换的动画" % path)
		return 0
	var out_path := OUTPUT_ROOT.path_join(String(part.part_id) + suffix + ".tres")
	var err := ResourceSaver.save(frames, out_path)
	if err != OK:
		push_error("CharacterFramesImporter: 保存失败 %s (err=%d)" % [out_path, err])
		return 0
	part.sprite_frames = load(out_path)

	if part.slot == CharacterPartData.PartSlot.SUIT and part.uses_standard_sit():
		var upper := CharacterFrameBuilder.build_standard_sit_upper(part)
		var lower := CharacterFrameBuilder.build_standard_sit_lower(part)
		if upper != null:
			var upper_path := OUTPUT_ROOT.path_join(String(part.part_id) + "_sit_upper.tres")
			if ResourceSaver.save(upper, upper_path) == OK:
				part.sit_upper_frames = load(upper_path)
		if lower != null:
			var lower_path := OUTPUT_ROOT.path_join(String(part.part_id) + "_sit_lower.tres")
			if ResourceSaver.save(lower, lower_path) == OK:
				part.sit_lower_frames = load(lower_path)

	err = ResourceSaver.save(part, part.resource_path)
	if err != OK:
		push_error("CharacterFramesImporter: 保存部件失败 %s (err=%d)" % [part.resource_path, err])
		return 0
	print("  converted ", part.part_id, " -> ", out_path)
	return 1
