# harvest_prompt.gd
# 收获提示 UI - 玩家靠近成熟作物时显示提示
class_name HarvestPrompt
extends Control

@onready var panel: Panel = $Panel
@onready var label: Label = $Panel/Label

var targetPosition: Vector2i = Vector2i(-1, -1)
var referenceLayer: TileMapLayer = null
# 不写死为 Player 类型：避免 Player <-> HarvestPrompt 的循环类依赖
var player = null
var farmManager: FarmManager = null

var isHarvesting: bool = false

# ==================== 生命周期 ====================
func _ready():
	visible = false
	farmManager = FarmManager

# 由玩家显式注入引用，避免递归扫描场景树查找 Player
func configure(p_player, p_reference_layer: TileMapLayer) -> void:
	player = p_player
	referenceLayer = p_reference_layer
	if not player or not referenceLayer or not farmManager:
		visible = false
		targetPosition = Vector2i(-1, -1)

# ==================== 主循环 ====================
func _process(_delta):
	if not referenceLayer or not player or not farmManager:
		return

	var playerGrid = referenceLayer.local_to_map(referenceLayer.to_local(player.global_position))
	var foundPosition = _findMatureCrop(playerGrid)

	if foundPosition != Vector2i(-1, -1):
		targetPosition = foundPosition
		if not visible:
			visible = true

		var worldPosition = referenceLayer.to_global(referenceLayer.map_to_local(targetPosition))
		global_position = worldPosition + Vector2(0, -60)

		if Input.is_action_just_pressed("ui_accept"):
			_harvestCrop()
	else:
		if visible:
			visible = false
		targetPosition = Vector2i(-1, -1)

# ==================== 检测 ====================
# 使用与种植范围相同的菱形 3×3，取最近的成熟作物
func _findMatureCrop(playerGrid: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := 1 << 30
	var center := InnManager.map_cell_to_diamond(playerGrid)
	for position in FarmManager.get_planting_cells(playerGrid):
		if farmManager.isCropMature(position):
			var delta := InnManager.map_cell_to_diamond(position) - center
			var distance = absi(delta.x) + absi(delta.y)
			if distance < best_distance:
				best_distance = distance
				best = position
	return best

# ==================== 收获 ====================
func _harvestCrop():
	if isHarvesting or targetPosition == Vector2i(-1, -1):
		return
	if not player or not player.playerInventory:
		return

	var crop = farmManager.getCropAt(targetPosition)
	if crop == null or crop.plantData == null or crop.plantData.harvestItem == null:
		return

	isHarvesting = true

	var drop_position := referenceLayer.to_global(referenceLayer.map_to_local(targetPosition))
	var result = farmManager.harvestCrop(targetPosition)

	if not result.is_empty():
		# 作物先消失，成品先落地，再由玩家的吸附层吸到身上
		player.drop_item_on_ground(result["item"], int(result["count"]), drop_position, false)
	visible = false
	targetPosition = Vector2i(-1, -1)

	isHarvesting = false
