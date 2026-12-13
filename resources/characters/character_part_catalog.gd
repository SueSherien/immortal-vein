# character_part_catalog.gd
# 扫描 resources/characters/parts 下的所有 CharacterPartData，供外观界面和随机 NPC 使用。
class_name CharacterPartCatalog
extends RefCounted

const PARTS_ROOT: String = "res://resources/characters/parts"

static var _loaded: bool = false
static var _parts_by_slot: Dictionary = {}

static func get_parts(slot: CharacterPartData.PartSlot) -> Array[CharacterPartData]:
	_ensure_loaded()
	var result: Array[CharacterPartData] = []
	var raw: Array = _parts_by_slot.get(slot, [])
	for part in raw:
		if part is CharacterPartData:
			result.append(part)
	return result

static func get_default(slot: CharacterPartData.PartSlot) -> CharacterPartData:
	var parts := get_parts(slot)
	return parts[0] if not parts.is_empty() else null

static func find_part(slot: CharacterPartData.PartSlot, part_id: StringName) -> CharacterPartData:
	for part in get_parts(slot):
		if part.part_id == part_id:
			return part
	return null

static func reload() -> void:
	_loaded = false
	_parts_by_slot.clear()
	_ensure_loaded()

static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_parts_by_slot.clear()
	_scan_dir(PARTS_ROOT)
	for slot in _parts_by_slot.keys():
		var parts: Array = _parts_by_slot[slot]
		parts.sort_custom(func(a: CharacterPartData, b: CharacterPartData) -> bool:
			return String(a.part_id) < String(b.part_id)
		)

static func _scan_dir(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full_path := path.path_join(name)
		if dir.current_is_dir():
			_scan_dir(full_path)
		elif name.ends_with(".tres"):
			var part := load(full_path) as CharacterPartData
			if part != null:
				if not _parts_by_slot.has(part.slot):
					_parts_by_slot[part.slot] = []
				var bucket: Array = _parts_by_slot[part.slot]
				bucket.append(part)
		name = dir.get_next()
	dir.list_dir_end()
