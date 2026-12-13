# npc_profile.gd
# NPC 身份数据：区分持久身份与临时身份，以及行为/生命周期类型。
class_name NpcProfile
extends Resource

enum Kind {
	WANDERER,   # 随机路人
	DINER,      # 随机食客
	LODGER,     # 随机住客
	COMPANION,  # 持久随行 NPC：跟随某个 Diner 出现/消失，可被玩家转化
	WORKER,     # 持久员工 NPC
}

@export var npc_id: StringName = &""
@export var display_name: String = ""
@export var kind: Kind = Kind.WANDERER
@export var appearance: CharacterAppearance

# 持久身份与临时身份分开：
# - persistent=true：有稳定 npc_id，玩家关系/转化状态需要保存
# - persistent=false：随机路人/食客/住客，目标完成后可以重新生成
@export var persistent: bool = false

# 生命周期绑定：
# companion 使用 host_npc_id 跟随一个 Diner；Diner 离开时 companion 一起离开。
@export var host_npc_id: StringName = &""
@export var follows_diner: bool = false

# 后续玩家互动可将其转化为 PersistentWorker
@export var can_become_worker: bool = false

func is_persistent() -> bool:
	return persistent

func is_companion() -> bool:
	return kind == Kind.COMPANION
