class_name Hud
extends Control
## HUD 与全部菜单：资源/分数、周抽卡、换乘站点选、模式选择、暂停/设置、结束遮罩。
## 常规文字走 Loc 双语，网页端使用随包的 Noto Sans SC。

const INK := Color("#2B2B2B")
const MUTED := Color("#7C7568")
const PAPER := Color("#FBF8F1")
const WATER := Color("#CFE4EA")
const ACCENT := Color("#D64545")
const GOLD := Color("#E8A33D")
const TEAL := Color("#2F8F9D")
const DEEP := Color("#121518")
const TITLE := preload("res://art/wordmark.svg")
const HUD_OCCLUSION_SHADER := preload("res://art/shaders/hud_occlusion.gdshader")
const CHIP_W := 46.0
const CHIP_H := 13.0
const CHIP_GAP := 12.0

var network: MetroNetwork = null
var level: LevelData = null
var font: Font = null

var paused := false
var speed := 1.0
var score := 0
## 无尽模式的评价指标：近 30 秒平均每 5 秒客运量
var throughput := 0.0
var endless_mode := false
var week := 1
var best_score := 0
## 游戏内时钟（1 现实秒 = 1 游戏小时）
var clock_hours := 7.0
var is_night := false
var weekday := ""
## 城镇发展阶段（村庄/小镇/城市/大都市 · 车站数）
var stage_label := ""
## 当前地图名（显示在屏幕顶部中央）
var map_name := ""
var handbook := preload("res://ui/handbook.gd").new(self)
var community := preload("res://ui/community.gd").new(self)
var campaign := preload("res://ui/campaign_panel.gd").new(self)
var room := preload("res://ui/control_room.gd").new(self)
var blueprints := preload("res://ui/blueprints.gd").new(self)
var atlas := preload("res://ui/atlas.gd").new(self)
var controls := preload("res://ui/network_controls.gd").new(self)
## 鼠标悬停车站时显示的地标名称
var heatmap := false
var hover_landmark := ""
var hover_error := false
var hover_screen := Vector2.ZERO
## 库存（可拖到地图上的资源）
var stock_counts := {"train": 0, "carriage": 0, "interchange": 0}
var _speed_rects: Array[Rect2] = []
var _pause_rect := Rect2()
var _settings_rect := Rect2()
var _stock_rects := {}
var _line_chips: Array[Dictionary] = []
var line_cancel_id := -1
var _line_cancel_rect := Rect2()

var game_over := false
var failure := {}
var ending_focus := false
var final_score := 0
var game_over_can_restart := true
var dialogs := preload("res://ui/dialogs.gd").new(self)
var reports := preload("res://ui/reports.gd").new(self)

var week_modal := false
var reward_title := ""
var week_cards: Array = []
var _card_rects: Array[Rect2] = []

var mode_menu := false
## 主菜单三层配置：资源获取 × 无尽 × 管理
var menu_config: RunConfig = RunConfig.classic()
var menu_best := 0
var departures := preload("res://ui/departures.gd").new(self)
var simulation: Simulation
## 发展模式：金币经济 + 商店
var development_mode := false
var coins := 0
var shop_open := false
## 每种商品的购买次数（用于动态价格显示）
var shop_purchase_counts := {}
var _shop_button_rect := Rect2()
var _shop_close_rect := Rect2()
var _shop_item_rects: Array[Rect2] = []
## 启动动画：只在本次启动第一次进入模式菜单时播放
var startup_intro_active := false
var startup_intro_time := 0.0
const STARTUP_INTRO_DURATION := 2.4

## 新手教程引导层
var tutorial_active := false
var tutorial_step := 0
var tutorial_total := 5
var tutorial_title := ""
var tutorial_body := ""
var tutorial_hint := ""
var tutorial_complete := false
var tutorial_highlights: Array[Vector2] = []
var _tutorial_skip_rect := Rect2()
var _tutorial_start_rect := Rect2()
var _tutorial_menu_rect := Rect2()

## 排行榜 / 地图大厅浮层
var leaderboard_open := false
var leaderboard_title := ""
var leaderboard_subtitle := ""
var leaderboard_lines: Array[String] = []
var _leaderboard_back_rect := Rect2()
## 地图排行榜按配置分类：每个分类有 title/lines
var _leaderboard_categories: Array[Dictionary] = []
var _leaderboard_category_index := 0
var _leaderboard_category_rects: Array[Rect2] = []
var map_hall_open := false
var map_hall_entries: Array = []
var _hall_terrain := {}
var _map_hall_row_rects: Array[Rect2] = []
var _map_hall_back_rect := Rect2()
## 模式菜单里的城市选择
var menu_cities: Array = []
var city_index := 0

var settings_menu := false
var settings_index := 0
var preferences := false
## 主循环每帧回填：master_volume / music_volume / fullscreen / language / player_name
var settings_values := {}

var toast_text := ""
var toast_left := 0.0
## 玩家名输入框（设置菜单中的"玩家名"）
var name_edit: LineEdit = null
var naming_design := false
var name_edit_open := false
var name_edit_required := false
var name_edit_error := false
signal name_submitted(player_name: String)

## 手机 / 低高度横屏把 UI 字号整体放大，避免 1080p 手机上文字过小。
var ui_text_scale := 1.0
var _mobile_ui := false
var touch_active := false
var _oversampling := 0.0

## 四角 HUD 遮挡站台时自动“隐身”，但保留很淡的轮廓；输入也会穿透到站台。
var _hud_material: ShaderMaterial = null
var _ghost_tl := 0.0
var _ghost_tr := 0.0
var _ghost_br := 0.0
var _ghost_bl := 0.0
var _tl_rect := Rect2()
var _tr_rect := Rect2()
var _br_rect := Rect2()
var _bl_rect := Rect2()


