# player.gd
# 玩家控制器 - 处理移动、背包、种植交互
class_name Player
extends CharacterBody2D

@onready var bagUi: Control = $GameUI/CanvasLayer/BagUI
@onready var hotBarUi: Control = $GameUI/CanvasLayer/HotBarUI

@export var playerInventory: Inventory

@onready var _bodySprite: AnimatedSprite2D = $Skeleton/Body
@onready var _headSprite: AnimatedSprite2D = $Skeleton/Head
@onready var _eyesSprite: AnimatedSprite2D = $Skeleton/Eyes
@onready var _hairSprite: AnimatedSprite2D = $Skeleton/Hair

var _sprites: Array[AnimatedSprite2D]

var isBagOpen: bool = false
var referenceLayer: TileMapLayer = null
var highlightLayer: TileMapLayer = null
var rangeHighlightLayer: TileMapLayer = null
var farmManager: FarmManager = null

var isSeedSelected: bool = false
const HIGHLIGHT_SOURCE_ID: int = 0
const RANGE_HIGHLIGHT_SOURCE_ID: int = 1
const RANGE_SIZE: int = 1

var _lastRangePlayerGrid: Vector2i = Vector2i(99999, 99999)

# 连续种植状态
var _isPlanting: bool = false
var _lastPlantedGrid: Vector2i = Vector2i(99999, 99999)

var speed: int = 150
var moveDirection: Vector2 = Vector2.ZERO

var _currentAnimation: String = ""
var _facingSuffix: String = "s"
const DIRECTION_SUFFIXES: Array[String] = ["e", "se", "s", "sw", "w", "nw", "n", "ne"]
const EYES_SUPPORTED_SUFFIXES: Array[String] = ["s", "sw", "w", "e", "se"]

# ==================== 初始化 ====================
func _ready():
	farmManager = FarmManager
	_setupHighlightLayer()
	call_deferred("_deferredSetup")
	_sprites = [_bodySprite, _headSprite, _eyesSprite, _hairSprite]
	_playAnimation("idle_s")

	if not playerInventory:
		playerInventory = Inventory.new()
	playerInventory.ensureSlotCount(Inventory.DEFAULT_SLOT_COUNT)
	playerInventory.sanitizeSlots()

	if hotBarUi:
		hotBarUi.hotBarInventory = playerInventory
		hotBarUi.hotBarReady()
		hotBarUi.selectorMoved.connect(_onHotBarChanged)

	if bagUi:
		bagUi.bagClosed.connect(_onBagClosed)

	if hotBarUi:
		_onHotBarChanged(hotBarUi.selectedIndex)

func _playAnimation(animationName: String) -> void:
	if animationName == _currentAnimation:
		return
	_currentAnimation = animationName

	var suffix := animationName.get_slice("_", 1)

	for sprite in _sprites:
		if sprite == _eyesSprite:
			if suffix in EYES_SUPPORTED_SUFFIXES:
				sprite.visible = true
				if sprite.sprite_frames and sprite.sprite_frames.has_animation(animationName):
					sprite.play(animationName)
			else:
				sprite.visible = false
			continue

		if sprite.sprite_frames and sprite.sprite_frames.has_animation(animationName):
			sprite.play(animationName)

func _directionToSuffix(direction: Vector2) -> String:
	var angle := rad_to_deg(direction.angle())
	var index := int(round(angle / 45.0))
	index = posmod(index, 8)
	return DIRECTION_SUFFIXES[index]

func _updateMoveAnimation() -> void:
	if moveDirection.length() > 0.01:
		_facingSuffix = _directionToSuffix(moveDirection.normalized())
		_playAnimation("walk_" + _facingSuffix)
	else:
		_playAnimation("idle_" + _facingSuffix)

func _deferredSetup():
	await get_tree().process_frame
	if farmManager and farmManager.referenceLayer == null:
		await get_tree().process_frame
	if farmManager and farmManager.referenceLayer:
		referenceLayer = farmManager.referenceLayer

# ==================== 高亮层初始化 ====================
func _setupHighlightLayer():
	var root = get_tree().current_scene
	if not root:
		root = get_tree().root
	highlightLayer = root.find_child("HighlightLayer", true, false) as TileMapLayer
	if highlightLayer:
		highlightLayer.clear()
		_ensureHighlightTile()
	rangeHighlightLayer = root.find_child("RangeHighlightLayer", true, false) as TileMapLayer
	if rangeHighlightLayer:
		rangeHighlightLayer.clear()

func _ensureHighlightTile():
	if not highlightLayer or not highlightLayer.tile_set:
		return
	var tileSet = highlightLayer.tile_set
	if tileSet.get_source_count() < 1:
		var texture = _createHighlightTexture(Color.YELLOW)
		var source = TileSetAtlasSource.new()
		source.texture = texture
		source.create_tile(Vector2i(0, 0))
		tileSet.add_source(source)

func _createHighlightTexture(color: Color) -> Texture2D:
	var size = 32
	var image = Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	var border = 3
	for x in range(size):
		for y in range(size):
			if x < border or x >= size - border or y < border or y >= size - border:
				image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)

# ==================== 输入处理 ====================
func _input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_bag"):
		_toggleBag()

	# 左键按下：开始种植
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_isPlanting = true
			_lastPlantedGrid = Vector2i(99999, 99999)
			_tryPlantAtMouse()
		else:
			_isPlanting = false
			_lastPlantedGrid = Vector2i(99999, 99999)

	# 鼠标移动：按住左键 + 选中种子 → 连续种植
	if event is InputEventMouseMotion:
		if _isPlanting and isSeedSelected:
			_tryPlantAtMouse()
		_updateHighlight(event)

	if event is InputEventKey and event.pressed:
		for i in range(10):
			if event.keycode == KEY_1 + i:
				if hotBarUi:
					hotBarUi.moveSelector(i)

		if event.keycode == KEY_K:
			TimeManager.skip4Steps()
		if event.keycode == KEY_L:
			TimeManager.skipToNextDay()

