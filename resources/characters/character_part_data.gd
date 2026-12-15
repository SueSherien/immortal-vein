# character_part_data.gd
# 角色单个外观部件的静态数据。
#
# 标准切图规则：
# - suit / head / hair / back hair 的 stand 图：
#     默认 7 列 × 8 行
#     第 1 列是 idle（每方向 1 帧），第 2 列起是该方向 walk
# - eyes 的 stand 图：
#     默认 6 列 × 10 行
#     前 5 行 idle（每方向 6 帧），后 5 行 walk（每方向 6 帧）
# - suit 的 sit 图：
#     默认 5 列 × 4 行
#     第 1 列 sit_idle，第 2~4 列 sit_eat（每方向 3 帧），
#     第 5 列 sit_lower（每方向 1 帧，用于遮挡）
@tool
class_name CharacterPartData
extends Resource

enum PartSlot {
	HEAD,
	HAIR,       # 前发
	EYES,
	SUIT,       # 整套服装
	BACK_HAIR,  # 后发
}

const DIRECTIONS_8: Array[String] = ["s", "sw", "w", "nw", "n", "ne", "e", "se"]
const DIRECTIONS_4_SIT: Array[String] = ["sw", "nw", "ne", "se"]
const DIRECTIONS_5_EYES: Array[String] = ["s", "sw", "w", "e", "se"]
const DEFAULT_DIRECTIONS: Array[String] = DIRECTIONS_8

@export var part_id: StringName = &""
@export var display_name: String = ""
@export var slot: PartSlot = PartSlot.HEAD

# ==================== 标准切图 ====================
@export_group("Standard Import")
@export var stand_texture: Texture2D
# 0 = 使用按 slot 的默认值
@export var stand_columns: int = 0
@export var stand_rows: int = 0
# suit 专用 sit 图（5 列 × 4 行）
@export var sit_texture: Texture2D
@export var sit_columns: int = 0
@export var sit_rows: int = 0

# 已生成/导入的 SpriteFrames
@export var sprite_frames: SpriteFrames = null            # stand
@export var sit_upper_frames: SpriteFrames = null         # suit sit upper
@export var sit_lower_frames: SpriteFrames = null         # suit sit lower

# 运行时缓存（不序列化）
var _stand_cache: SpriteFrames = null
var _sit_upper_cache: SpriteFrames = null
var _sit_lower_cache: SpriteFrames = null

# ==================== 动画速度 ====================
@export_group("Animation")
@export var idle_speed: float = 5.0
@export var walk_speed: float = 10.0

# ==================== 显示 ====================
@export_group("Display")
@export var supported_directions: Array[String] = DEFAULT_DIRECTIONS
@export var tint: Color = Color.WHITE

@export_group("Position Override")
@export var use_position_override: bool = false
@export var sprite_position: Vector2 = Vector2.ZERO
@export var sprite_offset: Vector2 = Vector2.ZERO

# ==================== 套装 / 资源库 ====================
@export var hide_slots: Array[PartSlot] = []
@export var tags: Array[StringName] = []

func default_stand_columns() -> int:
	match slot:
		PartSlot.SUIT:
			return 7
		PartSlot.HEAD, PartSlot.HAIR, PartSlot.BACK_HAIR:
			return 7
		PartSlot.EYES:
			return 6
	return 1

func default_stand_rows() -> int:
	return 10 if slot == PartSlot.EYES else 8

func default_sit_columns() -> int:
	return 5

func default_sit_rows() -> int:
	return 4

func get_stand_columns() -> int:
	return stand_columns if stand_columns > 0 else default_stand_columns()

func get_stand_rows() -> int:
	return stand_rows if stand_rows > 0 else default_stand_rows()

func get_sit_columns() -> int:
	return sit_columns if sit_columns > 0 else default_sit_columns()

func get_sit_rows() -> int:
	return sit_rows if sit_rows > 0 else default_sit_rows()

func uses_standard_stand() -> bool:
	return stand_texture != null

func uses_standard_sit() -> bool:
	return slot == PartSlot.SUIT and sit_texture != null

# 优先返回已生成的 SpriteFrames；否则按标准图生成。
func get_frames() -> SpriteFrames:
	if sprite_frames != null:
		return sprite_frames
	if _stand_cache != null:
		return _stand_cache
	if uses_standard_stand():
		_stand_cache = CharacterFrameBuilder.build_standard_stand(self)
		return _stand_cache
	return null

func get_sit_upper_frames() -> SpriteFrames:
	if slot != PartSlot.SUIT:
		return get_frames()
	if sit_upper_frames != null:
		return sit_upper_frames
	if _sit_upper_cache != null:
		return _sit_upper_cache
	if uses_standard_sit():
		_sit_upper_cache = CharacterFrameBuilder.build_standard_sit_upper(self)
		return _sit_upper_cache
	return get_frames()

func get_sit_lower_frames() -> SpriteFrames:
	if slot != PartSlot.SUIT:
		return null
	if sit_lower_frames != null:
		return sit_lower_frames
	if _sit_lower_cache != null:
		return _sit_lower_cache
	if uses_standard_sit():
		_sit_lower_cache = CharacterFrameBuilder.build_standard_sit_lower(self)
		return _sit_lower_cache
	return null

func supports_direction(direction: StringName) -> bool:
	return supported_directions.has(String(direction))

func is_full_set() -> bool:
	return not hide_slots.is_empty()

func hides_slot(target: PartSlot) -> bool:
	return hide_slots.has(target)