## 四角 HUD 遮挡站台时自动“隐身”，但保留很淡的轮廓；输入也会穿透到站台。
func _update_corner_occlusion(delta: float) -> void:
	if _hud_material == null:
		return
	var vp := get_viewport_rect().size
	var mapping: Transform2D = controls.toolbar_space(vp)
	var logical := Vector2(1350, vp.y / mapping.get_scale().x) if vp.y > vp.x * 0.94 else vp
	_tl_rect = mapping * Rect2(20, 18, 679, 194)
	_tr_rect = mapping * Rect2(logical.x - 643, 18, 623, 194)
	_br_rect = mapping * Rect2(logical.x - 591, logical.y - 130, 575, 122)
	_bl_rect = mapping * Rect2(20, logical.y - 130, 585 if development_mode or level.sandbox else 370, 122)
	var playable := network != null and not mode_menu and not game_over \
		and not week_modal and not settings_menu and not leaderboard_open \
		and not map_hall_open and not startup_intro_active and not shop_open and not reports.active and not atlas.active and not blueprints.active and not room.active and not campaign.active and not community.active
	var hit_tl := false
	var hit_tr := false
	var hit_br := false
	var hit_bl := false
	if playable:
		var canvas := get_viewport().get_canvas_transform()
		for station in network.stations:
			var screen_pos: Vector2 = canvas * station.pos
			var margin := (Shape.STATION_RADIUS + 12.0) * canvas.get_scale().x
			if _tl_rect.grow(margin).has_point(screen_pos):
				hit_tl = true
			if _tr_rect.grow(margin).has_point(screen_pos):
				hit_tr = true
			if _br_rect.grow(margin).has_point(screen_pos):
				hit_br = true
			if _bl_rect.grow(margin).has_point(screen_pos):
				hit_bl = true
	var follow := clampf(delta * 7.0, 0.0, 1.0)
	if not playable:
		_ghost_tl = 0.0
		_ghost_tr = 0.0
		_ghost_br = 0.0
		_ghost_bl = 0.0
	else:
		var pointer := get_local_mouse_position()
		_ghost_tl = move_toward(_ghost_tl, _occlusion(hit_tl, _tl_rect, pointer), follow)
		_ghost_tr = move_toward(_ghost_tr, _occlusion(hit_tr, _tr_rect, pointer), follow)
		_ghost_br = move_toward(_ghost_br, _occlusion(hit_br, _br_rect, pointer), follow)
		_ghost_bl = move_toward(_ghost_bl, _occlusion(hit_bl, _bl_rect, pointer), follow)
	_hud_material.set_shader_parameter("viewport_size", vp)
	_hud_material.set_shader_parameter("tl_rect", _rect_to_vec4(_tl_rect))
	_hud_material.set_shader_parameter("tr_rect", _rect_to_vec4(_tr_rect))
	_hud_material.set_shader_parameter("br_rect", _rect_to_vec4(_br_rect))
	_hud_material.set_shader_parameter("bl_rect", _rect_to_vec4(_bl_rect))
	_hud_material.set_shader_parameter("tl_ghost", _ghost_tl)
	_hud_material.set_shader_parameter("tr_ghost", _ghost_tr)
	_hud_material.set_shader_parameter("br_ghost", _ghost_br)
	_hud_material.set_shader_parameter("bl_ghost", _ghost_bl)


func _occlusion(has_station: bool, rect: Rect2, pointer: Vector2) -> float:
	if not has_station:
		return 0.0
	if rect.has_point(pointer):
		return 1.0 if ui_ghost_at(pointer) else 0.0
	return 0.46


static func _rect_to_vec4(rect: Rect2) -> Vector4:
	return Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y)


## 这个屏幕点是否落在正在“隐身”的 HUD 角上；Main 用它让点击穿透到站台。
func ui_ghost_at(pos: Vector2) -> bool:
	if network == null or not (_tl_rect.has_point(pos) or _tr_rect.has_point(pos) \
			or _br_rect.has_point(pos) or _bl_rect.has_point(pos)):
		return false
	var canvas := get_viewport().get_canvas_transform()
	for st in network.stations:
		if pos.distance_to(canvas * st.pos) <= (Shape.STATION_RADIUS + 14.0) * canvas.get_scale().x:
			return true
	return false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	font = UiFonts.get_font()
	_oversampling = get_viewport().oversampling_override
	_mobile_ui = OS.get_name() in ["Android", "iOS"] \
		or OS.has_feature("mobile") \
		or OS.get_cmdline_user_args().has("--mobile-ui") \
		or DisplayServer.is_touchscreen_available()
	touch_active = _mobile_ui
	var window_size := DisplayServer.window_get_size()
	if window_size.x > 0 and window_size.y > 0 and window_size.y <= 1120 \
			and window_size.x >= window_size.y:
		_mobile_ui = true
	ui_text_scale = 1.28 if _mobile_ui else 1.0
	name_edit = LineEdit.new()
	name_edit.add_theme_font_override("font", font)
	name_edit.visible = false
	name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_edit.max_length = 16
	name_edit.add_theme_font_size_override("font_size", _scaled_size(32))
	var entry := StyleBoxFlat.new()
	entry.bg_color = Color("#FFFFFF")
	entry.set_border_width_all(2)
	entry.set_corner_radius_all(14)
	entry.border_color = Color("#086F71")
	name_edit.add_theme_stylebox_override("normal", entry)
	name_edit.add_theme_stylebox_override("focus", entry)
	name_edit.add_theme_color_override("font_color", Color("#172E38"))
	name_edit.add_theme_color_override("caret_color", Color("#086F71"))
	name_edit.text_submitted.connect(_on_name_edit_submitted)
	add_child(name_edit)
	_hud_material = ShaderMaterial.new()
	_hud_material.shader = HUD_OCCLUSION_SHADER
	material = _hud_material
	set_process(true)


func setup(net: MetroNetwork, lvl: LevelData) -> void:
	network = net
	level = lvl
	queue_redraw()


