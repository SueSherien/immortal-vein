# reputation_badge.gd
# 菜品声望等级标识：
# - 图形与颜色由 reputation_badge.tscn 节点树中的 5 个 TextureRect 提供（素材来自 game_ui_usual.png）
# - 本脚本只根据 RecipeData.get_reputation_tier() 显示对应等级；声望 0 时整体隐藏
class_name ReputationBadge
extends Control

@onready var _tier_nodes: Array[TextureRect] = [
	$Green,
	$Blue,
	$Purple,
	$Gold,
	$Orange,
]

var _reputation: int = 0

func _ready() -> void:
	_apply(_reputation)

func set_reputation(value: int) -> void:
	_reputation = maxi(0, value)
	if is_node_ready():
		_apply(_reputation)

func _apply(value: int) -> void:
	var tier := RecipeData.get_reputation_tier(value)
	for i in range(_tier_nodes.size()):
		var node := _tier_nodes[i]
		if node != null:
			node.visible = tier == i + 1
	visible = tier != RecipeData.ReputationTier.NONE
