# build_ui.gd
# 客栈建造面板：只负责分类切换与选中项，不直接修改场景。
# 真正的放置逻辑由 inside_inn.gd 读取 get_mode() / get_wall_variant() /
# get_zone_type() / get_selected_equipment() 后执行。
class_name BuildUi
extends Control

signal selection_changed(mode: int, wall_variant: int)
signal save_requested
signal restore_requested
signal exit_requested
signal move_remove_requested

enum Category { WALL, FLOOR, EQUIPMENT, DECORATION, ZONE, KITCHEN, OPERATING }
enum PlaceMode { NONE, FLOOR, WALL, ZONE, OBJECT }
enum WallVariant { TALL, SHORT }

@onready var _wall_category_button: Button = $CategoryPanel/MarginContainer/VBox/CategoryGrid/WallButton
@onready var _floor_category_button: Button = $CategoryPanel/MarginContainer/VBox/CategoryGrid/FloorButton
@onready var _equipment_category_button: Button = $CategoryPanel/MarginContainer/VBox/CategoryGrid/EquipmentButton
@onready var _decoration_category_button: Button = $CategoryPanel/MarginContainer/VBox/CategoryGrid/DecorationButton
@onready var _zone_category_button: Button = $CategoryPanel/MarginContainer/VBox/CategoryGrid/ZoneButton
@onready var _kitchen_category_button: Button = $CategoryPanel/MarginContainer/VBox/CategoryGrid/KitchenButton
@onready var _operating_category_button: Button = $CategoryPanel/MarginContainer/VBox/CategoryGrid/OperatingButton
@onready var _remaining_label: Label = $CategoryPanel/MarginContainer/VBox/RemainingLabel
@onready var _save_button: Button = $CategoryPanel/MarginContainer/VBox/SaveButton
@onready var _restore_button: Button = $CategoryPanel/MarginContainer/VBox/RestoreButton
@onready var _exit_button: Button = $CategoryPanel/MarginContainer/VBox/ExitButton
@onready var _status_label: Label = $CategoryPanel/MarginContainer/VBox/StatusLabel

@onready var _title_label: Label = $DetailsPanel/MarginContainer/VBox/TitleLabel
@onready var _description_label: Label = $DetailsPanel/MarginContainer/VBox/DescriptionLabel
@onready var _wall_grid: GridContainer = $DetailsPanel/MarginContainer/VBox/WallGrid
@onready var _floor_grid: GridContainer = $DetailsPanel/MarginContainer/VBox/FloorGrid
@onready var _equipment_grid: GridContainer = $DetailsPanel/MarginContainer/VBox/EquipmentGrid
@onready var _decoration_grid: GridContainer = $DetailsPanel/MarginContainer/VBox/DecorationGrid
@onready var _zone_grid: GridContainer = $DetailsPanel/MarginContainer/VBox/ZoneGrid
@onready var _kitchen_grid: GridContainer = $DetailsPanel/MarginContainer/VBox/KitchenGrid
@onready var _operating_grid: GridContainer = $DetailsPanel/MarginContainer/VBox/OperatingGrid

@onready var _tall_wall_button: Button = $DetailsPanel/MarginContainer/VBox/WallGrid/TallWallButton
@onready var _short_wall_button: Button = $DetailsPanel/MarginContainer/VBox/WallGrid/ShortWallButton
@onready var _wood_floor_button: Button = $DetailsPanel/MarginContainer/VBox/FloorGrid/WoodFloorButton
@onready var _stone_floor_button: Button = $DetailsPanel/MarginContainer/VBox/FloorGrid/StoneFloorButton
@onready var _kitchen_zone_button: Button = $DetailsPanel/MarginContainer/VBox/ZoneGrid/KitchenZoneButton
@onready var _operating_zone_button: Button = $DetailsPanel/MarginContainer/VBox/ZoneGrid/OperatingZoneButton
@onready var _brush_label: Label = $DetailsPanel/MarginContainer/VBox/BrushLabel
@onready var _brush_grid: GridContainer = $DetailsPanel/MarginContainer/VBox/BrushGrid
@onready var _brush_1_button: Button = $DetailsPanel/MarginContainer/VBox/BrushGrid/Brush1Button
@onready var _brush_2_button: Button = $DetailsPanel/MarginContainer/VBox/BrushGrid/Brush2Button
@onready var _brush_4_button: Button = $DetailsPanel/MarginContainer/VBox/BrushGrid/Brush4Button
@onready var _delete_button: Button = $DetailsPanel/MarginContainer/VBox/DeleteButton
@onready var _move_grid: VBoxContainer = $DetailsPanel/MarginContainer/VBox/MoveGrid
@onready var _store_button: Button = $DetailsPanel/MarginContainer/VBox/MoveGrid/StoreButton
@onready var _remove_button: Button = $DetailsPanel/MarginContainer/VBox/MoveGrid/RemoveButton

