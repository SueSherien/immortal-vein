# item_data.gd
# 物品数据资源 - 所有物品的基础
extends Resource
class_name ItemData

# ==================== 基础属性 ====================
@export var itemId: int
@export var itemName: String
@export var itemTexture: Texture2D
@export var itemQuality: int = 0
@export var maxStack: int = 99
@export var description: String = ""

# ==================== 扩展引用 ====================
@export var plantData: PlantData = null
@export var decorationData: DecorationData = null
