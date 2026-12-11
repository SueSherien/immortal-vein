@tool
extends EditorPlugin

# 自动为 ItemData / PlaceableData 分配唯一 itemId。
# - 保留已有的、唯一的、在合法范围内的 ID（不破坏旧存档）
# - 只修复缺失、越界、重复的 ID
# - 新增 / 修改 .tres 后由文件系统变化自动触发
# - 也可以从 Project > Tools 菜单手动执行

# 物品资源可按用途分目录存放，这里统一扫描，避免重复分配 ID
const ITEM_DIRS: Array[String] = [
	"res://resources/food_material",
	"res://resources/dishes",
	"res://resources/tools_items",
]
const PLACEABLE_DIRS: Array[String] = [
	"res://resources/objects_placeables",
]

# 物品与可放置物品使用不同号段，避免混用
const ITEM_MIN := 1
const ITEM_MAX := 99
const PLACEABLE_MIN := 101
const PLACEABLE_MAX := 999

var _scanning := false

func _enter_tree() -> void:
	add_tool_menu_item("自动分配物品 ID", _assign_all)
	call_deferred("_assign_all")

	var fs := get_editor_interface().get_resource_filesystem()
	if fs and not fs.filesystem_changed.is_connected(_on_filesystem_changed):
		fs.filesystem_changed.connect(_on_filesystem_changed)

func _exit_tree() -> void:
	remove_tool_menu_item("自动分配物品 ID")

	var fs := get_editor_interface().get_resource_filesystem()
	if fs and fs.filesystem_changed.is_connected(_on_filesystem_changed):
		fs.filesystem_changed.disconnect(_on_filesystem_changed)

func _on_filesystem_changed() -> void:
	if _scanning:
		return
	# 文件系统信号可能在资源尚未稳定时触发，延迟到编辑器空闲
	call_deferred("_assign_all")

func _assign_all() -> void:
	if _scanning:
		return
	_scanning = true

	var changed := 0
	changed += _assign_group(ITEM_DIRS, ITEM_MIN, ITEM_MAX, false)
	changed += _assign_group(PLACEABLE_DIRS, PLACEABLE_MIN, PLACEABLE_MAX, true)

	_scanning = false
	if changed > 0:
		print("[ItemID] 自动修正了 %d 个资源的 itemId" % changed)

func _assign_group(dir_paths: Array[String], min_id: int, max_id: int, placeable_only: bool) -> int:
	var paths: Array[String] = []
	for dir_path in dir_paths:
		paths.append_array(_collect_tres(dir_path))
	var entries: Array[Dictionary] = []

	for path in paths:
		var item := load(path) as ItemData
		if item == null:
			continue
		var is_placeable := item is PlaceableData
		if placeable_only != is_placeable:
			continue
		entries.append({
			"path": path,
			"item": item,
			"mtime": FileAccess.get_modified_time(path),
		})

	# 先按修改时间排序：重复 ID 时保留更早存在的文件，新复制 / 新建的文件让出 ID
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var am := int(a["mtime"])
		var bm := int(b["mtime"])
		if am == bm:
			return String(a["path"]) < String(b["path"])
		return am < bm)

	# 第一遍：保留第一个合法且不重复的 ID
	var used: Dictionary = {}
	for entry in entries:
		var item: ItemData = entry["item"]
		var id := item.itemId
		var valid := id >= min_id and id <= max_id and not used.has(id)
		if valid:
			used[id] = true
		entry["valid"] = valid

	# 第二遍：为缺失 / 越界 / 重复的资源分配最小可用 ID
	var next_id := min_id
	var changed := 0
	for entry in entries:
		if bool(entry["valid"]):
			continue

		while used.has(next_id) and next_id <= max_id:
			next_id += 1
		if next_id > max_id:
			push_warning("[ItemID] %s 的 ID 号段已用完（%d-%d）" % [
				", ".join(dir_paths),
				min_id,
				max_id,
			])
			break

		var item: ItemData = entry["item"]
		item.itemId = next_id
		used[next_id] = true

		if ResourceSaver.save(item, String(entry["path"])) == OK:
			print("[ItemID] %s -> %d" % [entry["path"], next_id])
			changed += 1
		else:
			push_warning("[ItemID] 保存失败: %s" % entry["path"])

	return changed

func _collect_tres(dir_path: String) -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return result

	dir.list_dir_begin()
	var file := dir.get_next()
	while file != "":
		if dir.current_is_dir():
			if not file.begins_with("."):
				result.append_array(_collect_tres(dir_path.path_join(file)))
		elif file.ends_with(".tres"):
			result.append(dir_path.path_join(file))
		file = dir.get_next()
	dir.list_dir_end()

	result.sort()
	return result
