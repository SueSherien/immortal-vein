# inside_inn.gd
# 客栈内部场景协调器
# 两种模式（由 SceneRouter.inn_mode 决定）：
#   EDIT  - 装修编辑：没有角色，WASD 移动视角，鼠标左键连续铺地板/墙/区域/装备，右键连续拆除
#   VISIT - 拜访：操控角色在客栈内走动，靠近灶台 / 储物柜按空格交互，踩红色入口返回主地图
# 地板 / 区域 / 墙体分别绘制在 TileMap 下的对应 TileMapLayer 上，装备放在 Objects 节点下。
extends Node2D

const SPAWN_CELL: Vector2i = Vector2i(6, 0)
const ENTRANCE_COOLDOWN: float = 0.8
const EDIT_CAMERA_SPEED: float = 520.0
const INTERACT_RANGE: float = 56.0
const DROP_DIRECTIONS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]

const DINER_SCENE: PackedScene = preload("res://scenes/characters/npc/npc_actor.tscn")
const DEFAULT_APPEARANCE_PATH: String = "res://resources/characters/appearances/player_default.tres"
const RAG_PATH: String = "res://resources/tools_items/rag.tres"
const MAX_HELD_DISHES: int = 2

# 地形 ID（custom_tilesets.tres）
const FLOOR_TERRAIN_WOOD: int = 4
const FLOOR_TERRAIN_STONE: int = 7
const FLOOR_TERRAIN_EARTH: int = 8
const TERRAIN_SET: int = 0

# 墙体图集（original_tileset.tres）：source 2 = 高墙，source 3 = 矮墙。
# 墙瓦片区域为 32×128，绘制时底边对齐格子底顶点。
const WALL_TILE_SET: TileSet = preload("res://themes/original_tileset.tres")
const WALL_TEXTURE_HEIGHT: float = 128.0

@onready var _ground: War3TileMapLayer = $TileMap/InsideGround
@onready var _ground_base: TileMapLayer = $TileMap/InsideGround/_layer_0
@onready var _kitchen_zone: War3TileMapLayer = $TileMap/KitchenZone
@onready var _kitchen_zone_base: TileMapLayer = $TileMap/KitchenZone/_layer_0
@onready var _operating_zone: War3TileMapLayer = $TileMap/OperatingZone
@onready var _operating_zone_base: TileMapLayer = $TileMap/OperatingZone/_layer_0
@onready var _walls_node: Node2D = $Walls
@onready var _objects: Node2D = $Objects
@onready var _wall_collision: StaticBody2D = $WallCollision
@onready var _zone_overlay: Node2D = $ZoneOverlay
@onready var _preview: Node2D = $BuildPreview
@onready var _player: Player = $Objects/Player
@onready var _player_camera: Camera2D = $Objects/Player/Camera2D
@onready var _build_ui: BuildUi = $BuildCanvas/BuildUi
@onready var _editor_camera: Camera2D = $EditorCamera
@onready var _stove_ui: Control = $UILayer/StoveUi
@onready var _cupboard_ui: Control = $UILayer/CupboardUi
@onready var _counter_ui: CounterUi = $UILayer/CounterUi
@onready var _custom_appearance_ui: CustomAppearanceUi = $UILayer/CustomAppearance
@onready var _prompt: Control = $PromptLayer/Prompt
@onready var _prompt_label: Label = $PromptLayer/Prompt/Margin/Label
@onready var _dining_ui: OrderUI = $DiningCanvas/OrderUI
@onready var _diner_spawn_point: DinerSpawnPoint = $DinerSpawnPoint

var _mode: int = BuildUi.PlaceMode.NONE
var _wall_variant: int = BuildUi.WallVariant.SHORT
var _exiting: bool = false
var _entrance_cooldown: float = ENTRANCE_COOLDOWN
var _exit_dialog: ConfirmationDialog = null

var _drag_button: int = 0
var _last_paint_cell: Vector2i = Vector2i(99999, 99999)

var _wall_shape: ConvexPolygonShape2D = null
var _object_nodes: Dictionary = {}
var _wall_sprites: Dictionary = {}
var _wall_texture_cache: Dictionary = {}
var _nearest_interactable: Node2D = null
var _active_ui: Control = null
var _ghost: Node2D = null
var _ghost_item_id: int = 0
var _moving_group: Dictionary = {}
var _move_ghost: Node2D = null
var _mirror_selected: bool = false
var _last_selected_item: int = 0
var _suppress_paint_until_release: bool = false

# 烹饪状态显示
var _cooking_overlay: Node2D = null
var _stove_labels: Dictionary = {}

# 餐饮循环
var _held_dishes: Array[DishData] = []
var _party_actors: Dictionary = {}      # table_key -> Array[NpcActor]
var _interaction_table: Vector2i = InnManager.INVALID_CELL
var _diner_base_appearance: CharacterAppearance = null
var _diner_hairs: Array[CharacterPartData] = []
var _diner_eyes: Array[CharacterPartData] = []
var _near_counter: bool = false

# ==================== 生命周期 ====================
func _ready() -> void:
	add_to_group("inn_scene")
	# 客栈里不进行种植，先断开 FarmManager 对旧场景地形层的引用。
	# 作物数据仍保留在 cropMap 中，回到主地图后会重新挂载。
	FarmManager.detach()

	# 本次运行第一次进客栈时读取一次存档，之后以内存里的布局为准
	InnManager.ensure_loaded()

	_wall_shape = ConvexPolygonShape2D.new()
	_wall_shape.points = PackedVector2Array([
		Vector2(0, -8),
		Vector2(16, 0),
		Vector2(0, 8),
		Vector2(-16, 0),
	])

	_zone_overlay.configure(_ground_base)
	_preview.configure(_ground_base)
	# 区域瓦片本身是半透明的，稍微提亮以便在木地板上看清
	_kitchen_zone.modulate = Color(1.4, 1.4, 1.4, 1.0)
	_operating_zone.modulate = Color(1.45, 1.3, 1.05, 1.0)

	_build_ui.selection_changed.connect(_on_selection_changed)
	_build_ui.zones_cleared.connect(_on_zones_cleared)
	_build_ui.save_requested.connect(_on_save_requested)
	_build_ui.restore_requested.connect(_on_restore_requested)
	_build_ui.exit_requested.connect(_on_exit_requested)
	_build_ui.move_remove_requested.connect(_on_move_remove_requested)
	_stove_ui.closed.connect(_on_ui_closed)
	_cupboard_ui.closed.connect(_on_ui_closed)
	_counter_ui.closed.connect(_on_ui_closed)
	_custom_appearance_ui.closed.connect(_on_ui_closed)
	_stove_ui.cooking_cancelled.connect(_on_cooking_cancelled)
	CookingManager.stove_state_changed.connect(_on_stove_state_changed)

	_load_diner_appearance()
	_dining_ui.order_pressed.connect(_on_order_card_pressed)
	DiningManager.tables_changed.connect(_on_dining_tables_changed)
	DiningManager.table_state_changed.connect(_on_table_state_changed)
	DiningManager.table_order_changed.connect(_on_table_order_changed)
	DiningManager.orders_changed.connect(_on_orders_changed)
	DiningManager.table_settled.connect(_on_table_settled)
	DiningManager.party_spawn_requested.connect(_on_party_spawn_requested)
	DiningManager.party_despawn_requested.connect(_on_party_despawn_requested)
	DiningManager.table_eating_started.connect(_on_table_eating_started)
	BusinessManager.business_state_changed.connect(_on_business_state_changed)

	if _diner_spawn_point != null:
		_diner_spawn_point.global_position = _cell_center(SPAWN_CELL)
		if not _diner_spawn_point.is_configured():
			_diner_spawn_point.spawn_cell = SPAWN_CELL

	_cooking_overlay = Node2D.new()
	_cooking_overlay.name = "CookingOverlay"
	_cooking_overlay.z_index = WorldSort.OVERLAY_Z
	add_child(_cooking_overlay)
	_preview.z_index = WorldSort.OVERLAY_Z

	_repaint_all()
	_refresh_dining_visuals()
	_update_dining_ui()
	_update_world_sort()

	if SceneRouter.inn_mode == SceneRouter.InnMode.EDIT:
		_enter_edit_mode()
	else:
		_enter_visit_mode()

func is_edit_mode() -> bool:
	return SceneRouter.inn_mode == SceneRouter.InnMode.EDIT

func _exit_tree() -> void:
	remove_from_group("inn_scene")
	DiningManager.detach_scene()

func _enter_edit_mode() -> void:
	# 编辑模式没有营业界面；进入装修即停止营业，避免布局锁死。
	if BusinessManager.is_open:
		BusinessManager.close_business()
	if _dining_ui != null:
		_dining_ui.set_active(false)

	# 编辑模式下没有玩家角色
	_player.visible = false
	_player.set_physics_process(false)
	_player.set_process(false)
	_player.set_process_unhandled_input(false)
	_player.set_character_input_enabled(false)
	var shape := _player.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape:
		shape.disabled = true
	var game_ui := _player.get_node_or_null("GameUI")
	if game_ui:
		game_ui.visible = false
		# main_ui 内部用 CanvasLayer 承载时辰/快捷栏，CanvasLayer 不受父级可见性影响
		for child in game_ui.get_children():
			if child is CanvasLayer:
				child.visible = false

	_editor_camera.position = _cell_center(SPAWN_CELL) + Vector2(0, -40)
	_editor_camera.enabled = true
	_editor_camera.make_current()

	_zone_overlay.edit_guides_visible = true
	_prompt.visible = false

	# 记录“本次编辑的初始布局”，供“恢复初始布局”按钮使用
	InnManager.begin_edit()
	_build_ui.open()
	# 进入编辑时不保留上一次的物品/墙体选择，鼠标指针保持空。
	_moving_group = {}
	_mirror_selected = false
	_last_selected_item = 0
	_hide_ghost()
	_free_move_ghost()
	_set_preview(false, [], false, false)
	_build_ui.enter_neutral_state()
	_mode = BuildUi.PlaceMode.NONE
	_on_selection_changed(_mode, _build_ui.get_wall_variant())

func _enter_visit_mode() -> void:
	_build_ui.close()
	_editor_camera.enabled = false
	_player.global_position = _cell_center(SPAWN_CELL)
	_player_camera.make_current()
	_entrance_cooldown = ENTRANCE_COOLDOWN

	_zone_overlay.edit_guides_visible = false
	_update_zone_visibility()
	_set_player_frozen(false)
	_ensure_player_rag()
	if _dining_ui != null:
		_dining_ui.set_active(BusinessManager.is_open)
	_update_dining_ui()
	_restore_persisted_parties()
	_update_world_sort()

func _process(delta: float) -> void:
	_update_world_sort()
	if is_edit_mode():
		_process_editor_camera(delta)
		_process_drag_paint()
	else:
		if _active_ui == null:
			if _entrance_cooldown > 0.0:
				_entrance_cooldown -= delta
			if not _exiting and _entrance_cooldown <= 0.0:
				if InnManager.is_entrance(_world_to_cell(_player.global_position)):
					_exiting = true
					SceneRouter.exit_inn()
		_update_interaction()
		_update_cooking_overlay()
		_update_dining_proximity()

	_update_hover()

func _process_editor_camera(delta: float) -> void:
	var direction := Input.get_vector("walk_left", "walk_right", "walk_up", "walk_down")
	if direction != Vector2.ZERO:
		_editor_camera.position += direction * EDIT_CAMERA_SPEED * delta

func _process_drag_paint() -> void:
	# 按下时拾取了物品的那次点击，松开前不再继续放置，
	# 避免轻微的鼠标移动把刚拿起的物品又放回附近。
	if _drag_button != 0 and not _suppress_paint_until_release:
		_paint_at_mouse(false)

