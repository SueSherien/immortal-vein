# character_pose_preset.gd
# 角色姿态组装预设：
# - 定义各个 AnimatedSprite2D 的层级顺序
# - 定义该姿态下要隐藏的部件
# - 是否使用 suit 的 sit 上下半身拆分
class_name CharacterPosePreset
extends Resource

@export var pose_id: StringName = &""
# 节点名顺序，从下到上
@export var layer_order: Array[StringName] = []
# 该姿态下隐藏的节点名
@export var hide_nodes: Array[StringName] = []
# 坐姿层级偏移（相对于桌子 z 基准）；键为部件节点名
@export var layer_z: Dictionary = {}
