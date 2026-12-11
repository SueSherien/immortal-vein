# time_manager.gd
# 全局时间管理器 - 真实时间驱动游戏内时间流动
extends Node

signal timeChanged
signal hourScrollStarted(targetY)
signal dayEnded

const SECONDS_PER_STEP = 15.0
const STEPS_PER_HOUR = 8
const DAYS_PER_TERM = 4
const TERMS_PER_SEASON = 6
const EXTRA_TERM = 1
const TOTAL_TERMS = TERMS_PER_SEASON * 4 + EXTRA_TERM

var termNames = [
	"立春", "雨水", "惊蛰", "春分", "清明", "谷雨",
	"立夏", "小满", "芒种", "夏至", "小暑", "大暑",
	"立秋", "处暑", "白露", "秋分", "寒露", "霜降",
	"立冬", "小雪", "大雪", "冬至", "小寒", "大寒",
	"春节"
]

var hourNames = ["卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥", "子", "丑", "寅"]

var year = 1
var solarTermIndex = 0
var dayInTerm = 0
var hourIndex = 0
var stepIndex = 0
var _timeAccumulator = 0.0

# ==================== 生命周期 ====================
func _ready():
	timeChanged.emit()

func _process(delta):
	_timeAccumulator += delta
	while _timeAccumulator >= SECONDS_PER_STEP:
		_timeAccumulator -= SECONDS_PER_STEP
		_advanceStep()

# ==================== 核心逻辑 ====================
func _advanceStep():
	stepIndex += 1

	if stepIndex >= STEPS_PER_HOUR:
		stepIndex = 0
		hourIndex += 1

		if hourIndex > 10:
			_endDay()
			return

		var targetY = -hourIndex * 21
		hourScrollStarted.emit(targetY)
		timeChanged.emit()
	else:
		timeChanged.emit()

func _endDay():
	saveGame()

	dayInTerm += 1
	if dayInTerm >= DAYS_PER_TERM:
		dayInTerm = 0
		solarTermIndex += 1
		if solarTermIndex >= TOTAL_TERMS:
			solarTermIndex = 0
			year += 1

	hourIndex = 0
	stepIndex = 0

	hourScrollStarted.emit(0)
	timeChanged.emit()
	dayEnded.emit()

# ==================== 存档 ====================
func saveGame():
	# 作物数据由 FarmManager 单独持久化
	if is_instance_valid(FarmManager):
		FarmManager.save_crops()

# ==================== 调试功能 ====================
func skip4Steps():
	for i in range(4):
		_advanceStep()

func skipToNextDay():
	_endDay()

# ==================== 辅助方法 ====================
func getTermName() -> String:
	return termNames[solarTermIndex]

func getSeasonName() -> String:
	if solarTermIndex < 6:
		return "春季"
	elif solarTermIndex < 12:
		return "夏季"
	elif solarTermIndex < 18:
		return "秋季"
	elif solarTermIndex < 24:
		return "冬季"
	else:
		return "冬季"
