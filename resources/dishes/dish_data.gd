# dish_data.gd
# 成品菜：icon 使用 ItemData.itemTexture，场景实物使用 realTexture，
# 用餐结束后替换为 dirtyBowlTexture。
class_name DishData
extends ItemData

@export var realTexture: Texture2D
@export var dirtyBowlTexture: Texture2D
