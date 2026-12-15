# world_build_editor.gd
# testworld 的世界布局调试编辑器（按 I 开关）。
# - 只能放置/移动 WorldGridManager 里的世界物件（Category.WORLD，例如工具棚）
# - 不提供任何植物编辑；作物只会阻止放置
# - 操作方式对齐客栈：选中物品 -> 幽灵预览 -> 左键放置；空手左键拿起；右键删除/取消；中键镜像
class_name WorldBuildEditor
extends Node

const CAMERA_SPEED: float = 520.0
const THEME: Theme = preload("res://themes/game_ui_theme.tres")
const FONT: FontFile = preload("res://assets/ui/fonts/ChangBanDianSong-16.ttf")

var _player: Player = null
var _layer: WorldPlacementLayer = null
var _scene_id: String = ""

var _editing: bool = false
var _camera: Camera2D = null
var _ghost_root: Node2D = null
var _ghost_overlay: Node2D = null
var _overlay_polys: Array[Polygon2D] = []
var _overlay_cells: Array[Vector2i] = []
var _overlay_valid: bool = false
var _ui_layer: CanvasLayer = null
var _panel: PanelContainer = null
var _status: Label = null
var _info: Label = null
var _hint: Label = null
var _buttons: Dictionary = {}  # itemId -> Button

var _placeables: Array[PlaceableData] = []
var _selected: PlaceableData = null
var _mirrored: bool = false

var _ghost: Node2D = null
var _ghost_data: PlaceableData = null
var _ghost_anchor: Vector2i = Vector2i.ZERO
var _ghost_cells: Array[Vector2i] = []

# 从地图上拿起、尚未放下的物件
var _moving_data: PlaceableData = null
var _moving_mirrored: bool = false
var _moving_origin_anchor: Vector2i = Vector2i.ZERO
var _moving_origin_mirrored: bool = false

var _player_was_visible: bool = true

func setup(player: Player, layer: WorldPlacementLayer, scene_id: String) -> void:
	_player = player
	_layer = layer
	_scene_id = scene_id
	_placeables = WorldGridManager.get_world_placeables()
	_build_camera_and_ghost_root()
	_build_ui()

func is_editing() -> bool:
	return _editing

# ==================== 场景节点 ====================
func _build_camera_and_ghost_root() -> void:
	_camera = Camera2D.new()
	_camera.name = "WorldEditorCamera"
	_camera.enabled = false
	get_parent().add_child(_camera)

	_ghost_root = Node2D.new()
	_ghost_root.name = "WorldBuildGhostRoot"
	_ghost_root.z_index = 100
	get_parent().add_child(_ghost_root)

	_ghost_overlay = Node2D.new()
	_ghost_overlay.name = "WorldBuildFootprintOverlay"
	_ghost_overlay.z_index = 90
	get_parent().add_child(_ghost_overlay)

func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "WorldBuildCanvas"
	_ui_layer.layer = 10
	get_parent().add_child(_ui_layer)

	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(root)

	_panel = PanelContainer.new()
	_panel.theme = THEME
	_panel.theme_type_variation = &"PaperPanel"
	_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_panel.position = Vector2(16, 16)
	root.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "世界布局编辑（I 退出）"
	title.add_theme_font_override("font", FONT)
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color(0.15, 0.08, 0.03))
	vbox.add_child(title)

	for data in _placeables:
		var button := Button.new()
		button.text = data.itemName
		button.icon = data.itemTexture
		button.expand_icon = true
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(190, 34)
		button.theme_type_variation = &"UsualButton"
		button.add_theme_font_override("font", FONT)
		button.add_theme_font_size_override("font_size", 13)
		button.add_theme_color_override("font_color", Color(0, 0, 0, 1))
		button.toggled.connect(_on_placeable_toggled.bind(data))
		vbox.add_child(button)
		_buttons[data.itemId] = button

	if _placeables.is_empty():
		var empty := Label.new()
		empty.text = "没有世界可放置物"
		vbox.add_child(empty)

	_status = Label.new()
	_status.custom_minimum_size = Vector2(190, 22)
	_status.add_theme_font_override("font", FONT)
	_status.add_theme_font_size_override("font_size", 12)
	_status.add_theme_color_override("font_color", Color(0.6, 0.1, 0.05))
	vbox.add_child(_status)

	_hint = Label.new()
	_hint.text = "左键放置 / 右键取消或删除 / 中键镜像\n空手左键点击物件可拿起移动"
	_hint.add_theme_font_override("font", FONT)
	_hint.add_theme_font_size_override("font_size", 11)
	_hint.add_theme_color_override("font_color", Color(0.2, 0.12, 0.05))
	vbox.add_child(_hint)

	_info = Label.new()
	_info.add_theme_font_override("font", FONT)
	_info.add_theme_font_size_override("font_size", 11)
	_info.add_theme_color_override("font_color", Color(0.15, 0.08, 0.03))
	vbox.add_child(_info)

	_panel.reset_size()
	_panel.visible = false

