# harvest_prompt.gd
# 收获提示 UI - 玩家靠近成熟作物时显示提示
extends Control

@onready var panel: Panel = $Panel
@onready var label: Label = $Panel/Label

var targetPosition: Vector2i = Vector2i(-1, -1)
var referenceLayer: TileMapLayer = null
var player: Player = null
var farmManager: FarmManager = null

var detectionRange: int = 1
var isHarvesting: bool = false

# ==================== 生命周期 ====================
func _ready():
	visible = false
	call_deferred("_deferredSetup")

func _deferredSetup():
	await get_tree().process_frame
	_setupReferences()

func _setupReferences():
	var root = get_tree().current_scene
	if not root:
		root = get_tree().root

	farmManager = FarmManager
	if not farmManager:
		return

	if farmManager.referenceLayer == null:
		await get_tree().process_frame
	if farmManager.referenceLayer == null:
		return

	referenceLayer = farmManager.referenceLayer

	player = _findPlayer(root)
	if not player:
		return

func _findPlayer(node: Node) -> Player:
	for child in node.get_children():
		if child is Player:
			return child
		var found = _findPlayer(child)
		if found:
			return found
	return null

# ==================== 主循环 ====================
func _process(_delta):
	if not referenceLayer or not player or not farmManager:
		return

	var playerGrid = referenceLayer.local_to_map(player.global_position)
	var foundPosition = _findMatureCrop(playerGrid)

	if foundPosition != Vector2i(-1, -1):
		targetPosition = foundPosition
		if not visible:
			visible = true

		var worldPosition = referenceLayer.map_to_local(targetPosition)
		global_position = worldPosition + Vector2(0, -60)

		if Input.is_action_just_pressed("ui_accept"):
			_harvestCrop()
	else:
		if visible:
			visible = false
		targetPosition = Vector2i(-1, -1)

# ==================== 检测 ====================
func _findMatureCrop(playerGrid: Vector2i) -> Vector2i:
	for dx in range(-detectionRange, detectionRange + 1):
		for dy in range(-detectionRange, detectionRange + 1):
			var position = playerGrid + Vector2i(dx, dy)
			if farmManager.isCropMature(position):
				return position
	return Vector2i(-1, -1)

# ==================== 收获 ====================
func _harvestCrop():
	if isHarvesting or targetPosition == Vector2i(-1, -1):
		return

	isHarvesting = true

	var harvestItem = farmManager.harvestCrop(targetPosition)

	if harvestItem:
		var added = player.playerInventory.addItem(harvestItem, 1)
		if added:
			visible = false
			targetPosition = Vector2i(-1, -1)
	else:
		visible = false
		targetPosition = Vector2i(-1, -1)

	isHarvesting = false
