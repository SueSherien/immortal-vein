# crop.gd
# 作物节点 - 底部中心对齐显示阶段贴图
extends Node2D

# 默认格子高度，FarmManager 会按当前 TileSet 覆盖
var tile_height: float = 16.0

@onready var sprite: Sprite2D = $Sprite

var gridPosition: Vector2i

func setTileHeight(height: float) -> void:
	tile_height = maxf(1.0, height)

# 设置阶段贴图，自动底部中心对齐（Sprite2D.centered 天然居中）
# extraYOffset 仅用于美术微调（正数下移，负数上移）
func setStageTexture(texture: Texture2D, extraYOffset: float = 0.0):
	if not sprite or not texture:
		return
	sprite.texture = texture
	sprite.position.y = (tile_height - texture.get_height()) / 2.0 + extraYOffset

func setGridPosition(position: Vector2i):
	gridPosition = position