var _category: int = Category.FLOOR
var _place_mode: int = PlaceMode.FLOOR
var _wall_variant: int = WallVariant.SHORT
var _zone_type: int = InnManager.Zone.KITCHEN
var _brush_size: int = 1
var _floor_style: int = InnManager.FLOOR_STYLE_WOOD
var _delete_mode: bool = false
var _move_mode: bool = false
var _selected_equipment: int = 0
var _updating: bool = false
var _status_generation: int = 0
var _equipment_buttons: Dictionary = {}

const WALL_ATLAS: Texture2D = preload("res://assets/tilesets/tile_insidewa_type1.png")
const FLOOR_ATLAS: Texture2D = preload("res://assets/tilesets/tile_ground_wood1.png")
const STONE_FLOOR_ATLAS: Texture2D = preload("res://assets/tilesets/tile_ground_stone1.png")
const FONT: FontFile = preload("res://assets/ui/fonts/ChangBanDianSong-16.ttf")
const EQUIPMENT_BUTTON_SIZE := Vector2(186, 34)

# ==================== 生命周期 ====================
func _ready() -> void:
	_wall_category_button.pressed.connect(_on_wall_category_pressed)
	_floor_category_button.pressed.connect(_on_floor_category_pressed)
	_equipment_category_button.pressed.connect(_on_equipment_category_pressed)
	_decoration_category_button.pressed.connect(_on_decoration_category_pressed)
	_zone_category_button.pressed.connect(_on_zone_category_pressed)
	_kitchen_category_button.pressed.connect(_on_kitchen_category_pressed)
	_operating_category_button.pressed.connect(_on_operating_category_pressed)

	_tall_wall_button.pressed.connect(_on_tall_wall_pressed)
	_short_wall_button.pressed.connect(_on_short_wall_pressed)
	_wood_floor_button.pressed.connect(_on_floor_style_pressed.bind(InnManager.FLOOR_STYLE_WOOD))
	_stone_floor_button.pressed.connect(_on_floor_style_pressed.bind(InnManager.FLOOR_STYLE_STONE))
	_kitchen_zone_button.pressed.connect(_on_kitchen_zone_pressed)
	_operating_zone_button.pressed.connect(_on_operating_zone_pressed)
	_brush_1_button.pressed.connect(_on_brush_pressed.bind(1))
	_brush_2_button.pressed.connect(_on_brush_pressed.bind(2))
	_brush_4_button.pressed.connect(_on_brush_pressed.bind(4))
	_delete_button.toggled.connect(_on_delete_toggled)
	_remove_button.pressed.connect(func(): move_remove_requested.emit())

	_save_button.pressed.connect(func(): save_requested.emit())
	_restore_button.pressed.connect(func(): restore_requested.emit())
	_exit_button.pressed.connect(func(): exit_requested.emit())

	_apply_icons()
	_build_equipment_buttons()
	visible = false
	_apply_category(Category.FLOOR)

