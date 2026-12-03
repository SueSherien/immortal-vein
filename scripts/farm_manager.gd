# farm_manager.gd
# 全局农场管理器 - 管理作物种植、生长、收获
extends Node

class CropData:
	var position: Vector2i
	var plantData: PlantData
	var currentStage: int = 0
	var growthProgress: int = 0
	var isMature: bool = false
	var isWithered: bool = false
	var cropNode: Node2D
	var harvestCount: int = 0

signal cropPlanted(position: Vector2i)
signal cropHarvested(position: Vector2i)
signal cropWithered(position: Vector2i)

var cropMap: Dictionary = {}

var plantableLayers: Array[War3TileMapLayer] = []
var referenceLayer: TileMapLayer = null
var tilemapLayer: War3TileMapLayer = null

var cropsContainer: Node2D

const CROP_SCENE = "res://scenes/objects/plants/crop.tscn"
const PLANTABLE_LAYER_NAMES: Array[String] = ["FieldDry", "Field", "Dirt", "Grass"]

# ==================== 初始化 ====================
func _ready():
	if not TimeManager.dayEnded.is_connected(_onDayEnd):
		TimeManager.dayEnded.connect(_onDayEnd)
	call_deferred("_deferredSetup")

func _deferredSetup():
	await get_tree().process_frame
	_setupReferences()

func _setupReferences():
	var root = get_tree().current_scene
	if not root:
		root = get_tree().root

	var allLayers: Array[War3TileMapLayer] = []
	_collectWar3Layers(root, allLayers)

	if allLayers.is_empty():
		return

	plantableLayers.clear()
	for layerName in PLANTABLE_LAYER_NAMES:
		for layer in allLayers:
			if layer.name == layerName and not plantableLayers.has(layer):
				plantableLayers.append(layer)
	if plantableLayers.is_empty():
		plantableLayers = allLayers.duplicate()

	for layer in plantableLayers:
		if not layer.has_all_corner_layers():
			layer.build_all_layers()

	referenceLayer = null
	for layer in plantableLayers:
		var subLayers = layer.get_corner_layers()
		if not subLayers.is_empty() and subLayers[0] is TileMapLayer:
			referenceLayer = subLayers[0]
			tilemapLayer = layer
			break

	if not referenceLayer:
		return

	cropsContainer = root.find_child("Crops", true, false)
	if not cropsContainer:
		cropsContainer = Node2D.new()
		cropsContainer.name = "Crops"
		root.add_child(cropsContainer)

func _collectWar3Layers(node: Node, out: Array[War3TileMapLayer]):
	for child in node.get_children():
		if child is War3TileMapLayer:
			out.append(child)
		_collectWar3Layers(child, out)

# ==================== 地形检测 ====================
func isPlantable(gridPosition: Vector2i) -> bool:
	if plantableLayers.is_empty():
		return false

	var foundPlantable := false

	for war3Layer in plantableLayers:
		if not is_instance_valid(war3Layer):
			continue
		var subLayers = war3Layer.get_corner_layers()
		for sub in subLayers:
			if not is_instance_valid(sub):
				continue
			var tileData = sub.get_cell_tile_data(gridPosition)
			if not tileData:
				continue
			var groundType = tileData.get_custom_data("ground_type")
			if groundType == "dry_field" or groundType == "wet_field":
				foundPlantable = true
			else:
				return false

	return foundPlantable

# ==================== 距离检测 ====================
func isWithinRange(playerGrid: Vector2i, targetGrid: Vector2i) -> bool:
	var dx = targetGrid.x - playerGrid.x
	var dy = targetGrid.y - playerGrid.y
	return (
		(dx == -2 and dy == 0) or
		(dx == -1 and dy == -1) or
		(dx == -1 and dy == 1) or
		(dx == 0 and dy == -2) or
		(dx == 0 and dy == 2) or
		(dx == 1 and dy == -1) or
		(dx == 1 and dy == 1) or
		(dx == 2 and dy == 0)
	)