func show_toast(message: String) -> void:
	toast_text = message
	toast_left = 2.0
	queue_redraw()


func show_game_over(final: int, best: int, can_restart: bool = true) -> void:
	game_over = true
	final_score = final
	best_score = best
	game_over_can_restart = can_restart
	queue_redraw()


func show_week(cards: Array, week_number: int, title_text: String = "") -> void:
	week_cards = cards
	week = week_number
	reward_title = title_text
	week_modal = true
	queue_redraw()


func hide_week() -> void:
	week_modal = false
	reward_title = ""
	week_cards = []
	_card_rects = []
	queue_redraw()


func show_station_pick() -> void:
	queue_redraw()


func hide_station_pick() -> void:
	queue_redraw()


func show_mode_menu() -> void:
	mode_menu = true
	game_over = false
	week_modal = false
	queue_redraw()


func hide_mode_menu() -> void:
	mode_menu = false
	queue_redraw()


func show_shop() -> void:
	shop_open = true
	queue_redraw()


func hide_shop() -> void:
	shop_open = false
	_shop_item_rects = []
	_shop_close_rect = Rect2()
	queue_redraw()


func shop_button_at(pos: Vector2) -> bool:
	return development_mode and not shop_open and _shop_button_rect.has_point(pos)


func shop_close_at(pos: Vector2) -> bool:
	return _shop_close_rect.has_point(pos)


## 返回被点击的商店条目 id；“” 表示没点中。
func shop_item_at(pos: Vector2) -> String:
	var items := ShopCatalog.items(level)
	for i in _shop_item_rects.size():
		if i < items.size() and _shop_item_rects[i].has_point(pos):
			return String(items[i]["id"])
	return ""


func card_at(pos: Vector2) -> int:
	for i in _card_rects.size():
		if _card_rects[i].has_point(pos):
			return i
	return -1


func show_settings() -> void:
	settings_menu = true
	preferences = false
	settings_index = 0
	queue_redraw()


func hide_settings() -> void:
	settings_menu = false
	queue_redraw()


func settings_row_count() -> int:
	if preferences:
		return 7
	return 11 if mode_menu else 13

func show_name_editor(current_name: String, required: bool = false) -> void:
	if name_edit == null:
		return
	naming_design = mode_menu and departures.page == "workshop" and not settings_menu
	name_edit_open = true
	name_edit_required = required
	name_edit_error = false
	var vp := get_viewport_rect().size
	name_edit.position = Vector2(vp.x * 0.5 - 350.0, vp.y * 0.5 - 36.0)
	name_edit.size = Vector2(700.0, 80.0)
	name_edit.text = current_name
	name_edit.visible = true
	name_edit.grab_focus()
	name_edit.select_all()
	queue_redraw()


func hide_name_editor() -> void:
	name_edit_open = false
	name_edit_required = false
	if name_edit != null:
		name_edit.visible = false
		name_edit.release_focus()
	queue_redraw()


func _on_name_edit_submitted(text: String) -> void:
	var cleaned := text.strip_edges()
	if cleaned.is_empty():
		name_edit_error = true
		queue_redraw()
		return
	name_edit_error = false
	hide_name_editor()
	name_submitted.emit(cleaned)


func _process(delta: float) -> void:
	_update_ui_scale()
	if toast_left > 0.0:
		toast_left = maxf(0.0, toast_left - delta)
	if startup_intro_active:
		startup_intro_time += delta
		if startup_intro_time >= STARTUP_INTRO_DURATION:
			startup_intro_active = false
	atlas.advance(delta)
	room.advance()
	community.advance()
	controls.advance(delta)
	_update_corner_occlusion(delta)
	queue_redraw()


## 播放一次启动动画；点击/按键由 Main 调用 skip_startup_intro() 跳过。
## 手机端字号整体放大；桌面 2400×1200 保持原尺寸。
func _exit_tree() -> void:
	if get_viewport() != null:
		get_viewport().oversampling_override = _oversampling


func _update_ui_scale() -> void:
	var win := DisplayServer.window_get_size()
	# 竖屏控件会二次放大，按最终字号栅格化文字，避免先缩小再放大导致模糊。
	var sampling := 1.0 if win.x > 0 and win.x < 1500 and win.x < win.y else _oversampling
	if not is_equal_approx(get_viewport().oversampling_override, sampling):
		get_viewport().oversampling_override = sampling
	var compact_window := win.x > 0 and win.y > 0 and win.y <= 1120 and win.x >= win.y
	var target := 1.28 if (_mobile_ui or compact_window) else 1.0
	target *= Profile.FONT_SCALES[int(Save.get_setting("font_step", 0))]
	if not is_equal_approx(ui_text_scale, target):
		ui_text_scale = target
		queue_redraw()


## 手机端最小字号：以主菜单「发车」在手机上的字号为下限。
const MOBILE_MIN_FONT := 37

func _scaled_size(size: int) -> int:
	var scaled := maxi(1, int(round(float(size) * ui_text_scale)))
	if _mobile_ui:
		return maxi(scaled, MOBILE_MIN_FONT)
	return scaled


func start_startup_intro() -> void:
	startup_intro_active = true
	startup_intro_time = 0.0
	queue_redraw()


func skip_startup_intro() -> void:
	startup_intro_active = false
	startup_intro_time = STARTUP_INTRO_DURATION
	queue_redraw()


