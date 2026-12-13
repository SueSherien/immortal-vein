# testworld.gd
# 测试场景协调器 - 显式装配场景内的地形层、作物容器与高亮图层
# 世界放置物统一由 WorldGridManager 管理；FarmManager 只负责地形与作物。
extends Node2D

# 仅作表现、不允许种植的地形层
const NON_PLANTABLE_LAYERS: Array[StringName] = [&"River"]

# 从场景里返回主地图时，出生点相对目标物体的偏移（避免直接站在碰撞体 / 触发区里）
const TOOL_SHED_RETURN_OFFSET: Vector2 = Vector2(0, 70)
const INN_PORTAL_RETURN_OFFSET: Vector2 = Vector2(0, 80)

const TOOL_SHED_DATA_PATH: String = "res://resources/objects_placeables/tool_shed.tres"
# 旧版硬编码工具棚的位置；首次进入、存档里还没有布局时用它生成默认工具棚
const LEGACY_TOOL_SHED_POSITION: Vector2 = Vector2(780, 260)

@onready var _tilemap: Node2D = $Tilemap
@onready var _crops_container: Node2D = $Crops
@onready var _highlight_layer: TileMapLayer = $TilemapUI/HighlightLayer
@onready var _range_highlight_layer: TileMapLayer = $TilemapUI/RangeHighlightLayer
@onready var _player: Player = $Player
@onready var _inn_portal: InnPortal = $Node2D/InnPortal
@onready var _world_props: Node2D = $Node2D

var _scene_id: String = ""
var _placement_layer: WorldPlacementLayer = null
var _build_editor: WorldBuildEditor = null

func _ready() -> void:
	var plantable_layers: Array[War3TileMapLayer] = []
	for child in _tilemap.get_children():
		if child is War3TileMapLayer and not (child.name in NON_PLANTABLE_LAYERS):
			plantable_layers.append(child)

	if plantable_layers.is_empty():
		push_warning("TestWorld: 未在 $Tilemap 下找到可种植地形层")

	# 地形作为背景；高亮层与角色/作物按 y-sort 绘制在地形之上。
	# 这样原版 TileMapLayer 高亮瓦片可以继续复用，不需要额外 z_index。
	_tilemap.z_index = -1
	# 世界场景统一由 WorldGridManager 配置：内部会配置 FarmManager，
	# 并建立该场景的逻辑格占位表。坐标/地形/种植判断仍然走 FarmManager。
	_scene_id = scene_file_path if not scene_file_path.is_empty() else "testworld"
	WorldGridManager.configure(_scene_id, plantable_layers, _crops_container)

	# 世界放置物表现层：根据 WorldGridManager 的数据生成 ToolShed 等场景节点
	_placement_layer = WorldPlacementLayer.new()
	_placement_layer.name = "WorldPlacementLayer"
	_world_props.add_child(_placement_layer)
	_placement_layer.tool_shed_interacted.connect(_on_tool_shed_interacted)
	_ensure_default_tool_shed()
	_placement_layer.setup(_scene_id)

	# 世界布局调试编辑器（按 B 开关）
	_build_editor = WorldBuildEditor.new()
	_build_editor.name = "WorldBuildEditor"
	add_child(_build_editor)
	_build_editor.setup(_player, _placement_layer, _scene_id)

	# 世界侧的高亮图层由场景协调器交给玩家，玩家不再按节点名查找
	if _player:
		_player.configure_highlight_layers(_highlight_layer, _range_highlight_layer)

	if _inn_portal:
		_inn_portal.entered.connect(_on_inn_portal_entered)

	# 根据来源决定出生点：从工具棚（编辑）还是从红色入口（拜访）返回
	if _player:
		var spawn := SceneRouter.consume_return_spawn()
		if spawn == SceneRouter.ReturnSpawn.INN_PORTAL and _inn_portal:
			_player.global_position = _inn_portal.global_position + INN_PORTAL_RETURN_OFFSET
		else:
			var shed := _first_tool_shed()
			if shed != null:
				_player.global_position = shed.global_position + TOOL_SHED_RETURN_OFFSET

# 第一次进入世界场景时，把旧版硬编码的工具棚转成 WorldGridManager 里的默认放置。
func _ensure_default_tool_shed() -> void:
	if WorldGridManager.is_scene_initialized(_scene_id):
		return
	if not WorldGridManager.get_objects(_scene_id).is_empty():
		return
	var data := load(TOOL_SHED_DATA_PATH) as PlaceableData
	if data == null:
		return
	var center := WorldGridManager.global_to_cell(LEGACY_TOOL_SHED_POSITION)
	var footprint := data.get_footprint()
	var anchor := center - Vector2i(
		floori((footprint.x - 1) / 2.0),
		floori((footprint.y - 1) / 2.0)
	)
	WorldGridManager.place_footprint(anchor, footprint, data.itemId, &"furniture", data, false, {}, _scene_id)

func _first_tool_shed() -> Node2D:
	if _placement_layer == null:
		return null
	for child in _placement_layer.get_children():
		if child is ToolShed:
			return child
	return null

func _on_tool_shed_interacted() -> void:
	# 工具棚是装修编辑器入口
	SceneRouter.enter_inn_edit()

func _on_inn_portal_entered() -> void:
	# 红色区域是客栈内部入口
	SceneRouter.enter_inn_visit()
