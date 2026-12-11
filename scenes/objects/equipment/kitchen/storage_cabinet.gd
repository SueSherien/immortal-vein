# storage_cabinet.gd
# 储物柜（Storage Cabinet）：每个柜子拥有独立库存，容量由 PlaceableData 决定。
# 未来不同外观 / 名称的柜子只要 storageType 相同，都按储物柜处理。
class_name StorageCabinet
extends StaticBody2D

var inventory: Inventory = null
var storage_type: String = "Storage Cabinet"

func bind_inventory(inv: Inventory, type_name: String) -> void:
	inventory = inv
	storage_type = type_name