# ==================== 开关 ====================
func _toggle() -> void:
	if _editing:
		_exit_edit()
	else:
		_enter_edit()

func _enter_edit() -> void:
	if _player == null or _layer == null:
		return
	_editing = true
	_player_was_visible = _player.visible

	_camera.global_position = _player.global_position
	_camera.enabled = true
	_camera.make_current()

	_player.visible = false
	_player.set_physics_process(false)
	_player.set_process(false)
	_player.set_process_unhandled_input(false)
	if _player.has_method("set_character_input_enabled"):
		_player.set_character_input_enabled(false)
	_set_game_ui_visible(false)

	_layer.set_interaction_enabled(false)
	_clear_selection()
	_moving_data = null
	_panel.visible = true
	_status.text = "选择上方物品后左键放置"
	# 与客栈一致：进入编辑后自动选中第一个可放置物
	if not _placeables.is_empty():
		var first := _placeables[0]
		var first_button: Button = _buttons.get(first.itemId, null)
		if first_button != null:
			first_button.button_pressed = true
	_rebuild_ghost()

func _exit_edit() -> void:
	if not _editing:
		return
	_editing = false
	_restore_moving_if_needed()
	_free_ghost()
	_clear_selection()
	_moving_data = null
	_panel.visible = false

	_player.visible = _player_was_visible
	_player.set_physics_process(true)
	_player.set_process(true)
	_player.set_process_unhandled_input(true)
	if _player.has_method("set_character_input_enabled"):
		_player.set_character_input_enabled(true)
	_set_game_ui_visible(true)
	var player_camera := _player.get_node_or_null("Camera2D") as Camera2D
	if player_camera != null:
		player_camera.make_current()
	_camera.enabled = false

	_layer.set_interaction_enabled(true)
	WorldGridManager.save_all()

func _set_game_ui_visible(value: bool) -> void:
	var game_ui := _player.get_node_or_null("GameUI") as CanvasItem
	if game_ui == null:
		return
	game_ui.visible = value
	for child in game_ui.get_children():
		if child is CanvasLayer:
			(child as CanvasLayer).visible = value

# ==================== 输入 ====================
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.physical_keycode == KEY_I:
			get_viewport().set_input_as_handled()
			_toggle()
			return
		if _editing and key_event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_exit_edit()
			return

	if not _editing:
		return

	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if not mouse_event.pressed:
			return
		match mouse_event.button_index:
			MOUSE_BUTTON_LEFT:
				get_viewport().set_input_as_handled()
				_on_left_click()
			MOUSE_BUTTON_RIGHT:
				get_viewport().set_input_as_handled()
				_on_right_click()
			MOUSE_BUTTON_MIDDLE:
				get_viewport().set_input_as_handled()
				_mirrored = not _mirrored
				_rebuild_ghost()

func _process(delta: float) -> void:
	if not _editing:
		return
	var direction := Input.get_vector("walk_left", "walk_right", "walk_up", "walk_down")
	if direction != Vector2.ZERO:
		_camera.position += direction * CAMERA_SPEED * delta
	_update_ghost_at_mouse()

# ==================== 放置 ====================
func _on_placeable_toggled(pressed: bool, data: PlaceableData) -> void:
	if not pressed:
		if _selected == data:
			_selected = null
			_rebuild_ghost()
			_status.text = "已取消选择"
		return
	for id in _buttons.keys():
		if id != data.itemId:
			(_buttons[id] as Button).button_pressed = false
	_selected = data
	_moving_data = null
	_mirrored = false
	_status.text = "已选择：%s" % data.itemName
	_rebuild_ghost()

