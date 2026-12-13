# business_manager.gd
# 客栈营业状态：只有营业中才刷新客人，并锁定布局修改。
extends Node

signal business_state_changed(is_open: bool)

var is_open: bool = false

func open_business() -> void:
	if is_open:
		return
	is_open = true
	business_state_changed.emit(true)

func close_business() -> void:
	if not is_open:
		return
	is_open = false
	business_state_changed.emit(false)
