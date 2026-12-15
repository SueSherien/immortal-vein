# money_utils.gd
# 货币换算：100 铜 = 1 银，100 银 = 1 金。
# 所有数值统一以「铜」为内部单位，只在显示时换算成金/银/铜。
class_name MoneyUtils
extends RefCounted

const COPPER_PER_SILVER: int = 100
const SILVER_PER_GOLD: int = 100
const COPPER_PER_GOLD: int = COPPER_PER_SILVER * SILVER_PER_GOLD

static func split(amount: int) -> Dictionary:
	var value := maxi(0, amount)
	return {
		"gold": value / COPPER_PER_GOLD,
		"silver": (value / COPPER_PER_SILVER) % SILVER_PER_GOLD,
		"copper": value % COPPER_PER_SILVER,
	}

# 文本形式：12345 -> "1金23银45铜"；100 -> "1银"；0 -> "0铜"
static func format_text(amount: int) -> String:
	var parts := split(amount)
	var text := ""
	if int(parts["gold"]) > 0:
		text += "%d金" % int(parts["gold"])
	if int(parts["silver"]) > 0:
		text += "%d银" % int(parts["silver"])
	if int(parts["copper"]) > 0 or text.is_empty():
		text += "%d铜" % int(parts["copper"])
	return text
