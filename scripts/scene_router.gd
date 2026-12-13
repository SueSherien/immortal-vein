# scene_router.gd
# 场景路由（Autoload: SceneRouter）
# 统一处理主地图与客栈之间的切换，并记录返回主地图时的出生点。
extends Node

const WORLD_SCENE: String = "res://scenes/test/testworld/testworld.tscn"
const INN_SCENE: String = "res://scenes/test/inside_inn/inside_inn.tscn"

enum InnMode {
	EDIT,   # 装修编辑模式：无角色，上帝视角
	VISIT,  # 拜访模式：操控角色在客栈内走动
}

enum ReturnSpawn {
	TOOL_SHED,  # 从装修编辑器返回：出生在工具棚旁
	INN_PORTAL, # 从客栈内部返回：出生在主地图红色区域旁
}

# 本次进入客栈的模式
var inn_mode: int = InnMode.EDIT

# 返回主地图时的出生点
var return_spawn: int = ReturnSpawn.TOOL_SHED

# 防止一次输入触发多次场景切换
var _transitioning: bool = false

func enter_inn_edit() -> void:
	inn_mode = InnMode.EDIT
	return_spawn = ReturnSpawn.TOOL_SHED
	_change_scene(INN_SCENE)

func enter_inn_visit() -> void:
	inn_mode = InnMode.VISIT
	return_spawn = ReturnSpawn.INN_PORTAL
	_change_scene(INN_SCENE)

func exit_inn() -> void:
	_change_scene(WORLD_SCENE)

func _change_scene(path: String) -> void:
	if _transitioning:
		return
	_transitioning = true
	# 入口区域是在物理回调里触发的；直接换场景会在物理回调中移除碰撞体，
	# 这里延迟到空闲帧再执行，避免 Godot 报 CollisionObject 移除错误。
	call_deferred("_change_scene_deferred", path)
	# 场景切换在帧末完成，等两帧后再解锁，避免同一次输入重复触发
	await get_tree().process_frame
	await get_tree().process_frame
	_transitioning = false

func _change_scene_deferred(path: String) -> void:
	var error := get_tree().change_scene_to_file(path)
	if error != OK:
		_transitioning = false
		push_error("SceneRouter: 无法切换场景 %s，错误码 %d" % [path, error])

# 读取并清空「返回主地图出生点」标记
func consume_return_spawn() -> int:
	var spawn := return_spawn
	return_spawn = ReturnSpawn.TOOL_SHED
	return spawn
