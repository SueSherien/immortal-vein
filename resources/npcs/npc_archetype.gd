# npc_archetype.gd
# NPC 模板：用于随机 NPC 生成、主要/特殊 NPC 的默认配置。
# 运行时具体身份仍使用 NpcProfile。
class_name NpcArchetype
extends Resource

@export var archetype_id: StringName = &""
@export var display_name: String = ""
@export var kind: NpcProfile.Kind = NpcProfile.Kind.WANDERER
@export var persistent: bool = false

@export_group("Appearance")
# 固定外观（主要 / 特殊 NPC）
@export var appearance: CharacterAppearance
# 随机外观池（随机 NPC）；为空时使用部件库按 tags 随机
@export var appearance_pool: Array[CharacterAppearance] = []
@export var appearance_tags: Array[StringName] = []
@export var name_pool: Array[String] = []

@export_group("Behavior")
# 优先使用 brain_scene；为空时由 NpcBrainFactory 按 kind 创建
@export var brain_scene: PackedScene
@export var tags: Array[StringName] = []
