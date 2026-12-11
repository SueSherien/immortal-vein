# inn_portal.gd
# 主地图上的客栈入口：4×2 红色菱形区域，玩家走上去进入客栈内部（拜访模式）。
class_name InnPortal
extends Node2D

signal entered

const FILL_COLOR := Color(0.95, 0.22, 0.22, 0.42)
const LINE_COLOR := Color(1.0, 0.55, 0.5, 0.95)

func _ready() -> void:
	queue_redraw()

func _draw() -> void:
	# 4×2 菱形区域，以节点原点为中心
	for i in 4:
		for j in 2:
			var center := Vector2(16.0 * (i - j) - 16.0, 8.0 * (i + j) - 16.0)
			var points := PackedVector2Array([
				center + Vector2(0, -8),
				center + Vector2(16, 0),
				center + Vector2(0, 8),
				center + Vector2(-16, 0),
			])
			draw_colored_polygon(points, FILL_COLOR)
			var outline := points.duplicate()
			outline.append(points[0])
			draw_polyline(outline, LINE_COLOR, 1.0, true)

func _on_area_body_entered(body: Node2D) -> void:
	if body is Player:
		entered.emit()
