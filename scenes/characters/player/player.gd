# player.gd
# 玩家控制器 - 处理移动、背包、种植交互
class_name Player
extends CharacterBody2D

@onready var bagUi: Control = $GameUI/CanvasLayer/BagUI
@onready var hotBarUi: Control = $GameUI/CanvasLayer/HotBarUI
@onready var harvestPrompt: HarvestPrompt = get_node_or_null("GameUI/CanvasLayer/HarvestPrompt") as HarvestPrompt

@export var playerInventory: Inventory

@onready var _characterVisual: CharacterVisual = $CharacterVisual
@onready var _motor: CharacterMotor = $CharacterMotor
@onready var _state_machine: CharacterStateMachine = $CharacterStateMachine
@onready var _input_source: PlayerInputSource = $PlayerInputSource
@onready var _held_dish_0: Sprite2D = get_node_or_null("CharacterVisual/HeldDish0") as Sprite2D
@onready var _held_dish_1: Sprite2D = get_node_or_null("CharacterVisual/HeldDish1") as Sprite2D

# 本局运行时外观；切换场景后重建 Player 时继续沿用。
# 后续接入存档时可替换为 PlayerProfile。
static var _runtime_appearance: CharacterAppearance = null

var isBagOpen: bool = false
var _drop_layer: Node = null
var referenceLayer: TileMapLayer = null
var highlightLayer: TileMapLayer = null
var rangeHighlightLayer: TileMapLayer = null
var farmManager: FarmManager = null

var isSeedSelected: bool = false
var isToolSelected: bool = false
var selectedTool: ToolData = null
const HIGHLIGHT_SOURCE_ID: int = 0
const RANGE_HIGHLIGHT_SOURCE_ID: int = 1

var _lastRangePlayerGrid: Vector2i = Vector2i(99999, 99999)

# 连续种植状态
var _isPlanting: bool = false
var _lastPlantedVertex: Vector2i = Vector2i(99999, 99999)

# ==================== 初始化 ====================
func _ready():
	farmManager = FarmManager
	if not farmManager.cropPlanted.is_connected(_onFarmChanged):
		farmManager.cropPlanted.connect(_onFarmChanged)
	if not farmManager.cropHarvested.is_connected(_onFarmChanged):
		farmManager.cropHarvested.connect(_onFarmChanged)
	call_deferred("_deferredSetup")
	_input_source.bag_toggled.connect(_on_bag_toggled)
	_input_source.primary_pressed.connect(_on_primary_pressed)
	_input_source.primary_released.connect(_on_primary_released)
	_input_source.mouse_moved.connect(_on_mouse_moved)
	_input_source.hotbar_key.connect(_on_hotbar_key)
	_input_source.skip_steps.connect(_on_skip_steps)
	_input_source.skip_day.connect(_on_skip_day)

	if _runtime_appearance != null and _characterVisual != null:
		_characterVisual.apply_appearance(_runtime_appearance)

	_motor.setup(self)
	var context := CharacterContext.new()
	context.actor = self
	context.body = self
	context.motor = _motor
	context.visual = _characterVisual
	_state_machine.setup(context)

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
		bagUi.worldDropRequested.connect(_on_bag_world_drop_requested)

	if hotBarUi:
		hotBarUi.worldDropRequested.connect(_on_hotbar_world_drop_requested)
		_onHotBarChanged(hotBarUi.selectedIndex)

	_setup_ground_drop_layer()

# 供角色创建/自定义外观界面调用
func apply_character_appearance(value: CharacterAppearance) -> void:
	if value == null:
		return
	_runtime_appearance = value
	if _characterVisual != null:
		_characterVisual.apply_appearance(value)

func get_character_appearance() -> CharacterAppearance:
	return _characterVisual.appearance if _characterVisual != null else null

# 手上拿着的菜：直接显示在角色身上，同时切换 holding_walk 动画。
func set_held_dishes(dishes: Array) -> void:
	_set_held_dish_sprite(_held_dish_0, dishes, 0)
	_set_held_dish_sprite(_held_dish_1, dishes, 1)
	if _characterVisual != null:
		_characterVisual.set_holding(not dishes.is_empty())

func _set_held_dish_sprite(sprite: Sprite2D, dishes: Array, index: int) -> void:
	if sprite == null:
		return
	if index < dishes.size() and dishes[index] is DishData:
		var dish := dishes[index] as DishData
		sprite.texture = dish.realTexture if dish.realTexture != null else dish.itemTexture
		sprite.visible = sprite.texture != null
	else:
		sprite.texture = null
		sprite.visible = false