func _unhandled_input(event: InputEvent) -> void:
	if is_edit_mode():
		if not _build_ui.visible:
			return
		if event is InputEventMouseButton:
			var mouse_event := event as InputEventMouseButton
			if mouse_event.button_index == MOUSE_BUTTON_RIGHT and mouse_event.pressed:
				_cancel_current_selection()
				get_viewport().set_input_as_handled()
				return
			if mouse_event.button_index == MOUSE_BUTTON_MIDDLE and mouse_event.pressed:
				_toggle_mirror()
				get_viewport().set_input_as_handled()
				return
			if mouse_event.button_index != MOUSE_BUTTON_LEFT:
				return
			if mouse_event.pressed:
				_drag_button = MOUSE_BUTTON_LEFT
				_last_paint_cell = Vector2i(99999, 99999)
				_paint_at_mouse(true)
			elif _drag_button == MOUSE_BUTTON_LEFT:
				_drag_button = 0
				_suppress_paint_until_release = false
		return

	# 拜访模式：靠近灶台 / 储物柜按空格交互
	if _active_ui != null:
		return
	if event.is_action_pressed("ui_accept") and (_nearest_interactable != null or _interaction_table != InnManager.INVALID_CELL):
		get_viewport().set_input_as_handled()
		_interact()

func _on_selection_changed(mode: int, wall_variant: int) -> void:
	_mode = mode
	_wall_variant = wall_variant
	# 选中物品变化时重置镜像状态
	var selected := _build_ui.get_selected_equipment()
	if selected != _last_selected_item:
		_mirror_selected = false
		_last_selected_item = selected
	_update_zone_visibility()
	_update_hover()

# ==================== 放置 / 拆除 ====================
func _paint_at_mouse(from_press: bool = false) -> void:
	if _is_mouse_over_ui():
		return
	var cell := _mouse_cell()
	# 地板按 2×2 对齐后的锚点判重，鼠标在同一块内移动时不会重复绘制
	var anchor := _brush_anchor(cell)
	if anchor == _last_paint_cell:
		return
	_last_paint_cell = anchor
	if _try_place(cell, from_press):
		_repaint_all()

func _try_place(cell: Vector2i, allow_pickup: bool = true) -> bool:
	# 营业期间锁定布局修改
	if BusinessManager.is_open:
		_build_ui.flash_status("营业中不能修改布局")
		return false

	# 正在移动物品：点击空地放下
	if not _moving_group.is_empty():
		var moving_data := InnManager.get_placeable(int(_moving_group["id"]))
		if moving_data == null:
			return false
		var moving_anchor := InnManager.object_anchor_for_center(cell, moving_data, bool(_moving_group.get("mirrored", false)))
		if InnManager.place_moved_group(_moving_group, moving_anchor):
			_moving_group = {}
			_build_ui.exit_move_mode()
			# 移动完成后不自动选中任何物品类型，保持纯鼠标状态
			_build_ui.cancel_selection()
			_free_move_ghost()
			return true
		return false

	# 删除模式：只有选中删除按钮时才会删除对应内容
	if _build_ui.get_delete_mode():
		match _mode:
			BuildUi.PlaceMode.FLOOR:
				return InnManager.remove_floor_block(_brush_cells(cell))
			BuildUi.PlaceMode.WALL:
				return InnManager.remove_wall(cell)
			BuildUi.PlaceMode.ZONE, BuildUi.PlaceMode.ZONE_ERASE:
				return InnManager.erase_zone_block(_brush_cells(cell))
		return false

	# 只有鼠标没有选中任何工具/物品时，点击已放置物品才进入移动模式。
	# 只要当前选中了物体 / 地面 / 墙体 / 区域等工具，就永远执行放置逻辑，不拾取已有物体；
	# 想移动物体必须先右键取消选择。
	# allow_pickup 只在鼠标按下时为 true，拖动刷地板/墙时不会误拿起。
	if _mode == BuildUi.PlaceMode.NONE and allow_pickup and InnManager.occupancy.has(cell):
		if DiningManager.is_dirty_object_at(cell):
			_build_ui.flash_status("脏桌需要先清理，不能移动")
			return false
		var picked := InnManager.pick_up_object(cell)
		if not picked.is_empty():
			_moving_group = picked
			_suppress_paint_until_release = true
			_build_ui.enter_move_mode()
			_build_move_ghost()
			return true
		return false

	match _mode:
		BuildUi.PlaceMode.FLOOR:
			return InnManager.place_earth_floor_block(_brush_cells(cell))
		BuildUi.PlaceMode.FLOOR_APPEARANCE:
			return InnManager.restyle_floor_block(_brush_cells(cell), _build_ui.get_floor_style())
		BuildUi.PlaceMode.WALL:
			return InnManager.place_wall_auto(cell)
		BuildUi.PlaceMode.ZONE:
			return InnManager.paint_zone_block(_brush_cells(cell), _build_ui.get_zone_type())
		BuildUi.PlaceMode.ZONE_ERASE:
			return InnManager.erase_zone_block(_brush_cells(cell))
		BuildUi.PlaceMode.OBJECT:
			var data := InnManager.get_placeable(_build_ui.get_selected_equipment())
			if data == null:
				return false
			# 鼠标所在格视为占地中心，反推后角锚点
			var anchor := InnManager.object_anchor_for_center(cell, data, _mirror_selected)
			if InnManager.is_counter_cabinet(data):
				return InnManager.place_counter(anchor, _mirror_selected)
			return InnManager.place_object(anchor, data, _mirror_selected)
	return false

func _on_move_remove_requested() -> void:
	# 物品在拿起时已经移出布局，这里直接丢弃即可
	_moving_group = {}
	_build_ui.exit_move_mode()
	_build_ui.cancel_selection()
	_free_move_ghost()
	_repaint_all()

func _cancel_current_selection() -> void:
	if not _moving_group.is_empty():
		_cancel_move_if_needed()
	_build_ui.cancel_selection()

func _toggle_mirror() -> void:
	# 移动中的物品：整组一起翻转
	if not _moving_group.is_empty():
		_toggle_moving_group_mirror()
		return

	# 正在放置新物品：翻转幽灵预览
	if _mode == BuildUi.PlaceMode.OBJECT:
		_toggle_selected_ghost_mirror()
		return

	# 未选任何工具时，中键才可以直接拿起鼠标下的物品并翻转
	if _mode != BuildUi.PlaceMode.NONE or _is_mouse_over_ui():
		return
	var cell := _mouse_cell()
	if not InnManager.occupancy.has(cell):
		return
	if DiningManager.is_dirty_object_at(cell):
		_build_ui.flash_status("脏桌需要先清理，不能移动")
		return
	var data := InnManager.get_placeable(InnManager.object_id_at(cell))
	if data == null or (data.mirroredTexture == null and not data.mirrorable):
		return
	var picked := InnManager.pick_up_object(cell)
	if picked.is_empty():
		return
	_moving_group = picked
	_suppress_paint_until_release = true
	_build_ui.enter_move_mode()
	_build_move_ghost()
	_toggle_moving_group_mirror()
	_update_hover()

func _toggle_moving_group_mirror() -> void:
	if _moving_group.is_empty():
		return
	var base_data := InnManager.get_placeable(int(_moving_group["id"]))
	if base_data == null or (base_data.mirroredTexture == null and not base_data.mirrorable):
		return
	var new_state := not bool(_moving_group.get("mirrored", false))
	_moving_group["mirrored"] = new_state
	if String(_moving_group.get("kind", "")) == "counter":
		# 柜台组合竖直/水平镜像时，前后实体的相对偏移交换 x/y
		for part in _moving_group.get("chairs", []):
			var rel: Vector2i = part["rel"]
			part["rel"] = Vector2i(rel.y, rel.x)
			part["mirrored"] = new_state
	else:
		var table_footprint := base_data.get_footprint()
		for chair in _moving_group.get("chairs", []):
			var chair_data := InnManager.get_placeable(int(chair["id"]))
			var previous_mirrored := bool(chair.get("mirrored", false))
			var new_rel := InnManager.mirror_group_rel(Vector2i(chair["rel"]), table_footprint)
			chair["rel"] = new_rel
			chair["mirrored"] = InnManager.mirrored_chair_state_for_side(
				base_data, new_rel, chair_data, new_state, previous_mirrored
			)
	_build_move_ghost()
	_build_ui.flash_status("已切换镜像贴图" if new_state else "已恢复原贴图")
	_update_hover()

func _toggle_selected_ghost_mirror() -> void:
	var data := InnManager.get_placeable(_build_ui.get_selected_equipment())
	if data == null or (data.mirroredTexture == null and not data.mirrorable):
		return
	_mirror_selected = not _mirror_selected
	if _ghost != null:
		_apply_mirror_to_node(_ghost, data, _mirror_selected)
		PlaceableShadow.set_mirrored(_ghost, _mirror_selected)
	_build_ui.flash_status("已切换镜像贴图" if _mirror_selected else "已恢复原贴图")
	_update_hover()

func _on_save_requested() -> void:
	_cancel_move_if_needed()
	if InnManager.save_layout():
		_build_ui.flash_status("布局已保存")
	else:
		_build_ui.flash_status("保存失败")

func _on_restore_requested() -> void:
	_discard_move_if_needed()
	InnManager.restore_snapshot()
	_repaint_all()
	_build_ui.flash_status("已恢复初始布局")

func _on_exit_requested() -> void:
	_cancel_move_if_needed()
	if not InnManager.is_layout_dirty():
		_finish_exit()
		return
	_show_exit_dialog()

func _show_exit_dialog() -> void:
	if _exit_dialog == null:
		_exit_dialog = ConfirmationDialog.new()
		_exit_dialog.title = "保存布局"
		_exit_dialog.dialog_text = "当前布局还没有保存，是否保存？"
		_exit_dialog.ok_button_text = "保存并退出"
		_exit_dialog.cancel_button_text = "不保存退出"
		_exit_dialog.confirmed.connect(_on_exit_save_confirmed)
		# 仅取消按钮真正执行“不保存退出”；右上角 X / Esc 关闭对话框只回到编辑界面。
		_exit_dialog.close_requested.connect(_on_exit_dialog_close_requested)
		var cancel_button := _exit_dialog.get_cancel_button()
		if cancel_button != null:
			cancel_button.pressed.connect(_on_exit_discard_confirmed)
		var ui_layer := get_node_or_null("UILayer")
		if ui_layer != null:
			ui_layer.add_child(_exit_dialog)
		else:
			add_child(_exit_dialog)
	_exit_dialog.popup_centered(Vector2i(440, 160))

func _on_exit_save_confirmed() -> void:
	if InnManager.save_layout():
		_build_ui.flash_status("布局已保存")
		_finish_exit()
	else:
		_build_ui.flash_status("保存失败")

func _on_exit_discard_confirmed() -> void:
	InnManager.discard_unsaved_layout()
	_finish_exit()

func _on_exit_dialog_close_requested() -> void:
	# 点击右上角 X：既不保存也不退出，只关闭弹窗回到编辑界面。
	if _exit_dialog != null:
		_exit_dialog.hide()
	_build_ui.flash_status("已取消退出")

func _finish_exit() -> void:
	_exiting = true
	SceneRouter.exit_inn()

# 保存 / 退出时把正在移动的物品放回原位，避免丢失
func _cancel_move_if_needed() -> void:
	if _moving_group.is_empty():
		return
	var original: Vector2i = _moving_group.get("anchor", Vector2i.ZERO)
	InnManager.place_moved_group(_moving_group, original)
	_moving_group = {}
	_build_ui.exit_move_mode()
	_free_move_ghost()
	_repaint_all()

