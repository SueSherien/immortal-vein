# inventory_manager.gd
# 库存管理器 - 唯一数据源，管理 60 个 Slot
extends Resource
class_name Inventory

signal inventoryUpdated

const DEFAULT_SLOT_COUNT = 60

@export var slots: Array[Slot] = []

# ==================== 初始化 ====================
# 确保 slots 至少有 requiredSize 个格子（只补不删，不覆盖已有数据）
func ensureSlotCount(requiredSize: int):
	if slots == null:
		slots = []
	while slots.size() < requiredSize:
		slots.append(Slot.new())

# 确保所有位置都是有效 Slot（null 位置补空 Slot）
func sanitizeSlots():
	if slots == null:
		slots = []
	for i in range(slots.size()):
		if slots[i] == null:
			slots[i] = Slot.new()

# ==================== 查询 ====================
func getSlot(index: int) -> Slot:
	if index < 0 or index >= slots.size():
		return null
	return slots[index]

func isEmptyAt(index: int) -> bool:
	var s = getSlot(index)
	return s == null or s.isEmpty()

func getItemAt(index: int) -> ItemData:
	var s = getSlot(index)
	return s.item if s else null

# ==================== 基础修改（索引统一） ====================
func clearSlot(index: int):
	if index < 0 or index >= slots.size():
		return
	slots[index].clear()
	inventoryUpdated.emit()

func setSlot(index: int, item: ItemData, count: int):
	if index < 0 or index >= slots.size():
		return
	if item == null or count <= 0:
		slots[index].clear()
	else:
		slots[index].setContent(item, count)
	inventoryUpdated.emit()

# 交换两个格子
func swapSlots(indexA: int, indexB: int):
	if indexA == indexB:
		return
	if indexA < 0 or indexA >= slots.size() or indexB < 0 or indexB >= slots.size():
		return
	var temp = slots[indexA]
	slots[indexA] = slots[indexB]
	slots[indexB] = temp
	inventoryUpdated.emit()

# 减少指定格子数量，返回实际减少量
func removeItemAt(index: int, amount: int = 1) -> int:
	if index < 0 or index >= slots.size():
		return 0
	var s = slots[index]
	if s == null or s.isEmpty():
		return 0
	var removed = min(amount, s.count)
	s.count -= removed
	if s.count <= 0:
		s.clear()
	inventoryUpdated.emit()
	return removed

# ==================== 使用物品 ====================
func useItem(useIndex: int):
	if useIndex < 0 or useIndex >= slots.size():
		return
	var s = slots[useIndex]
	if s == null or s.isEmpty():
		return
	# 消耗 1 个
	s.count -= 1
	if s.count <= 0:
		s.clear()
	inventoryUpdated.emit()

func useTool(_useIndex: int):
	pass

# ==================== 添加物品 ====================
# slotLimit 用于限制扩容上限：玩家背包用默认 60，储物柜用自身容量
# 返回是否完全添加成功
func canAddItem(item: ItemData, count: int = 1, slotLimit: int = DEFAULT_SLOT_COUNT) -> bool:
	if item == null or count <= 0:
		return false

	ensureSlotCount(slotLimit)
	var limit := mini(slots.size(), maxi(0, slotLimit))
	var max_stack := maxi(1, item.maxStack)
	var remaining := count

	# 1. 先计算已有同类物品可堆叠的空间
	for i in range(limit):
		if remaining <= 0:
			break
		var s := slots[i]
		if s and s.item and s.item.itemId == item.itemId:
			remaining -= mini(remaining, maxi(0, max_stack - s.count))

	# 2. 再计算空位容量，每个空格最多放 maxStack 个
	for i in range(limit):
		if remaining <= 0:
			break
		var s := slots[i]
		if s and s.isEmpty():
			remaining -= mini(remaining, max_stack)

	return remaining <= 0

func addItem(item: ItemData, count: int = 1, slotLimit: int = DEFAULT_SLOT_COUNT) -> bool:
	if item == null or count <= 0:
		return false
	# 原子添加：不能全部放下就不改动背包，避免地面掉落被部分拾取后重复
	if not canAddItem(item, count, slotLimit):
		return false

	var limit := mini(slots.size(), maxi(0, slotLimit))
	var max_stack := maxi(1, item.maxStack)
	var remaining := count

	# 1. 优先堆叠到已有同类物品
	for i in range(limit):
		if remaining <= 0:
			break
		var s := slots[i]
		if s and s.item and s.item.itemId == item.itemId:
			var add := mini(remaining, maxi(0, max_stack - s.count))
			if add > 0:
				s.count += add
				remaining -= add

	# 2. 再找空位，按 maxStack 分格放入
	for i in range(limit):
		if remaining <= 0:
			break
		var s := slots[i]
		if s and s.isEmpty():
			var add := mini(remaining, max_stack)
			s.item = item
			s.count = add
			remaining -= add

	inventoryUpdated.emit()
	return true
