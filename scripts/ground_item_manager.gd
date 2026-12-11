# ground_item_manager.gd
# 地面掉落物管理器（Autoload: GroundItemManager）
# - 以「场景 + 世界坐标」保存掉落物，供主地图 / 客栈等不同场景共用
# - 记录是否要求玩家先离开拾取范围（背包 / 快捷栏主动丢弃、灶台取消掉落）
# - 持久化到 user://ground_items.json
extends Node

signal drops_changed

const SAVE_PATH: String = "user://ground_items.json"
const SAVE_VERSION: int = 1
const MERGE_DISTANCE: float = 6.0

# id -> {
#   id: int, scene: String, position: Vector2,
#   item_path: String, count: int, requires_release: bool
# }
var _drops: Dictionary = {}
var _next_id: int = 1
var _loaded: bool = false
var _item_cache: Dictionary = {}

# ==================== 生命周期 ====================
func _ready() -> void:
	load_data()

# ==================== 查询 / 修改 ====================
func add_drop(scene_id: String, position: Vector2, item: ItemData, count: int, requires_release: bool = true) -> int:
	if scene_id.is_empty() or item == null or count <= 0 or item.resource_path.is_empty():
		return -1

	var existing_id := _find_merge_target(scene_id, position, item)
	if existing_id >= 0:
		var entry: Dictionary = _drops[existing_id]
		entry["count"] = int(entry["count"]) + count
		entry["requires_release"] = bool(entry["requires_release"]) or requires_release
		_drops[existing_id] = entry
		drops_changed.emit()
		save_data()
		return existing_id

	var id := _next_id
	_next_id += 1
	_drops[id] = {
		"id": id,
		"scene": scene_id,
		"position": position,
		"item_path": item.resource_path,
		"count": count,
		"requires_release": requires_release,
	}
	drops_changed.emit()
	save_data()
	return id

func get_drops(scene_id: String) -> Array:
	var result: Array = []
	for id in _drops.keys():
		var entry: Dictionary = _drops[id]
		if String(entry.get("scene", "")) != scene_id:
			continue
		var item := _load_item(String(entry.get("item_path", "")))
		if item == null:
			continue
		result.append({
			"id": int(id),
			"position": entry.get("position", Vector2.ZERO),
			"item": item,
			"count": int(entry.get("count", 0)),
			"requires_release": bool(entry.get("requires_release", true)),
		})
	return result

func remove_drop(id: int, count: int = -1) -> void:
	if not _drops.has(id):
		return
	var entry: Dictionary = _drops[id]
	var remaining := int(entry.get("count", 0))
	if count < 0 or count >= remaining:
		_drops.erase(id)
	else:
		entry["count"] = remaining - count
		_drops[id] = entry
	drops_changed.emit()
	save_data()

# ==================== 存档 ====================
func save_data() -> bool:
	var drops: Array = []
	for id in _drops.keys():
		var entry: Dictionary = _drops[id]
		var position: Vector2 = entry.get("position", Vector2.ZERO)
		drops.append({
			"id": int(id),
			"scene": String(entry.get("scene", "")),
			"x": position.x,
			"y": position.y,
			"item": String(entry.get("item_path", "")),
			"count": int(entry.get("count", 0)),
			"requires_release": bool(entry.get("requires_release", true)),
		})

	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("GroundItemManager: 无法写入 %s" % SAVE_PATH)
		return false
	file.store_string(JSON.stringify({
		"version": SAVE_VERSION,
		"next_id": _next_id,
		"drops": drops,
	}, "\t"))
	file.close()
	return true

func load_data() -> void:
	_loaded = false
	_drops.clear()
	_next_id = 1

	if FileAccess.file_exists(SAVE_PATH):
		var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if file != null:
			var text := file.get_as_text()
			file.close()
			var parsed = JSON.parse_string(text)
			if typeof(parsed) == TYPE_DICTIONARY:
				_next_id = maxi(1, int(parsed.get("next_id", 1)))
				var max_id := 0
				for raw in parsed.get("drops", []):
					if not (raw is Dictionary):
						continue
					var item := _load_item(String(raw.get("item", "")))
					if item == null:
						continue
					var id := int(raw.get("id", 0))
					if id <= 0:
						id = _next_id
						_next_id += 1
					max_id = maxi(max_id, id)
					_drops[id] = {
						"id": id,
						"scene": String(raw.get("scene", "")),
						"position": Vector2(float(raw.get("x", 0.0)), float(raw.get("y", 0.0))),
						"item_path": item.resource_path,
						"count": maxi(1, int(raw.get("count", 1))),
						"requires_release": bool(raw.get("requires_release", true)),
					}
				_next_id = maxi(_next_id, max_id + 1)

	_loaded = true
	drops_changed.emit()

func reset() -> void:
	_drops.clear()
	_next_id = 1
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	drops_changed.emit()

# ==================== 工具 ====================
func _find_merge_target(scene_id: String, position: Vector2, item: ItemData) -> int:
	for id in _drops.keys():
		var entry: Dictionary = _drops[id]
		if String(entry.get("scene", "")) != scene_id:
			continue
		if String(entry.get("item_path", "")) != item.resource_path:
			continue
		var other: Vector2 = entry.get("position", Vector2.ZERO)
		if other.distance_to(position) <= MERGE_DISTANCE:
			return int(id)
	return -1

func _load_item(path: String) -> ItemData:
	if path.is_empty():
		return null
	if _item_cache.has(path):
		return _item_cache[path]
	var item := load(path) as ItemData
	if item != null:
		_item_cache[path] = item
	return item