# 恢复初始布局时直接丢弃移动中的物品（快照会恢复原布局）
func _discard_move_if_needed() -> void:
	if _moving_group.is_empty():
		return
	_moving_group = {}
	_build_ui.exit_move_mode()
	_free_move_ghost()

# ==================== 绘制 ====================
func _repaint_all() -> void:
	_repaint_floors()
	_repaint_walls()
	_repaint_zones()
	_sync_objects()
	_rebuild_wall_collision()
	_zone_overlay.queue_redraw()
	_build_ui.set_remaining_count(InnManager.remaining_floor_count())
	_update_zone_visibility()
	_update_cooking_overlay()
	_update_hover()
	DiningManager.refresh_tables()
	_refresh_dining_visuals()
	_update_dining_ui()

func _repaint_floors() -> void:
	for sub in _ground.get_corner_layers():
		sub.clear()
	# 按地板样式分别做地形连接：夯土地面为默认地面，木地板 / 石板作为外观样式。
	var earth_cells: Array[Vector2i] = []
	var wood_cells: Array[Vector2i] = []
	var stone_cells: Array[Vector2i] = []
	for cell in InnManager.get_default_floor_cells():
		earth_cells.append(InnManager.diamond_to_map_cell(cell))
	for cell in InnManager.get_floor_cells():
		if InnManager.is_default_floor(cell):
			continue
		var map_cell := InnManager.diamond_to_map_cell(cell)
		match InnManager.get_floor_style(cell):
			InnManager.FLOOR_STYLE_WOOD:
				wood_cells.append(map_cell)
			InnManager.FLOOR_STYLE_STONE:
				stone_cells.append(map_cell)
			_:
				earth_cells.append(map_cell)
	_ground_base.set_cells_terrain_connect(earth_cells, TERRAIN_SET, FLOOR_TERRAIN_EARTH, false)
	_ground_base.set_cells_terrain_connect(wood_cells, TERRAIN_SET, FLOOR_TERRAIN_WOOD, false)
	_ground_base.set_cells_terrain_connect(stone_cells, TERRAIN_SET, FLOOR_TERRAIN_STONE, false)

func _repaint_walls() -> void:
	var walls := InnManager.get_all_walls()
	var back_cells: Dictionary = {}
	var front_cells: Dictionary = {}
	for cell in walls.keys():
		var info: Dictionary = walls[cell]
		if bool(info.get("tall", true)):
			back_cells[cell] = true
		else:
			front_cells[cell] = true

	# 高矮墙交汇的拐角同时放入两层，让两段墙都能在拐角处收口
	var tall_short_junctions: Dictionary = {}
	for cell in walls.keys():
		var info: Dictionary = walls[cell]
		if not bool(info.get("corner", false)):
			continue
		var neighbor_tall := false
		var neighbor_short := false
		for offset in InnManager.ALL_DIRS:
			var neighbor: Vector2i = cell + offset
			if not walls.has(neighbor):
				continue
			if bool((walls[neighbor] as Dictionary).get("tall", true)):
				neighbor_tall = true
			else:
				neighbor_short = true
		if neighbor_tall and neighbor_short:
			back_cells[cell] = true
			front_cells[cell] = true
			tall_short_junctions[cell] = true

	# 墙格 -> 贴图，改为逐格 Sprite2D，才能和物品 / 玩家一起按 Y 排序
	var desired: Dictionary = {}
	for cell in back_cells.keys():
		desired[_wall_key(cell, true)] = {
			"cell": cell,
			"tall": true,
			"column": _wall_tile_column(cell, back_cells),
		}
	for cell in front_cells.keys():
		# 高矮墙交汇角仍保留在 front_cells 中供相邻矮墙判断连接方向，
		# 但不再额外绘制矮墙层贴图：交汇角由高墙层单独收口，
		# 否则叠加的矮墙顶部瓦片会突出到高墙一侧形成错误贴图。
		if tall_short_junctions.has(cell):
			continue
		desired[_wall_key(cell, false)] = {
			"cell": cell,
			"tall": false,
			"column": _wall_tile_column(cell, front_cells),
		}
	_sync_wall_sprites(desired)

func _wall_key(cell: Vector2i, tall: bool) -> String:
	return "%d_%d_%d" % [cell.x, cell.y, 1 if tall else 0]

func _sync_wall_sprites(desired: Dictionary) -> void:
	# 移除不再需要的墙格贴图
	for key in _wall_sprites.keys():
		if desired.has(key):
			continue
		var stale: Sprite2D = _wall_sprites[key]
		_wall_sprites.erase(key)
		if is_instance_valid(stale):
			stale.queue_free()

	# 新增 / 更新墙格贴图
	for key in desired.keys():
		var spec: Dictionary = desired[key]
		var cell: Vector2i = spec["cell"]
		var tall: bool = bool(spec["tall"])
		var column: int = int(spec["column"])
		var sprite: Sprite2D = _wall_sprites.get(key, null)
		if sprite == null:
			sprite = Sprite2D.new()
			sprite.centered = true
			sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			_walls_node.add_child(sprite)
			_wall_sprites[key] = sprite

		sprite.texture = _wall_texture(tall, column)
		# 以格子底顶点作为排序基准；贴图底边对齐该点。
		# 高矮墙同格时给矮墙一个极小的 Y 偏移，保证矮墙后绘制、收在下方。
		var center := _cell_center(cell)
		var sort_y := center.y + 8.0
		if not tall:
			sort_y += 0.01
		sprite.position = Vector2(center.x, sort_y)
		sprite.offset = Vector2(0, -WALL_TEXTURE_HEIGHT * 0.5)

func _wall_texture(tall: bool, column: int) -> AtlasTexture:
	var key := "%d_%d" % [1 if tall else 0, column]
	if _wall_texture_cache.has(key):
		return _wall_texture_cache[key]

	var source_id := 2 if tall else 3
	var atlas_coords := Vector2i(column, 0) if tall else Vector2i(column, 1)
	var atlas := AtlasTexture.new()
	var source := WALL_TILE_SET.get_source(source_id) as TileSetAtlasSource
	if source != null:
		atlas.atlas = source.texture
		atlas.region = source.get_tile_texture_region(atlas_coords)
		atlas.filter_clip = true
	_wall_texture_cache[key] = atlas
	return atlas

# 根据墙格与同层相邻墙格的连接情况，挑选 original_tileset 中对应的墙片。
const WALL_COLUMN_BY_BITS: Dictionary = {
	0: 10,   # 无连接
	1: 0,    # BR
	2: 5,    # BL
	3: 9,    # BR + BL
	4: 2,    # TL
	5: 1,    # BR + TL
	6: 7,    # BL + TL
	7: 13,   # BR + BL + TL
	8: 3,    # TR
	9: 6,    # BR + TR
	10: 4,   # BL + TR
	11: 12,  # BR + BL + TR
	12: 8,   # TL + TR
	13: 15,  # BR + TL + TR
	14: 14,  # BL + TL + TR
	15: 11,  # 四个方向都有墙
}

func _wall_tile_column(cell: Vector2i, cells: Dictionary) -> int:
	var bits := 0
	if cells.has(cell + InnManager.DIR_X_POS):
		bits |= 1
	if cells.has(cell + InnManager.DIR_Y_POS):
		bits |= 2
	if cells.has(cell + InnManager.DIR_X_NEG):
		bits |= 4
	if cells.has(cell + InnManager.DIR_Y_NEG):
		bits |= 8
	return int(WALL_COLUMN_BY_BITS.get(bits, 10))

func _repaint_zones() -> void:
	for sub in _kitchen_zone.get_corner_layers():
		sub.clear()
	for sub in _operating_zone.get_corner_layers():
		sub.clear()

	# 区域是覆盖在地板上的平面色块，直接使用图集里的「完整菱形」瓦片，
	# 避免 corner 混合在 STACKED 布局下选到残缺的边角瓦片。
	for cell in InnManager.zones.keys():
		var map_cell := InnManager.diamond_to_map_cell(cell)
		if int(InnManager.zones[cell]) == InnManager.Zone.KITCHEN:
			_kitchen_zone_base.set_cell(map_cell, 6, Vector2i(0, 3))
		elif int(InnManager.zones[cell]) == InnManager.Zone.OPERATING:
			_operating_zone_base.set_cell(map_cell, 5, Vector2i(0, 3))

	_update_zone_visibility()

func _update_zone_visibility() -> void:
	var edit_visible := is_edit_mode() and _build_ui.visible
	var mode := _build_ui.get_mode()
	var show_kitchen := false
	var show_operating := false
	if edit_visible:
		if mode == BuildUi.PlaceMode.ZONE:
			# 只有选中厨房区 / 经营区工具时，才显示对应区域。
			if _build_ui.get_zone_type() == InnManager.Zone.KITCHEN:
				show_kitchen = true
			else:
				show_operating = true
		elif mode == BuildUi.PlaceMode.ZONE_ERASE:
			# 擦除区域需要看到当前区域分布。
			show_kitchen = true
			show_operating = true
		elif mode == BuildUi.PlaceMode.OBJECT:
			# 只有明确选中必须在某个区域放置的物品时，才显示对应区域。
			var data := InnManager.get_placeable(_build_ui.get_selected_equipment())
			if data != null:
				if data.requiredZone == PlaceableData.RequiredZone.KITCHEN:
					show_kitchen = true
				elif data.requiredZone == PlaceableData.RequiredZone.OPERATING:
					show_operating = true
	_kitchen_zone.visible = show_kitchen
	_operating_zone.visible = show_operating

	var zone_mode := show_kitchen or show_operating
	_zone_overlay.zone_mode = zone_mode
	if show_kitchen and not show_operating:
		_zone_overlay.zone_filter = InnManager.Zone.KITCHEN
	elif show_operating and not show_kitchen:
		_zone_overlay.zone_filter = InnManager.Zone.OPERATING
	else:
		_zone_overlay.zone_filter = InnManager.Zone.NONE
	# 区域模式下隐藏黄色默认地板底色，避免和橙色经营区混淆
	_zone_overlay.show_default_floor = not zone_mode
	_zone_overlay.queue_redraw()

func _on_zones_cleared() -> void:
	_repaint_all()
	_update_zone_visibility()