# ==================== 种植（鼠标位置） ====================
func _tryPlantAtMouse():
	if not isSeedSelected or not referenceLayer or not farmManager:
		return
	var mouseLocal := referenceLayer.to_local(referenceLayer.get_global_mouse_position())
	var targetGrid := referenceLayer.local_to_map(mouseLocal)
	if targetGrid == _lastPlantedGrid:
		return
	if not _isInPlantingArea(targetGrid):
		return
	_lastPlantedGrid = targetGrid
	_tryPlant(targetGrid)

# ==================== 高亮系统 ====================
func _onHotBarChanged(_index: int):
	_updateSeedSelectedState()

func _onBagClosed():
	_updateSeedSelectedState()

func _updateSeedSelectedState():
	var item = _getSelectedItem()
	var wasSelected = isSeedSelected
	isSeedSelected = item != null and item.plantData != null

	if not isSeedSelected:
		if highlightLayer:
			highlightLayer.clear()
		if rangeHighlightLayer:
			rangeHighlightLayer.clear()
		_isPlanting = false
		_lastPlantedGrid = Vector2i(99999, 99999)
	else:
		_lastRangePlayerGrid = Vector2i(99999, 99999)
		_refreshRangeHighlight()
		if not wasSelected:
			_updateHighlight()

func _updateHighlight(event: InputEventMouseMotion = null) -> void:
	if not highlightLayer:
		return
	highlightLayer.clear()

	if not isSeedSelected or not referenceLayer or not highlightLayer.tile_set:
		return

	var mouseLocal := referenceLayer.get_local_mouse_position()
	if event:
		mouseLocal = referenceLayer.to_local(referenceLayer.get_global_mouse_position())
	var targetGrid := referenceLayer.local_to_map(mouseLocal)
	if _isInPlantingArea(targetGrid) and highlightLayer.tile_set.has_source(HIGHLIGHT_SOURCE_ID):
		highlightLayer.set_cell(targetGrid, HIGHLIGHT_SOURCE_ID, Vector2i(0, 0))

func _refreshRangeHighlight():
	if not rangeHighlightLayer or not referenceLayer or not farmManager:
		return
	rangeHighlightLayer.clear()
	if not isSeedSelected:
		return
	if not rangeHighlightLayer.tile_set or not rangeHighlightLayer.tile_set.has_source(RANGE_HIGHLIGHT_SOURCE_ID):
		return
	var playerGrid = _getPlayerGrid()
	for dx in range(-RANGE_SIZE, RANGE_SIZE + 1):
		for dy in range(-RANGE_SIZE, RANGE_SIZE + 1):
			var gridPos = playerGrid + Vector2i(dx, dy)
			if farmManager.isPlantable(gridPos):
				rangeHighlightLayer.set_cell(gridPos, RANGE_HIGHLIGHT_SOURCE_ID, Vector2i(0, 0))

func _getPlayerGrid() -> Vector2i:
	if not referenceLayer:
		return Vector2i.ZERO
	return referenceLayer.local_to_map(referenceLayer.to_local(global_position))

func _isInPlantingArea(targetGrid: Vector2i) -> bool:
	if not referenceLayer or not farmManager:
		return false
	var playerGrid := _getPlayerGrid()
	return farmManager.isPlantable(targetGrid) and farmManager.isWithinRange(playerGrid, targetGrid)

# ==================== 背包 ====================
func _toggleBag():
	if not playerInventory:
		return

	if isBagOpen:
		bagUi.closeBag()
		isBagOpen = false
		hotBarUi.visible = true
		_onBagClosed()
	else:
		bagUi.openBag(playerInventory)
		isBagOpen = true
		hotBarUi.visible = false

# ==================== 快捷栏 ====================
func _getSelectedItem() -> ItemData:
	if not hotBarUi or not hotBarUi.hotBarInventory:
		return null
	var index = hotBarUi.selectedIndex
	return hotBarUi.hotBarInventory.getItemAt(index)

# ==================== 种植 ====================
func _tryPlant(gridPosition: Vector2i):
	if not farmManager or not playerInventory:
		return
	if farmManager.hasCrop(gridPosition):
		return

	var item = _getSelectedItem()
	if not item or not item.plantData:
		_updateSeedSelectedState()
		return

	if farmManager.plantCrop(gridPosition, item.plantData):
		if hotBarUi and hotBarUi.hotBarInventory:
			hotBarUi.hotBarInventory.useItem(hotBarUi.selectedIndex)
		# 种子用完后 _updateSeedSelectedState 会清空高亮和种植状态
		_updateSeedSelectedState()

# ==================== 移动 ====================
func _physics_process(_delta: float) -> void:
	_movementLoop()
	if isSeedSelected:
		var currentGrid = _getPlayerGrid()
		if currentGrid != _lastRangePlayerGrid:
			_lastRangePlayerGrid = currentGrid
			_refreshRangeHighlight()
		_updateHighlight()

func _movementLoop() -> void:
	moveDirection.x = int(Input.is_action_pressed("walk_right")) - int(Input.is_action_pressed("walk_left"))
	moveDirection.y = (int(Input.is_action_pressed("walk_down")) - int(Input.is_action_pressed("walk_up"))) / float(2)
	set_velocity(moveDirection.normalized() * speed)
	move_and_slide()
	_updateMoveAnimation()
