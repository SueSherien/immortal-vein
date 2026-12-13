# world_grid.gd
# 单个世界场景的格子占位表。
# - cells: 逻辑格 -> WorldGridObject
# - objects: id -> WorldGridObject
# 只记录“放置物/占用物”，不记录作物生长（作物仍归 FarmManager）。
class_name WorldGrid
extends RefCounted

signal changed

var scene_id: String = ""
var bounds: Rect2i = Rect2i()   # size <= 0 表示不限制范围

var _cells: Dictionary = {}     # Vector2i -> WorldGridObject
var _objects: Dictionary = {}   # int -> WorldGridObject
var _next_id: int = 1

func set_bounds(rect: Rect2i) -> void:
	bounds = rect
	changed.emit()

func has_bounds() -> bool:
	return bounds.size.x > 0 and bounds.size.y > 0

func is_inside(cell: Vector2i) -> bool:
	if not has_bounds():
		return true
	return bounds.has_point(cell)

func occupant_at(cell: Vector2i) -> WorldGridObject:
	return _cells.get(cell, null)

func object_by_id(id: int) -> WorldGridObject:
	return _objects.get(id, null)

func is_cell_free(cell: Vector2i) -> bool:
	return not _cells.has(cell)

func get_objects() -> Array:
	var result: Array = []
	for id in _objects.keys():
		result.append(_objects[id])
	result.sort_custom(func(a: WorldGridObject, b: WorldGridObject) -> bool:
		return a.id < b.id
	)
	return result

func is_empty() -> bool:
	return _objects.is_empty()

func clear() -> void:
	_cells.clear()
	_objects.clear()
	_next_id = 1
	changed.emit()

# 添加一个已经填好 cells/anchor/footprint 的对象；id 由这里分配。
func add_object(obj: WorldGridObject) -> bool:
	if obj == null or obj.cells.is_empty():
		return false
	for cell in obj.cells:
		if has_bounds() and not is_inside(cell):
			return false
		if _cells.has(cell):
			return false
	obj.scene_id = scene_id
	obj.id = _claim_id(0)
	_objects[obj.id] = obj
	for cell in obj.cells:
		_cells[cell] = obj
	changed.emit()
	return true

func remove_object(obj: WorldGridObject) -> bool:
	if obj == null or not _objects.has(obj.id):
		return false
	for cell in obj.cells:
		if _cells.get(cell) == obj:
			_cells.erase(cell)
	_objects.erase(obj.id)
	changed.emit()
	return true

func remove_at_cell(cell: Vector2i) -> bool:
	var obj := occupant_at(cell)
	if obj == null:
		return false
	return remove_object(obj)

func _claim_id(preferred: int) -> int:
	if preferred > 0 and not _objects.has(preferred):
		_next_id = maxi(_next_id, preferred + 1)
		return preferred
	var id := _next_id
	_next_id += 1
	return id

# ==================== 序列化 ====================
func to_dict() -> Dictionary:
	var object_list: Array = []
	for obj in get_objects():
		object_list.append(obj.to_dict())
	return {
		"next_id": _next_id,
		"bounds": [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y],
		"objects": object_list,
	}

func from_dict(data: Dictionary) -> void:
	_cells.clear()
	_objects.clear()
	_next_id = maxi(1, int(data.get("next_id", 1)))

	var bounds_data: Variant = data.get("bounds", null)
	if bounds_data is Array and bounds_data.size() >= 4:
		bounds = Rect2i(
			int(bounds_data[0]), int(bounds_data[1]),
			int(bounds_data[2]), int(bounds_data[3])
		)
	else:
		bounds = Rect2i()

	var object_list: Variant = data.get("objects", [])
	if object_list is Array:
		for entry in object_list:
			if entry is Dictionary:
				_restore_object(entry)
	changed.emit()

func _restore_object(entry: Dictionary) -> void:
	var obj := WorldGridObject.new()
	obj.scene_id = scene_id
	obj.item_id = int(entry.get("item_id", 0))
	obj.kind = StringName(String(entry.get("kind", "furniture")))
	obj.anchor = Vector2i(int(entry.get("anchor_x", 0)), int(entry.get("anchor_y", 0)))
	obj.footprint = Vector2i(
		maxi(1, int(entry.get("footprint_x", 1))),
		maxi(1, int(entry.get("footprint_y", 1)))
	)
	obj.mirrored = bool(entry.get("mirrored", false))
	var meta_data: Variant = entry.get("meta", {})
	if meta_data is Dictionary:
		obj.meta = meta_data.duplicate(true)

	var data_path := String(entry.get("data_path", ""))
	if not data_path.is_empty() and ResourceLoader.exists(data_path):
		obj.data = load(data_path)
		obj.data_path = data_path

	var cell_list: Variant = entry.get("cells", [])
	if cell_list is Array:
		for cell_entry in cell_list:
			if cell_entry is Array and cell_entry.size() >= 2:
				obj.cells.append(Vector2i(int(cell_entry[0]), int(cell_entry[1])))
	if obj.cells.is_empty():
		_fill_cells_from_footprint(obj)

	obj.id = _claim_id(int(entry.get("id", 0)))
	_objects[obj.id] = obj
	for cell in obj.cells:
		_cells[cell] = obj

func _fill_cells_from_footprint(obj: WorldGridObject) -> void:
	var size := Vector2i(obj.footprint.y, obj.footprint.x) if obj.mirrored else obj.footprint
	for dx in range(maxi(1, size.x)):
		for dy in range(maxi(1, size.y)):
			obj.cells.append(obj.anchor + Vector2i(dx, dy))
