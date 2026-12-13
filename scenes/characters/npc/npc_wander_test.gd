extends Node2D

const NPC_SCENE: PackedScene = preload("res://scenes/characters/npc/npc_actor.tscn")
const DEFAULT_APPEARANCE_PATH: String = "res://resources/characters/appearances/player_default.tres"

func _ready() -> void:
	var base := load(DEFAULT_APPEARANCE_PATH) as CharacterAppearance
	if base == null:
		return
	var hairs := CharacterPartCatalog.get_parts(CharacterPartData.PartSlot.HAIR)
	var eyes := CharacterPartCatalog.get_parts(CharacterPartData.PartSlot.EYES)

	var wander_positions := [Vector2(220, 330), Vector2(480, 360), Vector2(740, 330)]
	for i in range(wander_positions.size()):
		var profile := _make_profile(
			NpcProfile.Kind.WANDERER,
			"wanderer_%d" % i,
			"路人 %d" % (i + 1),
			_make_appearance(base, hairs, eyes, i),
			false
		)
		_spawn(profile, wander_positions[i], Vector2(2.5, 2.5))

	# Diner + persistent companion：companion 与 diner 同生命周期出现/消失
	var diner_profile := _make_profile(
		NpcProfile.Kind.DINER,
		"diner_debug",
		"食客",
		_make_appearance(base, hairs, eyes, 1),
		false
	)
	var diner := _spawn(diner_profile, Vector2(400, 470), Vector2(2.0, 2.0))

	var companion_profile := _make_profile(
		NpcProfile.Kind.COMPANION,
		"companion_debug",
		"随行客",
		_make_appearance(base, hairs, eyes, 2),
		true
	)
	companion_profile.host_npc_id = &"diner_debug"
	companion_profile.follows_diner = true
	companion_profile.can_become_worker = true
	var companion: NpcActor = NPC_SCENE.instantiate()
	companion.profile = companion_profile
	companion.host_actor = diner
	companion.position = Vector2(300, 470)
	companion.visual_scale = Vector2(2.0, 2.0)
	add_child(companion)

func _make_profile(kind: NpcProfile.Kind, id: String, display_name: String, appearance: CharacterAppearance, persistent: bool) -> NpcProfile:
	var profile := NpcProfile.new()
	profile.kind = kind
	profile.npc_id = StringName(id)
	profile.display_name = display_name
	profile.appearance = appearance
	profile.persistent = persistent
	return profile

func _make_appearance(base: CharacterAppearance, hairs: Array[CharacterPartData], eyes: Array[CharacterPartData], index: int) -> CharacterAppearance:
	var appearance := base.duplicate() as CharacterAppearance
	if not hairs.is_empty():
		appearance.hair = hairs[index % hairs.size()]
	if not eyes.is_empty():
		appearance.eyes = eyes[index % eyes.size()]
	return appearance

func _spawn(profile: NpcProfile, position: Vector2, scale: Vector2) -> NpcActor:
	var npc: NpcActor = NPC_SCENE.instantiate()
	npc.profile = profile
	npc.position = position
	npc.visual_scale = scale
	add_child(npc)
	return npc
