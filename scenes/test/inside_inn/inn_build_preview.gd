# inn_build_preview.gd
# 鼠标悬停格子的放置预览，绘制在所有墙体之上。
# 可放置物品可能占多格，因此支持一次高亮多个格子。
extends Node2D

const FLOOR_VALID := Color(0.35, 1.0, 0.45, 0.28)
const FLOOR_INVALID := Color(1.0, 0.3, 0.3, 0.25)
const WALL_VALID := Color(1.0, 0.78, 0.3, 0.28)
const WALL_INVALID := Color(1.0, 0.3, 0.3, 0.25)
const LINE_VALID := Color(0.8, 1.0, 0.8, 0.95)
const LINE_INVALID := Color(1.0, 0.5, 0.5, 0.95)
const LINE_WALL := Color(1.0, 0.9, 0.55, 0.95)

var _layer: TileMapLayer = null
var _cells: Array[Vector2i] = []
var _valid: bool = false
var _is_wall: bool = false
var _active: bool = false
var _is_delete: bool = false

func configure(layer: TileMapLayer) -> void:
	_layer = layer
	queue_redraw()

func set_preview(cell: Vector2i, valid: bool, is_wall: bool, active: bool) -> void:
	var cells: Array[Vector2i] = [cell]
	set_preview_cells(cells, valid, is_wall, active)

func set_preview_cells(cells: Array[Vector2i], valid: bool, is_wall: bool, active: bool, is_delete: bool = false) -> void:
	_cells = cells
	_valid = valid
	_is_wall = is_wall
	_active = active
	_is_delete = is_delete
	queue_redraw()

func _draw() -> void:
	if not _active or not _layer or not _layer.tile_set:
		return

	var fill := FLOOR_INVALID
	var line := LINE_INVALID
	if _is_delete:
		fill = Color(1.0, 0.3, 0.3, 0.3)
		line = Color(1.0, 0.6, 0.6, 0.95)
	elif _valid:
		if _is_wall:
			fill = WALL_VALID
			line = LINE_WALL
		else:
			fill = FLOOR_VALID
			line = LINE_VALID

	for cell in _cells:
		var center := _layer.map_to_local(InnManager.diamond_to_map_cell(cell))
		var points := PackedVector2Array([
			center + Vector2(0, -8),
			center + Vector2(16, 0),
			center + Vector2(0, 8),
			center + Vector2(-16, 0),
		])
		draw_colored_polygon(points, fill)
		var outline := points.duplicate()
		outline.append(points[0])
		draw_polyline(outline, line, 2.0, true)
