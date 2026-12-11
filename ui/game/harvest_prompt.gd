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

	var playerGrid = FarmManager.world_to_cell(referenceLayer.to_local(player.global_position))
	var foundPosition = _findMatureCrop(playerGrid)

	if foundPosition != Vector2i(-1, -1):
		targetPosition = foundPosition
		if not visible:
			visible = true

		var worldPosition = FarmManager.vertex_to_global(targetPosition)
		global_position = worldPosition + Vector2(0, -60)

		if Input.is_action_just_pressed("ui_accept"):
			_harvestCrop()
	else:
		if visible:
			visible = false
		targetPosition = Vector2i(-1, -1)

# ==================== 检测 ====================
# 使用与种植范围相同的菱形 3×3 顶点，取距离玩家最近的成熟作物
func _findMatureCrop(playerGrid: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := INF
	for vertex in FarmManager.get_planting_vertices(playerGrid):
		if not farmManager.isCropMature(vertex):
			continue
		if not FarmManager.is_vertex_within_planting_range(playerGrid, vertex):
			continue
		var distance := FarmManager.vertex_to_global(vertex).distance_squared_to(player.global_position)
		if distance < best_distance:
			best_distance = distance
			best = vertex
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

	var drop_position := FarmManager.vertex_to_global(targetPosition)
	var result = farmManager.harvestCrop(targetPosition)

	if not result.is_empty():
		# 作物先消失，成品先落地，再由玩家的吸附层吸到身上
		player.drop_item_on_ground(result["item"], int(result["count"]), drop_position, false)
	visible = false
	targetPosition = Vector2i(-1, -1)

	isHarvesting = false
