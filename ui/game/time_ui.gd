# time_ui.gd
# 时间显示 UI - 显示时辰、节气、日期
extends Control

@onready var hourContainer = $HourContainer
@onready var allHours = $HourContainer/AllHours
@onready var dialPointer = $DialPointer
@onready var dateLabel = $DateButton/Date
@onready var dayContainer = $Day

const HOUR_HEIGHT = 21

var currentY = 0.0
var targetY = 0.0
var isAnimating = false
var animationSpeed = 2.0

# ==================== 生命周期 ====================
func _ready():
	hourContainer.clip_contents = true
	TimeManager.timeChanged.connect(_onTimeChanged)
	TimeManager.hourScrollStarted.connect(_onHourScrollStarted)
	_onTimeChanged()

func _process(delta):
	if isAnimating:
		var diff = targetY - currentY
		if abs(diff) < 0.01:
			currentY = targetY
			isAnimating = false
		else:
			currentY += diff * (1.0 - exp(-animationSpeed * delta))
		allHours.position.y = currentY

# ==================== 信号处理 ====================
func _onHourScrollStarted(target):
	targetY = target
	isAnimating = true

func _onTimeChanged():
	var tm = TimeManager
	var step = tm.stepIndex

	if not isAnimating:
		var idx = tm.hourIndex
		currentY = -idx * HOUR_HEIGHT
		targetY = currentY
		allHours.position.y = currentY

	var angle = (step / float(TimeManager.STEPS_PER_HOUR)) * 360.0
	dialPointer.rotation_degrees = angle

	dateLabel.text = tm.getTermName()

	var day = tm.dayInTerm
	for i in range(4):
		var rect = dayContainer.get_child(i)
		if rect is TextureRect:
			rect.visible = (i >= day)