func _on_left_click() -> void:
	if _is_mouse_over_ui():
		return
	var center_cell := _mouse_cell()
	if _selected != null:
		_try_place_at(center_cell, _selected, _mirrored, false)
	elif _moving_data != null:
		_try_place_at(center_cell, _moving_data, _moving_mirrored, true)
	else:
		_try_pick_up_at(center_cell)

func _on_right_click() -> void:
	if _moving_data != null:
		_restore_moving_if_needed()
		_rebuild_ghost()
		_status.text = "已放回原位"
		return
	if _selected != null:
		_clear_selection()
		_rebuild_ghost()
		_status.text = "已取消选择"
		return
	if _is_mouse_over_ui():
		return
	var obj := WorldGridManager.occupant_at(_mouse_cell(), _scene_id)
	if obj == null:
		return
	if obj.kind != &"furniture" or obj.id <= 0:
		_status.text = "植物由农场管理，布局编辑不能删除"
		return
	if WorldGridManager.remove_object(obj, _scene_id):
		_status.text = "已删除：%s" % _data_name(obj)

func _try_place_at(center_cell: Vector2i, data: PlaceableData, mirrored: bool, is_move: bool) -> bool:
	var anchor := _anchor_for_center(center_cell, data, mirrored)
	var cells := WorldGridManager.cells_for_footprint(anchor, data.get_footprint(), mirrored)
	if not WorldGridManager.can_place_cells(cells, _scene_id):
		_status.text = "位置被占用或不可放置"
		return false
	var obj := WorldGridManager.place_footprint(
		anchor, data.get_footprint(), data.itemId, &"furniture", data, mirrored, {}, _scene_id
	)
	if obj == null:
		_status.text = "放置失败"
		return false
	_status.text = "已放置：%s" % data.itemName
	if is_move:
		_moving_data = null
		_clear_selection()
		_free_ghost()
	return true

func _try_pick_up_at(cell: Vector2i) -> void:
	var obj := WorldGridManager.occupant_at(cell, _scene_id)
	if obj == null:
		return
	if obj.kind != &"furniture" or obj.id <= 0:
		_status.text = "植物由农场管理，布局编辑不能移动"
		return
	var data: Variant = obj.data
	if data == null and not obj.data_path.is_empty():
		data = load(obj.data_path)
	if not (data is PlaceableData):
		return
	_moving_data = data as PlaceableData
	_moving_mirrored = obj.mirrored
	_moving_origin_anchor = obj.anchor
	_moving_origin_mirrored = obj.mirrored
	_clear_selection()
	_mirrored = _moving_mirrored
	if not WorldGridManager.remove_object(obj, _scene_id):
		_moving_data = null
		return
	_rebuild_ghost()
	_status.text = "已拿起：%s，点击空地放下" % _moving_data.itemName

func _restore_moving_if_needed() -> void:
	if _moving_data == null:
		return
	var data := _moving_data
	var footprint := data.get_footprint()
	WorldGridManager.place_footprint(
		_moving_origin_anchor, footprint, data.itemId, &"furniture", data,
		_moving_origin_mirrored, {}, _scene_id
	)
	_moving_data = null
	_moving_mirrored = false

func _anchor_for_center(center_cell: Vector2i, data: PlaceableData, mirrored: bool) -> Vector2i:
	var footprint := data.get_footprint_mirrored(mirrored)
	return center_cell - Vector2i(
		floori((footprint.x - 1) / 2.0),
		floori((footprint.y - 1) / 2.0)
	)

# ==================== 幽灵 ====================
func _rebuild_ghost() -> void:
	_free_ghost()
	var data: PlaceableData = _moving_data if _moving_data != null else _selected
	if data == null or data.scene == null:
		return
	_ghost_data = data
	_ghost = data.scene.instantiate() as Node2D
	if _ghost == null:
		return
	_ghost.name = "WorldBuildGhost"
	_ghost_root.add_child(_ghost)
	_disable_collision(_ghost)
	_hide_prompts(_ghost)
	_ghost.modulate = Color(1, 1, 1, 0.7)
	_update_ghost_at_mouse()

func _free_ghost() -> void:
	if is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost = null
	_ghost_data = null
	_ghost_cells.clear()
	_clear_footprint_overlay()