func _deferredSetup():
	await get_tree().process_frame

	# 场景应在自己的 _ready() 中显式配置 FarmManager；
	# 这里最多再等一帧做兜底，绝不自行为扫描场景树。
	if farmManager and not farmManager.is_configured:
		await get_tree().process_frame

	if farmManager and farmManager.referenceLayer:
		referenceLayer = farmManager.referenceLayer
		_align_highlight_layers()

	_updateSelectedItemState()

	# 收获提示是玩家 UI 的一部分，由玩家用已有引用进行配置
	if harvestPrompt and referenceLayer:
		harvestPrompt.configure(self, referenceLayer)

# ==================== 高亮初始化 ====================
# 继续使用场景里的原始 TileMapLayer 高亮系统：
# - RangeHighlightLayer 高亮 3×3 逻辑格范围
# - HighlightLayer 高亮鼠标下的目标格
# 地形本身仍由 War3TileMapLayer 的角点掩码系统编辑，两套系统通过逻辑格统一。
func configure_highlight_layers(highlight: TileMapLayer, range_highlight: TileMapLayer) -> void:
	highlightLayer = highlight
	rangeHighlightLayer = range_highlight
	if highlightLayer:
		highlightLayer.visible = true
		highlightLayer.clear()
	if rangeHighlightLayer:
		rangeHighlightLayer.visible = true
		rangeHighlightLayer.clear()
	_align_highlight_layers()

# 把原版 TileMapLayer 高亮层整体偏移到 War3 角点网格。
# 偏移后，高亮格中心与 cell_to_vertex() 的实际操作点完全重合。
func _align_highlight_layers() -> void:
	_align_highlight_layer(highlightLayer)
	_align_highlight_layer(rangeHighlightLayer)

func _align_highlight_layer(layer: TileMapLayer) -> void:
	if layer == null or referenceLayer == null:
		return
	var desired := referenceLayer.to_global(FarmManager.logical_cell_to_local(Vector2i.ZERO))
	var current := layer.to_global(layer.map_to_local(Vector2i.ZERO))
	layer.global_position += desired - current

# ==================== 输入信号 ====================
func set_character_input_enabled(enabled: bool) -> void:
	if _input_source != null:
		_input_source.set_process_input(enabled)
		_input_source.set_process_unhandled_input(enabled)

func _on_bag_toggled() -> void:
	_toggleBag()

func _on_primary_pressed() -> void:
	if isBagOpen:
		return
	if isToolSelected:
		_tryUseToolAtMouse()
	else:
		_isPlanting = true
		_lastPlantedVertex = Vector2i(99999, 99999)
		_tryPlantAtMouse()

func _on_primary_released() -> void:
	_isPlanting = false
	_lastPlantedVertex = Vector2i(99999, 99999)

func _on_mouse_moved() -> void:
	if isBagOpen:
		return
	if _isPlanting and isSeedSelected:
		_tryPlantAtMouse()
	_updateHighlight()

func _on_hotbar_key(keycode: int) -> void:
	if isBagOpen:
		return
	_handle_hotbar_key(keycode)

func _on_skip_steps() -> void:
	if isBagOpen:
		return
	TimeManager.skip4Steps()

func _on_skip_day() -> void:
	if isBagOpen:
		return
	TimeManager.skipToNextDay()

# 数字键 1~9 选择前 9 格，0 选择第 10 格
func _handle_hotbar_key(keycode: int) -> void:
	if not hotBarUi:
		return
	if keycode >= KEY_1 and keycode <= KEY_9:
		hotBarUi.moveSelector(keycode - KEY_1)
	elif keycode == KEY_0:
		hotBarUi.moveSelector(9)

# ==================== 种植（鼠标位置） ====================
func _tryPlantAtMouse():
	if not isSeedSelected or not referenceLayer or not farmManager:
		return
	if _state_machine.is_action_active():
		return
	var mouse_local := referenceLayer.get_local_mouse_position()
	var target_cell := FarmManager.world_to_cell(mouse_local)
	if not _isPlantingCellTarget(target_cell):
		return
	var target_vertex := FarmManager.cell_to_vertex(target_cell)
	if target_vertex == _lastPlantedVertex:
		return
	_lastPlantedVertex = target_vertex
	_tryPlant(target_vertex)

