# main_ui.gd
# 主界面中的客栈营业开关。
extends Control

@onready var business_button: TextureButton = $CanvasLayer/TimeDataUI/BusinessButton
@onready var closed_button: TextureButton = $CanvasLayer/TimeDataUI/ClosedButton

func _ready() -> void:
	business_button.tooltip_text = "开始营业"
	closed_button.tooltip_text = "停止营业"
	business_button.pressed.connect(_on_business_pressed)
	closed_button.pressed.connect(_on_closed_pressed)
	BusinessManager.business_state_changed.connect(_on_business_state_changed)
	_refresh_buttons()

func _on_business_pressed() -> void:
	BusinessManager.open_business()

func _on_closed_pressed() -> void:
	BusinessManager.close_business()

func _on_business_state_changed(_is_open: bool) -> void:
	_refresh_buttons()

func _refresh_buttons() -> void:
	business_button.disabled = BusinessManager.is_open
	closed_button.disabled = not BusinessManager.is_open
