# diner_spawn_point.gd
# 食客入口标记：当前在客栈内部使用；主地图同名节点预留给跨场景步行入场。
class_name DinerSpawnPoint
extends Marker2D

# 客栈内部用于寻路的入口格；(-9999,-9999) 表示由场景协调器自动填充。
@export var spawn_cell: Vector2i = Vector2i(-9999, -9999)

func is_configured() -> bool:
	return spawn_cell.x != -9999