func _draw() -> void:
	if font == null or level == null:
		return
	var vp := get_viewport_rect().size
	if handbook.active:
		handbook.draw(vp)
		return
	if community.active:
		community.draw(vp)
		return
	if campaign.active:
		campaign.draw(vp)
		return
	if room.active:
		room.draw(vp)
		return
	if blueprints.active:
		blueprints.draw(vp)
		return
	if atlas.active:
		atlas.draw(vp)
		return
	if startup_intro_active:
		# 先画菜单，再让启动动画淡出，最后一帧自然接到模式选择
		if mode_menu:
			_draw_mode_menu(vp)
		_draw_startup_intro(vp)
		return
	if not mode_menu:
		_draw_game_hud(vp)
	if tutorial_active:
		dialogs.lesson(vp)
	if week_modal:
		dialogs.reward(vp)
	if game_over:
		dialogs.result(vp)
	if mode_menu:
		_draw_mode_menu(vp)
	if settings_menu:
		dialogs.settings(vp)
	if leaderboard_open:
		_draw_leaderboard(vp)
	if map_hall_open:
		_draw_map_hall(vp)
	if shop_open:
		dialogs.shop(vp)
	if reports.active:
		reports.draw(vp)
	if name_edit_open:
		dialogs.name_box(vp)
	if line_cancel_id >= 0:
		dialogs.cancel_line(vp)
	if toast_left > 0 and not game_over and not name_edit_open and not week_modal:
		controls.toast(vp)


# ---------------------------------------------------------------------------
# 游戏内 HUD
# ---------------------------------------------------------------------------

func _draw_game_hud(vp: Vector2) -> void:
	controls.draw(vp)

## 暂停按钮命中。
func pause_button_at(pos: Vector2) -> bool:
	return _pause_rect.has_point(pos)


## 设置按钮命中。
func settings_button_at(pos: Vector2) -> bool:
	return _settings_rect.has_point(pos)


## 点击倍速按钮：返回 1/2/3，0 = 没点中。
func speed_button_at(pos: Vector2) -> int:
	for i in _speed_rects.size():
		if _speed_rects[i].has_point(pos):
			return i + 1
	return 0


## 左上角库存图标：列车 / 车厢 / 换乘中心 / 新干线 / 桥梁。
func _draw_stock_icon(kind: String, center: Vector2, enabled: bool) -> void:
	var ink := Color(INK, 0.9) if enabled else Color(MUTED, 0.45)
	var paper := Color(PAPER, 0.95) if enabled else Color(PAPER, 0.5)
	match kind:
		"train":
			_draw_capsule(center, paper, 42.0, 21.0)
			_draw_capsule_outline(center, ink, 42.0, 21.0)
			draw_rect(Rect2(center + Vector2(7.0, -7.0), Vector2(11.0, 14.0)), Color(ink, 0.25))
			draw_rect(Rect2(center + Vector2(10.0, -4.0), Vector2(5.0, 8.0)), ink)
		"carriage":
			_draw_capsule(center, paper, 30.0, 19.0)
			_draw_capsule_outline(center, ink, 30.0, 19.0)
			draw_rect(Rect2(center + Vector2(-9.0, -4.0), Vector2(7.0, 8.0)), Color(ink, 0.28))
			draw_rect(Rect2(center + Vector2(2.0, -4.0), Vector2(7.0, 8.0)), Color(ink, 0.28))
		"interchange":
			draw_circle(center, 17.0, paper, true, -1.0, true)
			draw_arc(center, 17.0, 0.0, TAU, 32, ink, 2.8, true)
			draw_circle(center, 8.0, Color(ink, 0.18), true, -1.0, true)
			draw_arc(center, 8.0, 0.0, TAU, 24, ink, 2.2, true)
		"express":
			# 新干线：更长的胶囊 + 尖头 + 两道速度线
			_draw_capsule(center + Vector2(-3.0, 0.0), paper, 46.0, 18.0)
			_draw_capsule_outline(center + Vector2(-3.0, 0.0), ink, 46.0, 18.0)
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(20.0, -9.0), center + Vector2(30.0, 0.0),
				center + Vector2(20.0, 9.0),
			]), paper)
			draw_polyline(DrawUtil.closed(PackedVector2Array([
				center + Vector2(20.0, -9.0), center + Vector2(30.0, 0.0),
				center + Vector2(20.0, 9.0),
			])), ink, 2.2, true)
			draw_line(center + Vector2(-20.0, -4.0), center + Vector2(6.0, -4.0),
				Color(1.0, 1.0, 1.0, 0.75), 2.0, true)
			draw_line(center + Vector2(-23.0, 4.0), center + Vector2(3.0, 4.0),
				Color(1.0, 1.0, 1.0, 0.55), 2.0, true)
		"tunnel":
			draw_arc(center, 17.0, PI, TAU, 26, ink, 3.0, true)
			draw_arc(center, 10.0, PI, TAU, 26, ink, 2.5, true)
			for side in [-1.0, 1.0]:
				var wall := center + Vector2(side * 17, 0)
				draw_line(wall, wall + Vector2(0, 12), ink, 3.0, true)
				draw_line(center + Vector2(side * 10, 0), center + Vector2(side * 10, 12), ink, 2.5, true)
				draw_line(center + Vector2(side * 4, 3), center + Vector2(side * 7, 16), ink, 2.4, true)
		"bridge":
			draw_line(center + Vector2(-16.0, 8.0), center + Vector2(16.0, 8.0), ink, 3.2, true)
			draw_arc(center + Vector2(0.0, 8.0), 16.0, PI, TAU, 24, ink, 2.8, true)
			draw_line(center + Vector2(-11.0, 8.0), center + Vector2(-11.0, 15.0), ink, 2.6, true)
			draw_line(center + Vector2(11.0, 8.0), center + Vector2(11.0, 15.0), ink, 2.6, true)


## 点中了哪个库存图标："train" / "carriage" / "interchange" / ""。
func stock_icon_at(pos: Vector2) -> String:
	for kind in _stock_rects.keys():
		if (_stock_rects[kind] as Rect2).has_point(pos):
			return String(kind)
	return ""


## 库存图标中心（截图姿态 / 拖拽起点用）。
func stock_icon_center(kind: String) -> Vector2:
	if _stock_rects.has(kind):
		var rect: Rect2 = _stock_rects[kind]
		return rect.get_center()
	return Vector2(118.0, 146.0)


