# cooking_tool.gd
# 烹饪工具类型：菜谱与厨房设备共用同一套类型标识，未来新增工具只需在此扩展。
class_name CookingTool
extends RefCounted

enum Kind {
	NONE,
	STOVE,    # 灶台
	STEAMER,  # 烧锅
}

static func get_display_name(tool: int) -> String:
	match tool:
		Kind.STOVE:
			return "灶台"
		Kind.STEAMER:
			return "烧锅"
	return ""
