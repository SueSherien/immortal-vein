# npc_brain_factory.gd
# 根据 NpcProfile.Kind 创建对应 Brain。
class_name NpcBrainFactory
extends RefCounted

static func create(profile: NpcProfile) -> NpcBrain:
	var kind := NpcProfile.Kind.WANDERER
	if profile != null:
		kind = profile.kind
	match kind:
		NpcProfile.Kind.DINER:
			return DinerBrain.new()
		NpcProfile.Kind.LODGER:
			return LodgerBrain.new()
		NpcProfile.Kind.COMPANION:
			return CompanionBrain.new()
		NpcProfile.Kind.WORKER:
			return WorkerBrain.new()
		_:
			return WandererBrain.new()
