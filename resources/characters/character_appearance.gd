# character_appearance.gd
# 一套角色外观：四部件 + 整体表现参数。
# 部件本身是 CharacterPartData，外观只负责组合。
@tool
class_name CharacterAppearance
extends Resource

@export var head: CharacterPartData
@export var hair: CharacterPartData
@export var eyes: CharacterPartData
@export var cloth: CharacterPartData

# 整体缩放/染色；部件自身也可以有 tint
@export var scale: Vector2 = Vector2.ONE
@export var tint: Color = Color.WHITE

func get_part(slot: CharacterPartData.PartSlot) -> CharacterPartData:
	match slot:
		CharacterPartData.PartSlot.HEAD:
			return head
		CharacterPartData.PartSlot.HAIR:
			return hair
		CharacterPartData.PartSlot.EYES:
			return eyes
		CharacterPartData.PartSlot.CLOTH:
			return cloth
	return null