# ---------------------------------------------------------------------------
# 周抽卡 / 换乘站点选
# ---------------------------------------------------------------------------

func tutorial_skip_at(pos: Vector2) -> bool:
	return tutorial_active and not tutorial_complete \
		and _tutorial_skip_rect.has_point(pos)


func tutorial_start_at(pos: Vector2) -> bool:
	return tutorial_complete and _tutorial_start_rect.has_point(pos)


func tutorial_menu_at(pos: Vector2) -> bool:
	return tutorial_complete and _tutorial_menu_rect.has_point(pos)


func _draw_mode_menu(vp: Vector2) -> void:
	departures.draw(vp)

func show_leaderboard(title: String, subtitle: String, lines: Array[String]) -> void:
	leaderboard_open = true
	leaderboard_title = title
	leaderboard_subtitle = subtitle
	leaderboard_lines = lines.duplicate()
	_leaderboard_categories = []
	_leaderboard_category_index = 0
	map_hall_open = false
	queue_redraw()


## 按模式配置分类的地图排行榜。
func show_rank_leaderboard(title: String, subtitle: String,
		categories: Array[Dictionary], selected: int = 0) -> void:
	leaderboard_open = true
	leaderboard_title = title
	leaderboard_subtitle = subtitle
	_leaderboard_categories = categories.duplicate(true)
	_leaderboard_category_index = clampi(selected, 0, maxi(categories.size() - 1, 0))
	_sync_leaderboard_category_lines()
	map_hall_open = false
	queue_redraw()


func _sync_leaderboard_category_lines() -> void:
	if _leaderboard_categories.is_empty():
		leaderboard_lines = []
		return
	var category: Dictionary = _leaderboard_categories[_leaderboard_category_index]
	leaderboard_lines = []
	var lines: Array = category.get("lines", [])
	for line in lines:
		leaderboard_lines.append(String(line))


func leaderboard_category_at(pos: Vector2) -> int:
	for i in _leaderboard_category_rects.size():
		if _leaderboard_category_rects[i].has_point(pos):
			return i
	return -1


func select_leaderboard_category(index: int) -> void:
	if _leaderboard_categories.is_empty():
		return
	_leaderboard_category_index = clampi(index, 0, _leaderboard_categories.size() - 1)
	_sync_leaderboard_category_lines()
	queue_redraw()


func hide_leaderboard() -> void:
	leaderboard_open = false
	queue_redraw()


func show_map_hall(entries: Array) -> void:
	map_hall_open = true
	map_hall_entries = entries.duplicate(true)
	_hall_terrain.clear()
	leaderboard_open = false
	queue_redraw()


func hide_map_hall() -> void:
	map_hall_open = false
	queue_redraw()


func map_hall_row_at(pos: Vector2) -> int:
	for i in _map_hall_row_rects.size():
		if _map_hall_row_rects[i].has_point(pos):
			return i
	return -1


func leaderboard_back_at(pos: Vector2) -> bool:
	return _leaderboard_back_rect.has_point(pos)


func map_hall_back_at(pos: Vector2) -> bool:
	return _map_hall_back_rect.has_point(pos)


## 左上角线路颜色条的命中：返回线路 id，-1 表示没点中。
func line_chip_at(pos: Vector2) -> int:
	for raw in _line_chips:
		if (raw["rect"] as Rect2).has_point(pos):
			return int(raw["id"])
	return -1


func show_line_cancel(id: int) -> void:
	line_cancel_id = id
	queue_redraw()


func hide_line_cancel() -> void:
	line_cancel_id = -1
	_line_cancel_rect = Rect2()
	queue_redraw()


func line_cancel_at(pos: Vector2) -> bool:
	return line_cancel_id >= 0 and _line_cancel_rect.has_point(pos)