func _apply_icons() -> void:
	_tall_wall_button.icon = _make_icon(WALL_ATLAS, Rect2(32, 0, 30, 32))
	_short_wall_button.icon = _make_icon(WALL_ATLAS, Rect2(32, 208, 30, 32))
	_wood_floor_button.icon = _make_icon(FLOOR_ATLAS, Rect2(0, 0, 32, 16))
	_stone_floor_button.icon = _make_icon(STONE_FLOOR_ATLAS, Rect2(0, 0, 32, 16))
	for button in [_tall_wall_button, _short_wall_button, _wood_floor_button, _stone_floor_button]:
		button.expand_icon = true

func _make_icon(atlas: Texture2D, region: Rect2) -> AtlasTexture:
	var texture := AtlasTexture.new()
	texture.atlas = atlas
	texture.region = region
	return texture

# 根据 PlaceableData 动态生成厨房 / 经营用品按钮
func _build_equipment_buttons() -> void:
	var kitchen_group := ButtonGroup.new()
	var operating_group := ButtonGroup.new()
	_fill_equipment_grid(_kitchen_grid, PlaceableData.Category.KITCHEN, kitchen_group)
	_fill_equipment_grid(_operating_grid, PlaceableData.Category.OPERATING, operating_group)

func _fill_equipment_grid(grid: GridContainer, category: int, group: ButtonGroup) -> void:
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()

	for data in InnManager.get_placeable_list(category):
		var button := Button.new()
		button.custom_minimum_size = EQUIPMENT_BUTTON_SIZE
		button.theme_type_variation = &"UsualButton"
		button.toggle_mode = true
		button.button_group = group
		button.text = data.itemName
		button.icon = data.itemTexture
		button.expand_icon = true
		button.add_theme_font_override("font", FONT)
		button.add_theme_font_size_override("font_size", 13)
		button.add_theme_color_override("font_color", Color(0, 0, 0, 1))
		button.pressed.connect(_on_equipment_pressed.bind(data.itemId))
		grid.add_child(button)
		_equipment_buttons[data.itemId] = button

# ==================== 对外接口 ====================
func open() -> void:
	visible = true

func close() -> void:
	visible = false

func get_mode() -> int:
	return _place_mode

func get_wall_variant() -> int:
	return _wall_variant

func get_category() -> int:
	return _category

func get_zone_type() -> int:
	return _zone_type

func get_brush_size() -> int:
	return _brush_size

func get_floor_style() -> int:
	return _floor_style

func get_delete_mode() -> bool:
	return _delete_mode

func is_move_mode() -> bool:
	return _move_mode

# 进入物品移动状态：DetailsPanel 只保留“收纳 / 拆除”
func enter_move_mode() -> void:
	_move_mode = true
	_delete_mode = false
	_delete_button.button_pressed = false
	_set_category_buttons_disabled(true)
	_wall_grid.visible = false
	_floor_grid.visible = false
	_equipment_grid.visible = false
	_decoration_grid.visible = false
	_zone_grid.visible = false
	_kitchen_grid.visible = false
	_operating_grid.visible = false
	_brush_label.visible = false
	_brush_grid.visible = false
	_delete_button.visible = false
	_move_grid.visible = true
	_title_label.text = "移动物品"
	_description_label.text = "点击空地放置，或点击「拆除」移除该物品。"

func exit_move_mode() -> void:
	_move_mode = false
	_move_grid.visible = false
	_set_category_buttons_disabled(false)
	_apply_category(_category)

func _set_category_buttons_disabled(disabled: bool) -> void:
	for button in [
		_wall_category_button, _floor_category_button, _equipment_category_button,
		_decoration_category_button, _zone_category_button, _kitchen_category_button,
		_operating_category_button,
	]:
		button.disabled = disabled

func _on_delete_toggled(pressed: bool) -> void:
	if _updating:
		return
	_delete_mode = pressed
	if pressed:
		# 删除模式下取消放置项的高亮
		_wood_floor_button.button_pressed = false
		_stone_floor_button.button_pressed = false
		_tall_wall_button.button_pressed = false
		_short_wall_button.button_pressed = false
	selection_changed.emit(_place_mode, _wall_variant)

func get_selected_equipment() -> int:
	return _selected_equipment

