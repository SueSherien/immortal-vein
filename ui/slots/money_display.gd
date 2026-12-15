# money_display.gd
# 金/银/铜三段式价格显示。内部金额一律使用铜。
# 图形结构（图标、字号、间距）全部在 money_display.tscn 节点树中调整。
class_name MoneyDisplay
extends HBoxContainer

@onready var _gold_row: HBoxContainer = $GoldRow
@onready var _silver_row: HBoxContainer = $SilverRow
@onready var _copper_row: HBoxContainer = $CopperRow
@onready var _gold_label: Label = $GoldRow/Label
@onready var _silver_label: Label = $SilverRow/Label
@onready var _copper_label: Label = $CopperRow/Label

func _ready() -> void:
	set_amount(0)

func set_amount(amount: int) -> void:
	var parts := MoneyUtils.split(amount)
	var gold := int(parts["gold"])
	var silver := int(parts["silver"])
	var copper := int(parts["copper"])

	var show_gold := gold > 0
	var show_silver := silver > 0
	var show_copper := copper > 0 or (not show_gold and not show_silver)

	_gold_row.visible = show_gold
	_silver_row.visible = show_silver
	_copper_row.visible = show_copper
	_gold_label.text = str(gold)
	_silver_label.text = str(silver)
	_copper_label.text = str(copper)
