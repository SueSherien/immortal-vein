# placeable_shadow.gd
# 可放置物品阴影：根据 PlaceableData.shadowTexture 在物品主贴图下层生成阴影 Sprite2D。
# - 阴影贴图由 .tres 手动设置；未设置时不生成/不显示阴影。
# - 阴影是对应占地范围的地面投影，由调用方传入占地中心在物品根节点下的本地坐标 local_center。
# - 镜像翻转时阴影自动水平翻转（flip_h）。
class_name PlaceableShadow
extends RefCounted

const SHADOW_META: StringName = &"placeable_shadow"
const SHADOW_NAME: StringName = &"Shadow"

static func is_shadow_sprite(sprite: Node) -> bool:
	return sprite != null and sprite.has_meta(SHADOW_META)

static func find_primary_sprite(node: Node) -> Sprite2D:
	for child in node.get_children():
		if child is Sprite2D and not is_shadow_sprite(child):
			return child as Sprite2D
	return null

static func find_shadow(node: Node) -> Sprite2D:
	for child in node.get_children():
		if child is Sprite2D and is_shadow_sprite(child):
			return child as Sprite2D
		var nested := find_shadow(child)
		if nested != null:
			return nested
	return null

static func set_mirrored(node: Node2D, mirrored: bool) -> void:
	if node == null:
		return
	var shadow := find_shadow(node)
	if shadow != null:
		shadow.flip_h = mirrored

static func apply(node: Node2D, data: PlaceableData, mirrored: bool, local_center: Vector2) -> void:
	if node == null:
		return
	var shadow := find_shadow(node)
	if data == null or data.shadowTexture == null:
		if shadow != null:
			shadow.visible = false
		return

	if shadow != null and shadow.get_parent() != node:
		shadow.queue_free()
		shadow = null
	if shadow == null:
		shadow = Sprite2D.new()
		shadow.name = String(SHADOW_NAME)
		shadow.set_meta(SHADOW_META, true)
		shadow.z_as_relative = true
		shadow.z_index = -1
		node.add_child(shadow)
		node.move_child(shadow, 0)
	elif node.get_child_count() > 0 and node.get_child(0) != shadow:
		node.move_child(shadow, 0)

	# 阴影是地面投影，按占地中心对齐，不继承物品主贴图的视觉偏移/造型偏移。
	shadow.centered = true
	shadow.offset = Vector2.ZERO
	shadow.position = local_center
	shadow.rotation = 0.0
	shadow.scale = Vector2.ONE
	shadow.texture = data.shadowTexture
	shadow.flip_h = mirrored
	shadow.visible = true