func _draw_leaderboard(vp: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.06, 0.07, 0.08, 0.80))
	_draw_vignette(vp, 1.1)
	var mobile := _mobile_ui
	var has_categories := not _leaderboard_categories.is_empty()
	var content_lines := leaderboard_lines.size()
	var mobile_tab_rows := 2 if mobile and has_categories else 1
	var panel_height := (360.0 if has_categories else 260.0) + float(content_lines) * 40.0
	if mobile:
		panel_height = (300.0 if not has_categories else 300.0) \
			+ (float(mobile_tab_rows) * 64.0 if has_categories else 0.0) \
			+ float(content_lines) * 46.0
	var panel_size := Vector2(minf(1760.0, vp.x - 120.0), panel_height)
	panel_size.y = minf(panel_size.y, vp.y - 100.0)
	var panel := Rect2((vp - panel_size) * 0.5, panel_size)
	_draw_soft_shadow(panel, 22.0, 0.40, Vector2(0.0, 16.0))
	var poly := DrawUtil.rounded_rect(panel, 22.0, 10)
	draw_colored_polygon(poly, Color(0.99, 0.97, 0.92, 0.99))
	draw_polyline(DrawUtil.closed(poly), Color(GOLD, 0.42), 1.5, true)
	draw_rect(Rect2(panel.position + Vector2(32.0, 0.0), Vector2(panel.size.x - 64.0, 4.0)),
		Color(GOLD, 0.85))
	_text_centered(leaderboard_title, panel.position.x + panel.size.x * 0.5,
		panel.position.y + 62.0, 38, INK)
	var subtitle := leaderboard_subtitle
	if has_categories and _leaderboard_category_index < _leaderboard_categories.size():
		var category: Dictionary = _leaderboard_categories[_leaderboard_category_index]
		subtitle = "%s · %s" % [subtitle, String(category.get("metric", ""))]
	_text_centered(subtitle, panel.position.x + panel.size.x * 0.5,
		panel.position.y + 98.0, 21, MUTED)
	var content_y := panel.position.y + (138.0 if not mobile else 156.0)
	_leaderboard_category_rects = []
	if has_categories:
		var count := _leaderboard_categories.size()
		var tab_gap := 6.0
		if mobile:
			var cols := 4
			var row_gap := 8.0
			var tab_w := (panel.size.x - 96.0 - 8.0 * float(cols - 1)) / float(cols)
			for i in count:
				var row := i / cols
				var col := i % cols
				var tab := Rect2(panel.position.x + 48.0 + float(col) * (tab_w + 8.0),
					panel.position.y + 124.0 + float(row) * 64.0, tab_w, 56.0)
				_leaderboard_category_rects.append(tab)
				var selected := i == _leaderboard_category_index
				var hovered := tab.has_point(get_global_mouse_position())
				var tab_poly := DrawUtil.rounded_rect(tab, 10.0, 6)
				draw_colored_polygon(tab_poly, Color(GOLD, 0.20 if selected else
					(0.10 if hovered else 0.035)))
				draw_polyline(DrawUtil.closed(tab_poly),
					Color(GOLD, 0.60 if selected else 0.16), 1.2, true)
				var name := String((_leaderboard_categories[i] as Dictionary).get("title", "?"))
				_text_centered(name, tab.get_center().x, tab.position.y + 35.0, 15,
					Color(INK, 0.92 if selected else 0.55))
			content_y = panel.position.y + 124.0 + float(mobile_tab_rows) * 64.0 + 20.0
		else:
			var tab_w := (panel.size.x - 96.0 - tab_gap * float(count - 1)) / float(maxi(count, 1))
			var tab_start := panel.position.x + 48.0
			for i in count:
				var tab := Rect2(tab_start + float(i) * (tab_w + tab_gap),
					panel.position.y + 124.0, tab_w, 40.0)
				_leaderboard_category_rects.append(tab)
				var selected := i == _leaderboard_category_index
				var hovered := tab.has_point(get_global_mouse_position())
				var tab_poly := DrawUtil.rounded_rect(tab, 10.0, 6)
				draw_colored_polygon(tab_poly, Color(GOLD, 0.20 if selected else
					(0.10 if hovered else 0.035)))
				draw_polyline(DrawUtil.closed(tab_poly),
					Color(GOLD, 0.60 if selected else 0.16), 1.2, true)
				var name := String((_leaderboard_categories[i] as Dictionary).get("title", "?"))
				_text_centered(name, tab.get_center().x, tab.position.y + 27.0, 15,
					Color(INK, 0.92 if selected else 0.55))
			content_y = panel.position.y + 188.0
	var y := content_y
	for line in leaderboard_lines:
		_text(line, Vector2(panel.position.x + 70.0, y), 23, INK)
		y += 46.0 if mobile else 38.0
		if y > panel.end.y - 110.0:
			break
	_leaderboard_back_rect = Rect2(Vector2(panel.position.x + panel.size.x * 0.5 - 160.0,
		panel.end.y - 96.0), Vector2(320.0, 80.0))
	_draw_touch_button(_leaderboard_back_rect, Loc.t("返回", "Back"),
		_leaderboard_back_rect.has_point(get_global_mouse_position()))


func _draw_map_hall_preview(entry: Dictionary, rect: Rect2) -> void:
	var border := DrawUtil.rounded_rect(rect, 8.0, 6)
	draw_colored_polygon(border, Color("#F3EFE6"))
	var key := String(entry.get("id", ""))
	if not _hall_terrain.has(key) or _hall_terrain[key][0] != rect:
		var city := CustomMapStore.to_city_map(entry)
		var settings := LevelData.new()
		city.configure(settings)
		var layer := preload("res://view/terrain_ink.gd").new()
		var scale := minf(rect.size.x / settings.world_size.x, rect.size.y / settings.world_size.y)
		var origin := rect.get_center() - settings.world_size * scale * 0.5
		layer.build(settings, border, origin, Vector2.ONE * scale)
		_hall_terrain[key] = [rect, layer]
	_hall_terrain[key][1].draw(self)
	draw_polyline(DrawUtil.closed(border), Color(0.55, 0.52, 0.47, 0.7), 1.5, true)