# 右键取消当前物品选择，回到纯鼠标状态
func cancel_selection() -> void:
	if _move_mode:
		return
	if _place_mode != PlaceMode.OBJECT:
		return
	_selected_equipment = 0
	_place_mode = PlaceMode.NONE
	for button in _equipment_buttons.values():
		button.button_pressed = false
		if button.has_focus():
			button.release_focus()
	_title_label.text = "未选择物品"
	_description_label.text = "右键取消选择；点击厨房 / 经营用品中的物品重新选择。"
	selection_changed.emit(_place_mode, _wall_variant)

func set_remaining_count(count: int) -> void:
	if _remaining_label:
		_remaining_label.text = "剩余可放置地板：%d / %d" % [count, InnManager.MAX_PLACED_FLOORS]

# 在面板底部短暂显示一条操作结果
func flash_status(text: String) -> void:
	_status_generation += 1
	var generation := _status_generation
	if _status_label:
		_status_label.text = text
	await get_tree().create_timer(1.6).timeout
	if generation == _status_generation and _status_label:
		_status_label.text = ""

# ==================== 分类 ====================
func _on_wall_category_pressed() -> void:
	_apply_category(Category.WALL)

func _on_floor_category_pressed() -> void:
	_apply_category(Category.FLOOR)

func _on_equipment_category_pressed() -> void:
	_apply_category(Category.EQUIPMENT)

func _on_decoration_category_pressed() -> void:
	_apply_category(Category.DECORATION)

func _on_zone_category_pressed() -> void:
	_apply_category(Category.ZONE)

func _on_kitchen_category_pressed() -> void:
	_apply_category(Category.KITCHEN)

func _on_operating_category_pressed() -> void:
	_apply_category(Category.OPERATING)

func _apply_category(category: int) -> void:
	if _move_mode:
		return
	_category = category
	_updating = true
	# 切换分类时退出删除模式
	_delete_mode = false
	_delete_button.button_pressed = false

	_wall_category_button.button_pressed = category == Category.WALL
	_floor_category_button.button_pressed = category == Category.FLOOR
	_equipment_category_button.button_pressed = category == Category.EQUIPMENT
	_decoration_category_button.button_pressed = category == Category.DECORATION
	_zone_category_button.button_pressed = category == Category.ZONE
	_kitchen_category_button.button_pressed = category == Category.KITCHEN
	_operating_category_button.button_pressed = category == Category.OPERATING

	_wall_grid.visible = category == Category.WALL
	_floor_grid.visible = category == Category.FLOOR
	_equipment_grid.visible = category == Category.EQUIPMENT
	_decoration_grid.visible = category == Category.DECORATION
	_zone_grid.visible = category == Category.ZONE
	_kitchen_grid.visible = category == Category.KITCHEN
	_operating_grid.visible = category == Category.OPERATING

	var show_brush := category == Category.FLOOR or category == Category.ZONE
	_brush_label.visible = show_brush
	_brush_grid.visible = show_brush
	if category == Category.FLOOR:
		# 地板固定 2×2，禁用其它笔刷尺寸
		_brush_label.text = "笔刷大小（地板固定 2×2）"
		_brush_1_button.disabled = true
		_brush_2_button.disabled = false
		_brush_4_button.disabled = true
		_brush_1_button.button_pressed = false
		_brush_2_button.button_pressed = true
		_brush_4_button.button_pressed = false
	else:
		_brush_label.text = "笔刷大小"
		_brush_1_button.disabled = false
		_brush_2_button.disabled = false
		_brush_4_button.disabled = false
		_brush_1_button.button_pressed = _brush_size == 1
		_brush_2_button.button_pressed = _brush_size == 2
		_brush_4_button.button_pressed = _brush_size == 4

	var show_delete := category == Category.WALL or category == Category.FLOOR or category == Category.ZONE
	_delete_button.visible = show_delete
	match category:
		Category.WALL:
			_delete_button.text = "删除墙体"
		Category.FLOOR:
			_delete_button.text = "删除地板"
		Category.ZONE:
			_delete_button.text = "删除区域"
		_:
			pass

	match category:
		Category.WALL:
			_place_mode = PlaceMode.WALL
			_title_label.text = "墙体"
			_description_label.text = "自动围墙会生成在建筑外圈。\n这里可以手动放置室内隔断；勾选删除墙体后点击可拆除。"
			_tall_wall_button.button_pressed = _wall_variant == WallVariant.TALL
			_short_wall_button.button_pressed = _wall_variant == WallVariant.SHORT
		Category.FLOOR:
			_place_mode = PlaceMode.FLOOR
			_title_label.text = "地板"
			_description_label.text = "地板固定使用 2×2 笔刷，按 2 格步进对齐。\n选择木地板 / 石板后左键铺设；勾选删除地板后点击可拆除。"
			_wood_floor_button.button_pressed = _floor_style == InnManager.FLOOR_STYLE_WOOD
			_stone_floor_button.button_pressed = _floor_style == InnManager.FLOOR_STYLE_STONE
		Category.ZONE:
			_place_mode = PlaceMode.ZONE
			_title_label.text = "区域划分"
			_description_label.text = "在已有地板上刷逻辑区域。\n蓝色为厨房区，橙色为经营区；勾选删除区域后点击可擦除。"
			_kitchen_zone_button.button_pressed = _zone_type == InnManager.Zone.KITCHEN
			_operating_zone_button.button_pressed = _zone_type == InnManager.Zone.OPERATING
		Category.KITCHEN:
			_place_mode = PlaceMode.OBJECT
			_title_label.text = "厨房用品"
			_description_label.text = "只能放在蓝色厨房区。\n靠近后按空格交互。"
			_ensure_equipment_selection(PlaceableData.Category.KITCHEN)
		Category.OPERATING:
			_place_mode = PlaceMode.OBJECT
			_title_label.text = "经营用品"
			_description_label.text = "只能放在橙色经营区。"
			_ensure_equipment_selection(PlaceableData.Category.OPERATING)
		Category.EQUIPMENT:
			_place_mode = PlaceMode.NONE
			_title_label.text = "设备"
			_description_label.text = "设备分类暂未开放。"
		Category.DECORATION:
			_place_mode = PlaceMode.NONE
			_title_label.text = "装饰"
			_description_label.text = "装饰分类暂未开放。"

	_updating = false
	selection_changed.emit(_place_mode, _wall_variant)