func _sync_objects() -> void:
	# 移除已经被删除 / 类型 / 镜像状态变化的物品节点
	var stale: Array[Vector2i] = []
	for anchor in _object_nodes.keys():
		var node: Node2D = _object_nodes[anchor]
		var id: int = int(InnManager.objects.get(anchor, 0))
		var mirrored := bool(node.get_meta("mirrored", false))
		if id <= 0 or not is_instance_valid(node) or int(node.get_meta("placeable_id", 0)) != id \
				or mirrored != InnManager.is_object_mirrored(anchor):
			stale.append(anchor)
	for anchor in stale:
		var node: Node2D = _object_nodes[anchor]
		_object_nodes.erase(anchor)
		if is_instance_valid(node):
			node.queue_free()

	# 创建新增的物品节点
	for anchor in InnManager.objects.keys():
		if _object_nodes.has(anchor):
			continue
		var id: int = int(InnManager.objects[anchor])
		var data := InnManager.get_placeable(id)
		if data == null or data.scene == null:
			continue
		var mirrored := InnManager.is_object_mirrored(anchor)
		var node: Node2D = data.scene.instantiate()
		node.name = "Object_%d_%d" % [anchor.x, anchor.y]
		# 物品整体作为一个 Y 排序单位：关闭根节点的 y_sort，
		# 否则子精灵会被拆进父级的 Y 排序列表，按精灵自身位置而不是脚下排序。
		node.y_sort_enabled = false
		_apply_mirror_to_node(node, data, mirrored)
		# 素材水平中心对齐占地范围外接框中心，最底部对齐占地前角的底顶点；
		# 这样左右两侧与素材区域边缘贴合，visualOffset 仅用于像素级微调。
		var footprint := data.get_footprint_mirrored(mirrored)
		var front_center := _cell_center(data.front_cell_mirrored(anchor, mirrored))
		var bbox_center := Vector2(
			front_center.x - 8.0 * float(footprint.x - footprint.y),
			front_center.y
		)
		var visual_pos := _visual_position(node, bbox_center) + data.visualOffset
		# 节点原点放在「占地前角格底顶点」作为 Y 排序基准；
		# 子精灵整体反向偏移，保持视觉位置不变。
		# 这样物品的排序基准是脚下而不是精灵中心，才能和墙 / 玩家正确遮挡。
		var sort_pos := front_center + Vector2(0, 8)
		var visual_delta := visual_pos - sort_pos
		for child in node.get_children():
			if child is Node2D:
				(child as Node2D).position += visual_delta
		node.position = sort_pos
		node.set_meta("placeable_id", id)
		node.set_meta("mirrored", mirrored)
		node.set_meta("anchor", anchor)
		_objects.add_child(node)
		PlaceableShadow.apply(
			node, data, mirrored,
			node.to_local(_footprint_shadow_center(anchor, data, mirrored))
		)
		_object_nodes[anchor] = node

		# 用 footprint 自动生成碰撞，场景里原有的碰撞体不再使用
		_apply_footprint_collision(node, anchor, data, mirrored)

		if node is StorageCabinet:
			var inventory := InnManager.get_storage_inventory(anchor)
			if inventory == null:
				inventory = Inventory.new()
				InnManager.storage_inventories[anchor] = inventory
			# 资源容量调整后，已有库存也同步扩充
			inventory.ensureSlotCount(data.storageCapacity)
			inventory.sanitizeSlots()
			node.bind_inventory(inventory, data.storageType)

# 碰撞生成规则：
# - useSceneCollision = false（默认）：按 footprint 自动生成，每格一个菱形碰撞体；
#   场景里原有的 CollisionShape2D / CollisionPolygon2D 会被移除。
# - useSceneCollision = true：保留 .tscn 里手写的碰撞形状，用于大型物品的精确微调。
func _apply_footprint_collision(node: Node2D, anchor: Vector2i, data: PlaceableData, mirrored: bool = false) -> void:
	if data.useSceneCollision:
		var scene_body: StaticBody2D = node as StaticBody2D
		if scene_body != null:
			scene_body.collision_layer = 1
			scene_body.collision_mask = 0
			return
		# 场景根不是 StaticBody2D 时退回自动碰撞，避免物品没有碰撞

	_strip_collision_shapes(node)

	var body: StaticBody2D = node as StaticBody2D
	if body == null:
		body = StaticBody2D.new()
		body.name = "FootprintCollision"
		node.add_child(body)
	body.collision_layer = 1
	body.collision_mask = 0

	for cell in data.footprint_cells_mirrored(anchor, mirrored):
		var shape := CollisionShape2D.new()
		shape.shape = _wall_shape
		shape.position = _cell_center(cell) - node.position
		body.add_child(shape)

func _strip_collision_shapes(node: Node) -> void:
	for child in node.get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			child.queue_free()
		else:
			_strip_collision_shapes(child)

func _rebuild_wall_collision() -> void:
	for child in _wall_collision.get_children():
		_wall_collision.remove_child(child)
		child.queue_free()

	var walls := InnManager.get_all_walls()
	for cell in walls.keys():
		var shape := CollisionShape2D.new()
		shape.shape = _wall_shape
		shape.position = _cell_center(cell)
		_wall_collision.add_child(shape)

# ==================== 交互（拜访模式） ====================
func _update_interaction() -> void:
	_interaction_table = InnManager.INVALID_CELL
	if _active_ui != null:
		_prompt.visible = false
		return

	_nearest_interactable = null
	_interaction_table = _find_nearest_table_in_range()
	if _interaction_table != InnManager.INVALID_CELL:
		_prompt.visible = true
		_prompt_label.text = _table_prompt_text(_interaction_table)
		return
	var best := INTERACT_RANGE
	for anchor in _object_nodes.keys():
		var node: Node2D = _object_nodes[anchor]
		if not is_instance_valid(node):
			continue
		var data := InnManager.get_placeable(int(InnManager.objects.get(anchor, 0)))
		var counter_cabinet := InnManager.is_counter_cabinet(data)
		var counter_body := InnManager.is_counter_body(data)
		if not (node is Stove or node is StorageCabinet or node is Wardrobe or counter_cabinet or counter_body):
			continue
		# 多格家具按占地范围内最近的格子计算距离，站在任意一侧都能交互；
		# 柜台后柜按整体占地判断，玩家可以站在前后过道里操作。
		var distance := INF
		if data != null:
			var mirrored := InnManager.is_object_mirrored(anchor)
			for cell in data.footprint_cells_mirrored(anchor, mirrored):
				distance = minf(distance, _player.global_position.distance_to(_cell_center(cell)))
		else:
			distance = _player.global_position.distance_to(node.global_position)
		if distance < best:
			best = distance
			_nearest_interactable = node

	_prompt.visible = _nearest_interactable != null
	if _nearest_interactable is Stove:
		var anchor := _interactable_anchor(_nearest_interactable)
		if CookingManager.is_stove_ready(anchor):
			_prompt_label.text = "按空格收获菜品"
		elif CookingManager.is_stove_cooking(anchor):
			_prompt_label.text = "按空格查看烹饪进度"
		else:
			var tool_name := CookingTool.get_display_name(_cooking_tool_at(anchor))
			if tool_name.is_empty():
				tool_name = "灶台"
			_prompt_label.text = "按空格使用%s" % tool_name
	elif _nearest_interactable is StorageCabinet:
		_prompt_label.text = "按空格打开储物柜"
	elif _nearest_interactable is Wardrobe:
		_prompt_label.text = "按空格更换外观"
	elif _nearest_is_counter_cabinet():
		_prompt_label.text = "按空格打开柜台柜子"
	elif _nearest_is_counter_body():
		_prompt_label.text = "按空格查看/编辑菜谱"

func _nearest_is_counter_body() -> bool:
	if _nearest_interactable == null:
		return false
	var anchor := _interactable_anchor(_nearest_interactable)
	var data := InnManager.get_placeable(int(InnManager.objects.get(anchor, 0)))
	return InnManager.is_counter_body(data)

func _nearest_is_counter_cabinet() -> bool:
	if _nearest_interactable == null:
		return false
	var anchor := _interactable_anchor(_nearest_interactable)
	var data := InnManager.get_placeable(int(InnManager.objects.get(anchor, 0)))
	return InnManager.is_counter_cabinet(data)

func _interact() -> void:
	if _interaction_table != InnManager.INVALID_CELL:
		if _try_clean_table(_interaction_table):
			return
		_try_serve_table(_interaction_table)
		return
	if _nearest_interactable is Stove:
		var anchor := _interactable_anchor(_nearest_interactable)
		if CookingManager.is_stove_ready(anchor):
			_harvest_stove(anchor)
		else:
			_open_stove_ui(anchor)
	elif _nearest_interactable is StorageCabinet:
		_open_cupboard_ui(_nearest_interactable)
	elif _nearest_interactable is Wardrobe:
		_open_custom_appearance_ui()
	elif _nearest_is_counter_cabinet():
		_open_counter_cabinet_ui()
	elif _nearest_is_counter_body():
		_open_counter_body_ui()

func _open_counter_body_ui() -> void:
	if _counter_ui == null:
		return
	_active_ui = _counter_ui
	_set_player_frozen(true)
	_set_main_hud_visible(false)
	_counter_ui.open()

func _interactable_anchor(node: Node2D) -> Vector2i:
	return node.get_meta("anchor", Vector2i(99999, 99999))

func _open_stove_ui(anchor: Vector2i) -> void:
	var inventories: Array[Inventory] = []
	for cell in InnManager.objects.keys():
		if InnManager.zone_at(cell) != InnManager.Zone.KITCHEN:
			continue
		var data := InnManager.get_placeable(int(InnManager.objects[cell]))
		if data == null or not data.is_storage():
			continue
		var inventory := InnManager.get_storage_inventory(cell)
		if inventory != null:
			inventories.append(inventory)

	_active_ui = _stove_ui
	_set_player_frozen(true)
	_set_main_hud_visible(false)
	_stove_ui.open(anchor, inventories, _player.playerInventory, _cooking_tool_at(anchor))

func _cooking_tool_at(anchor: Vector2i) -> int:
	var data := InnManager.get_placeable(int(InnManager.objects.get(anchor, 0)))
	if data == null:
		return CookingTool.Kind.STOVE
	return int(data.cooking_tool)

func _open_cupboard_ui(cabinet: StorageCabinet) -> void:
	if cabinet.inventory == null:
		return
	_active_ui = _cupboard_ui
	_set_player_frozen(true)
	_set_main_hud_visible(false)
	_cupboard_ui.open(cabinet.inventory, _player.playerInventory, cabinet.storage_type)

func _open_counter_cabinet_ui() -> void:
	var inventory := InnManager.get_counter_inventory()
	if inventory == null:
		return
	_active_ui = _cupboard_ui
	_set_player_frozen(true)
	_set_main_hud_visible(false)
	_cupboard_ui.open(inventory, _player.playerInventory, "Counter Cabinet")

func _open_custom_appearance_ui() -> void:
	if _custom_appearance_ui == null:
		return
	_active_ui = _custom_appearance_ui
	_set_player_frozen(true)
	_set_main_hud_visible(false)
	_custom_appearance_ui.open(_player)

func _on_ui_closed() -> void:
	_active_ui = null
	_set_player_frozen(false)
	_set_main_hud_visible(true)
	_update_dining_ui()

# 打开交互 UI 时隐藏整个 HUD（main_ui + 右上角点单 HUD），关闭后恢复。
func _set_main_hud_visible(visible: bool) -> void:
	if _player != null:
		var game_ui := _player.get_node_or_null("GameUI")
		if game_ui != null:
			game_ui.visible = visible
			# main_ui 内部使用 CanvasLayer，CanvasLayer 不受父级 visible 影响。
			for child in game_ui.get_children():
				if child is CanvasLayer:
					child.visible = visible
	if _dining_ui != null:
		_dining_ui.set_active(
			visible and BusinessManager.is_open and not is_edit_mode() and _active_ui == null
		)
	if not visible and _prompt != null:
		_prompt.visible = false

func _set_player_frozen(frozen: bool) -> void:
	_player.set_physics_process(not frozen)
	_player.set_process(not frozen)
	_player.set_process_unhandled_input(not frozen)
	_player.set_character_input_enabled(not frozen)
	if frozen:
		_player.velocity = Vector2.ZERO

# ==================== 烹饪状态显示 / 收获 ====================
func _on_stove_state_changed(_anchor: Vector2i) -> void:
	_update_cooking_overlay()

func _on_cooking_cancelled(anchor: Vector2i, deducted: Array) -> void:
	for entry in deducted:
		var item := load(String(entry.get("item", ""))) as ItemData
		var count := int(entry.get("count", 0))
		if item == null or count <= 0:
			continue
		# 材料落在灶台周围的地面，玩家离开范围后再靠近才会吸附拾取
		var drop_position := _cell_center(_random_drop_cell(anchor))
		_player.drop_item_on_ground(item, count, drop_position, true)

