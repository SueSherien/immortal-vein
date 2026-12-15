# world_placement_layer.gd
# 把 WorldGridManager 里的世界放置物实例化成场景节点，并保持双向同步。
# - 只负责表现层：位置对齐、生成/销毁、ToolShed 交互转发
# - 占位数据仍由 WorldGridManager 持有
class_name WorldPlacementLayer
extends Node2D

signal tool_shed_interacted

var scene_id: String = ""

var _nodes: Dictionary = {}          # obj.id -> Node2D
var _used_rect_cache: Dictionary = {}

func setup(p_scene_id: String) -> void:
	scene_id = p_scene_id
	if not WorldGridManager.object_placed.is_connected(_on_object_placed):
		WorldGridManager.object_placed.connect(_on_object_placed)
	if not WorldGridManager.object_removed.is_connected(_on_object_removed):
		WorldGridManager.object_removed.connect(_on_object_removed)
	rebuild()

func rebuild() -> void:
	for node in _nodes.values():
		if is_instance_valid(node):
			node.queue_free()
	_nodes.clear()
	for obj in WorldGridManager.get_objects(scene_id):
		_spawn(obj)

func node_for(obj: WorldGridObject) -> Node2D:
	if obj == null:
		return null
	return _nodes.get(obj.id, null)

func set_interaction_enabled(enabled: bool) -> void:
	for node in _nodes.values():
		if not is_instance_valid(node):
			continue
		node.process_mode = Node.PROCESS_MODE_INHERIT if enabled else Node.PROCESS_MODE_DISABLED
		var prompt: Node = node.get_node_or_null("Prompt")
		if prompt is CanvasItem:
			(prompt as CanvasItem).visible = false

func _on_object_placed(p_scene_id: String, obj: WorldGridObject) -> void:
	if p_scene_id == scene_id and not _nodes.has(obj.id):
		_spawn(obj)

func _on_object_removed(p_scene_id: String, obj: WorldGridObject) -> void:
	if p_scene_id != scene_id:
		return
	var node: Node2D = _nodes.get(obj.id, null)
	if is_instance_valid(node):
		node.queue_free()
	_nodes.erase(obj.id)

func _spawn(obj: WorldGridObject) -> void:
	var data: Variant = obj.data
	if data == null and not obj.data_path.is_empty():
		data = load(obj.data_path)
	if not (data is PlaceableData):
		return
	var placeable := data as PlaceableData
	if placeable.scene == null:
		return

	var node := placeable.scene.instantiate() as Node2D
	if node == null:
		return
	add_child(node)
	node.global_position = compute_object_position(obj.anchor, placeable.get_footprint(), obj.mirrored, node) + placeable.visualOffset
	PlaceableShadow.apply(
		node, placeable, obj.mirrored,
		node.to_local(footprint_shadow_center_global(
			obj.anchor, placeable.get_footprint(), obj.mirrored,
			float(placeable.shadowTexture.get_size().y) if placeable.shadowTexture != null else 0.0
		))
	)
	node.set_meta("world_grid_object_id", obj.id)
	_nodes[obj.id] = node

	if node.has_signal("interacted"):
		node.interacted.connect(func() -> void: tool_shed_interacted.emit())

# 世界格的对齐：与 inn 的 _object_bbox_center + _visual_position 完全一致。
# anchor/footprint 都是菱形格；front = 菱形 footprint 的最前格。
# 阴影贴图区域中心（世界坐标）：横向对齐占地格中心，纵向把贴图底边对齐占地范围底边。
func footprint_shadow_center_global(anchor: Vector2i, footprint: Vector2i, mirrored: bool, texture_height: float = 0.0) -> Vector2:
	var cells := WorldGridManager.cells_for_footprint(anchor, footprint, mirrored)
	if cells.is_empty():
		return global_position
	var sum := Vector2.ZERO
	for cell in cells:
		sum += WorldGridManager.cell_to_global(cell)
	var center := sum / float(cells.size())
	if texture_height <= 0.0:
		return center
	var fp := Vector2i(maxi(1, footprint.x), maxi(1, footprint.y))
	var size := Vector2i(fp.y, fp.x) if mirrored else fp
	var half := FarmManager.get_tile_half_size()
	var footprint_height := float(size.x + size.y) * half.y
	return Vector2(center.x, center.y + footprint_height * 0.5 - texture_height * 0.5)

func compute_object_position(anchor: Vector2i, footprint: Vector2i, mirrored: bool, node: Node2D) -> Vector2:
	var ref := FarmManager.get_reference_layer()
	if ref == null or node == null:
		return Vector2.ZERO
	var fp := Vector2i(maxi(1, footprint.x), maxi(1, footprint.y))
	var size := Vector2i(fp.y, fp.x) if mirrored else fp
	var front := anchor + size - Vector2i.ONE
	var front_center_local := WorldGridManager.cell_to_local(front)
	var half := FarmManager.get_tile_half_size()
	var center_global := ref.to_global(front_center_local)
	var bottom_global := ref.to_global(front_center_local + Vector2(0, half.y))
	# 与 inn 相同：footprint 的投影中心相对最前格中心的 x 偏移
	var foot_x := center_global.x - half.y * float(size.x - size.y)
	var bounds := node_visible_rect(node)
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return Vector2(foot_x, bottom_global.y)
	var visible_center_x := bounds.position.x + bounds.size.x * 0.5
	var visible_bottom := bounds.position.y + bounds.size.y
	return Vector2(foot_x - visible_center_x, bottom_global.y - visible_bottom)

# ==================== 可见区域 ====================
func node_visible_rect(node: Node2D) -> Rect2:
	var result := Rect2()
	var has := false
	for sprite in _collect_sprites(node):
		if sprite.texture == null:
			continue
		if sprite.is_inside_tree() and not sprite.is_visible_in_tree():
			continue
		if not sprite.is_inside_tree() and not sprite.visible:
			continue
		var rect := _sprite_visible_rect(sprite)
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

func _sprite_visible_rect(sprite: Sprite2D) -> Rect2:
	var texture := sprite.texture
	if texture == null:
		return Rect2()
	var size := texture.get_size()
	var used := _sprite_used_rect(texture)
	var sprite_scale := sprite.scale.abs()
	var origin := sprite.position + sprite.offset
	if sprite.centered:
		origin -= size * 0.5
	return Rect2(origin + used.position * sprite_scale, used.size * sprite_scale)

func _sprite_used_rect(texture: Texture2D) -> Rect2:
	var key := texture.get_instance_id()
	if _used_rect_cache.has(key):
		return _used_rect_cache[key]

	var rect := Rect2(Vector2.ZERO, texture.get_size())
	if texture is AtlasTexture:
		var atlas_texture := texture as AtlasTexture
		if atlas_texture.atlas != null and atlas_texture.atlas.get_image() != null:
			var region := Rect2i(atlas_texture.region)
			var used := atlas_texture.atlas.get_image().get_region(region).get_used_rect()
			if used.size.x > 0 and used.size.y > 0:
				rect = Rect2(used.position, used.size)
	else:
		var image := texture.get_image()
		if image != null:
			var used := image.get_used_rect()
			if used.size.x > 0 and used.size.y > 0:
				rect = Rect2(used.position, used.size)

	_used_rect_cache[key] = rect
	return rect
