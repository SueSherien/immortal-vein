# plant_data.gd
# 作物数据资源 - 定义作物生长参数、贴图和显示偏移
extends Resource
class_name PlantData

# ==================== 生长贴图 ====================
@export var growthAtlas: AtlasTexture:
	set(value):
		growthAtlas = value
		if growthAtlas:
			_splitAtlasIntoStages()
		else:
			growthStageTextures = []

var growthStageTextures: Array[Texture2D] = []

# ==================== 生长参数 ====================
@export var growthDays: int = 4
@export var growthMultiplier: int = 1
@export var harvestType: int = 0
@export var regrowthDays: int = 3
@export var seasonRestriction: String = ""

# ==================== 收获产物 ====================
@export var harvestItem: ItemData
@export var harvestCount: int = 1

# ==================== 枯萎贴图 ====================
@export var witheredTexture: Texture2D

# ==================== 显示偏移 ====================
@export var yOffset: int = 0

# ==================== Atlas 分割 ====================
func _splitAtlasIntoStages() -> void:
	if not growthAtlas:
		return

	var sourceTexture: Texture2D = growthAtlas.atlas
	if not sourceTexture:
		return

	var region: Rect2 = growthAtlas.region
	if region == Rect2(0, 0, 0, 0):
		region = Rect2(0, 0, sourceTexture.get_width(), sourceTexture.get_height())

	var stageWidth: float = region.size.x / 4.0
	var stageHeight: float = region.size.y

	if stageWidth < 1.0:
		growthStageTextures = []
		return

	growthStageTextures.clear()

	for i in range(4):
		var subRegion: Rect2 = Rect2(
			region.position.x + i * stageWidth,
			region.position.y,
			stageWidth,
			stageHeight
		)

		var stageAtlas: AtlasTexture = AtlasTexture.new()
		stageAtlas.atlas = sourceTexture
		stageAtlas.region = subRegion
		stageAtlas.filter_clip = growthAtlas.filter_clip
		growthStageTextures.append(stageAtlas)

# ==================== 查询方法 ====================
func getStageTexture(stage: int) -> Texture2D:
	if stage >= 0 and stage < growthStageTextures.size():
		return growthStageTextures[stage]
	return null

func getStageCount() -> int:
	return 4

# ==================== 工具方法 ====================
func isValid() -> bool:
	return not growthStageTextures.is_empty() and harvestItem != null