func _harvest_stove(anchor: Vector2i) -> void:
	var result := CookingManager.collect_cooking(anchor)
	if result.is_empty():
		return
	var item: ItemData = result.get("item")
	var count := int(result.get("count", 0))
	if item == null or count <= 0:
		return
	var inventory := _player.playerInventory
	if inventory != null and inventory.canAddItem(item, count):
		inventory.addItem(item, count)
	else:
		var drop_position := _cell_center(_random_drop_cell(anchor))
		_player.drop_item_on_ground(item, count, drop_position, true)

func _update_cooking_overlay() -> void:
	if _cooking_overlay == null:
		return
	var active: Dictionary = {}
	for anchor in _object_nodes.keys():
		var node: Node2D = _object_nodes[anchor]
		if not is_instance_valid(node) or not (node is Stove):
			continue
		active[anchor] = true
		var label: Label = _stove_labels.get(anchor, null)
		if label == null:
			label = _make_stove_label()
			_cooking_overlay.add_child(label)
			_stove_labels[anchor] = label

		var phase := String(CookingManager.get_stove_state(anchor).get("state", ""))
		if phase == "cooking":
			label.visible = true
			label.text = "烹饪中 %d 秒" % ceili(CookingManager.get_remaining(anchor))
		elif phase == "ready":
			label.visible = true
			label.text = "可收获"
		else:
			label.visible = false
		var data := InnManager.get_placeable(int(InnManager.objects.get(anchor, 0)))
		var footprint := Vector2i.ONE
		if data != null:
			footprint = data.get_footprint_mirrored(InnManager.is_object_mirrored(anchor))
		var center_cell: Vector2i = anchor + Vector2i(footprint.x / 2, footprint.y / 2)
		label.position = _cell_center(center_cell) + Vector2(-52, -128)
		label.size = Vector2(104, 24)

	for anchor in _stove_labels.keys().duplicate():
		if active.has(anchor):
			continue
		var label: Label = _stove_labels[anchor]
		_stove_labels.erase(anchor)
		if is_instance_valid(label):
			label.queue_free()

func _make_stove_label() -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	label.add_theme_constant_override("outline_size", 4)
	label.z_index = 30
	return label

# ==================== 灶台掉落位置 ====================
func _random_drop_cell(anchor: Vector2i) -> Vector2i:
	var candidates := _drop_cells_around(anchor)
	if candidates.is_empty():
		return anchor
	return candidates[randi() % candidates.size()]

func _drop_cells_around(anchor: Vector2i) -> Array[Vector2i]:
	var data := InnManager.get_placeable(int(InnManager.objects.get(anchor, 0)))
	var footprint: Array[Vector2i] = []
	if data != null:
		footprint = data.footprint_cells_mirrored(anchor, InnManager.is_object_mirrored(anchor))
	else:
		footprint = [anchor]

	var inside: Dictionary = {}
	for cell in footprint:
		inside[cell] = true

	var candidates: Array[Vector2i] = []
	for cell in footprint:
		for direction in DROP_DIRECTIONS:
			var neighbor: Vector2i = cell + direction
			if inside.has(neighbor):
				continue
			if not InnManager.has_floor(neighbor):
				continue
			if InnManager.occupancy.has(neighbor):
				continue
			if not candidates.has(neighbor):
				candidates.append(neighbor)
	return candidates

# ==================== 悬停预览 ====================
func _update_hover() -> void:
	if _mode != BuildUi.PlaceMode.OBJECT:
		_hide_ghost()
	if not is_edit_mode() or not _build_ui.visible or _is_mouse_over_ui():
		_set_preview(false, [], false, false)
		_hide_ghost()
		if _move_ghost != null:
			_move_ghost.visible = false
		return

	var cell := _mouse_cell()

	# 正在移动物品：任何模式下都优先显示组合 ghost 与整组占地
	if not _moving_group.is_empty():
		var base_data := InnManager.get_placeable(int(_moving_group["id"]))
		if base_data != null:
			var base_mirrored := bool(_moving_group.get("mirrored", false))
			var anchor := InnManager.object_anchor_for_center(cell, base_data, base_mirrored)
			var move_cells: Array[Vector2i] = base_data.footprint_cells_mirrored(anchor, base_mirrored)
			for chair in _moving_group.get("chairs", []):
				var chair_data := InnManager.get_placeable(int(chair["id"]))
				if chair_data != null:
					var chair_mirrored := bool(chair.get("mirrored", false))
					move_cells.append_array(chair_data.footprint_cells_mirrored(anchor + Vector2i(chair["rel"]), chair_mirrored))
			var move_valid := InnManager.can_place_moved_group(_moving_group, anchor)
			_hide_ghost()
			_update_move_ghost(anchor, move_valid)
			_set_preview(true, move_cells, move_valid, false)
		return

	# 右键取消选择后的纯鼠标状态（仍可点击已放置物品进入移动）
	if _mode == BuildUi.PlaceMode.NONE:
		_set_preview(false, [], false, false)
		_hide_ghost()
		if _move_ghost != null:
			_move_ghost.visible = false
		return

	if not InnManager.is_in_build_zone(cell):
		_set_preview(false, [], false, false)
		_hide_ghost()
		if _move_ghost != null:
			_move_ghost.visible = false
		return

	var valid := false
	var is_wall := _mode == BuildUi.PlaceMode.WALL
	var cells: Array[Vector2i] = [cell]

	# 删除模式 / 擦除区域：红色高亮，只有可删除的内容才有效
	var deleting := _build_ui.get_delete_mode() or _mode == BuildUi.PlaceMode.ZONE_ERASE
	if deleting:
		match _mode:
			BuildUi.PlaceMode.FLOOR:
				cells = _brush_cells(cell)
				for brush_cell in cells:
					if InnManager.placed_floors.has(brush_cell):
						valid = true
			BuildUi.PlaceMode.WALL:
				valid = InnManager.manual_walls.has(cell)
			BuildUi.PlaceMode.ZONE, BuildUi.PlaceMode.ZONE_ERASE:
				cells = _brush_cells(cell)
				for brush_cell in cells:
					if InnManager.zones.has(brush_cell):
						valid = true
		_hide_ghost()
		_set_preview(true, cells, valid, is_wall, true)
		return

	match _mode:
		BuildUi.PlaceMode.FLOOR:
			cells = _brush_cells(cell)
			valid = InnManager.can_place_earth_floor_block(cells)
		BuildUi.PlaceMode.FLOOR_APPEARANCE:
			cells = _brush_cells(cell)
			valid = InnManager.can_restyle_floor_block(cells, _build_ui.get_floor_style())
		BuildUi.PlaceMode.WALL:
			valid = InnManager.can_place_wall(cell)
		BuildUi.PlaceMode.ZONE:
			cells = _brush_cells(cell)
			var any_zone := false
			for brush_cell in cells:
				if InnManager.can_paint_zone(brush_cell) or InnManager.zones.has(brush_cell):
					any_zone = true
			valid = any_zone
		BuildUi.PlaceMode.OBJECT:
			var data := InnManager.get_placeable(_build_ui.get_selected_equipment())
			if data != null:
				# 鼠标格 = 占地中心格，后角锚点由它反推
				var anchor := InnManager.object_anchor_for_center(cell, data, _mirror_selected)
				if InnManager.is_counter_cabinet(data):
					cells = _counter_preview_cells(anchor, data, _mirror_selected)
					valid = InnManager.can_place_counter(anchor, _mirror_selected)
				else:
					cells = data.footprint_cells_mirrored(anchor, _mirror_selected)
					# 占地范围内已有任何物品时显示红色并禁止放置
					valid = InnManager.can_place_object(anchor, data, [], _mirror_selected)
				_update_ghost(anchor, data, valid, _mirror_selected)
			else:
				_hide_ghost()
		_:
			valid = false
			_hide_ghost()

	_set_preview(true, cells, valid, is_wall)

func _set_preview(active: bool, cells: Array[Vector2i], valid: bool, is_wall: bool, is_delete: bool = false) -> void:
	_preview.set_preview_cells(cells, valid, is_wall, active, is_delete)

# ==================== 放置预览（真实贴图半透明） ====================
func _update_ghost(anchor: Vector2i, data: PlaceableData, valid: bool, mirrored: bool = false) -> void:
	var ghost := _ensure_ghost(data)
	if ghost == null:
		return
	var tint := Color(1, 1, 1, 0.55) if valid else Color(1, 0.45, 0.45, 0.6)

	# 柜台组合：前后两个实体分别按自己的 4×1 / 1×4 占地摆放，合成完整预览
	if InnManager.is_counter_cabinet(data):
		var body_data := InnManager._counter_body_data()
		if ghost.get_child_count() >= 2 and body_data != null:
			var cabinet_node := ghost.get_child(0) as Node2D
			var body_node := ghost.get_child(1) as Node2D
			_apply_mirror_to_node(cabinet_node, data, mirrored)
			_apply_mirror_to_node(body_node, body_data, mirrored)
			var body_anchor := anchor + InnManager.counter_part_offset(mirrored)
			var cabinet_bbox := _object_bbox_center(anchor, data, mirrored)
			var body_bbox := _object_bbox_center(body_anchor, body_data, mirrored)
			var cabinet_visual := _visual_position(cabinet_node, cabinet_bbox) + data.visualOffset
			var body_visual := _visual_position(body_node, body_bbox) + body_data.visualOffset
			cabinet_node.position = Vector2.ZERO
			body_node.position = body_visual - cabinet_visual
			ghost.position = cabinet_visual
			PlaceableShadow.apply(
				cabinet_node, data, mirrored,
				cabinet_node.to_local(_footprint_shadow_center(anchor, data, mirrored))
			)
			PlaceableShadow.apply(
				body_node, body_data, mirrored,
				body_node.to_local(_footprint_shadow_center(body_anchor, body_data, mirrored))
			)
			ghost.modulate = tint
			ghost.visible = true
			return

	var footprint := data.get_footprint_mirrored(mirrored)
	var front_center := _cell_center(data.front_cell_mirrored(anchor, mirrored))
	var bbox_center := Vector2(
		front_center.x - 8.0 * float(footprint.x - footprint.y),
		front_center.y
	)
	_apply_mirror_to_node(ghost, data, mirrored)
	ghost.position = _visual_position(ghost, bbox_center) + data.visualOffset
	PlaceableShadow.apply(
		ghost, data, mirrored,
		ghost.to_local(_footprint_shadow_center(anchor, data, mirrored))
	)
	ghost.modulate = tint
	ghost.visible = true

func _counter_preview_cells(anchor: Vector2i, cabinet_data: PlaceableData, mirrored: bool = false) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var body_data := InnManager._counter_body_data()
	var body_anchor := anchor + InnManager.counter_part_offset(mirrored)
	cells.append_array(cabinet_data.footprint_cells_mirrored(anchor, mirrored))
	if body_data != null:
		cells.append_array(body_data.footprint_cells_mirrored(body_anchor, mirrored))
	cells.append_array(InnManager.counter_corridor_cells(body_anchor, anchor))
	return cells

func _ensure_ghost(data: PlaceableData) -> Node2D:
	if _ghost != null and _ghost_item_id == data.itemId:
		return _ghost
	if _ghost != null:
		_ghost.visible = false
		_ghost.queue_free()
		_ghost = null
	_ghost_item_id = data.itemId
	if data.scene == null:
		return null

	if InnManager.is_counter_cabinet(data):
		_ghost = Node2D.new()
		_ghost.name = "PlaceGhost"
		_ghost.z_index = WorldSort.OVERLAY_Z + 1
		add_child(_ghost)
		var cabinet_node: Node2D = data.scene.instantiate()
		_ghost.add_child(cabinet_node)
		var body_data := InnManager._counter_body_data()
		if body_data != null and body_data.scene != null:
			var body_node: Node2D = body_data.scene.instantiate()
			_ghost.add_child(body_node)
		_disable_collision(_ghost)
		return _ghost

	_ghost = data.scene.instantiate()
	_ghost.name = "PlaceGhost"
	_ghost.z_index = WorldSort.OVERLAY_Z + 1
	add_child(_ghost)
	_disable_collision(_ghost)
	return _ghost

