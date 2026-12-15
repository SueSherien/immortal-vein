# world_sort.gd
# 客栈内按“排序单元”分配 z_index。
# 每个单元占 16 层，桌椅组合内部再使用固定层偏移。
class_name WorldSort
extends RefCounted

const SLOT_SIZE: int = 16
const OVERLAY_Z: int = 4050

static func z_for_rank(rank: int) -> int:
	return clampi((rank + 1) * SLOT_SIZE, 0, 4000)

static func with_layer(base: int, layer: int) -> int:
	return clampi(base + layer, 0, 4000)
