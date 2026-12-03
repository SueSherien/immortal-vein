# slot.gd
# 库存格子数据 - 存储物品和数量
extends Resource
class_name Slot

@export var item: ItemData = null
@export var count: int = 0

# 是否为空格子
func isEmpty() -> bool:
	return item == null or count <= 0

# 清空
func clear():
	item = null
	count = 0

# 设置内容
func setContent(newItem: ItemData, newCount: int):
	item = newItem
	count = newCount

# 剩余可堆叠空间
func getRemainingStackSpace() -> int:
	if not item:
		return 0
	return max(0, item.maxStack - count)