func _hide_ghost() -> void:
	if _ghost != null:
		_ghost.visible = false

func _disable_collision(node: Node) -> void:
	if node is CollisionObject2D:
		node.collision_layer = 0
		node.collision_mask = 0
	if node is CollisionShape2D:
		node.disabled = true
	if node is CollisionPolygon2D:
		node.disabled = true
	for child in node.get_children():
		_disable_collision(child)

# ==================== 移动预览（桌子 + 椅子组合） ====================
func _build_move_ghost() -> void:
	_free_move_ghost()
	if _moving_group.is_empty():
		return
	var base_data := InnManager.get_placeable(int(_moving_group["id"]))
	if base_data == null or base_data.scene == null:
		return

	_move_ghost = Node2D.new()
	_move_ghost.name = "MoveGhost"
	_move_ghost.z_index = WorldSort.OVERLAY_Z + 1
	add_child(_move_ghost)

	# 移动已有物品时不显示阴影贴图（新放置的预览 Ghost 才显示阴影）。
	var base_node: Node2D = base_data.scene.instantiate()
	var initial_base_mirrored := bool(_moving_group.get("mirrored", false))
	_apply_mirror_to_node(base_node, base_data, initial_base_mirrored)
	base_node.position = Vector2.ZERO
	_move_ghost.add_child(base_node)
	_disable_collision(base_node)

	var base_mirrored := bool(_moving_group.get("mirrored", false))
	var base_world := _visual_position(base_node, _object_bbox_center(Vector2i.ZERO, base_data, base_mirrored)) + base_data.visualOffset
	for chair in _moving_group.get("chairs", []):
		var chair_data := InnManager.get_placeable(int(chair["id"]))
		if chair_data == null or chair_data.scene == null:
			continue
		var chair_mirrored := bool(chair.get("mirrored", false))
		var chair_node: Node2D = chair_data.scene.instantiate()
		_apply_mirror_to_node(chair_node, chair_data, chair_mirrored)
		var rel: Vector2i = chair["rel"]
		var chair_world := _visual_position(chair_node, _object_bbox_center(rel, chair_data, chair_mirrored)) + chair_data.visualOffset
		chair_node.position = chair_world - base_world
		_move_ghost.add_child(chair_node)
		_disable_collision(chair_node)

func _update_move_ghost(anchor: Vector2i, valid: bool) -> void:
	if _move_ghost == null or _moving_group.is_empty():
		return
	var base_data := InnManager.get_placeable(int(_moving_group["id"]))
	if base_data == null:
		return
	var base_mirrored := bool(_moving_group.get("mirrored", false))
	_move_ghost.position = _visual_position(_move_ghost.get_child(0), _object_bbox_center(anchor, base_data, base_mirrored)) + base_data.visualOffset
	_move_ghost.modulate = Color(1, 1, 1, 0.55) if valid else Color(1, 0.45, 0.45, 0.6)
	_move_ghost.visible = true

func _free_move_ghost() -> void:
	if _move_ghost != null:
		_move_ghost.queue_free()
		_move_ghost = null

func _object_bbox_center(anchor: Vector2i, data: PlaceableData, mirrored: bool = false) -> Vector2:
	var footprint := data.get_footprint_mirrored(mirrored)
	var front_center := _cell_center(data.front_cell_mirrored(anchor, mirrored))
	return Vector2(
		front_center.x - 8.0 * float(footprint.x - footprint.y),
		front_center.y
	)

# 阴影贴图区域中心：横向对齐占地格中心，纵向把贴图底边对齐占地范围底边。
# 阴影贴图直接按占地格绘制，个别贴图区域顶部可能带有透明留白，底边对齐可保证形状与占地格完全重合。
func _footprint_shadow_center(anchor: Vector2i, data: PlaceableData, mirrored: bool = false) -> Vector2:
	var cells := data.footprint_cells_mirrored(anchor, mirrored)
	if cells.is_empty():
		return _cell_center(anchor)
	var sum := Vector2.ZERO
	for cell in cells:
		sum += _cell_center(cell)
	var center := sum / float(cells.size())
	if data.shadowTexture == null:
		return center
	var fp := data.get_footprint_mirrored(mirrored)
	var footprint_height := 8.0 * float(fp.x + fp.y)
	var texture_height := float(data.shadowTexture.get_size().y)
	return Vector2(center.x, center.y + footprint_height * 0.5 - texture_height * 0.5)

func _is_mouse_over_ui() -> bool:
	var hovered := get_viewport().gui_get_hovered_control()
	return hovered != null and _build_ui.is_ancestor_of(hovered)

# ==================== 坐标转换 ====================
func _cell_center(cell: Vector2i) -> Vector2:
	return _ground_base.map_to_local(InnManager.diamond_to_map_cell(cell))

# 笔刷锚点：地板 1×1 以鼠标格为准；2×2 / 4×4 继续按默认地板起点对齐。
# 区域使用以鼠标格为中心的 1/2/4 笔刷。
func _brush_anchor(center: Vector2i) -> Vector2i:
	if _mode == BuildUi.PlaceMode.FLOOR or _mode == BuildUi.PlaceMode.FLOOR_APPEARANCE:
		var size := _build_ui.get_brush_size()
		if size <= 1:
			return center
		var origin := InnManager.DEFAULT_FLOOR_RECT.position
		return origin + Vector2i(
			floori(float(center.x - origin.x) / size) * size,
			floori(float(center.y - origin.y) / size) * size
		)
	if _mode == BuildUi.PlaceMode.ZONE or _mode == BuildUi.PlaceMode.ZONE_ERASE:
		var size := _build_ui.get_brush_size()
		var offset := floori((size - 1) / 2.0)
		return center - Vector2i(offset, offset)
	return center

# 生成笔刷覆盖的格子：地板 / 区域共用 1×1 / 2×2 / 4×4
func _brush_cells(center: Vector2i) -> Array[Vector2i]:
	var size := _build_ui.get_brush_size()
	var anchor := _brush_anchor(center)
	var cells: Array[Vector2i] = []
	for dx in range(size):
		for dy in range(size):
			cells.append(anchor + Vector2i(dx, dy))
	return cells

# 让场景素材的「完整贴图区域」水平中心对齐占地外接框中心，
# 最底部对齐占地范围前角格的底顶点。
# 每个素材区域的宽度与 footprint 的屏幕宽高一一对应，透明留白也是美术
# 对齐的一部分（例如凳子底部留白 4px、桌子只留 1px）。如果按可见像素
# 裁剪后再居中，凳子会被整体下移几像素，和桌子/地图格错位，因此这里
# 必须使用完整贴图区域，而不是非透明像素的包围盒。
func _visual_position(node: Node2D, foot_center: Vector2) -> Vector2:
	var bounds := _node_sprite_rect(node)
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return foot_center
	var center_x := bounds.position.x + bounds.size.x * 0.5
	var bottom := bounds.position.y + bounds.size.y
	return Vector2(foot_center.x - center_x, foot_center.y + 8.0 - bottom)

# 组合物品（柜台 Body/Cabinet）取所有可见 Sprite2D 的完整贴图区域并集，
# 这样多贴图物品也能按整体区域对齐到占地格。
func _node_sprite_rect(node: Node2D) -> Rect2:
	var result := Rect2()
	var has := false
	for sprite in _collect_sprites(node):
		if sprite.texture == null:
			continue
		if sprite.is_inside_tree() and not sprite.is_visible_in_tree():
			continue
		if not sprite.is_inside_tree() and not sprite.visible:
			continue
		var rect := _sprite_rect(sprite)
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			continue
		if not has:
			result = rect
			has = true
		else:
			result = result.merge(rect)
	return result

func _collect_sprites(node: Node) -> Array[Sprite2D]:
	var result: Array[Sprite2D] = []
	for child in node.get_children():
		if child is Sprite2D and not PlaceableShadow.is_shadow_sprite(child):
			result.append(child as Sprite2D)
		result.append_array(_collect_sprites(child))
	return result

# 精灵的完整贴图矩形（相对节点坐标，包含透明留白）。
func _sprite_rect(sprite: Sprite2D) -> Rect2:
	var texture := sprite.texture
	if texture == null:
		return Rect2()
	var size := texture.get_size()
	var sprite_scale := sprite.scale.abs()
	var origin := sprite.position + sprite.offset
	if sprite.centered:
		origin -= size * 0.5
	return Rect2(origin, size * sprite_scale)

func _apply_mirror_to_node(node: Node2D, data: PlaceableData, mirrored: bool) -> void:
	# 组合物品（柜台等）自己处理多个实体和镜像贴图
	if node.has_method("apply_mirror"):
		node.apply_mirror(mirrored)
		return
	var sprite := _find_primary_sprite(node)
	if sprite == null:
		return
	if not sprite.has_meta("base_texture"):
		sprite.set_meta("base_texture", sprite.texture)
	var base_texture: Texture2D = sprite.get_meta("base_texture")
	if not mirrored:
		sprite.texture = base_texture
		_set_flip_h(node, false)
	elif data.mirroredTexture != null:
		sprite.texture = data.mirroredTexture
		_set_flip_h(node, false)
	else:
		# 没有专门镜像图的对象，直接水平翻转所有 Sprite2D。
		sprite.texture = base_texture
		_set_flip_h(node, true)

func _set_flip_h(node: Node2D, value: bool) -> void:
	for child in node.get_children():
		if child is Sprite2D:
			if not PlaceableShadow.is_shadow_sprite(child):
				(child as Sprite2D).flip_h = value
		elif child is Node2D:
			_set_flip_h(child, value)

func _find_primary_sprite(node: Node) -> Sprite2D:
	return PlaceableShadow.find_primary_sprite(node)

func _world_to_cell(world_position: Vector2) -> Vector2i:
	var map_cell := _ground_base.local_to_map(_ground_base.to_local(world_position))
	return InnManager.map_cell_to_diamond(map_cell)

func _mouse_cell() -> Vector2i:
	var map_cell := _ground_base.local_to_map(_ground_base.to_local(get_global_mouse_position()))
	return InnManager.map_cell_to_diamond(map_cell)

# ==================== 餐饮循环 ====================
func _load_diner_appearance() -> void:
	_diner_base_appearance = load(DEFAULT_APPEARANCE_PATH) as CharacterAppearance
	_diner_hairs = CharacterPartCatalog.get_parts(CharacterPartData.PartSlot.HAIR)
	_diner_eyes = CharacterPartCatalog.get_parts(CharacterPartData.PartSlot.EYES)

func _make_diner_profile(index: int) -> NpcProfile:
	var profile := NpcProfile.new()
	profile.kind = NpcProfile.Kind.DINER
	profile.npc_id = StringName("diner_%d_%d" % [Time.get_ticks_msec(), index])
	profile.display_name = "食客"
	profile.persistent = false
	if _diner_base_appearance != null:
		var appearance := _diner_base_appearance.duplicate() as CharacterAppearance
		if not _diner_hairs.is_empty():
			appearance.hair = _diner_hairs[randi() % _diner_hairs.size()]
		if not _diner_eyes.is_empty():
			appearance.eyes = _diner_eyes[randi() % _diner_eyes.size()]
		profile.appearance = appearance
	return profile

