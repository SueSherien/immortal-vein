# character_part_data.gd
# 角色单个外观部件的静态数据。
# 当前素材约定：
# - idle 图：一行方向帧，按 idle_direction_order 从左到右排列
# - walk 图：每行一个方向，每行 walk_frame_count 帧
@tool
class_name CharacterPartData
extends Resource

enum PartSlot {
	HEAD,
	HAIR,
	EYES,
	CLOTH,
}

const DEFAULT_DIRECTIONS: Array[String] = ["s", "sw", "w", "nw", "n", "ne", "e", "se"]
const EYE_DIRECTIONS: Array[String] = ["s", "sw", "w", "e", "se"]
# 坐姿用于餐桌/椅子。等轴测视角下桌子四条边对应四个斜方向。
const SIT_DIRECTIONS: Array[String] = ["sw", "nw", "ne", "se"]
const DEFAULT_WALK_ROWS: Dictionary = {
	"s": 0,
	"sw": 1,
	"w": 2,
	"nw": 3,
	"ne": 5,
	"se": 7,
	"e": 6,
}
# 方向 -> 坐姿帧的起始列。
# 当前 char_human_body_sit_0.png 的帧顺序是 nw / se / ne / sw，每个方向 1 帧。
const DEFAULT_SIT_FRAMES: Dictionary = {
	"sw": 3,
	"se": 1,
	"nw": 0,
	"ne": 2,
}

@export var part_id: StringName = &""
@export var display_name: String = ""
@export var slot: PartSlot = PartSlot.HEAD

# ==================== idle ====================
@export var idle_texture: Texture2D
@export var idle_frame_size: Vector2i = Vector2i(32, 64)
@export var idle_frame_count: int = 1
@export var idle_row: int = 0
@export var idle_direction_order: Array[String] = DEFAULT_DIRECTIONS
@export var idle_speed: float = 5.0

# ==================== walk ====================
@export var walk_texture: Texture2D
@export var walk_frame_size: Vector2i = Vector2i(32, 64)
@export var walk_frame_count: int = 6
# direction -> row；没有列出的方向会回退到 idle_<direction>
@export var walk_direction_rows: Dictionary = DEFAULT_WALK_ROWS
@export var walk_speed: float = 10.0

# ==================== sit ====================
# 坐姿只有 idle（单帧），并且只支持等轴测的四个斜方向 sw/nw/ne/se（对应桌子四条边）。
# 身体坐姿由 Cloth 部件提供；head/hair/eyes 没有 sit 数据时继续用同方向 idle 帧。
@export var sit_texture: Texture2D
@export var sit_frame_size: Vector2i = Vector2i(32, 64)
# 每个方向连续几帧；当前素材每个方向只有 1 帧。
@export var sit_frame_count: int = 1
# 坐姿贴图所在行。
@export var sit_row: int = 0
# 方向 -> 起始列。单帧时就是该方向对应的列。
@export var sit_direction_frames: Dictionary = DEFAULT_SIT_FRAMES

# ==================== 显示 ====================
# 没列出的方向不显示该部件（例如眼睛没有 n / ne / nw）
@export var supported_directions: Array[String] = DEFAULT_DIRECTIONS
@export var tint: Color = Color.WHITE
@export var z_index: int = 0

# ==================== 特殊位置覆盖 ====================
# 常规部件位置由 CharacterVisual 场景里的 Rig 节点决定。
# 只有确实需要偏离 Rig 的特殊部件才启用覆盖。
@export_group("Position Override")
@export var use_position_override: bool = false
@export var sprite_position: Vector2 = Vector2.ZERO
@export var sprite_offset: Vector2 = Vector2.ZERO

func get_direction_index(direction: StringName) -> int:
	return idle_direction_order.find(String(direction))

func supports_direction(direction: StringName) -> bool:
	return supported_directions.has(String(direction))

func get_walk_row(direction: StringName) -> int:
	return int(walk_direction_rows.get(String(direction), -1))

func get_sit_column(direction: StringName) -> int:
	return int(sit_direction_frames.get(String(direction), -1))

func has_sit() -> bool:
	return sit_texture != null and not sit_direction_frames.is_empty()
