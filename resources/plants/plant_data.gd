# plant_data.gd
# 作物数据资源 - 定义作物生长参数、贴图和显示偏移
extends Resource
class_name PlantData

# 生长图集横向固定 4 等分（4 个生长阶段）
const GROWTH_COLUMNS: int = 4

enum HarvestType {
	ONE_TIME,  # 收获一次后消失
	REGROW,    # 收获后重新生长
}

# ==================== 生长贴图 ====================
# 完整生长图集：横向固定 4 列，纵向按 frameHeight 自动切行。
@export var growthTexture: Texture2D:
	get:
		return _growth_texture
	set(value):
		_growth_texture = value
		notify_property_list_changed()
		_rebuild_stages()

var _growth_texture: Texture2D = null

# 每行像素高度；行数 = 图集高度 / frameHeight（向下取整）。
@export_range(1, 4096, 1) var frameHeight: int = 48:
	get:
		return _frame_height
	set(value):
		_frame_height = maxi(1, value)
		notify_property_list_changed()
		_rebuild_stages()

var _frame_height: int = 48

# 该植物实际使用的行号（0 = 第一行）。
@export var rowIndex: int = 0:
	get:
		return _row_index
	set(value):
		_row_index = maxi(0, value)
		_rebuild_stages()

var _row_index: int = 0

var growthStageTextures: Array[Texture2D] = []

# ==================== 生长参数 ====================
# 从第 0 阶段长到成熟需要的天数
@export_range(1, 365, 1) var growthDays: int = 4
# 每天推进的生长进度（可用于加速 / 调试）
@export_range(1, 10, 1) var growthMultiplier: int = 1
@export var harvestType: HarvestType = HarvestType.ONE_TIME
# 再生作物收获后到再次成熟需要的天数
@export_range(0, 365, 1) var regrowthDays: int = 3

# 成熟后经过多少天开始枯萎；0 = 不枯萎
@export_range(0, 365, 1) var witherAfterDays: int = 0

# ==================== 收获产物 ====================
@export var harvestItem: ItemData
@export_range(1, 99, 1) var harvestCount: int = 1

# ==================== 枯萎贴图 ====================
@export var witheredTexture: Texture2D

# ==================== 显示偏移 ====================
@export var yOffset: int = 0

# ==================== Atlas 分割 ====================
# 自动计算图集能切出多少行完整行
func getRowCount() -> int:
	if _growth_texture == null or _frame_height <= 0:
		return 0
	return _growth_texture.get_height() / _frame_height

func _rebuild_stages() -> void:
	growthStageTextures.clear()
	if _growth_texture == null or _frame_height <= 0:
		return

	var rows := getRowCount()
	if rows <= 0:
		return

	# 行号越界时使用最后一行，避免运行时没有贴图
	var row := clampi(_row_index, 0, rows - 1)
	var frame_width := float(_growth_texture.get_width()) / float(GROWTH_COLUMNS)
	var frame_y := float(row * _frame_height)

	for i in range(GROWTH_COLUMNS):
		var stage_atlas := AtlasTexture.new()
		stage_atlas.atlas = _growth_texture
		stage_atlas.region = Rect2(
			float(i) * frame_width,
			frame_y,
			frame_width,
			float(_frame_height)
		)
		growthStageTextures.append(stage_atlas)

# 检查器里根据图集高度自动限制行号范围
func _validate_property(property: Dictionary) -> void:
	if property.name == "rowIndex":
		var rows := getRowCount()
		property.hint = PROPERTY_HINT_RANGE
		property.hint_string = "0,%d,1" % maxi(0, rows - 1)

# ==================== 查询方法 ====================
func getStageTexture(stage: int) -> Texture2D:
	if stage >= 0 and stage < growthStageTextures.size():
		return growthStageTextures[stage]
	return null

func getStageCount() -> int:
	return GROWTH_COLUMNS

# ==================== 工具方法 ====================
func isValid() -> bool:
	return _growth_texture != null \
		and growthStageTextures.size() == GROWTH_COLUMNS \
		and harvestItem != null