# ==================== 工具使用 ====================
func _tryUseToolAtMouse():
	if not isToolSelected or selectedTool == null or not referenceLayer or not farmManager:
		return
	if _state_machine.is_action_active():
		return
	# 鼠标在 UI 上时不操作世界
	if get_viewport().gui_get_hovered_control() != null:
		return

	# 铁铲优先铲除鼠标直接点中的作物贴图（作物通常高于它所在的格子）
	if selectedTool.toolType == ToolData.ToolType.SHOVEL:
		var crop_vertex := FarmManager.get_crop_vertex_at_world(referenceLayer.get_global_mouse_position())
		if crop_vertex != FarmManager.INVALID_VERTEX:
			var player_grid := _getPlayerGrid()
			if FarmManager.is_cell_within_tool_range(player_grid, FarmManager.vertex_to_cell(crop_vertex)) \
					and farmManager.removeCropAt(crop_vertex):
				_play_tool_use_animation(selectedTool)
				_refreshRangeHighlight()
				_updateHighlight()
			# 鼠标点在作物上时，即使超出范围也不继续挖它下方的地形
			return

	var mouse_local := referenceLayer.get_local_mouse_position()
	var target_cell := FarmManager.world_to_cell(mouse_local)
	if not _isToolCellTarget(target_cell):
		return
	var target_vertex := FarmManager.cell_to_vertex(target_cell)
	if _tool_use_vertex(target_vertex):
		_play_tool_use_animation(selectedTool)
		_refreshRangeHighlight()
		_updateHighlight()

func _isToolCellTarget(target_cell: Vector2i) -> bool:
	if not isToolSelected or selectedTool == null or not farmManager or not referenceLayer:
		return false
	var player_grid := _getPlayerGrid()
	if not FarmManager.is_cell_within_tool_range(player_grid, target_cell):
		return false
	return _tool_can_use_vertex(FarmManager.cell_to_vertex(target_cell))

func _tool_can_use_vertex(vertex: Vector2i) -> bool:
	if selectedTool == null:
		return false
	match selectedTool.toolType:
		ToolData.ToolType.SHOVEL:
			return farmManager.can_use_shovel_vertex(vertex)
		ToolData.ToolType.HOE:
			return farmManager.can_use_hoe_vertex(vertex)
	return false

func _tool_use_vertex(vertex: Vector2i) -> bool:
	if selectedTool == null:
		return false
	match selectedTool.toolType:
		ToolData.ToolType.SHOVEL:
			return farmManager.use_shovel_vertex(vertex)
		ToolData.ToolType.HOE:
			return farmManager.use_hoe_vertex(vertex)
	return false

func _play_tool_use_animation(tool: ToolData) -> void:
	# useAnimation 留空时不做动作状态；填入动画名后由 ActionState 播放并锁定移动
	if tool == null or tool.useAnimation.is_empty():
		return
	var animation_name := tool.useAnimation
	if not animation_name.contains("_"):
		animation_name = "%s_%s" % [animation_name, String(_motor.get_facing_suffix())]
	_state_machine.play_action(StringName(animation_name), 0.35)

# ==================== 高亮系统 ====================
func _onHotBarChanged(_index: int):
	_updateSelectedItemState()

func _onBagClosed():
	_updateSelectedItemState()

func _onFarmChanged(_position: Vector2i):
	if isSeedSelected or isToolSelected:
		_refreshRangeHighlight()
		_updateHighlight()

func _updateSelectedItemState():
	var item = _getSelectedItem()
	isSeedSelected = item != null and item.plantData != null

	selectedTool = null
	if item is ToolData:
		var tool := item as ToolData
		if tool.toolType == ToolData.ToolType.SHOVEL or tool.toolType == ToolData.ToolType.HOE:
			selectedTool = tool
	isToolSelected = selectedTool != null

	if not isSeedSelected and not isToolSelected:
		if highlightLayer:
			highlightLayer.clear()
		if rangeHighlightLayer:
			rangeHighlightLayer.clear()
		_isPlanting = false
		_lastPlantedVertex = Vector2i(99999, 99999)
	else:
		_lastRangePlayerGrid = Vector2i(99999, 99999)
		_refreshRangeHighlight()
		_updateHighlight()

func _updateHighlight(_event: InputEventMouseMotion = null) -> void:
	if not highlightLayer:
		return
	highlightLayer.clear()
	if (not isSeedSelected and not isToolSelected) or not referenceLayer or not farmManager:
		return
	if not highlightLayer.tile_set or not highlightLayer.tile_set.has_source(HIGHLIGHT_SOURCE_ID):
		return
	# 鼠标在 UI 上时不显示世界目标
	if get_viewport().gui_get_hovered_control() != null:
		return

	var mouse_local := referenceLayer.get_local_mouse_position()
	var target_cell := FarmManager.world_to_cell(mouse_local)
	var can_use := false
	if isToolSelected and selectedTool != null and selectedTool.toolType == ToolData.ToolType.SHOVEL:
		var crop_vertex := FarmManager.get_crop_vertex_at_world(referenceLayer.get_global_mouse_position())
		if crop_vertex != FarmManager.INVALID_VERTEX:
			var crop_cell := FarmManager.vertex_to_cell(crop_vertex)
			if FarmManager.is_cell_within_tool_range(_getPlayerGrid(), crop_cell):
				target_cell = crop_cell
				can_use = true
		else:
			can_use = _isToolCellTarget(target_cell)
	elif isToolSelected:
		can_use = _isToolCellTarget(target_cell)
	else:
		can_use = _isPlantingCellTarget(target_cell)
	if can_use:
		highlightLayer.set_cell(target_cell, HIGHLIGHT_SOURCE_ID, Vector2i(0, 0))

