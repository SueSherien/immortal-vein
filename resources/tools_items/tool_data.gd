# tool_data.gd
# 工具类物品数据。工具本身不堆叠，使用效果由具体工具类型决定。
extends ItemData
class_name ToolData

enum ToolType {
	WATERING_CAN, # 洒水壶
	SHOVEL,       # 铁铲
	HOE,          # 锄头
	PICKAXE,      # 镐头
	AXE,          # 斧头
	RAG,          # 抹布
	SCYTHE,       # 镰刀
}

@export var toolType: ToolType = ToolType.SHOVEL
# 使用工具时的角色动画名；留空，由手动编辑补充
@export var useAnimation: String = ""
