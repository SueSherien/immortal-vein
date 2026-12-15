# table.gd
# 餐桌表现层：点餐气泡 + DishSlot 上的菜品 / 脏碗贴图。
class_name DiningTable
extends StaticBody2D

const ORDER_DIALOG_SCENE: PackedScene = preload("res://ui/objects/order_dialog.tscn")

# 菜品槽数量：小桌子 2，大桌子 4。取场景里 DishSlot0..N 的位置。
@export var slotCount: int = 2
# 点餐气泡相对桌面上方的显示高度（手动调整用）
@export var order_bubble_height: float = 40.0

var _dish_sprites: Array[Sprite2D] = []
var _bubble: OrderDialog

func _ready() -> void:
	for i in range(slotCount):
		var sprite := Sprite2D.new()
		sprite.visible = false
		# 菜品随桌子一起参与 Y-Sort，不能用 z_index 抢到角色前面。
		sprite.z_index = 0
		add_child(sprite)
		_dish_sprites.append(sprite)

	_bubble = ORDER_DIALOG_SCENE.instantiate() as OrderDialog
	_bubble.name = "OrderDialog"
	_bubble.position = _bubble_anchor()
	# 点餐气泡始终在最上层，不参与桌椅/角色的层级排序。
	_bubble.z_as_relative = false
	_bubble.z_index = WorldSort.OVERLAY_Z + 5
	add_child(_bubble)

func _bubble_anchor() -> Vector2:
	var sprite := get_node_or_null("Sprite") as Sprite2D
	if sprite == null:
		return Vector2(0, -100)
	var top := sprite.position + sprite.offset
	if sprite.texture != null:
		top.y -= sprite.texture.get_height() * 0.5
	return Vector2(top.x, top.y - order_bubble_height)

func show_order_bubble(orders: Array, table_id: String = "") -> void:
	if _bubble != null:
		_bubble.show_orders(orders, table_id)

func show_dish(index: int, texture: Texture2D) -> void:
	_set_slot_texture(index, texture)

func show_dirty(index: int, texture: Texture2D) -> void:
	_set_slot_texture(index, texture)

func clear_dishes() -> void:
	for sprite in _dish_sprites:
		sprite.visible = false
		sprite.texture = null

func _set_slot_texture(index: int, texture: Texture2D) -> void:
	if index < 0 or index >= _dish_sprites.size():
		return
	var sprite := _dish_sprites[index]
	var marker := get_node_or_null("DishSlot%d" % index) as Node2D
	sprite.position = marker.position if marker != null else Vector2.ZERO
	sprite.texture = texture
	sprite.visible = texture != null
