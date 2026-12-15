# character_appearance.gd
# 一套角色外观：头部 / 前发 / 后发 / 眼睛 / 服装（suit）。
# - 前发提供 hide_slots=[BACK_HAIR] 时视为套发，后发不需要设置
# - 服装只有 suit 一类，不再区分上装、下装、鞋子
@tool
class_name CharacterAppearance
extends Resource

@export var head: CharacterPartData
@export var hair: CharacterPartData
@export var back_hair: CharacterPartData
@export var eyes: CharacterPartData
@export var suit: CharacterPartData

# 整体缩放/染色；部件自身也可以有 tint
@export var scale: Vector2 = Vector2.ONE
@export var tint: Color = Color.WHITE

func get_part(slot: CharacterPartData.PartSlot) -> CharacterPartData:
	match slot:
		CharacterPartData.PartSlot.HEAD:
			return head
		CharacterPartData.PartSlot.HAIR:
			return hair
		CharacterPartData.PartSlot.BACK_HAIR:
			return back_hair
		CharacterPartData.PartSlot.EYES:
			return eyes
		CharacterPartData.PartSlot.SUIT:
			return suit
	return null

func get_suit() -> CharacterPartData:
	return suit

func is_hair_full_set() -> bool:
	return hair != null and hair.hides_slot(CharacterPartData.PartSlot.BACK_HAIR)

func hides_slot(slot: CharacterPartData.PartSlot) -> bool:
	if hair != null and hair.hides_slot(slot):
		return true
	var suit_part := get_suit()
	if suit_part != null and suit_part.hides_slot(slot):
		return true
	return false