func _refreshRangeHighlight():
	if not rangeHighlightLayer:
		return
	rangeHighlightLayer.clear()
	if not referenceLayer or not farmManager:
		return
	if not isSeedSelected and not isToolSelected:
		return
	if not rangeHighlightLayer.tile_set or not rangeHighlightLayer.tile_set.has_source(RANGE_HIGHLIGHT_SOURCE_ID):
		return

	var player_grid := _getPlayerGrid()
	if isToolSelected:
		# 工具范围是 3×3 去掉玩家脚下格
		for cell in FarmManager.get_tool_cells(player_grid):
			if _isToolCellTarget(cell):
				rangeHighlightLayer.set_cell(cell, RANGE_HIGHLIGHT_SOURCE_ID, Vector2i(0, 0))
	else:
		# 种植范围是 3×3 格
		for cell in FarmManager.get_planting_cells(player_grid):
			if _isPlantingCellTarget(cell):
				rangeHighlightLayer.set_cell(cell, RANGE_HIGHLIGHT_SOURCE_ID, Vector2i(0, 0))

func _getPlayerGrid() -> Vector2i:
	if not referenceLayer:
		return Vector2i.ZERO
	return FarmManager.world_to_cell(referenceLayer.to_local(global_position))

func _isPlantingCellTarget(target_cell: Vector2i) -> bool:
	if not referenceLayer or not farmManager:
		return false
	var player_grid := _getPlayerGrid()
	if not FarmManager.is_cell_within_planting_range(player_grid, target_cell):
		return false
	return farmManager.is_plantable_vertex(FarmManager.cell_to_vertex(target_cell))

# ==================== 地面掉落物 ====================
func _setup_ground_drop_layer() -> void:
	if _drop_layer != null:
		return
	var layer = load("res://scripts/ground_drop_layer.gd").new()
	layer.name = "GroundDropLayer"
	add_child(layer)
	layer.setup(self, get_drop_scene_id())

func get_drop_scene_id() -> String:
	var scene := get_tree().current_scene
	if scene != null and not scene.scene_file_path.is_empty():
		return scene.scene_file_path
	var parent := get_parent()
	if parent != null and not parent.scene_file_path.is_empty():
		return parent.scene_file_path
	return "default"

func drop_item_on_ground(item: ItemData, count: int, world_position: Vector2, requires_release: bool = true) -> bool:
	if item == null or count <= 0:
		return false
	return GroundItemManager.add_drop(get_drop_scene_id(), world_position, item, count, requires_release) >= 0

func drop_item_at_player(item: ItemData, count: int, requires_release: bool = true) -> bool:
	return drop_item_on_ground(item, count, global_position, requires_release)

func _on_bag_world_drop_requested(item: ItemData, count: int) -> void:
	drop_item_at_player(item, count, true)

func _on_hotbar_world_drop_requested(item: ItemData, count: int, slot_index: int) -> void:
	if playerInventory == null or item == null or count <= 0:
		return
	var slot := playerInventory.getSlot(slot_index)
	if slot == null or slot.isEmpty() or slot.item.itemId != item.itemId:
		return
	var amount := mini(count, slot.count)
	playerInventory.removeItemAt(slot_index, amount)
	drop_item_at_player(item, amount, true)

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

# 供客栈/餐饮交互查询当前快捷栏选中的物品（例如抹布）
func get_selected_hotbar_item() -> ItemData:
	return _getSelectedItem()

# ==================== 种植 ====================
func _tryPlant(vertex: Vector2i):
	if not farmManager or not playerInventory:
		return
	if farmManager.hasCrop(vertex):
		return

	var item = _getSelectedItem()
	if not item or not item.plantData:
		_updateSelectedItemState()
		return

	if farmManager.plantCrop(vertex, item.plantData):
		if hotBarUi and hotBarUi.hotBarInventory:
			hotBarUi.hotBarInventory.useItem(hotBarUi.selectedIndex)
		# 种子用完后 _updateSelectedItemState 会清空高亮和种植状态
		_updateSelectedItemState()

# ==================== 移动 / 状态机 ====================
func _physics_process(delta: float) -> void:
	_update_move_intent()
	_state_machine.tick(delta)

	if isSeedSelected or isToolSelected:
		var currentGrid = _getPlayerGrid()
		if currentGrid != _lastRangePlayerGrid:
			_lastRangePlayerGrid = currentGrid
			_refreshRangeHighlight()
		_updateHighlight()

func _update_move_intent() -> void:
	_motor.set_move_intent(_input_source.get_move_intent())
