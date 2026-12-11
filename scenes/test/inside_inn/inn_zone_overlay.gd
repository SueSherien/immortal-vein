# inn_zone_overlay.gd
# 客栈区域显示：蓝色可建造范围、黄色默认地板、红色入口/出口。
# 绘制在木地板之上（z 由场景决定），坐标按菱形地图格处理。
# 拜访模式下只保留红色入口提示，编辑辅助（蓝色范围 / 黄色默认地板）隐藏。
extends Node2D

const ZONE_FILL := Color(0.22, 0.48, 0.95, 0.05)
const ZONE_LINE := Color(0.45, 0.72, 1.0, 0.85)
const DEFAULT_FILL := Color(0.95, 0.78, 0.25, 0.22)
const DEFAULT_LINE := Color(1.0, 0.86, 0.35, 0.9)
const ENTRANCE_FILL := Color(0.95, 0.22, 0.22, 0.45)
const ENTRANCE_LINE := Color(1.0, 0.55, 0.5, 0.95)
const KITCHEN_FILL := Color(0.20, 0.45, 0.95, 0.28)
const KITCHEN_LINE := Color(0.45, 0.72, 1.0, 0.9)
const OPERATING_FILL := Color(1.0, 0.55, 0.15, 0.30)
const OPERATING_LINE := Color(1.0, 0.72, 0.32, 0.95)

var edit_guides_visible: bool = true
var show_default_floor: bool = true
var zone_mode: bool = false
var zone_filter: int = 0

var _layer: TileMapLayer = null

func configure(layer: TileMapLayer) -> void:
	_layer = layer
	queue_redraw()

func _draw() -> void:
	if not _layer or not _layer.tile_set:
		return

	if edit_guides_visible:
		_draw_build_zone()
		if show_default_floor:
			_draw_default_floor()
	if zone_mode:
		_draw_zones()
	_draw_entrance()

func _draw_build_zone() -> void:
	var rect := InnManager.BUILD_ZONE
	var top := _cell_center(rect.position) + Vector2(0, -8)
	var right := _cell_center(Vector2i(rect.end.x - 1, rect.position.y)) + Vector2(16, 0)
	var bottom := _cell_center(rect.end - Vector2i.ONE) + Vector2(0, 8)
	var left := _cell_center(Vector2i(rect.position.x, rect.end.y - 1)) + Vector2(-16, 0)
	var points := PackedVector2Array([top, right, bottom, left])

	draw_colored_polygon(points, ZONE_FILL)
	var outline := points.duplicate()
	outline.append(top)
	draw_polyline(outline, ZONE_LINE, 1.0, true)

func _draw_default_floor() -> void:
	var rect := InnManager.DEFAULT_FLOOR_RECT
	for v in range(rect.position.y, rect.end.y):
		for u in range(rect.position.x, rect.end.x):
			var points := _cell_diamond(Vector2i(u, v))
			draw_colored_polygon(points, DEFAULT_FILL)
			var outline := points.duplicate()
			outline.append(points[0])
			draw_polyline(outline, DEFAULT_LINE, 1.0, true)

func _draw_zones() -> void:
	for cell in InnManager.zones.keys():
		var zone: int = int(InnManager.zones[cell])
		if zone_filter != InnManager.Zone.NONE and zone != zone_filter:
			continue
		var fill := KITCHEN_FILL
		var line := KITCHEN_LINE
		if zone == InnManager.Zone.OPERATING:
			fill = OPERATING_FILL
			line = OPERATING_LINE
		var points := _cell_diamond(cell)
		draw_colored_polygon(points, fill)
		var outline := points.duplicate()
		outline.append(points[0])
		draw_polyline(outline, line, 1.0, true)

func _draw_entrance() -> void:
	var rect := InnManager.ENTRANCE_RECT
	for v in range(rect.position.y, rect.end.y):
		for u in range(rect.position.x, rect.end.x):
			var points := _cell_diamond(Vector2i(u, v))
			draw_colored_polygon(points, ENTRANCE_FILL)
			var outline := points.duplicate()
			outline.append(points[0])
			draw_polyline(outline, ENTRANCE_LINE, 1.0, true)

func _cell_center(cell: Vector2i) -> Vector2:
	return _layer.map_to_local(InnManager.diamond_to_map_cell(cell))

func _cell_diamond(cell: Vector2i) -> PackedVector2Array:
	var center := _cell_center(cell)
	return PackedVector2Array([
		center + Vector2(0, -8),
		center + Vector2(16, 0),
		center + Vector2(0, 8),
		center + Vector2(-16, 0),
	])