func _on_party_spawn_requested(table_key: String) -> void:
	var info := DiningManager.get_table_by_key(table_key)
	if info.is_empty():
		return
	var anchor: Vector2i = info["anchor"]
	if is_edit_mode() or not BusinessManager.is_open:
		DiningManager.abort_spawn(anchor)
		return
	var chairs: Array = info.get("chairs", [])
	if chairs.size() < 2:
		DiningManager.abort_spawn(anchor)
		return
	var slots := DiningManager.get_seat_slots(info)
	var party_size := DiningManager.get_order_party_size(info)
	if party_size > slots.size():
		party_size = slots.size()
	if party_size <= 0:
		DiningManager.abort_spawn(anchor)
		return

	var spawn_position := _cell_center(SPAWN_CELL)
	if _diner_spawn_point != null and _diner_spawn_point.is_configured():
		spawn_position = _cell_center(_diner_spawn_point.spawn_cell)
	var actors: Array = []
	var profiles: Array = []
	for i in range(party_size):
		var actor: NpcActor = DINER_SCENE.instantiate()
		var profile := _make_diner_profile(i)
		profiles.append(profile)
		actor.profile = profile
		actor.host_actor = self
		actor.visual_scale = Vector2.ONE
		$Objects.add_child(actor)
		# 食客完全按格子路径行动，关闭物理碰撞，避免被玩家/彼此卡在过道里。
		actor.collision_layer = 0
		actor.collision_mask = 0
		actor.global_position = spawn_position + Vector2(-8.0 + float(i) * 16.0, 0.0)
		actor.despawn_requested.connect(_on_diner_despawn_requested)

		var slot: Dictionary = slots[i]
		var chair_anchor: Vector2i = slot["chair"]
		var seat_index := int(slot["seat"])
		var facing := _chair_sit_facing(anchor, chair_anchor, info)
		var seat := _chair_seat_position(chair_anchor, facing, seat_index)
		var approach := _chair_approach_cell(anchor, chair_anchor, info, seat_index)
		if actor.brain != null and actor.brain.has_method("assign_dining"):
			actor.brain.assign_dining(table_key, i, chair_anchor, seat, facing, approach)
		actors.append(actor)

	_party_actors[table_key] = actors
	DiningManager.register_party(anchor, actors, profiles)
	_update_world_sort()

# 玩家离开客栈再回来时，已经坐下/用餐中的桌子直接按原状态恢复食客。
func _restore_persisted_parties() -> void:
	if is_edit_mode():
		return
	for table_key in DiningManager.get_tables_needing_party():
		var info := DiningManager.get_table_by_key(table_key)
		if info.is_empty():
			continue
		var anchor: Vector2i = info["anchor"]
		var chairs: Array = info.get("chairs", [])
		if chairs.size() < 2:
			continue
		var slots := DiningManager.get_seat_slots(info)
		var party_size := DiningManager.get_order_party_size(info)
		if party_size > slots.size():
			party_size = slots.size()
		var stored_profiles: Array = info.get("party_profiles", [])
		var actors: Array = []
		for i in range(party_size):
			var actor: NpcActor = DINER_SCENE.instantiate()
			var profile: NpcProfile = null
			if i < stored_profiles.size() and stored_profiles[i] is NpcProfile:
				profile = stored_profiles[i]
			if profile == null:
				profile = _make_diner_profile(i)
			actor.profile = profile
			actor.host_actor = self
			actor.visual_scale = Vector2.ONE
			$Objects.add_child(actor)
			actor.collision_layer = 0
			actor.collision_mask = 0
			actor.despawn_requested.connect(_on_diner_despawn_requested)

			var slot: Dictionary = slots[i]
			var chair_anchor: Vector2i = slot["chair"]
			var seat_index := int(slot["seat"])
			var facing := _chair_sit_facing(anchor, chair_anchor, info)
			var seat := _chair_seat_position(chair_anchor, facing, seat_index)
			var approach := _chair_approach_cell(anchor, chair_anchor, info, seat_index)
			actor.global_position = seat
			if actor.brain != null and actor.brain.has_method("assign_dining"):
				actor.brain.assign_dining(table_key, i, chair_anchor, seat, facing, approach, true)
			actors.append(actor)
		_party_actors[table_key] = actors
		DiningManager.register_restored_party(anchor, actors)
		_update_world_sort()

func _on_party_despawn_requested(table_key: String, immediate: bool) -> void:
	var actors: Array = _party_actors.get(table_key, [])
	for actor in actors:
		if not is_instance_valid(actor):
			continue
		if actor.has_method("set_eating"):
			actor.set_eating(false)
		if immediate:
			actor.queue_free()
		elif actor.brain != null and actor.brain.has_method("request_leave"):
			actor.brain.request_leave(false)
	if immediate:
		_party_actors.erase(table_key)
		_update_world_sort()

func _on_table_eating_started(table_key: String) -> void:
	for actor in _party_actors.get(table_key, []):
		if is_instance_valid(actor) and actor.has_method("set_eating"):
			actor.set_eating(true)

func _on_diner_despawn_requested(actor: NpcActor) -> void:
	var table_key := ""
	if actor != null and actor.brain != null and actor.brain.has_method("get_dining_table_key"):
		table_key = String(actor.brain.get_dining_table_key())
	if not table_key.is_empty():
		var actors: Array = _party_actors.get(table_key, [])
		actors.erase(actor)
		var party_empty := actors.is_empty()
		if party_empty:
			_party_actors.erase(table_key)
		var info := DiningManager.get_table_by_key(table_key)
		if not info.is_empty():
			DiningManager.remove_party_member(info["anchor"], actor)
	if is_instance_valid(actor):
		if actor.has_method("set_eating"):
			actor.set_eating(false)
		actor.queue_free()

func _chair_side(table_anchor: Vector2i, chair_anchor: Vector2i, info: Dictionary) -> StringName:
	var table_data: PlaceableData = info.get("data")
	if table_data == null:
		return &""
	var chair_data := InnManager.get_placeable(int(InnManager.objects.get(chair_anchor, 0)))
	if chair_data == null:
		return &""
	var chair_mirrored := InnManager.is_object_mirrored(chair_anchor)
	return InnManager.chair_side_of(
		table_anchor,
		table_data,
		chair_anchor,
		chair_data.get_footprint_mirrored(chair_mirrored),
		bool(info.get("mirrored", false))
	)

# 椅子在桌子哪条边 -> 角色面朝桌子中心的方向（等轴测斜方向）
func _chair_sit_facing(table_anchor: Vector2i, chair_anchor: Vector2i, info: Dictionary) -> StringName:
	match _chair_side(table_anchor, chair_anchor, info):
		&"top":
			return &"sw"
		&"bottom":
			return &"ne"
		&"left":
			return &"se"
		&"right":
			return &"nw"
	return &"sw"

func _chair_seat_position(chair_anchor: Vector2i, facing: StringName, seat_index: int = 0) -> Vector2:
	var node := _object_nodes.get(chair_anchor) as Node2D
	if node != null:
		var mirrored := InnManager.is_object_mirrored(chair_anchor)
		var chair_data := InnManager.get_placeable(int(InnManager.objects.get(chair_anchor, 0)))
		# 第 1 个座位用 Seat/SeatMirrored，第 2 个用 Seat1/Seat1Mirrored。
		var marker_name := _seat_marker_name(mirrored, seat_index)
		var marker := node.get_node_or_null(marker_name) as Marker2D
		if marker == null:
			marker = node.get_node_or_null("SeatMirrored" if mirrored else "Seat") as Marker2D
		if marker == null:
			marker = node.get_node_or_null("Seat") as Marker2D
		var seat := marker.global_position if marker != null else node.global_position + Vector2(0, -6)
		if chair_data != null:
			seat += chair_data.get_seat_offset(facing, seat_index, mirrored)
		return seat
	return _cell_center(chair_anchor) + Vector2(0, -4)

func _seat_marker_name(mirrored: bool, seat_index: int) -> String:
	var base := "Seat" if seat_index == 0 else "Seat%d" % seat_index
	return base + ("Mirrored" if mirrored else "")

# ==================== 世界排序 ====================
# 每帧把“排序单元”按 Y 排名，写成 z_index。
# 活跃的桌椅组合作为一个单元，内部再按固定层偏移。
func _update_world_sort() -> void:
	var units: Array = []
	var grouped := {}

	# 活跃桌椅组合
	for table_key in _party_actors.keys():
		var info := DiningManager.get_table_by_key(table_key)
		if info.is_empty():
			continue
		var anchor: Vector2i = info.get("anchor", Vector2i(-999, -999))
		var table_node := _object_nodes.get(anchor) as Node2D
		if table_node == null:
			continue
		var used := {}
		var slots := DiningManager.get_seat_slots(info)
		var count := mini(DiningManager.get_order_party_size(info), slots.size())
		for i in range(count):
			used[slots[i]["chair"]] = true
		for chair_anchor in used.keys():
			var chair_node := _object_nodes.get(chair_anchor) as Node2D
			if chair_node != null:
				grouped[chair_node] = true
		grouped[table_node] = true
		for actor in _party_actors[table_key]:
			if is_instance_valid(actor) and actor.visual != null and actor.visual.is_sitting():
				grouped[actor] = true
		units.append({
			"node": table_node,
			"y": table_node.global_position.y,
			"x": table_node.global_position.x,
			"name": String(table_node.name),
			"group": table_key,
			"info": info,
			"used": used,
		})

	# 独立家具
	for node in _object_nodes.values():
		if not is_instance_valid(node) or grouped.has(node):
			continue
		units.append({"node": node, "y": node.global_position.y, "x": node.global_position.x, "name": String(node.name)})

	# 墙体
	for sprite in _wall_sprites.values():
		if is_instance_valid(sprite):
			units.append({"node": sprite, "y": sprite.global_position.y, "x": sprite.global_position.x, "name": String(sprite.name)})

	# 玩家 / 食客 / 其他客栈角色
	if _objects != null:
		for child in _objects.get_children():
			if child is CharacterBody2D and not grouped.has(child):
				units.append({"node": child, "y": child.global_position.y, "x": child.global_position.x, "name": String(child.name)})

	units.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["y"] == b["y"]:
			if a["x"] == b["x"]:
				return a["name"] < b["name"]
			return a["x"] < b["x"]
		return a["y"] < b["y"]
	)

	for i in range(units.size()):
		var base := WorldSort.z_for_rank(i)
		var unit: Dictionary = units[i]
		if unit.has("group"):
			_apply_group_rank(unit, base)
		else:
			var node := unit["node"] as CanvasItem
			if node != null and node.z_index != base:
				node.z_index = base

func _apply_group_rank(unit: Dictionary, base: int) -> void:
	var info: Dictionary = unit["info"]
	var anchor: Vector2i = info.get("anchor", Vector2i(-999, -999))
	var table_node := unit["node"] as CanvasItem
	if table_node != null and table_node.z_index != base:
		table_node.z_index = base
	for chair_anchor in unit["used"].keys():
		var chair_node := _object_nodes.get(chair_anchor) as CanvasItem
		if chair_node == null:
			continue
		var facing := _chair_sit_facing(anchor, chair_anchor, info)
		var layer := -3 if (facing == &"sw" or facing == &"se") else 2
		var z := WorldSort.with_layer(base, layer)
		if chair_node.z_index != z:
			chair_node.z_index = z
	for actor in _party_actors.get(unit["group"], []):
		if not is_instance_valid(actor) or actor.visual == null:
			continue
		if actor.visual.is_sitting():
			var actor_node := actor as CanvasItem
			if actor_node.z_index != base:
				actor_node.z_index = base
			actor.visual.configure_sit_layers(base)