func _update_ghost_at_mouse() -> void:
	if not is_instance_valid(_ghost) or _ghost_data == null:
		_clear_footprint_overlay()
		return
	if _is_mouse_over_ui():
		_ghost.visible = false
		_clear_footprint_overlay()
		return
	_ghost.visible = true
	var mirrored := _moving_mirrored if _moving_data != null else _mirrored
	var footprint := _ghost_data.get_footprint()
	var anchor := _anchor_for_center(_mouse_cell(), _ghost_data, mirrored)
	_ghost_anchor = anchor
	_ghost_cells = WorldGridManager.cells_for_footprint(anchor, footprint, mirrored)
	_ghost.global_position = _layer.compute_object_position(anchor, footprint, mirrored, _ghost) + _ghost_data.visualOffset
	# 抓取已有物品进行移动时不显示阴影；新放置预览才显示阴影。
	if _moving_data == null:
		PlaceableShadow.apply(
			_ghost, _ghost_data, mirrored,
			_ghost.to_local(_layer.footprint_shadow_center_global(
				anchor, footprint, mirrored,
				float(_ghost_data.shadowTexture.get_size().y) if _ghost_data.shadowTexture != null else 0.0
			))
		)
	else:
		var moving_shadow := PlaceableShadow.find_shadow(_ghost)
		if moving_shadow != null:
			moving_shadow.visible = false
	var can_place := WorldGridManager.can_place_cells(_ghost_cells, _scene_id)
	_ghost.modulate = Color(1, 1, 1, 0.7) if can_place else Color(1, 0.3, 0.3, 0.55)
	_update_footprint_overlay(_ghost_cells, can_place)
	if _info != null:
		var size := Vector2i(footprint.y, footprint.x) if mirrored else footprint
		_info.text = "尺寸 %d×%d   锚点 (%d,%d)   %s" % [
			size.x, size.y, anchor.x, anchor.y, "可放置" if can_place else "不可放置"
		]

func _update_footprint_overlay(cells: Array[Vector2i], valid: bool) -> void:
	if _ghost_overlay == null:
		return
	if cells == _overlay_cells and valid == _overlay_valid and not _overlay_polys.is_empty():
		return
	_clear_footprint_overlay()
	_overlay_cells = cells.duplicate()
	_overlay_valid = valid
	var ref := FarmManager.get_reference_layer()
	if ref == null:
		return
	var half := FarmManager.get_tile_half_size()
	var color := Color(0.2, 1.0, 0.3, 0.22) if valid else Color(1.0, 0.2, 0.2, 0.22)
	for cell in cells:
		var center_global := ref.to_global(WorldGridManager.cell_to_local(cell))
		var c := _ghost_overlay.to_local(center_global)
		var poly := Polygon2D.new()
		poly.polygon = PackedVector2Array([
			c + Vector2(0, -half.y),
			c + Vector2(half.x, 0),
			c + Vector2(0, half.y),
			c + Vector2(-half.x, 0),
		])
		poly.color = color
		_ghost_overlay.add_child(poly)
		_overlay_polys.append(poly)

func _clear_footprint_overlay() -> void:
	for poly in _overlay_polys:
		if is_instance_valid(poly):
			poly.queue_free()
	_overlay_polys.clear()
	_overlay_cells.clear()
	_overlay_valid = false
	if _info != null:
		_info.text = ""

func _disable_collision(node: Node) -> void:
	if node is CollisionObject2D:
		(node as CollisionObject2D).collision_layer = 0
		(node as CollisionObject2D).collision_mask = 0
	if node is Area2D:
		(node as Area2D).monitoring = false
		(node as Area2D).monitorable = false
	for child in node.get_children():
		_disable_collision(child)

func _hide_prompts(node: Node) -> void:
	for child in node.get_children():
		if child is CanvasItem and child.name == "Prompt":
			(child as CanvasItem).visible = false
		_hide_prompts(child)

# ==================== 工具 ====================
func _mouse_cell() -> Vector2i:
	return WorldGridManager.global_to_cell(_camera.get_global_mouse_position())

func _is_mouse_over_ui() -> bool:
	if _panel == null:
		return false
	var hovered := get_viewport().gui_get_hovered_control()
	if hovered == null:
		return false
	return hovered == _panel or _panel.is_ancestor_of(hovered)

func _clear_selection() -> void:
	_selected = null
	for button in _buttons.values():
		if is_instance_valid(button):
			(button as Button).button_pressed = false

func _data_name(obj: WorldGridObject) -> String:
	if obj != null and obj.data is PlaceableData:
		return (obj.data as PlaceableData).itemName
	return "物件"
