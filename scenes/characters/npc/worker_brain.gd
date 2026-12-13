# worker_brain.gd
# 持久员工占位：后续接 JobBoard / 种地 / 烹饪 / 客栈维护。
class_name WorkerBrain
extends NpcBrain

func tick(_delta: float) -> void:
	move_intent = Vector2.ZERO