func _chair_approach_cell(table_anchor: Vector2i, chair_anchor: Vector2i, info: Dictionary, seat_index: int = 0) -> Vector2i:
	var side := _chair_side(table_anchor, chair_anchor, info)
	var chair_data := InnManager.get_placeable(int(InnManager.objects.get(chair_anchor, 0)))
	var footprint := Vector2i.ONE
	if chair_data != null:
		footprint = chair_data.get_footprint_mirrored(InnManager.is_object_mirrored(chair_anchor))

	var outward := Vector2i.ZERO
	match side:
		&"top":
			outward = Vector2i(0, -1)
		&"bottom":
			outward = Vector2i(0, 1)
		&"left":
			outward = Vector2i(-1, 0)
		&"right":
			outward = Vector2i(1, 0)

	# 大椅子的第 2 个座位沿椅子宽度错开一个格子，避免两人走同一个点。
	var lateral := Vector2i.ZERO
	if seat_index > 0:
		lateral = Vector2i(-outward.y, outward.x)

	var base := chair_anchor + Vector2i(floori((footprint.x - 1) / 2.0), floori((footprint.y - 1) / 2.0))
	var walls: Dictionary = InnManager.get_all_walls()
	var candidates: Array[Vector2i] = [
		base + outward + lateral,
		base + outward,
		chair_anchor + outward + lateral,
		chair_anchor + outward,
		chair_anchor + footprint - Vector2i.ONE + outward + lateral,
		base + outward * 2 + lateral,
	]
	for candidate in candidates:
		if _is_diner_free(candidate, walls):
			return candidate
	return base + outward

func _is_diner_free(cell: Vector2i, walls: Dictionary) -> bool:
	return InnManager.has_floor(cell) and not walls.has(cell) and not InnManager.occupancy.has(cell)

func _is_diner_walkable(cell: Vector2i, goal: Vector2i, walls: Dictionary) -> bool:
	if not InnManager.has_floor(cell):
		return false
	if walls.has(cell):
		return false
	if cell != goal and InnManager.occupancy.has(cell):
		return false
	return true

# 供 DinerBrain 使用的世界坐标 / 路径接口
func cell_center(cell: Vector2i) -> Vector2:
	return _cell_center(cell)

func get_diner_spawn_cell() -> Vector2i:
	if _diner_spawn_point != null and _diner_spawn_point.is_configured():
		return _diner_spawn_point.spawn_cell
	return SPAWN_CELL

func find_diner_path(from_world: Vector2, to_cell: Vector2i) -> Array:
	var start := _world_to_cell(from_world)
	if start == to_cell:
		return []
	var walls: Dictionary = InnManager.get_all_walls()
	var frontier: Array[Vector2i] = [start]
	var came_from: Dictionary = {start: start}
	var visited: Dictionary = {start: true}
	var head := 0
	while head < frontier.size():
		var current: Vector2i = frontier[head]
		head += 1
		if current == to_cell:
			break
		for direction in InnManager.ALL_DIRS:
			var next: Vector2i = current + direction
			if visited.has(next):
				continue
			if not _is_diner_walkable(next, to_cell, walls):
				continue
			visited[next] = true
			came_from[next] = current
			frontier.append(next)
	if not visited.has(to_cell):
		return []

	var path: Array = []
	var cursor := to_cell
	var guard := 0
	while cursor != start and guard < 20000:
		path.push_front(cursor)
		cursor = came_from.get(cursor, start)
		guard += 1
	return path

# ==================== 点菜单 / 上菜 / 清理 ====================
func _on_order_card_pressed(order: Dictionary) -> void:
	if not _is_near_counter():
		_flash_dining("需要靠近柜台才能取菜")
		return
	if _held_dishes.size() >= MAX_HELD_DISHES:
		_flash_dining("手上最多只能拿 2 道菜")
		return
	var dish: DishData = order.get("dish")
	if dish == null:
		return
	if not DiningManager.take_dish_from_counter(dish):
		_flash_dining("柜台柜子里没有 %s" % dish.itemName)
		return
	_held_dishes.append(dish)
	_update_dining_ui()
	_flash_dining("取菜：%s" % dish.itemName)

func _is_near_counter() -> bool:
	if _player == null:
		return false
	var anchor := InnManager.get_counter_anchor()
	if anchor == InnManager.INVALID_CELL:
		return false
	var node := _object_nodes.get(anchor) as Node2D
	if node == null:
		return false
	var data := InnManager.get_placeable(int(InnManager.objects.get(anchor, 0)))
	if data != null:
		var mirrored := InnManager.is_object_mirrored(anchor)
		for cell in data.footprint_cells_mirrored(anchor, mirrored):
			if _player.global_position.distance_to(_cell_center(cell)) <= INTERACT_RANGE:
				return true
	return _player.global_position.distance_to(node.global_position) <= INTERACT_RANGE

func _find_nearest_table_in_range() -> Vector2i:
	var best := INTERACT_RANGE
	var best_anchor := InnManager.INVALID_CELL
	for info in DiningManager.get_tables():
		var anchor: Vector2i = info["anchor"]
		var data: PlaceableData = info.get("data")
		if data == null:
			continue
		var mirrored := bool(info.get("mirrored", false))
		for cell in data.footprint_cells_mirrored(anchor, mirrored):
			var distance := _player.global_position.distance_to(_cell_center(cell))
			if distance < best:
				best = distance
				best_anchor = anchor
	return best_anchor

func _table_prompt_text(anchor: Vector2i) -> String:
	var state := DiningManager.get_state(anchor)
	if state == DiningManager.TableState.DIRTY:
		return "按空格用抹布清理桌面" if _is_rag_selected() else "脏桌需要在快捷栏选中抹布"
	var info := DiningManager.get_table_by_anchor(anchor)
	var outstanding := 0
	for order in info.get("orders", []):
		if not bool(order.get("served", false)):
			outstanding += 1
	if state == DiningManager.TableState.IN_USE and outstanding > 0:
		var wait_seconds := ceili(DiningManager.get_wait_left(anchor))
		if _held_dishes.is_empty():
			return "先去柜台取菜（客人等待 %d 秒）" % wait_seconds
		return "按空格上菜（客人等待 %d 秒）" % wait_seconds
	if state == DiningManager.TableState.EATING:
		return "食客用餐中..."
	return "餐桌"

func _try_clean_table(anchor: Vector2i) -> bool:
	if DiningManager.get_state(anchor) != DiningManager.TableState.DIRTY:
		return false
	if not _is_rag_selected():
		_flash_dining("需要在快捷栏选中抹布才能清理桌面")
		return true
	if DiningManager.clean_table(anchor):
		_refresh_table_visual(anchor)
		_update_dining_ui()
		_flash_dining("桌面已清理")
	return true

func _is_rag_selected() -> bool:
	if _player == null:
		return false
	var item := _player.get_selected_hotbar_item()
	return item is ToolData and (item as ToolData).toolType == ToolData.ToolType.RAG

func _try_serve_table(anchor: Vector2i) -> bool:
	if DiningManager.get_state(anchor) != DiningManager.TableState.IN_USE:
		return false
	if _held_dishes.is_empty():
		_flash_dining("先去柜台取菜")
		return true
	var results := DiningManager.serve_dishes(anchor, _held_dishes)
	if results.is_empty():
		_flash_dining("手上的菜和这张桌子的点单不符")
		return true
	for result in results:
		var dish: DishData = result.get("dish")
		if dish == null:
			continue
		for i in range(_held_dishes.size()):
			if _held_dishes[i] != null and _held_dishes[i].itemId == dish.itemId:
				_held_dishes.remove_at(i)
				break
	_refresh_table_visual(anchor)
	_update_dining_ui()
	_flash_dining("上菜成功")
	return true

func _player_has_rag() -> bool:
	if _player == null or _player.playerInventory == null:
		return false
	var rag := load(RAG_PATH) as ToolData
	if rag == null:
		return false
	for slot in _player.playerInventory.slots:
		if slot != null and not slot.isEmpty() and slot.item != null and slot.item.itemId == rag.itemId:
			return true
	return false

func _ensure_player_rag() -> void:
	if _player == null or _player.playerInventory == null:
		return
	if _player_has_rag():
		return
	var rag := load(RAG_PATH) as ToolData
	if rag != null:
		_player.playerInventory.addItem(rag, 1)

# ==================== 桌面试觉 / UI 刷新 ====================
func _refresh_dining_visuals() -> void:
	for info in DiningManager.get_tables():
		_refresh_table_visual(info["anchor"])

func _refresh_table_visual_by_key(table_key: String) -> void:
	var info := DiningManager.get_table_by_key(table_key)
	if info.is_empty():
		return
	_refresh_table_visual(info["anchor"])

func _refresh_table_visual(anchor: Vector2i) -> void:
	var info := DiningManager.get_table_by_anchor(anchor)
	if info.is_empty():
		return
	var node := _object_nodes.get(anchor) as DiningTable
	if node == null:
		return
	node.clear_dishes()
	var state := int(info.get("state", DiningManager.TableState.FREE))
	var dirty_bowls := bool(info.get("dirty_bowls", true))
	var orders: Array = info.get("orders", [])
	var outstanding: Array = []
	for i in range(orders.size()):
		var order: Dictionary = orders[i]
		var dish: DishData = order.get("dish")
		if not bool(order.get("served", false)):
			if dish != null:
				outstanding.append(order)
			node.show_dish(i, null)
		elif state == DiningManager.TableState.DIRTY and dirty_bowls:
			node.show_dirty(i, dish.dirtyBowlTexture if dish != null else null)
		else:
			node.show_dish(i, dish.realTexture if dish != null else null)
	node.show_order_bubble(outstanding, String(info.get("temp_id", "")))

func _update_dining_ui() -> void:
	if _dining_ui == null:
		return
	var active := BusinessManager.is_open and not is_edit_mode() and _active_ui == null
	_dining_ui.set_active(active)
	_dining_ui.set_orders(DiningManager.get_outstanding_orders())
	_dining_ui.set_near_counter(_is_near_counter())
	if _player != null:
		_player.set_held_dishes(_held_dishes)

func _update_dining_proximity() -> void:
	if _dining_ui == null:
		return
	var near := _is_near_counter()
	if near != _near_counter:
		_near_counter = near
		_dining_ui.set_near_counter(near)

func _flash_dining(text: String) -> void:
	if _dining_ui != null:
		_dining_ui.flash(text)

func _on_table_settled(_table_key: String, summary: Dictionary) -> void:
	var dishes: Array = summary.get("dishes", [])
	if dishes.is_empty():
		return
	var price := int(summary.get("price", 0))
	var reputation := int(summary.get("reputation", 0))
	_flash_dining("本桌结算：%s，声望 +%d" % [MoneyUtils.format_text(price), reputation])

func _on_dining_tables_changed() -> void:
	_refresh_dining_visuals()
	_update_dining_ui()

func _on_table_state_changed(table_key: String, _state: int) -> void:
	_refresh_table_visual_by_key(table_key)
	_update_dining_ui()

func _on_table_order_changed(table_key: String) -> void:
	_refresh_table_visual_by_key(table_key)
	_update_dining_ui()

func _on_orders_changed() -> void:
	_update_dining_ui()

func _on_business_state_changed(is_open: bool) -> void:
	if _dining_ui != null:
		_dining_ui.set_active(is_open and not is_edit_mode() and _active_ui == null)
	if is_open:
		_ensure_player_rag()
		DiningManager.refresh_tables()
		_refresh_dining_visuals()
	else:
		# 食客由 DiningManager 的 party_despawn_requested(false) 驱动走出客栈，
		# 这里不立即删除，避免客人原地消失。
		_refresh_dining_visuals()
	_update_dining_ui()
