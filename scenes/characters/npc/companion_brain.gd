# companion_brain.gd
# 持久随行 NPC：身份持久化，但活动生命周期跟随 host（通常是 Diner）。
# host 离开/销毁时，自身请求 despawn；身份数据仍保留。
# 后续玩家互动可将其转为 PersistentWorker。
class_name CompanionBrain
extends NpcBrain

@export var follow_distance: float = 44.0
@export var stop_distance: float = 26.0

func setup(p_actor: CharacterBody2D, p_profile: NpcProfile = null, p_host: Node2D = null) -> void:
	super.setup(p_actor, p_profile, p_host)
	if host == null and profile != null and not profile.host_npc_id.is_empty():
		# 实际的 host 查找由 PopulationManager 负责；这里只保留身份信息。
		pass

func tick(_delta: float) -> void:
	move_intent = Vector2.ZERO
	if actor == null:
		return

	if host == null or not is_instance_valid(host):
		# 没有 host 时随行 NPC 不能独立行动；由人口管理器决定是等待还是移除
		wants_despawn = true
		return

	var to_host := host.global_position - actor.global_position
	var distance := to_host.length()
	if distance > follow_distance:
		move_intent = to_host.normalized()
	elif distance < stop_distance:
		move_intent = Vector2.ZERO