func _ensure_equipment_selection(category: int) -> void:
	var list := InnManager.get_placeable_list(category)
	if list.is_empty():
		_selected_equipment = 0
		return
	var valid := false
	for data in list:
		if data.itemId == _selected_equipment:
			valid = true
			break
	if not valid:
		_selected_equipment = list[0].itemId
	var button: Button = _equipment_buttons.get(_selected_equipment, null)
	if button:
		button.button_pressed = true

# ==================== 选中项 ====================
func _on_tall_wall_pressed() -> void:
	if _updating:
		return
	_wall_variant = WallVariant.TALL
	_apply_category(Category.WALL)

func _on_short_wall_pressed() -> void:
	if _updating:
		return
	_wall_variant = WallVariant.SHORT
	_apply_category(Category.WALL)

func _on_floor_style_pressed(style: int) -> void:
	if _updating:
		return
	_floor_style = style
	_apply_category(Category.FLOOR)

func _on_kitchen_zone_pressed() -> void:
	if _updating:
		return
	_zone_type = InnManager.Zone.KITCHEN
	_apply_category(Category.ZONE)

func _on_operating_zone_pressed() -> void:
	if _updating:
		return
	_zone_type = InnManager.Zone.OPERATING
	_apply_category(Category.ZONE)

func _on_brush_pressed(size: int) -> void:
	if _updating:
		return
	# 地板固定 2×2，忽略其它尺寸
	if _category == Category.FLOOR:
		return
	_brush_size = size
	selection_changed.emit(_place_mode, _wall_variant)

func _on_equipment_pressed(id: int) -> void:
	if _updating:
		return
	_selected_equipment = id
	_place_mode = PlaceMode.OBJECT
	selection_changed.emit(_place_mode, _wall_variant)