func _draw_map_hall(vp: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.06, 0.07, 0.08, 0.80))
	_draw_vignette(vp, 1.1)
	var mobile := _mobile_ui
	var panel_size := Vector2(minf(1760.0, vp.x - 120.0),
		(300.0 + float(map_hall_entries.size()) * 124.0) if mobile
		else (260.0 + float(map_hall_entries.size()) * 96.0))
	panel_size.y = minf(panel_size.y, vp.y - 100.0)
	var panel := Rect2((vp - panel_size) * 0.5, panel_size)
	_draw_soft_shadow(panel, 22.0, 0.40, Vector2(0.0, 16.0))
	var poly := DrawUtil.rounded_rect(panel, 22.0, 10)
	draw_colored_polygon(poly, Color(0.99, 0.97, 0.92, 0.99))
	draw_polyline(DrawUtil.closed(poly), Color(GOLD, 0.42), 1.5, true)
	draw_rect(Rect2(panel.position + Vector2(32.0, 0.0), Vector2(panel.size.x - 64.0, 4.0)),
		Color(GOLD, 0.85))
	_text_centered(Loc.t("地图大厅", "Map Hall"), panel.position.x + panel.size.x * 0.5,
		panel.position.y + 64.0, 40, INK)
	_text_centered(Loc.t("点选一张地图，即可加入城市列表",
		"Choose a map to add it to your city list"),
		panel.position.x + panel.size.x * 0.5, panel.position.y + 104.0, 21, MUTED)
	_map_hall_row_rects = []
	var y := panel.position.y + (160.0 if mobile else 140.0)
	var row_w := panel.size.x - 120.0
	var mouse := get_global_mouse_position()
	for i in map_hall_entries.size():
		var entry: Dictionary = map_hall_entries[i]
		var row := Rect2(panel.position.x + 60.0, y, row_w, 112.0 if mobile else 84.0)
		_map_hall_row_rects.append(row)
		var hovered := row.has_point(mouse)
		var row_poly := DrawUtil.rounded_rect(row, 12.0, 6)
		draw_colored_polygon(row_poly, Color(INK, 0.06 if hovered else 0.03))
		draw_polyline(DrawUtil.closed(row_poly), Color(0.72, 0.69, 0.62), 1.2, true)
		var preview := Rect2(row.position + Vector2(12.0, 10.0 if mobile else 8.0),
			Vector2(180.0, 92.0) if mobile else Vector2(150.0, 68.0))
		_draw_map_hall_preview(entry, preview)
		_text(Loc.t(String(entry.get("name_zh", "未命名")), String(entry.get("name_en", entry.get("name_zh", "Untitled")))),
			row.position + Vector2(200.0 if mobile else 180.0, 48.0 if mobile else 36.0),
			28, INK)
		var source := Loc.t("本机地图", "Local map")
		if Cloud.is_remote():
			source = Loc.t("作者 %s · 下载 %d", "by %s · %d downloads") % [
				String(entry.get("author", "?")), int(entry.get("downloads", 0))]
		elif String(entry.get("id", "")) in ["hall_1", "hall_2", "hall_3"]:
			source = Loc.t("内置示例", "Built-in example")
		_text(source, row.position + Vector2(200.0 if mobile else 180.0, 94.0 if mobile else 66.0), 20, MUTED)
		_text_centered(Loc.t("导入", "Import"), row.end.x - 100.0,
			row.position.y + (68.0 if mobile else 50.0), 26, Color(INK, 0.8))
		y += 124.0 if mobile else 96.0
		if y > panel.end.y - 110.0:
			break
	_map_hall_back_rect = Rect2(Vector2(panel.position.x + panel.size.x * 0.5 - 160.0,
		panel.end.y - 96.0), Vector2(320.0, 80.0))
	_draw_touch_button(_map_hall_back_rect, Loc.t("返回", "Back"),
		_map_hall_back_rect.has_point(get_global_mouse_position()))


func _draw_touch_button(rect: Rect2, label: String, hovered: bool) -> void:
	if rect.size.x <= 0.0:
		return
	_draw_soft_shadow(rect, 15.0, 0.22 if hovered else 0.12, Vector2(0.0, 7.0))
	var poly := DrawUtil.rounded_rect(rect, 16.0, 10)
	draw_colored_polygon(poly, Color("#FFFFFF") if hovered else Color("#FBF8F1", 0.96))
	# 顶部一条极浅高光，底部一条强调色细线
	draw_line(rect.position + Vector2(18.0, 2.0), Vector2(rect.end.x - 18.0, rect.position.y + 2.0),
		Color(1.0, 1.0, 1.0, 0.72), 1.5, true)
	draw_line(rect.position + Vector2(24.0, rect.size.y - 3.0),
		Vector2(rect.end.x - 24.0, rect.position.y + rect.size.y - 3.0),
		Color(ACCENT, 0.50 if hovered else 0.26), 2.0, true)
	draw_polyline(DrawUtil.closed(poly), Color(INK, 0.34 if hovered else 0.20), 1.4, true)
	_text_centered(label, rect.get_center().x,
		rect.position.y + rect.size.y * 0.5 + 10.0, 30, INK)


# ---------------------------------------------------------------------------
# 小工具
# ---------------------------------------------------------------------------

func _draw_vignette(vp: Vector2, strength: float = 1.0) -> void:
	for i in 9:
		var depth := float(i) * 16.0
		var band := 16.0
		var alpha := 0.028 * strength * (1.0 - float(i) / 12.0)
		draw_rect(Rect2(Vector2(0.0, depth), Vector2(vp.x, band)), Color(DEEP, alpha))
		draw_rect(Rect2(Vector2(0.0, vp.y - depth - band), Vector2(vp.x, band)), Color(DEEP, alpha))
		draw_rect(Rect2(Vector2(depth, 0.0), Vector2(band, vp.y)), Color(DEEP, alpha))
		draw_rect(Rect2(Vector2(vp.x - depth - band, 0.0), Vector2(band, vp.y)), Color(DEEP, alpha))


## 卡片背后的柔和投影（CanvasItem 没有 blur，用几层 alpha 叠出层次）。
func _draw_soft_shadow(rect: Rect2, radius: float, strength: float = 0.18,
		offset: Vector2 = Vector2(0.0, 9.0)) -> void:
	var base := Rect2(rect.position + offset, rect.size)
	for i in 3:
		var grow := 5.0 + float(i) * 5.0
		var alpha := strength * (0.42 - float(i) * 0.10)
		var poly := DrawUtil.rounded_rect(base.grow(grow), radius + grow, 8)
		draw_colored_polygon(poly, Color(0.04, 0.05, 0.06, alpha))