# ==================== 种植 ====================
func plantCrop(gridPosition: Vector2i, plantData: PlantData) -> bool:
	if cropMap.has(gridPosition):
		return false
	if not plantData or not referenceLayer:
		return false
	if plantData.growthStageTextures.is_empty():
		return false

	var crop = CropData.new()
	crop.position = gridPosition
	crop.plantData = plantData

	crop.cropNode = _createCropNode(gridPosition, plantData, 0)
	if not crop.cropNode:
		return false

	cropMap[gridPosition] = crop
	cropPlanted.emit(gridPosition)
	return true

func _createCropNode(gridPosition: Vector2i, plantData: PlantData, stage: int) -> Node2D:
	var scene = load(CROP_SCENE)
	if not scene:
		return null

	var instance = scene.instantiate() as Node2D
	if not instance:
		return null

	if cropsContainer:
		cropsContainer.add_child(instance)
	else:
		get_tree().current_scene.add_child(instance)

	instance.global_position = referenceLayer.to_global(referenceLayer.map_to_local(gridPosition))

	# 交给 crop.gd 负责贴图与底部对齐
	if instance.has_method("setStageTexture"):
		var texture = plantData.getStageTexture(stage)
		instance.setStageTexture(texture, plantData.yOffset)
	if instance.has_method("setGridPosition"):
		instance.setGridPosition(gridPosition)

	return instance

# ==================== 生长 ====================
func _onDayEnd():
	for position in cropMap.keys():
		var crop = cropMap[position]
		if crop.isWithered or crop.isMature:
			continue

		crop.growthProgress += 1

		if crop.growthProgress >= crop.plantData.growthDays:
			crop.isMature = true
			crop.currentStage = 3
			_updateDisplay(position)
		else:
			var newStage = _calculateStage(crop)
			if newStage != crop.currentStage:
				crop.currentStage = newStage
				_updateDisplay(position)

func _calculateStage(crop: CropData) -> int:
	var ratio = float(crop.growthProgress) / float(crop.plantData.growthDays)
	if ratio >= 0.75:
		return 2
	elif ratio >= 0.4:
		return 1
	return 0

func _updateDisplay(gridPosition: Vector2i):
	var crop = cropMap.get(gridPosition)
	if not crop or not crop.cropNode:
		return

	var texture: Texture2D
	if crop.isWithered:
		texture = crop.plantData.witheredTexture
	elif crop.isMature:
		texture = crop.plantData.getStageTexture(3)
	else:
		texture = crop.plantData.getStageTexture(crop.currentStage)

	if texture and crop.cropNode.has_method("setStageTexture"):
		crop.cropNode.setStageTexture(texture, crop.plantData.yOffset)

# ==================== 收获 ====================
func harvestCrop(gridPosition: Vector2i) -> ItemData:
	var crop = cropMap.get(gridPosition)
	if not crop or not crop.isMature:
		return null

	var item = crop.plantData.harvestItem
	if not item:
		return null

	if crop.plantData.harvestType == 0:
		_removeCrop(gridPosition)
	else:
		crop.isMature = false
		crop.growthProgress = 1
		crop.currentStage = 1
		crop.harvestCount += 1
		_updateDisplay(gridPosition)

	cropHarvested.emit(gridPosition)
	return item

func _removeCrop(gridPosition: Vector2i):
	var crop = cropMap.get(gridPosition)
	if crop:
		if crop.cropNode:
			crop.cropNode.queue_free()
		cropMap.erase(gridPosition)

# ==================== 铲除枯萎 ====================
func removeWithered(gridPosition: Vector2i) -> bool:
	var crop = cropMap.get(gridPosition)
	if crop and crop.isWithered:
		_removeCrop(gridPosition)
		return true
	return false

# ==================== 查询接口 ====================
func hasCrop(gridPosition: Vector2i) -> bool:
	return cropMap.has(gridPosition)

func isCropMature(gridPosition: Vector2i) -> bool:
	var crop = cropMap.get(gridPosition)
	return crop != null and crop.isMature

func isCropWithered(gridPosition: Vector2i) -> bool:
	var crop = cropMap.get(gridPosition)
	return crop != null and crop.isWithered

func getCropAt(gridPosition: Vector2i) -> CropData:
	return cropMap.get(gridPosition, null)

func getAllCrops() -> Dictionary:
	return cropMap

func getCropCount() -> int:
	return cropMap.size()
