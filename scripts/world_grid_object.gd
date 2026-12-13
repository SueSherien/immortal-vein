# world_grid_object.gd
# 世界场景（inn 以外）中的一个占位物记录。
# 这里的“格”统一使用与 inn 相同的菱形格：x 右下、y 左下。
class_name WorldGridObject
extends RefCounted

var id: int = 0
var scene_id: String = ""
var item_id: int = 0
var kind: StringName = &"furniture"   # furniture / plant / decor / ...
var anchor: Vector2i = Vector2i.ZERO
var cells: Array[Vector2i] = []
var footprint: Vector2i = Vector2i.ONE
var mirrored: bool = false
var data: Variant = null               # PlaceableData / PlantData 等
var data_path: String = ""
var meta: Dictionary = {}

func covers(cell: Vector2i) -> bool:
	return cells.has(cell)

func is_plant() -> bool:
	return kind == &"plant"

func to_dict() -> Dictionary:
	var cell_list: Array = []
	for cell in cells:
		cell_list.append([cell.x, cell.y])
	var dict := {
		"id": id,
		"item_id": item_id,
		"kind": String(kind),
		"anchor_x": anchor.x,
		"anchor_y": anchor.y,
		"footprint_x": footprint.x,
		"footprint_y": footprint.y,
		"mirrored": mirrored,
		"cells": cell_list,
		"meta": meta.duplicate(true),
	}
	if not data_path.is_empty():
		dict["data_path"] = data_path
	return dict
