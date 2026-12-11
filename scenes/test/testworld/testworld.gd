# testworld.gd
# 测试场景协调器 - 显式装配场景内的地形层、作物容器与高亮图层
# 全局管理器（FarmManager）本身不扫描场景树，由本脚本注入它需要的引用。
extends Node2D

# 仅作表现、不允许种植的地形层
const NON_PLANTABLE_LAYERS: Array[StringName] = [&"River"]

# 从场景里返回主地图时，出生点相对目标物体的偏移（避免直接站在碰撞体 / 触发区里）
const TOOL_SHED_RETURN_OFFSET: Vector2 = Vector2(0, 70)
const INN_PORTAL_RETURN_OFFSET: Vector2 = Vector2(0, 80)

@onready var _tilemap: Node2D = $Tilemap
@onready var _crops_container: Node2D = $Crops
@onready var _highlight_layer: TileMapLayer = $TilemapUI/HighlightLayer
@onready var _range_highlight_layer: TileMapLayer = $TilemapUI/RangeHighlightLayer
@onready var _player: Player = $Player
@onready var _tool_shed: ToolShed = $Node2D/ToolShed
@onready var _inn_portal: InnPortal = $Node2D/InnPortal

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
	FarmManager.configure(plantable_layers, _crops_container)

	# 世界侧的高亮图层由场景协调器交给玩家，玩家不再按节点名查找
	if _player:
		_player.configure_highlight_layers(_highlight_layer, _range_highlight_layer)

	if _tool_shed:
		_tool_shed.interacted.connect(_on_tool_shed_interacted)
	if _inn_portal:
		_inn_portal.entered.connect(_on_inn_portal_entered)

	# 根据来源决定出生点：从工具棚（编辑）还是从红色入口（拜访）返回
	if _player:
		var spawn := SceneRouter.consume_return_spawn()
		if spawn == SceneRouter.ReturnSpawn.INN_PORTAL and _inn_portal:
			_player.global_position = _inn_portal.global_position + INN_PORTAL_RETURN_OFFSET
		elif _tool_shed:
			_player.global_position = _tool_shed.global_position + TOOL_SHED_RETURN_OFFSET

func _on_tool_shed_interacted() -> void:
	# 工具棚是装修编辑器入口
	SceneRouter.enter_inn_edit()

func _on_inn_portal_entered() -> void:
	# 红色区域是客栈内部入口
	SceneRouter.enter_inn_visit()