func _draw_startup_intro(vp: Vector2) -> void:
	var t := clampf(startup_intro_time / STARTUP_INTRO_DURATION, 0.0, 1.0)
	var alpha := 1.0 - smoothstep(0.84, 1.0, t)
	var cx := vp.x * 0.5
	var cy := vp.y * 0.5
	draw_rect(Rect2(Vector2.ZERO, vp), Color("#0B2D3A", alpha))
	# 中心暖光与低对比度网格
	for i in 4:
		draw_circle(Vector2(cx, cy - 40.0), 240.0 + float(i) * 120.0,
			Color(ACCENT, (0.026 - float(i) * 0.005) * alpha), true, -1.0, true)
	for i in 7:
		var gy := fmod(float(i) * 190.0 + t * 8.0, vp.y + 120.0) - 60.0
		draw_line(Vector2(0.0, gy), Vector2(vp.x, gy), Color(1.0, 1.0, 1.0, 0.028 * alpha), 1.0, true)

	var reveal := smoothstep(0.06, 0.64, t)
	var route := PackedVector2Array([
		Vector2(vp.x * 0.05, vp.y * 0.75),
		Vector2(vp.x * 0.23, vp.y * 0.75),
		Vector2(vp.x * 0.34, vp.y * 0.63),
		Vector2(vp.x * 0.58, vp.y * 0.63),
		Vector2(vp.x * 0.69, vp.y * 0.75),
		Vector2(vp.x * 0.95, vp.y * 0.75),
	])
	var colors := [Color("#FF6032"), Color("#27D2B2"), GOLD, Color("#FF6032"), Color("#27D2B2")]
	var total := 0.0
	for i in range(route.size() - 1):
		total += route[i].distance_to(route[i + 1])
	var remaining := total * reveal
	var cumulative := 0.0
	for i in range(route.size() - 1):
		var a := route[i]
		var b := route[i + 1]
		var seg_len := a.distance_to(b)
		var color: Color = colors[i % colors.size()]
		if remaining > 0.01 and seg_len > 0.01:
			var take := minf(seg_len, remaining)
			var partial := a.lerp(b, take / seg_len)
			draw_line(a, partial, Color(color, 0.13 * alpha), 30.0, true)
			draw_line(a, partial, Color(color, 0.92 * alpha), 8.0, true)
			draw_line(a, partial, Color(1.0, 1.0, 1.0, 0.38 * alpha), 2.0, true)
		cumulative += seg_len
		if reveal * total >= cumulative - 1.0:
			draw_circle(b, 10.0, Color(PAPER, alpha), true, -1.0, true)
			draw_arc(b, 10.0, 0.0, TAU, 32, Color(color, alpha), 3.5, true)
		remaining -= seg_len
	# 起点站也画出来
	if reveal > 0.01:
		draw_circle(route[0], 10.0, Color(PAPER, alpha), true, -1.0, true)
		draw_arc(route[0], 10.0, 0.0, TAU, 32, Color(ACCENT, alpha), 3.5, true)

	# 车头沿线行驶
	if reveal > 0.02:
		var target_len := total * reveal
		var walked := 0.0
		for i in range(route.size() - 1):
			var a := route[i]
			var b := route[i + 1]
			var seg_len := a.distance_to(b)
			if walked + seg_len >= target_len:
				var local := 0.0 if seg_len <= 0.01 else (target_len - walked) / seg_len
				var head := a.lerp(b, clampf(local, 0.0, 1.0))
				var angle := (b - a).angle()
				draw_circle(head, 20.0, Color(ACCENT, 0.09 * alpha), true, -1.0, true)
				draw_set_transform(head, angle)
				_draw_capsule(Vector2.ZERO, Color(PAPER, alpha), 62.0, 30.0)
				_draw_capsule(Vector2.ZERO, Color(ACCENT, alpha), 54.0, 23.0)
				draw_line(Vector2(-15.0, 0.0), Vector2(15.0, 0.0),
					Color(1.0, 1.0, 1.0, 0.55 * alpha), 2.0, true)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				break
			walked += seg_len

	var title_ease := smoothstep(0.16, 0.48, t)
	var title_y := cy - 243.0 + (1.0 - title_ease) * 32.0
	draw_texture_rect(TITLE, Rect2(cx - 184, title_y, 368, 234), false, Color(1, 1, 1, title_ease * alpha))
	var sub_alpha := smoothstep(0.42, 0.62, t) * alpha
	_text_centered(Loc.t("穿山越江，送每个人回家", "Across the river, all the way home"), cx, cy + 59.0, 27,
		Color(0.98, 0.89, 0.71, 0.96 * sub_alpha))

	# 底部进度条与状态文案
	var bar_y := vp.y - 104.0
	var bar_w := 360.0
	draw_rect(Rect2(cx - bar_w * 0.5, bar_y, bar_w, 2.0), Color(1.0, 1.0, 1.0, 0.10 * alpha))
	draw_rect(Rect2(cx - bar_w * 0.5, bar_y, bar_w * t, 2.0), Color(GOLD, 0.85 * alpha))
	_text_centered(Loc.t("轻触或按键跳过", "Tap or press a key to skip"), cx, bar_y - 32.0, 22,
		Color(1.0, 1.0, 1.0, 0.72 * alpha))


func _draw_capsule(center: Vector2, color: Color, w: float, h: float) -> void:
	var r := h * 0.5
	var half := w * 0.5 - r
	var a := center - Vector2(half, 0.0)
	var b := center + Vector2(half, 0.0)
	draw_line(a, b, color, h, true)
	draw_circle(a, r, color, true, -1.0, true)
	draw_circle(b, r, color, true, -1.0, true)


func _draw_capsule_outline(center: Vector2, color: Color, w: float, h: float) -> void:
	var r := h * 0.5
	var half := w * 0.5 - r
	var a := center - Vector2(half, 0.0)
	var b := center + Vector2(half, 0.0)
	draw_line(a + Vector2(0.0, -r), b + Vector2(0.0, -r), color, 2.0, true)
	draw_line(a + Vector2(0.0, r), b + Vector2(0.0, r), color, 2.0, true)
	draw_arc(a, r, 0.5 * PI, 1.5 * PI, 16, color, 2.0, true)
	draw_arc(b, r, -0.5 * PI, 0.5 * PI, 16, color, 2.0, true)


func _text(s: String, pos: Vector2, size: int, color: Color,
		align: int = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var scaled := _scaled_size(size)
	draw_string(font, pos, s, align, -1.0, scaled, color)


func _text_centered(s: String, center_x: float, baseline_y: float, size: int, color: Color) -> void:
	var scaled := _scaled_size(size)
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1.0, scaled).x
	draw_string(font, Vector2(center_x - w * 0.5, baseline_y), s,
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, scaled, color)


func _text_right(s: String, right_x: float, baseline_y: float, size: int, color: Color) -> void:
	var scaled := _scaled_size(size)
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1.0, scaled).x
	draw_string(font, Vector2(right_x - w, baseline_y), s,
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, scaled, color)
