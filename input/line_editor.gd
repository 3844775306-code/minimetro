class_name LineEditor
extends Node2D
## 画线手势控制器。
##
## 交互：
##   · 按住车站拖拽 → 新建线路；经过其他站即时接线（连续画线）
##   · 拖回上一站 → 回退一段
##   · 按住线路端点的小圆手柄 → 从该端继续延伸
##   · 按住线路中间的车站拖动 → 调整站序
##   · 拖拽中在"已在本线上的非相邻站"停留 0.8s → 把该站移出线路（画线橡皮擦）
##   · 轻点线路（按下即抬起、几乎不移动）→ 翻转该段 45° 折线的弯曲方向
##   · 从一段线路中间拖到别的车站 → 把该站插入这两站之间
##   · 拖到空地设置途经点。按住 Shift 拖动可以只改抓住的直线段。
##   · 右键 / Esc 取消手势，Ctrl+Z 撤销，Ctrl+Y 或 Ctrl+Shift+Z 重做。
##   · 悬停轨道按 Delete 撤除整条线路。
##
## 本节点负责拾取、预览与线路快照。工程费、车辆和乘客的结算由 Simulation 处理。
## begin_gesture / move_gesture / end_gesture / advance 是公开 API，测试直接调用。

signal construction_committed
signal passenger_picked(person: Passenger)
signal station_picked(id: int)
signal station_snapped(station: Station)
signal toast_requested(message: String)
## 没有手势在进行时按 Esc：交给外层打开暂停/设置菜单。
signal settings_requested

enum State { IDLE, DRAFT, REORDER, SEGMENT, TRAIN, CARRIAGE, STOCK, LOOP, PASSENGER, PICK_STATION }

signal stock_drop_requested(kind: String, pos: Vector2)

const SNAP_RADIUS := 32.0
## 端点手柄做大一点，更容易抓住
const HANDLE_HIT_RADIUS := 30.0
const HANDLE_DISTANCE := 34.0
## 站台移出线路后，1 秒内不能再接回同一条线
const RECONNECT_COOLDOWN := 1.0
const REORDER_SNAP := 52.0
const REORDER_DEADZONE := 9.0
const SWAP_COOLDOWN := 0.15
const UNDO_LIMIT := 40
const LINE_HIT_RADIUS := 13.0
const TAP_MAX_MOVE := 7.0
## 画线时在已在本线上的站点停留多久触发"移出线路"。
const DWELL_REMOVE_TIME := 0.8

var network: MetroNetwork = null
var level: LevelData = null
var station_layer: StationLayer = null
## 撤销站台（停留移出）的悬停时间，设置里可调，默认 0.8 秒。
var dwell_remove_time := DWELL_REMOVE_TIME
## 主场景注入：拖车换线时由模拟层负责"先下客再移动"的收尾流程
var simulation: Simulation = null

var state: int = State.IDLE
var cursor := Vector2.ZERO
var hover_station: Station = null
var focus_id := -1:
	set(value):
		if focus_id != value:
			focus_id = value
			_request_redraw()
var touch_mode := false
var touch_unit := 1.0
var touch_bends := false
var show_counts := false
var compact_riders := false
var inspected_id := -1
var _passenger: Passenger
const Signage := preload("res://ui/rail_style.gd")
var works_hint := ""
var works_quote := {}
var preview_segments: Array[PackedVector2Array] = []
var preview_color := Color.WHITE
var _last_detour := false
var works_blocked := false
var _preview_key := []
var _preview_plan: TerrainSurvey
var _last_notice: TerrainSurvey
const Planner := preload("res://model/route_planner.gd")
var planner: Planner
var comparison: Array[Dictionary] = []
var _idle_pointer := 0.0
var _initial_strategy := -1

var _dragging := false
var _press_pos := Vector2.ZERO
var _gesture_dirty := false

var _draft_line: MetroLine = null
var _draft_is_new := false
var _draft_at_start := false
var _draft_base_len := 0

var _reorder_line: MetroLine = null
var _reorder_station: Station = null
var _swap_cooldown := 0.0

var _segment_line: MetroLine = null
var _segment_index := -1
var _segment_dragging := false
## 本次拖线段手势已经通过"停留"移出过站台：抬手时不要再触发插入/翻折
var _segment_removed := false

## 拖动列车 / 车厢换线
var _fleet_line: MetroLine = null
var _fleet_train: Train = null
var _fleet_dragging := false
var _fleet_target_line: MetroLine = null
var _fleet_target_train: Train = null

## 从 HUD 库存图标拖资源到地图
var _stock_kind := ""
var _stock_hover_line: MetroLine = null
var _stock_hover_station: Station = null
var _stock_hover_train: Train = null

## 环线合并手柄：只有长按才会拆环，普通点击/拖动不改变线路
var _loop_hold_line: MetroLine = null
var _loop_hold_time := 0.0
var _loop_hold_broken := false

var _hover_dwell := 0.0
var _fresh_stop: Station
var _dwell_station: Station = null
## 拖回对侧端点时进入"可闭合环线"状态：松手成环
var _loop_candidate := false
## 站台被移出线路后的再接冷却（key = "线路id:站台id"，值 = 剩余秒数）
var _removal_cooldowns := {}

var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var _via_key := []
var _keep_bends := false
var _via: TerrainSurvey
var _base_plan: TerrainSurvey


func setup(net: MetroNetwork, lvl: LevelData, view: StationLayer = null) -> void:
	network = net
	planner = Planner.new(net)
	level = lvl
	station_layer = view


## 缩小时补偿手指大小。吸附范围有上限，放大后可精确选取相邻车站和手柄。
func station_radius(mouse_radius := SNAP_RADIUS) -> float:
	return clampf(22.0 * touch_unit, 36.0, 60.0) if touch_mode else mouse_radius


func _unhandled_input(event: InputEvent) -> void:
	if network == null:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			cursor = get_canvas_transform().affine_inverse() * event.position
			if event.pressed:
				begin_gesture(cursor, event.shift_pressed or touch_bends, true, station_picked.has_connections())
			else:
				end_gesture(cursor)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			cancel_gesture()
	elif event is InputEventMouseMotion:
		cursor = get_canvas_transform().affine_inverse() * event.position
		if _dragging:
			move_gesture(cursor)
		else:
			_refresh_hover(cursor)
			_request_redraw()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.ctrl_pressed and (event.keycode == KEY_Y or (event.keycode == KEY_Z and event.shift_pressed)):
			redo()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_DELETE and not is_busy():
			var hit := _line_hit(cursor)
			if not hit.is_empty():
				delete_line(hit.line)
				get_viewport().set_input_as_handled()
		elif event.ctrl_pressed and event.keycode == KEY_Z:
			undo()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE:
			if state != State.IDLE or _dragging:
				cancel_gesture()
				get_viewport().set_input_as_handled()
			else:
				settings_requested.emit()
				get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	advance(delta)


## 独立于渲染推进手势计时（停留删除、重排冷却）。测试直接调用。
func advance(delta: float) -> void:
	if _swap_cooldown > 0.0:
		_swap_cooldown = maxf(0.0, _swap_cooldown - delta)
	for key in _removal_cooldowns.keys():
		var remaining := float(_removal_cooldowns[key]) - delta
		if remaining <= 0.0:
			_removal_cooldowns.erase(key)
		else:
			_removal_cooldowns[key] = remaining
	_idle_pointer += delta
	_update_dwell(delta)
	if state == State.LOOP and _loop_hold_line != null and not _loop_hold_broken:
		_loop_hold_time += delta
		if _loop_hold_time >= dwell_remove_time:
			_break_loop_hold()
	_request_redraw()


## 站台刚被移出：1 秒内不允许再接到同一条线上。
func _mark_removed(line: MetroLine, station: Station) -> void:
	if line == null or station == null:
		return
	_removal_cooldowns["%d:%d" % [line.id, station.id]] = RECONNECT_COOLDOWN


func _cooling(line: MetroLine, station: Station) -> bool:
	if line == null or station == null:
		return false
	return float(_removal_cooldowns.get("%d:%d" % [line.id, station.id], 0.0)) > 0.0


# ---------------------------------------------------------------------------
# 公开手势 API（测试直接调用）
# ---------------------------------------------------------------------------

func begin_gesture(pos: Vector2, keep_bends := false, inspect := true, defer_line := false) -> bool:
	_keep_bends = keep_bends
	if network == null:
		return false
	_initial_strategy = network.strategy
	_dragging = true
	_press_pos = pos
	cursor = pos
	_gesture_dirty = false
	_segment_line = null
	_segment_index = -1
	_segment_dragging = false
	_segment_removed = false
	_loop_candidate = false
	_fleet_line = null
	_fleet_train = null
	_fleet_dragging = false
	_fleet_target_line = null
	_fleet_target_train = null
	_refresh_hover(pos)

	if inspect and simulation != null and simulation.is_development():
		_passenger = PassengerLayer.pick(network, pos, touch_mode, show_counts, compact_riders, inspected_id)
		if _passenger != null:
			state = State.PASSENGER
			return true

	# 遮罩下的列车不能抢走轨道手势。选取时只看聚焦线，跨线调车仍允许落到别处。
	if not network.is_mountain(pos) or network.is_point_in_water(pos):
		var carriage_hit := _carriage_at(pos)
		if not carriage_hit.is_empty():
			_begin_fleet_drag(carriage_hit, true)
			return true
		var train_hit := _train_at(pos, true)
		if not train_hit.is_empty():
			_begin_fleet_drag(train_hit, false)
			return true

	var handle_line := _handle_at(pos)
	if handle_line != null:
		if handle_line.is_loop:
			_begin_loop_hold(handle_line)
			return true
		_begin_extend(handle_line)
		return true

	var st := network.station_at(pos, station_radius())
	if st != null:
		if defer_line and simulation != null and simulation.mission == null:
			# 单击读站信息不应创建一站草稿，更不能消耗下一个可用线号。
			state = State.PICK_STATION
			return true
		var middle_line := _middle_line_of(st)
		if middle_line != null:
			_begin_reorder(middle_line, st)
			return true
		return _begin_new_line(st)

	var hit := _line_hit(pos)
	if not hit.is_empty():
		_segment_line = hit["line"]
		_segment_index = int(hit["segment"])
		_base_plan = network.line_survey(_segment_line)
		_segment_dragging = false
		state = State.SEGMENT
		return true

	var zone := network.restricted_at(pos)
	if zone >= 0:
		toast_requested.emit(Loc.t("%s禁建，请绕行", "%s · no building, reroute") % level.restriction_text(zone))
	elif network.is_mountain(pos):
		toast_requested.emit(Loc.t("山地不设站，穿越需要隧道", "No mountain stops. Cross with a tunnel."))
	_dragging = false
	state = State.IDLE
	_request_redraw()
	return false


func move_gesture(pos: Vector2) -> void:
	if not _dragging:
		return
	if state in [State.PASSENGER, State.PICK_STATION]:
		if pos.distance_to(_press_pos) < (14.0 if touch_mode else TAP_MAX_MOVE):
			return
		# 只有轻点打开行程。拖过阈值时按原按下位置重新交给调车或画线。
		_passenger = null
		state = State.IDLE
		if not begin_gesture(_press_pos, _keep_bends, false):
			return
	_idle_pointer = 0.0
	cursor = pos
	_refresh_hover(pos)
	_update_loop_candidate()
	match state:
		State.DRAFT:
			_draft_update()
		State.REORDER:
			_reorder_update()
		State.LOOP:
			if not _loop_hold_broken and cursor.distance_to(_press_pos) >= REORDER_DEADZONE:
				_reorder_line = _loop_hold_line
				_reorder_station = network.station_at(_press_pos, station_radius())
				state = State.REORDER
				_reorder_update()
		State.SEGMENT:
			if cursor.distance_to(_press_pos) >= (15.0 if touch_mode else TAP_MAX_MOVE):
				_segment_dragging = true
		State.TRAIN:
			if cursor.distance_to(_press_pos) >= 8.0:
				_fleet_dragging = true
			_fleet_target_line = _target_line(pos, null)
		State.CARRIAGE:
			if cursor.distance_to(_press_pos) >= 8.0:
				_fleet_dragging = true
			_fleet_target_train = _target_train(pos, _fleet_train)
		State.STOCK:
			_stock_update_hover(pos)
	_request_redraw()


func end_gesture(pos: Vector2) -> void:
	_dragging = false
	cursor = pos
	if state == State.PASSENGER:
		var picked := _passenger
		_reset_gesture()
		_request_redraw()
		if picked != null:
			passenger_picked.emit(picked)
		return
	# 手指点站使用松手判定。先还原单站草稿，再交给界面按稳定编号找回车站。
	var tapped: Station
	if state in [State.DRAFT, State.REORDER, State.LOOP, State.TRAIN, State.CARRIAGE, State.PICK_STATION] \
			and not _gesture_dirty and not _fleet_dragging \
			and _press_pos.distance_to(pos) < (15.0 if touch_mode else TAP_MAX_MOVE):
		tapped = network.station_at(_press_pos, station_radius())
	match state:
		State.DRAFT:
			if _loop_candidate and _draft_line != null and _draft_line.stops.size() >= 3:
				_close_loop()
			# 仅尝试闭环却被地形或预算拒绝时，不消耗一次撤销。
			if _draft_line == null or _draft_line.stops.size() < 2:
				_restore_pending_undo()
			elif not _gesture_dirty:
				_drop_pending_undo()
		State.REORDER:
			if not _gesture_dirty:
				_drop_pending_undo()
		State.SEGMENT:
			if _segment_removed:
				pass
			elif not _segment_dragging:
				_apply_segment_tap()
			elif hover_station != null:
				_apply_segment_insert()
			else:
				_apply_waypoint()
		State.TRAIN:
			if _fleet_dragging and _fleet_train != null and _fleet_target_line != null:
				_move_train(_fleet_train, _fleet_line, _fleet_target_line)
		State.CARRIAGE:
			if _fleet_dragging and _fleet_train != null:
				_move_carriage(_fleet_train, _fleet_target_train)
		State.STOCK:
			stock_drop_requested.emit(_stock_kind, pos)
		State.LOOP:
			if not _loop_hold_broken:
				_drop_pending_undo()
	_reset_gesture(tapped != null)
	_request_redraw()
	if tapped != null:
		station_picked.emit(tapped.id)


func cancel_gesture() -> void:
	if state in [State.DRAFT, State.SEGMENT]:
		network.strategy = _initial_strategy
	# 长按删除区间端点也属于当前手势。
	if state == State.SEGMENT and _segment_removed:
		_restore_pending_undo()
	# 资源和车辆拖动在松手时才提交，没有压入线路快照。
	if state in [State.SEGMENT, State.STOCK, State.TRAIN, State.CARRIAGE, State.PASSENGER, State.PICK_STATION]:
		_dragging = false
		_reset_gesture()
		_request_redraw()
		return
	if state == State.LOOP:
		if _loop_hold_broken:
			_restore_pending_undo()
		else:
			_drop_pending_undo()
		_dragging = false
		_reset_gesture()
		_request_redraw()
		return
	if state == State.IDLE:
		return
	_restore_pending_undo()
	_dragging = false
	_reset_gesture()
	_request_redraw()


func undo() -> void:
	if is_busy():
		cancel_gesture()
		return
	_restore_history(_undo, _redo)


func redo() -> void:
	if not is_busy():
		_restore_history(_redo, _undo)


func _restore_history(source: Array[Dictionary], target: Array[Dictionary]) -> void:
	if source.is_empty():
		return
	if network.reserve != Vector2i.ZERO:
		var room := network.planning_budget() + network.used_works()
		for entry in source.back().lines:
			var stops: Array[Station] = []
			for id in entry.stops:
				stops.append(network.station_by_id(id))
			room -= network.route_survey(stops, entry.loop, entry.flips, entry.detours).cost()
		if room.x < 0 or room.y < 0:
			toast_requested.emit(Loc.t("请先在蓝图里释放预留工程", "Release reserved crossings in Plans first"))
			return
	if simulation != null:
		var restriction := _history_restriction(source.back())
		if not restriction.is_empty():
			toast_requested.emit(restriction)
			return
		var due := int(source.back().capital) - simulation.construction_total()
		if due > simulation.coins:
			toast_requested.emit(Loc.t("恢复线路还差 %d 金币", "Need %d more coins to restore track") % (due - simulation.coins))
			return
	target.append(_snapshot())
	_apply_snapshot(source.pop_back())
	construction_committed.emit()
	_request_redraw()


## 撤销与重做同样需要遵守当前的老城高峰保护。取消尚未完成的手势始终可用。
func _history_restriction(snapshot: Dictionary) -> String:
	if level.city_id != "london" or simulation.peak_direction() == 0:
		return ""
	for line in network.lines:
		var plan: TerrainSurvey
		for entry in snapshot.lines:
			if entry.id != line.id:
				continue
			var stops: Array[Station] = []
			for id in entry.stops:
				stops.append(network.station_by_id(id))
			plan = network.route_survey(stops, entry.loop, entry.flips, entry.detours)
			break
		var reason := simulation.city.alteration_limit(line, plan, simulation.peak_direction())
		if not reason.is_empty():
			return reason
	return ""


func delete_line(line: MetroLine) -> bool:
	if is_busy() or line == null or not network.lines.has(line):
		return false
	if simulation != null:
		var reason := simulation.city.alteration_limit(line, null, simulation.peak_direction())
		if not reason.is_empty():
			toast_requested.emit(reason)
			return false
	_push_undo()
	if simulation != null:
		simulation.cancel_line(line)
	else:
		network.remove_line(line)
	_commit_undo()
	_hover_after_change()
	toast_requested.emit(Loc.t("整条线路已删除 · Ctrl+Z 恢复轨道", "Route removed · Ctrl+Z restores track"))
	_request_redraw()
	return true


# ---------------------------------------------------------------------------
# 新建 / 延长 / 回退
# ---------------------------------------------------------------------------

func _begin_new_line(st: Station) -> bool:
	if network.available_lines() <= 0:
		toast_requested.emit(Loc.t("没有可用的线路了", "No spare lines"))
		_dragging = false
		state = State.IDLE
		return false
	_push_undo()
	var line := network.create_line()
	_draft_line = line
	_draft_is_new = true
	_draft_at_start = false
	_draft_base_len = 0
	line.add_stop(st)
	network.touch()
	state = State.DRAFT
	_base_plan = TerrainSurvey.new(level, line.geometry.clone())
	_request_redraw()
	return true


func _begin_extend(line: MetroLine) -> void:
	_push_undo()
	_draft_line = line
	_draft_is_new = false
	_draft_at_start = _handle_at_start
	_draft_base_len = line.stops.size()
	_base_plan = TerrainSurvey.new(level, line.geometry.clone())
	state = State.DRAFT


## 环线只有一个合并手柄：按下后只开始计时，0.8 秒后才拆环。
func _begin_loop_hold(line: MetroLine) -> void:
	_push_undo()
	_loop_hold_line = line
	_loop_hold_time = 0.0
	_loop_hold_broken = false
	state = State.LOOP


func _break_loop_hold() -> void:
	if _loop_hold_line == null or _loop_hold_broken:
		return
	var line := _loop_hold_line
	var plan := network.route_survey(line.stops, false, line.bend_flips, line.detours)
	if not _accept(line, plan):
		_drop_pending_undo()
		_reset_gesture()
		return
	_apply_plan(line, plan)
	_loop_hold_broken = true
	_gesture_dirty = true
	_loop_hold_line.is_loop = false
	_loop_hold_line.loop_seam_station_id = -1
	_loop_hold_line.rebuild()
	network.touch()
	_notify_edited(_loop_hold_line)
	toast_requested.emit(Loc.t("环线已拆开", "Loop opened"))
	_request_redraw()


func _begin_reorder(line: MetroLine, st: Station) -> void:
	_push_undo()
	_reorder_line = line
	_reorder_station = st
	state = State.REORDER


func _draft_update() -> void:
	if _draft_line == null or hover_station == null:
		return
	if _loop_candidate:
		return
	var tip_index := _draft_tip_index()
	if hover_station == _draft_line.stops[tip_index]:
		return
	if _draft_line.has_station(hover_station):
		# 已在本线上的站：交给"停留 0.8s 移出"逻辑处理
		return
	_extend_with(hover_station)


func _draft_tip_index() -> int:
	return 0 if _draft_at_start else _draft_line.stops.size() - 1


func _reason(line: MetroLine, plan: TerrainSurvey) -> String:
	var reason := plan.obstruction(level, network.planning_budget(line))
	if not reason.is_empty() and plan.allowed(network.available_works(line)):
		return Loc.t("可用桥隧不足，请在蓝图里减少预留", "Crossings reserved. Release some in Plans.")
	if reason.is_empty() and simulation != null:
		reason = simulation.city.alteration_limit(line, plan, simulation.peak_direction())
		var due := simulation.construction_delta(line, plan)
		if reason.is_empty() and due > simulation.coins:
			return Loc.t("无法建造 · 施工需 %d 金币，还差 %d", "Cannot build · cost %d, short by %d") % [due, due - simulation.coins]
	return reason


func _apply_plan(line: MetroLine, plan: TerrainSurvey) -> void:
	if simulation == null:
		line.set_routing(plan)
		return
	simulation.build_track(line, plan)
	if is_busy() and not _undo.is_empty():
		simulation.reserved_refund = maxi(0, int(_undo.back().capital) - simulation.construction_total())


func _accept(line: MetroLine, plan: TerrainSurvey) -> bool:
	var reason := _reason(line, plan)
	# 指针在同一座站上抖动时只提示一次。
	if reason.is_empty():
		_last_detour = plan.rerouted
	if plan != _last_notice:
		if not reason.is_empty():
			toast_requested.emit(reason)
		elif plan.rerouted:
			toast_requested.emit(Loc.t("已自动绕行", "Track rerouted"))
		_last_notice = plan
	return reason.is_empty()


func _plan(line: MetroLine, stops: Array[Station], loop: bool, changed: Array) -> TerrainSurvey:
	var budget := network.planning_budget(line)
	var smart := network.strategy >= 0 and not changed.is_empty()
	var snapped := true
	for st in stops:
		if st.id < 0:
			snapped = false
	# 连续画线时，只释放本次手势内新增的区间。未经过车站的临时光标稍停再比选。
	var whole := _draft_segments(stops, loop) if line == _draft_line and smart else changed
	var compare := smart and (snapped or _idle_pointer >= 0.12)
	var key := [line, line.version, loop, whole, budget, compare, network.strategy]
	for stop in stops:
		key.append(stop.id)
		key.append(stop.pos)
	if _preview_key != key:
		_preview_key = key
		_preview_plan = null
		comparison.clear()
		if compare:
			var candidates := planner.compare(stops, loop, line.bend_flips, line.detours, budget, whole)
			if not candidates.is_empty():
				_preview_plan = candidates[network.strategy]
				_show_choices(line, candidates)
		if _preview_plan == null:
			_preview_plan = network.plan_route(stops, loop, line.bend_flips, budget, changed, line.detours)
			# 默认手势也可回溯本次新增路段，让前段绕路腾出最后一座桥。
			if not smart and snapped and line == _draft_line and not _preview_plan.allowed(budget):
				var all := _draft_segments(stops, loop)
				if all.size() > changed.size():
					var options := planner.compare(stops, loop, line.bend_flips, line.detours, budget, all)
					if not options.is_empty():
						_preview_plan = options[Planner.SHORTEST]
	return _preview_plan


func _draft_segments(stops: Array[Station], loop: bool) -> Array:
	var locked := {}
	if not _draft_is_new and not _undo.is_empty():
		for item in _undo.back().lines:
			if item.id == _draft_line.id:
				for i in range(1, item.stops.size()):
					locked[LineGeometry.segment_key(item.stops[i - 1], item.stops[i])] = true
	var changes := []
	for i in range(stops.size() if loop else stops.size() - 1):
		if not locked.has(LineGeometry.segment_key(stops[i].id, stops[(i+1) % stops.size()].id)):
			changes.append(i)
	return changes


func _show_choices(line: MetroLine, candidates: Array[TerrainSurvey]) -> void:
	comparison.clear()
	for plan in candidates:
		var cost := plan.cost()
		var seconds := Routing.journey_seconds(Routing.leg_seconds(plan.path, level, plan))
		var row := {"length": plan.path.total_length / 100.0, "seconds": seconds, "cost": cost}
		if simulation != null and simulation.is_development():
			var delta := simulation.construction_delta(line, plan)
			if state == State.DRAFT and not _undo.is_empty():
				delta += simulation.construction_total() - int(_undo.back().capital)
			row.coins = -delta
		comparison.append(row)


func cycle_strategy(direction := 1) -> void:
	if state not in [State.DRAFT, State.SEGMENT]:
		return
	network.strategy = posmod(network.strategy + direction, 3) if network.strategy >= 0 else 0
	_idle_pointer = 1.0
	_preview_key = []
	comparison.clear()
	# 途经车站会立即接线，切换时还要重新报价并替换已落下的本次草稿。
	if state == State.DRAFT and _draft_line != null:
		var stops := _draft_line.stops
		var changed := _draft_segments(stops, false)
		if not changed.is_empty() and not _loop_candidate:
			var plan := _plan(_draft_line, stops, false, changed)
			if plan.path.points != _draft_line.geometry.points and _accept(_draft_line, plan):
				_refresh_edit_legacy()
				_apply_plan(_draft_line, plan)
				_draft_line.rebuild()
				network.touch()
				_notify_edited(_draft_line)
				_gesture_dirty = true
		_draft_update()
	_request_redraw()


## 交换站序、移站、环线接缝都可能改变站对。保留其余区间原来的绕行。
func _changed_segments(line: MetroLine, stops: Array[Station], loop: bool) -> Array:
	var previous := {}
	for i in line.segment_count():
		previous[LineGeometry.segment_key(line.stops[i].id, line.segment_end(i).id)] = true
	var changed := []
	for i in range(stops.size() if loop else stops.size() - 1):
		var key := LineGeometry.segment_key(stops[i].id, stops[(i+1) % stops.size()].id)
		if not previous.has(key):
			changed.append(i)
	return changed


func _removal_plan(line: MetroLine, idx: int) -> TerrainSurvey:
	if idx < 0 or line.stops.size() <= 1:
		return null
	var stops := line.stops.duplicate()
	stops.remove_at(idx)
	var loop := line.is_loop and stops.size() >= 3
	var plan := _plan(line, stops, loop, _changed_segments(line, stops, loop))
	return plan if _accept(line, plan) else null


func _extend_with(st: Station) -> void:
	if _cooling(_draft_line, st):
		toast_requested.emit(Loc.t("站台刚被移出线路，稍后再接", "Wait a moment before reconnecting this station"))
		return
	var stops := _draft_line.stops.duplicate()
	stops.insert(0 if _draft_at_start else stops.size(), st)
	var plan := _plan(_draft_line, stops, false, [0 if _draft_at_start else stops.size() - 2])
	if not _accept(_draft_line, plan):
		return
	_refresh_edit_legacy()
	_apply_plan(_draft_line, plan)
	_draft_line.is_loop = false
	_draft_line.loop_seam_station_id = -1
	_draft_line.stops = stops
	if touch_mode:
		_fresh_stop = st
	_draft_line.rebuild()
	network.touch()
	_notify_edited(_draft_line)
	_gesture_dirty = true
	station_snapped.emit(st)


## 拖回对侧端点（首站↔末站）时进入"可闭合成环"状态；松手即闭合。
func _update_loop_candidate() -> void:
	_loop_candidate = false
	if state != State.DRAFT or _draft_line == null or hover_station == null:
		return
	if _draft_line.is_loop or _draft_line.stops.size() < 3:
		return
	var opposite: Station
	if _draft_at_start:
		opposite = _draft_line.stops[_draft_line.stops.size() - 1]
	else:
		opposite = _draft_line.stops[0]
	if hover_station == opposite:
		_loop_candidate = true


func _close_loop() -> void:
	if _draft_line == null or _draft_line.stops.size() < 3:
		return
	var plan := _plan(_draft_line, _draft_line.stops, true, [_draft_line.stops.size() - 1])
	if not _accept(_draft_line, plan):
		return
	_refresh_edit_legacy()
	_apply_plan(_draft_line, plan)
	# 长按/闭合发生在哪座站台上，就把合并手柄放在哪座站台
	_draft_line.loop_seam_station_id = hover_station.id if hover_station != null \
		else _draft_line.stops[0].id
	_draft_line.is_loop = true
	_draft_line.rebuild()
	network.touch()
	_notify_edited(_draft_line)
	_gesture_dirty = true
	station_snapped.emit(hover_station if hover_station != null else _draft_line.stops[0])


# ---------------------------------------------------------------------------
# 画线时"停留移出站点"（任意已在本线上的站，不限相邻）
# ---------------------------------------------------------------------------

func _update_dwell(delta: float) -> void:
	var line: MetroLine = null
	var drafting := false
	if state == State.DRAFT:
		line = _draft_line
		drafting = true
	elif state == State.SEGMENT and _segment_line != null \
			and (cursor.distance_to(_press_pos) >= (15.0 if touch_mode else TAP_MAX_MOVE) or _segment_dragging):
		line = _segment_line
	else:
		_reset_dwell()
		return
	if line == null or line.stops.size() <= 1:
		_reset_dwell()
		return
	if drafting:
		# 触屏刚连上的站，手指先移开再返回才允许长按移除。
		if hover_station == null or hover_station == _fresh_stop or not line.has_station(hover_station):
			_reset_dwell()
			return
		if hover_station != _dwell_station:
			_dwell_station = hover_station
			_hover_dwell = 0.0
		_hover_dwell += delta
		if _hover_dwell >= dwell_remove_time:
			_remove_dwelled_station()
		return
	# 拖线段时只认这一段的两个端点站；按光标距离判断，避免 hover 状态抖动导致计时被重置
	var endpoints := _segment_endpoint_stations(line, _segment_index)
	if endpoints.is_empty():
		_reset_dwell()
		return
	var target: Station = null
	for endpoint in endpoints:
		if cursor.distance_to(endpoint.pos) <= SNAP_RADIUS + 8.0:
			target = endpoint
			break
	if target == null:
		_reset_dwell()
		return
	hover_station = target
	if target != _dwell_station:
		_dwell_station = target
		_hover_dwell = 0.0
	_hover_dwell += delta
	if _hover_dwell >= dwell_remove_time:
		_remove_segment_endpoint()


func _reset_dwell() -> void:
	_hover_dwell = 0.0
	_dwell_station = null


func _remove_dwelled_station() -> void:
	var target := _dwell_station
	_reset_dwell()
	if target == null or _draft_line == null:
		return
	var idx := _draft_line.stops.find(target)
	var plan := _removal_plan(_draft_line, idx)
	if plan == null:
		return
	_refresh_edit_legacy()
	_apply_plan(_draft_line, plan)
	_draft_line.remove_stop_at(idx)
	network.touch()
	_notify_edited(_draft_line)
	_mark_removed(_draft_line, target)
	_gesture_dirty = true
	_loop_candidate = false
	if not _draft_is_new and _draft_line.stops.size() < 2:
		_cancel_short_line(_draft_line)
		_reset_gesture()


## 拖线段时，在段两端的车站上停留 0.8s 也能把该站移出线路。
func _remove_segment_endpoint() -> void:
	var target := _dwell_station
	_reset_dwell()
	var line := _segment_line
	if target == null or line == null:
		return
	var idx := line.stops.find(target)
	var plan := _removal_plan(line, idx)
	if plan == null:
		return
	_push_undo()
	_apply_plan(line, plan)
	line.remove_stop_at(idx)
	network.touch()
	_notify_edited(line)
	_mark_removed(line, target)
	_segment_line = null
	_segment_index = -1
	_segment_dragging = false
	_segment_removed = true
	_gesture_dirty = true
	if line.stops.size() < 2:
		_cancel_short_line(line)


## 编辑后不足两站：移除线路并返还列车（有模拟层时由 Simulation 处理库存）。
func _cancel_short_line(line: MetroLine) -> void:
	if line == null or line.stops.size() >= 2:
		return
	if simulation != null:
		simulation.cancel_line(line)
	else:
		network.remove_line(line)


## 当前正在编辑/选中的线路（用于给该线所有车站画颜色描边）。
func selected_line() -> MetroLine:
	match state:
		State.DRAFT:
			return _draft_line
		State.REORDER:
			return _reorder_line
		State.SEGMENT:
			return _segment_line
		State.LOOP:
			return _loop_hold_line
		_:
			return null


## 是否正在画线/拖线（供 Simulation 避免剪掉草稿线）。
func is_busy() -> bool:
	return _dragging or state != State.IDLE


# ---------------------------------------------------------------------------
# 轻点翻转 / 拖拽插入
# ---------------------------------------------------------------------------

func _apply_segment_tap() -> void:
	var line := _segment_line
	if line == null or _segment_index < 0:
		return
	var endpoints := _segment_endpoint_stations(line, _segment_index)
	if endpoints.size() != 2:
		return
	var plan := network.plan_turn(line, _segment_index)
	if plan == null:
		toast_requested.emit(Loc.t("无法建造 · 另一侧不通，已保留原线", "Cannot build · no alternative, track unchanged"))
		return
	if not _accept(line, plan):
		return
	_push_undo()
	_apply_plan(line, plan)
	line.rebuild()
	network.touch()
	_notify_edited(line)
	_gesture_dirty = true


func _waypoint_plan() -> TerrainSurvey:
	var key := [_segment_line, _segment_line.version, _segment_index, cursor, network.planning_budget(_segment_line)]
	if key != _via_key:
		_via_key = key
		_via = network.plan_waypoint(_segment_line, _segment_index, cursor,
			_press_pos if _keep_bends else Vector2.INF)
	return _via


func _apply_waypoint() -> void:
	var line := _segment_line
	if line == null or _segment_index < 0:
		return
	var plan := _waypoint_plan()
	if plan == null:
		toast_requested.emit(Loc.t("无法建造 · 途经点超出地图", "Cannot build · waypoint outside map"))
		return
	if not _accept(line, plan) or plan.path.points == line.geometry.points:
		return
	_push_undo()
	_apply_plan(line, plan)
	line.rebuild()
	network.touch()
	_notify_edited(line)
	_gesture_dirty = true


func _apply_segment_insert() -> void:
	var line := _segment_line
	if line == null or _segment_index < 0:
		return
	var endpoints := _segment_endpoint_stations(line, _segment_index)
	if endpoints.size() != 2:
		return
	var st := hover_station
	if st == null or line.has_station(st):
		return
	if _cooling(line, st):
		toast_requested.emit(Loc.t("站台刚被移出线路，稍后再接", "Wait a moment before reconnecting this station"))
		return
	var stops := line.stops.duplicate()
	stops.insert(_segment_index + 1, st)
	var plan := _plan(line, stops, line.is_loop, [_segment_index, _segment_index + 1])
	if not _accept(line, plan):
		return
	_push_undo()
	_apply_plan(line, plan)
	line.insert_stop(_segment_index + 1, st)
	network.touch()
	_notify_edited(line)
	_gesture_dirty = true
	station_snapped.emit(st)


## 命中哪条线、哪一段（按最近距离）。
func _line_hit(pos: Vector2) -> Dictionary:
	var best_line: MetroLine = null
	var best_segment := -1
	var best_dist := clampf(12.0 * touch_unit, 19.0, 31.0) if touch_mode else LINE_HIT_RADIUS
	for line in network.lines:
		if focus_id >= 0 and line.id != focus_id:
			continue
		if line.stops.size() < 2 or not line.geometry.is_drawable():
			continue
		var d := line.geometry.track().nearest_distance(pos)
		var nearest := line.geometry.track().sample(d).origin
		var dist := nearest.distance_to(pos)
		if dist > best_dist:
			continue
		var segment := _segment_at_offset(line, d)
		if segment < 0:
			continue
		best_line = line
		best_segment = segment
		best_dist = dist
	if best_line == null:
		return {}
	return {"line": best_line, "segment": best_segment}


func _segment_at_offset(line: MetroLine, offset: float) -> int:
	var offsets := line.geometry.stop_offsets
	if offsets.size() < 2:
		return -1
	if line.is_loop and line.stops.size() >= 3:
		# 环线的闭合段（末站 -> 首站）也要能拖
		if offset >= offsets[offsets.size() - 1] - 1.0 or offset <= offsets[0] + 1.0:
			return offsets.size() - 1
	for i in range(offsets.size() - 1):
		if offset >= offsets[i] - 1.0 and offset <= offsets[i + 1] + 1.0:
			return i
	return -1


## 取某个段索引的两端站；环线的闭合段（index = 末站下标）另一端是首站。
func _segment_endpoint_stations(line: MetroLine, segment: int) -> Array[Station]:
	var result: Array[Station] = []
	if line == null or segment < 0 or segment >= line.segment_count():
		return result
	result.append(line.stops[segment])
	result.append(line.segment_end(segment))
	return result


# ---------------------------------------------------------------------------
# 从 HUD 库存图标拖资源到地图
# ---------------------------------------------------------------------------

func begin_stock_drag(kind: String, pos: Vector2) -> bool:
	if network == null:
		return false
	_dragging = true
	_press_pos = pos
	cursor = pos
	_stock_kind = kind
	_stock_hover_line = null
	_stock_hover_station = null
	_stock_hover_train = null
	state = State.STOCK
	_refresh_hover(pos)
	_request_redraw()
	return true


func _stock_update_hover(pos: Vector2) -> void:
	_stock_hover_station = network.station_at(pos, station_radius(Shape.STATION_RADIUS + 14.0))
	_stock_hover_train = _train_at(pos).get("train")
	_stock_hover_line = null
	if _stock_kind == "interchange":
		return
	_stock_hover_line = _target_line(pos, null)
	if _stock_kind == "carriage" and _stock_hover_train == null and _stock_hover_line != null:
		_stock_hover_train = _least_carriage_train(_stock_hover_line)


func _draw_stock_preview() -> void:
	var paper := Color.WHITE
	var ink := Color("#2B2B2B")
	match _stock_kind:
		"train":
			var body := Vector2(56.0, 28.0)
			draw_rect(Rect2(cursor - body * 0.5, body), Color(paper, 0.85))
			draw_rect(Rect2(cursor - body * 0.5, body), Color(ink, 0.85), false, 2.5)
		"express":
			var body := Vector2(66.0, 24.0)
			draw_rect(Rect2(cursor - body * 0.5, body), Color(paper, 0.85))
			draw_rect(Rect2(cursor - body * 0.5, body), Color(ink, 0.85), false, 2.5)
			draw_colored_polygon(PackedVector2Array([
				cursor + Vector2(body.x * 0.5, -body.y * 0.5),
				cursor + Vector2(body.x * 0.5 + 10.0, 0.0),
				cursor + Vector2(body.x * 0.5, body.y * 0.5),
			]), Color(paper, 0.85))
		"carriage":
			var rect := Rect2(cursor - Vector2(10.0, 11.0), Vector2(20.0, 22.0))
			draw_rect(rect, Color(paper, 0.85))
			draw_rect(rect, Color(ink, 0.85), false, 2.5)
		"interchange":
			draw_circle(cursor, 13.0, Color(paper, 0.9), true, -1.0, true)
			draw_arc(cursor, 13.0, 0.0, TAU, 32, Color(ink, 0.9), 2.5, true)
	if _stock_kind == "interchange" and _stock_hover_station != null:
		draw_arc(_stock_hover_station.pos, Shape.STATION_RADIUS + 16.0, 0.0, TAU, 48,
			Color(ink, 0.7), 3.0, true)
	elif _stock_hover_line != null:
		var offset := _stock_hover_line.geometry.track().nearest_distance(cursor)
		var point := _stock_hover_line.geometry.track().sample(offset).origin
		draw_arc(point, 24.0, 0.0, TAU, 40, Color(ink, 0.7), 3.0, true)
	if _stock_kind == "carriage" and _stock_hover_train != null:
		for line in network.lines:
			if line.geometry.is_drawable() and line.trains.has(_stock_hover_train):
				var point := _stock_hover_train.visible_track(line).sample(_stock_hover_train.dist).origin
				draw_arc(point, 30.0, 0.0, TAU, 40, Color(ink, 0.8), 3.0, true)
				break


# ---------------------------------------------------------------------------
# 拖动列车 / 车厢换线
# ---------------------------------------------------------------------------

func _begin_fleet_drag(hit: Dictionary, is_carriage: bool) -> void:
	_fleet_line = hit["line"]
	_fleet_train = hit["train"]
	_fleet_dragging = false
	_fleet_target_line = null
	_fleet_target_train = null
	state = State.CARRIAGE if is_carriage else State.TRAIN


## 光标下的列车（靠近车身中心；旧线收尾时按旧几何算位置）。
func _train_at(pos: Vector2, focused_only := false) -> Dictionary:
	var best := {}
	var radius := 23.0
	for line in network.lines:
		if focused_only and focus_id >= 0 and line.id != focus_id:
			continue
		if not line.geometry.is_drawable():
			continue
		for train in line.trains:
			var distance := _train_world_position(line, train).distance_to(pos)
			if distance <= radius:
				best = {"line": line, "train": train}
				radius = distance
	return best


func _train_world_position(line: MetroLine, train: Train) -> Vector2:
	return train.visible_track(line).sample(train.dist).origin


## 在并轨区同时命中多个候选时，挑离指针最近的那一节。
func _carriage_at(pos: Vector2) -> Dictionary:
	var best := {}
	var radius := 26.0
	for line in network.lines:
		if focus_id >= 0 and line.id != focus_id:
			continue
		if not line.geometry.is_drawable():
			continue
		for train in line.trains:
			for i in train.carriages:
				var distance := _carriage_position(line, train, i).distance_to(pos)
				if distance <= radius:
					best = {"line": line, "train": train, "index": i}
					radius = distance
	return best


func _carriage_position(line: MetroLine, train: Train, index: int) -> Vector2:
	return TrainView.carriage_transform(train, line, index).origin


## 拖动目标是哪条线（排除源线路）：优先线路本体，其次站内线路。
func _target_line(pos: Vector2, exclude: MetroLine) -> MetroLine:
	var best: MetroLine = null
	var best_dist := 29.0 if touch_mode else LINE_HIT_RADIUS + 5.0
	for line in network.lines:
		if line == exclude or line.stops.size() < 2 or not line.geometry.is_drawable():
			continue
		var offset := line.geometry.track().nearest_distance(pos)
		var nearest := line.geometry.track().sample(offset).origin
		var distance := nearest.distance_to(pos)
		if distance < best_dist:
			best_dist = distance
			best = line
	if best != null:
		return best
	var station := network.station_at(pos, 40.0)
	if station != null:
		for line in network.lines:
			if line != exclude and line.stops.size() >= 2 and line.has_station(station):
				return line
	return null


## 车厢的落点列车：优先光标附近的列车，其次目标线路上车厢最少的列车。
func _target_train(pos: Vector2, exclude: Train) -> Train:
	var best: Train = null
	var best_dist := 60.0
	for line in network.lines:
		if not line.geometry.is_drawable():
			continue
		for train in line.trains:
			if train == exclude:
				continue
			var distance := _train_world_position(line, train).distance_to(pos)
			if distance < best_dist:
				best_dist = distance
				best = train
	if best != null:
		return best
	var line := _target_line(pos, null)
	if line == null:
		return null
	return _least_carriage_train(line)


func _least_carriage_train(line: MetroLine) -> Train:
	var best: Train = null
	for train in line.trains:
		if best == null or train.carriages < best.carriages:
			best = train
	return best


## 把列车拖到别处：先停靠当前线路最近站下客，再移动到目标位置。
## 有模拟层时交给 Simulation 做收尾；没有（纯编辑器测试）时直接落位。
func _move_train(train: Train, from_line: MetroLine, to_line: MetroLine) -> void:
	if train == null or from_line == null or to_line == null:
		return
	if train.peak_extra:
		toast_requested.emit(Loc.t("加班车平峰自动回库，不能调往其他线路", "Peak extras return to the depot and cannot be moved"))
		return
	if to_line.stops.size() < 2 or not to_line.geometry.is_drawable():
		return
	if from_line == to_line and absf(to_line.geometry.track().nearest_distance(cursor) - train.dist) < 20.0:
		return
	if simulation != null:
		simulation.request_train_relocation(train, from_line, to_line, cursor)
		return
	_apply_train_move_instant(train, from_line, to_line)


func _apply_train_move_instant(train: Train, from_line: MetroLine, to_line: MetroLine) -> void:
	from_line.trains.erase(train)
	to_line.trains.append(train)
	train.line_id = to_line.id
	train.line_version = -1
	train.place_on_line(to_line, cursor)
	network.touch()


## 把一节车厢从一列车挂到另一列车上（可跨线路）。
func _move_carriage(source: Train, target: Train) -> void:
	if source == null or target == null or source == target:
		return
	if source.carriages <= 0:
		return
	if target.carriages >= level.max_carriages:
		toast_requested.emit(Loc.t("目标列车已满编", "No room for another carriage"))
		return
	if source.riders.size() > source.capacity - Train.CARRIAGE_CAPACITY:
		toast_requested.emit(Loc.t("车内乘客较多，待乘客下车后再拆车厢", "Wait for riders to exit before detaching this carriage."))
		return
	source.carriages -= 1
	source.refresh_capacity()
	target.carriages += 1
	target.refresh_capacity()
	if simulation != null:
		simulation.routing.version = -1
		if simulation.solution_history != null:
			simulation.solution_history.mark()


# ---------------------------------------------------------------------------
# 重排
# ---------------------------------------------------------------------------

func _reorder_update() -> void:
	if _reorder_line == null or _reorder_station == null:
		return
	if cursor.distance_to(_press_pos) < REORDER_DEADZONE:
		return
	# 中间站也能直接引出换乘线。只有拖到本线以外的站且尚未交换过站序时转为画线。
	if not _gesture_dirty and hover_station != null and not _reorder_line.has_station(hover_station):
		var origin := _reorder_station
		_drop_pending_undo()
		_reorder_line = null
		_reorder_station = null
		if _begin_new_line(origin):
			_draft_update()
		return
	if _swap_cooldown > 0.0:
		return
	var idx := _reorder_line.stops.find(_reorder_station)
	if idx < 0:
		return
	var neighbors: Array[int] = []
	var count := _reorder_line.stops.size()
	if idx > 0 or _reorder_line.is_loop:
		neighbors.append(posmod(idx - 1, count))
	if idx < count - 1 or _reorder_line.is_loop:
		neighbors.append((idx + 1) % count)
	for ni in neighbors:
		var other: Station = _reorder_line.stops[ni]
		if cursor.distance_to(other.pos) <= REORDER_SNAP:
			var stops := _reorder_line.stops.duplicate()
			stops[idx] = other
			stops[ni] = _reorder_station
			var loop := _reorder_line.is_loop
			var plan := _plan(_reorder_line, stops, loop, _changed_segments(_reorder_line, stops, loop))
			if not _accept(_reorder_line, plan):
				return
			_refresh_edit_legacy()
			_apply_plan(_reorder_line, plan)
			_reorder_line.stops = stops
			_reorder_line.rebuild()
			_gesture_dirty = true
			_swap_cooldown = SWAP_COOLDOWN
			network.touch()
			_notify_edited(_reorder_line)
			station_snapped.emit(other)
			return


# ---------------------------------------------------------------------------
# 拾取
# ---------------------------------------------------------------------------

var _handle_at_start := false


## 命中某条线路的端点手柄则返回该线路，并记录是首端还是末端。
func _handle_at(pos: Vector2) -> MetroLine:
	if network == null:
		return null
	var best: MetroLine
	var radius := clampf(20.0 * touch_unit, 32.0, 50.0) if touch_mode else HANDLE_HIT_RADIUS
	if touch_mode:
		var nearby := network.station_at(pos, radius)
		if nearby != null:
			radius = minf(radius, nearby.pos.distance_to(pos) + 3.0)
	for line in network.lines:
		if focus_id >= 0 and line.id != focus_id:
			continue
		if line.stops.size() < 2:
			continue
		for at_start in ([false] if line.is_loop else [true, false]):
			var hp := _loop_handle_position(line) if line.is_loop else _handle_world_position(line, at_start)
			var distance := pos.distance_to(hp)
			if distance <= radius:
				radius = distance
				_handle_at_start = at_start
				best = line
	return best


## 环线首末手柄合并到接环时鼠标所在的站台；只保留一个，长按才拆环。
func _loop_handle_position(line: MetroLine) -> Vector2:
	var idx := line.stops.find(network.station_by_id(line.loop_seam_station_id)) \
		if line.loop_seam_station_id >= 0 else -1
	if idx < 0 and not line.stops.is_empty():
		idx = 0
	if idx >= 0:
		return line.stops[idx].pos
	return (_handle_world_position(line, true) + _handle_world_position(line, false)) * 0.5


func _handle_world_position(line: MetroLine, at_start: bool) -> Vector2:
	var hp := line.geometry.handle_position(at_start, HANDLE_DISTANCE)
	if line.geometry.lanes.is_empty():
		return hp
	var xf := line.geometry.sample(0.0 if at_start else line.geometry.total_length)
	var shift := line.geometry.lanes[0 if at_start else -1]
	return hp + Vector2(-xf.x.y, xf.x.x) * shift * 2.0


## 若不是端点、且在某条线的中间，则返回那条线（用于重排）。
func _middle_line_of(st: Station) -> MetroLine:
	for line in network.lines:
		if focus_id >= 0 and line.id != focus_id:
			continue
		if (line.is_loop and line.has_station(st)) or line.is_middle(st):
			return line
	return null


func _refresh_hover(pos: Vector2) -> void:
	var st := network.station_at(pos, station_radius()) if network != null else null
	if st != hover_station:
		_fresh_stop = null
		hover_station = st
		if station_layer != null:
			station_layer.set_hover(st)


# ---------------------------------------------------------------------------
# 快照 / 撤销
# ---------------------------------------------------------------------------

## 结构变更前刷新“编辑前几何”：旧线收尾应该对应刚刚这次删除/插入，
## 而不是整个手势开始时的更早状态（否则列车可能找不到变化段而瞬移）。
func _refresh_edit_legacy() -> void:
	for line in network.lines:
		line.edit_legacy_geometry = line.geometry.clone()
		line.edit_legacy_stops = line.stops.duplicate()
		line.edit_legacy_flips = line.bend_flips.duplicate()
		line.edit_legacy_detours = line.detours.duplicate()
		line.edit_legacy_valid = line.stops.size() >= 2 and not line.geometry.points.is_empty()


## 编辑完成后立刻通知模拟层：即使暂停，也要先把列车挂到旧线收尾，
## 不能让下一次编辑覆盖掉它还没处理的那份旧几何。
func _notify_edited(line: MetroLine) -> void:
	if simulation != null and line != null:
		simulation.on_line_edited(line)


func _push_undo() -> void:
	_refresh_edit_legacy()
	_undo.append(_snapshot())


func _commit_undo() -> void:
	construction_committed.emit()
	_redo.clear()
	if _undo.size() > UNDO_LIMIT:
		_undo.pop_front()


func _snapshot() -> Dictionary:
	var lines_data := []
	var capital := 0
	for line in network.lines:
		capital += line.capital
		var ids := []
		for st in line.stops:
			ids.append(st.id)
		var sections := {}
		for train in line.trains:
			if train.section != Train.FULL:
				sections[train.id] = train.section
		lines_data.append({
			"id": line.id,
			"sections": sections,
			"color": line.color,
			"capital": line.capital,
			"service": line.service,
			"skip_ids": line.skip_ids.duplicate(),
			"peak_enabled": line.peak_enabled,
			"tide": line.tide,
			"headway": line.headway,
			"color_slot": level.line_colors.find(line.color),
			"stops": ids,
			"flips": line.bend_flips.duplicate(),
			"detours": line.detours.duplicate(),
			"loop": line.is_loop,
			"loop_seam": line.loop_seam_station_id,
		})
	return {"lines": lines_data, "capital": capital}


## 只沿用本关轨道，配车、候车队列和计时均由新对局初始化。
func puzzle_routes() -> Dictionary:
	if simulation == null or simulation.mission == null or simulation.mission.id not in DispatchPuzzles.IDS \
			or is_busy() or network.lines.is_empty():
		return {}
	var plan := _snapshot()
	plan["puzzle"] = simulation.mission.id
	return plan


func reuse_puzzle_routes(plan: Dictionary) -> bool:
	if plan.is_empty() or simulation == null or simulation.elapsed != 0.0 or simulation.mission == null \
			or simulation.mission.id not in DispatchPuzzles.IDS or plan.puzzle != simulation.mission.id:
		return false
	_push_undo()
	_apply_snapshot(plan)
	for line in network.lines:
		network.next_line_id = maxi(network.next_line_id, line.id + 1)
	_commit_undo()
	return true


func _restore_pending_undo() -> void:
	_gesture_dirty = false
	if not _undo.is_empty():
		_apply_snapshot(_undo.pop_back())


func _drop_pending_undo() -> void:
	if not _undo.is_empty():
		_undo.pop_back()


func _apply_snapshot(snap: Dictionary) -> void:
	# 只撤销线路编辑，不回滚运营时间。已消失的线路 ID 不复用，避免拖车误入新线。
	if simulation != null:
		simulation.account_construction(int(snap.capital) - simulation.construction_total())
		simulation.reserved_refund = 0
	var entries: Array = snap["lines"]
	var restored: Array[MetroLine] = []
	_refresh_edit_legacy()
	for entry: Dictionary in entries:
		var id := int(entry["id"])
		var line := network.line_by_id(id)
		if line == null:
			var slot := int(entry.get("color_slot", -1))
			var color: Color = level.line_colors[slot] if slot >= 0 and slot < level.line_colors.size() else entry["color"]
			line = MetroLine.new(id, color)
			line.service = entry.service
			line.skip_ids = entry.skip_ids.duplicate()
			line.peak_enabled = entry.peak_enabled
			line.tide = entry.get("tide", 0)
			line.headway = entry.get("headway", 0)
		restored.append(line)
		var stops: Array[Station] = []
		for raw_id in entry["stops"]:
			var st := network.station_by_id(int(raw_id))
			if st != null:
				stops.append(st)
		line.capital = entry.capital
		line.loop_seam_station_id = entry["loop_seam"]
		if line.stops == stops and line.bend_flips == entry["flips"] \
				and line.detours == entry["detours"] and line.is_loop == entry["loop"]:
			continue
		for id_to_restore in entry.skip_ids:
			if not line.skip_ids.has(id_to_restore) and not line.has_station(network.station_by_id(id_to_restore)):
				line.skip_ids.append(id_to_restore)
		# 仅恢复被闭环、拆站或缩线自动清除的交路，不覆盖玩家后来主动改过的排班。
		if not entry["loop"]:
			if line.is_loop and line.peak_enabled:
				line.tide = entry.get("tide", 0)
			var old_sections: Dictionary = entry.get("sections", {})
			for train in line.trains:
				if not old_sections.has(train.id) or train.section != Train.FULL or train.relocating or train.peak_extra:
					continue
				var removed: Vector2i = old_sections[train.id]
				var span := line.bounds(removed)
				if line.is_loop or span.x < 0 or span.y < 0 or span == Vector2i(0, line.stops.size() - 1):
					train.section = removed
		line.stops = stops
		line.bend_flips = entry["flips"]
		line.detours = entry["detours"]
		line.is_loop = entry["loop"]
		line.rebuild()
		_notify_edited(line)
	for line in network.lines.duplicate():
		if restored.has(line):
			continue
		if simulation != null:
			simulation.cancel_line(line, false)
		else:
			network.remove_line(line)
	network.lines.assign(restored)
	network.touch()
	_hover_after_change()


func _reset_gesture(tapped_station := false) -> void:
	# 抬手后没有悬停指针。只有主动点站时，才保留该站的详情和目的地。
	if touch_mode and not tapped_station:
		hover_station = null
	if simulation != null:
		simulation.reserved_refund = 0
	if _gesture_dirty:
		_commit_undo()
	_passenger = null
	_via = null
	_keep_bends = false
	_via_key = []
	_base_plan = null
	_preview_key = []
	_preview_plan = null
	comparison.clear()
	_idle_pointer = 0.0
	_last_notice = null
	works_hint = ""
	works_quote.clear()
	preview_segments.clear()
	_last_detour = false
	works_blocked = false
	state = State.IDLE
	_draft_line = null
	_draft_is_new = false
	_draft_at_start = false
	_draft_base_len = 0
	_reorder_line = null
	_reorder_station = null
	_segment_line = null
	_segment_index = -1
	_segment_dragging = false
	_segment_removed = false
	_loop_candidate = false
	_fleet_line = null
	_fleet_train = null
	_fleet_dragging = false
	_fleet_target_line = null
	_fleet_target_train = null
	_stock_kind = ""
	_stock_hover_line = null
	_stock_hover_station = null
	_stock_hover_train = null
	_hover_dwell = 0.0
	_dwell_station = null
	_fresh_stop = null
	_loop_hold_line = null
	_loop_hold_time = 0.0
	_loop_hold_broken = false
	_gesture_dirty = false
	_hover_after_change()


func _hover_after_change() -> void:
	if station_layer != null:
		station_layer.set_hover(hover_station)


# ---------------------------------------------------------------------------
# 预览绘制
# ---------------------------------------------------------------------------

func directed_label(origin: Station) -> String:
	var count := 0
	var stops := {}
	for passenger in origin.waiting:
		if passenger.destination_id >= 0:
			count += 1
			stops[passenger.destination_id] = true
	if count == 0:
		return ""
	if stops.size() == 1:
		return Loc.t("   蓝点 %d 人 → %d 号站", "   Blue · %d to stop %d") % [count, int(stops.keys()[0]) + 1]
	return Loc.t("   蓝点 %d 人 → %d 个蓝圈站", "   Blue · %d to %d marked stops") % [count, stops.size()]


func _draw_directions() -> void:
	if simulation != null:
		var events := simulation.city.events
		var mark := Vector2.INF
		if events.active == "repair":
			mark = events.bridge
		elif events.station_id >= 0:
			var station := network.station_by_id(events.station_id)
			if station != null:
				mark = station.pos
		if mark.is_finite():
			for i in 4:
				var a := i * PI * 0.5
				draw_arc(mark, 48.0, a + 0.22, a + 1.35, 16, Color("#BC6116"), 5.0, true)
	if state != State.IDLE or hover_station == null:
		return
	var marked := {}
	for passenger in hover_station.waiting:
		var id := passenger.destination_id
		if id < 0 or marked.has(id):
			continue
		marked[id] = true
		var target := network.station_by_id(id)
		if target != null:
			draw_arc(target.pos, 44, 0, TAU, 48, Color("#F8FBFD"), 9, true)
			draw_arc(target.pos, 44, 0, TAU, 48, Color("#0673BA"), 5, true)


func _draw() -> void:
	works_hint = ""
	works_quote.clear()
	preview_segments.clear()
	works_blocked = false
	if network == null:
		return
	_draw_the_selected_line_stations()
	_draw_endpoint_handles()
	_draw_directions()
	if hover_station != null and state == State.IDLE:
		draw_arc(hover_station.pos, Shape.STATION_RADIUS + 14.0, 0.0, TAU, 48,
			Color(0.16, 0.17, 0.19, 0.45), 2.5, true)
	if state == State.DRAFT and _draft_line != null and not _draft_line.stops.is_empty():
		_draw_draft_preview()
	if state == State.REORDER and _reorder_station != null:
		draw_dashed_line(_reorder_station.pos, cursor, Color(0.16, 0.17, 0.19, 0.55), 4.0, 8.0, true, true)
		draw_arc(_reorder_station.pos, Shape.STATION_RADIUS + 16.0, 0.0, TAU, 48,
			Color(0.16, 0.17, 0.19, 0.5), 3.0, true)
	if state == State.SEGMENT:
		_draw_segment_preview()
	if state == State.TRAIN and _fleet_dragging and _fleet_train != null:
		_draw_train_drag_preview()
	if state == State.CARRIAGE and _fleet_dragging:
		_draw_carriage_drag_preview()
	if state == State.STOCK:
		_draw_stock_preview()
	if touch_mode and _dragging and state in [State.DRAFT, State.SEGMENT] and hover_station != null:
		# 在指腹外露出四段短弧，显示此次吸附的站点。禁建的原因仍由路径提示显示。
		var radius := station_radius() + 6.0
		var tone := Color("#B6362B") if works_blocked else Color("#006F68")
		for i in 4:
			var a := i * TAU * 0.25
			draw_arc(hover_station.pos, radius, a-0.39, a+0.39, 16, Color.WHITE, 7.0, true)
			draw_arc(hover_station.pos, radius, a-0.39, a+0.39, 16, tone, 4.0, true)


func plan_summary(line: MetroLine, plan: TerrainSurvey) -> String:
	var before := _base_plan if _base_plan != null else network.line_survey(line)
	var seconds := Routing.journey_seconds(Routing.leg_seconds(plan.path, level, plan))
	var previous := Routing.journey_seconds(Routing.leg_seconds(before.path, level, before))
	var change := " (%+.1f)" % (seconds - previous) if previous > 0 else ""
	var costs := plan.cost()
	works_quote = {
		"length": plan.path.total_length / 100.0, "seconds": seconds, "difference": seconds - previous,
		"has_base": previous > 0, "cost": costs, "delta": costs - before.cost(),
		"detour": plan.rerouted or (_last_detour and line == _draft_line and hover_station != null and line.has_station(hover_station)),
		"route": line.id, "attached": hover_station != null and line.has_station(hover_station),
	}
	var label := Loc.t("%.1f 公里   约 %.1f 秒%s   桥 %d · 隧 %d",
		"%.1f km   ~%.1f s%s   Bridges %d · Tunnels %d") % [
		plan.path.total_length / 100.0, seconds, change, costs.x, costs.y]
	if simulation != null and simulation.is_development():
		var amount := simulation.construction_delta(line, plan)
		if state == State.DRAFT and not _undo.is_empty():
			amount += simulation.construction_total() - int(_undo.back().capital)
		works_quote.coins = -amount
		label += Loc.t("   金币 %+d", "   Coins %+d") % -amount
	if plan.rerouted:
		label += Loc.t("   自动绕行", "   Detour")
	if state == State.DRAFT or (state == State.SEGMENT and hover_station != null):
		label += "  ·  " + (Planner.title(network.strategy) if network.strategy >= 0 else Loc.t("Tab 比选", "Tab compare"))
	return label


## 断点只出现在待修的片段上。未改动的跨越先扣库存，以免把已有的桥标为缺桥。
func _gap_offset(plan: TerrainSurvey, changed: Array, budget: Vector2i, to: Vector2) -> float:
	var ranges: Array[Vector2] = []
	var nearest := INF
	var fallback := -1.0
	for index in changed:
		var a := plan.path.stop_offsets[index]
		var b := plan.path.total_length if index+1 >= plan.path.stop_offsets.size() else plan.path.stop_offsets[index+1]
		ranges.append(Vector2(a,b))
		var d := minf(plan.path.sample(a).origin.distance_to(to), plan.path.sample(b).origin.distance_to(to))
		if d < nearest:
			nearest = d
			fallback = (a+b)*0.5
		if plan.blocked_index >= 0:
			var pieces := Geometry2D.intersect_polyline_with_polygon(plan.path.points_between(a,b), level.restricted_zones[plan.blocked_index])
			if not pieces.is_empty() and not pieces[0].is_empty():
				var target: Vector2 = pieces[0][0]
				return clampf(plan.path.nearest_distance(target),a,b)
	for k in 2:
		var spans := plan.water if k==0 else plan.tunnels
		var shortfall := spans.size()-budget[k]
		if shortfall <= 0:
			continue
		var candidates: Array[float] = []
		for span in spans:
			for segment in ranges:
				if span.x < segment.y and span.y > segment.x:
					candidates.append((maxf(span.x,segment.x)+minf(span.y,segment.y))*0.5)
					break
		if not candidates.is_empty():
			return candidates[maxi(0,candidates.size()-shortfall)]
	return fallback


func _preview_path(path: PackedVector2Array, col: Color, width: float) -> void:
	if path.size() < 2:
		return
	if touch_mode:
		preview_color = col
		preview_segments.append(path)
	draw_polyline(path, Color(Signage.WHITE, 0.95), width+5.0, true)
	for i in range(path.size()-1):
		draw_dashed_line(path[i],path[i+1],col,width,13.0,true,true)


func _draw_plan(line: MetroLine, stops: Array[Station], loop: bool, changed: Array, to: Vector2,
		plan: TerrainSurvey = null) -> void:
	if plan == null:
		plan = _plan(line, stops, loop, changed)
	works_hint = _reason(line, plan)
	works_blocked = not works_hint.is_empty()
	if not works_blocked:
		works_hint = plan_summary(line, plan)
	if line == _draft_line and not comparison.is_empty():
		changed = _draft_segments(stops, loop)
	var col := Color("#D83C26") if works_blocked else line.color
	var width := 6.0 if changed.size() == 2 else 8.0
	var gap := _gap_offset(plan,changed,network.planning_budget(line),to) if works_blocked else -1.0
	var radius := clampf(46.0 / maxf(0.5,get_canvas_transform().get_scale().x),32.0,61.0)
	for index in changed:
		var start := plan.path.stop_offsets[index]
		var end := plan.path.total_length if index + 1 >= stops.size() else plan.path.stop_offsets[index + 1]
		if gap >= start and gap <= end:
			if gap-radius > start:
				_preview_path(plan.path.points_between(start,gap-radius),col,width)
			if gap+radius < end:
				_preview_path(plan.path.points_between(gap+radius,end),col,width)
		else:
			_preview_path(plan.path.points_between(start,end),col,width)
		for span in plan.water:
			if span.x >= start and span.x < end:
				_mark_work(plan.path, span, Color("#256481"), false, gap)
		for span in plan.tunnels:
			if span.x >= start and span.x < end:
				_mark_work(plan.path, span, Color("#385939"), true, gap)
	if works_blocked:
		if gap >= 0.0:
			var blocked := plan.path.sample(gap).origin
			if blocked.distance_to(to) > radius+12:
				_work_sign(blocked,"alert",col)
		_work_sign(to, "close", col)
	else:
		draw_circle(to, 11.0, Signage.WHITE, true, -1.0, true)
		draw_circle(to, 7.0, col, true, -1.0, true)


func _work_sign(point: Vector2, symbol: String, tint: Color) -> void:
	var k := clampf(1.42 / maxf(0.5, get_canvas_transform().get_scale().x), 0.76, 1.45)
	draw_circle(point, 19.0*k, Signage.WHITE, true, -1, true)
	draw_circle(point, 16.0*k, tint, true, -1, true)
	Signage.glyph(self, symbol, point, 25.0*k, Color.WHITE)


## 预览使用与落线相同的里程。进出水面用短横杠，山体两端用相向的洞门。
func _mark_work(geometry: LineGeometry, span: Vector2, col: Color, tunnel: bool, gap := -1.0) -> void:
	for distance in [span.x, span.y]:
		var at := geometry.sample(distance)
		var side := at.y * 10.0
		var lip := at.x * (5.0 if distance == span.x else -5.0) if tunnel else Vector2.ZERO
		var marker := PackedVector2Array([at.origin - side, at.origin + lip, at.origin + side])
		draw_polyline(marker, Color("#FCF9F1"), 6.0, true)
		draw_polyline(marker, col, 3.0, true)
	if span.y - span.x >= 53 and (gap<0.0 or absf((span.x+span.y)*0.5-gap)>60.0):
		_work_sign(geometry.sample((span.x+span.y)*0.5).origin, "hill" if tunnel else "bridge", col)


func _draw_draft_preview() -> void:
	var stops := _draft_line.stops.duplicate()
	var target := hover_station if hover_station != null else Station.new(-1, 0, cursor)
	if _loop_candidate:
		_draw_plan(_draft_line, stops, true, [stops.size() - 1], target.pos)
	elif not _draft_line.has_station(target):
		stops.insert(0 if _draft_at_start else stops.size(), target)
		_draw_plan(_draft_line, stops, false, [0 if _draft_at_start else stops.size() - 2], target.pos)
	elif _draft_line.stops.size() >= 2:
		# 从空白处移回已接入的车站时，丢弃临时终点的报价，恢复当前整条草稿。
		if network.strategy >= 0:
			var changed := _draft_segments(stops, false)
			if not changed.is_empty():
				_plan(_draft_line, stops, false, changed)
			else:
				comparison.clear()
		works_hint = plan_summary(_draft_line, network.line_survey(_draft_line))
	else:
		comparison.clear()
	if _loop_candidate and _draft_line != null and _draft_line.stops.size() >= 3:
		var opposite: Station
		if _draft_at_start:
			opposite = _draft_line.stops[_draft_line.stops.size() - 1]
		else:
			opposite = _draft_line.stops[0]
		draw_arc(opposite.pos, Shape.STATION_RADIUS + 20.0, 0.0, TAU, 48,
			Color("#C23634") if works_blocked else Color(_draft_line.color, 0.9), 3.0, true)
	if _dwell_station != null and _hover_dwell > 0.0:
		var t: float = clampf(_hover_dwell / dwell_remove_time, 0.0, 1.0)
		draw_arc(_dwell_station.pos, Shape.STATION_RADIUS + 19.0, -PI * 0.5,
			-PI * 0.5 + TAU * t, 48, Color(0.84, 0.27, 0.27, 0.95), 4.0, true)


func _draw_segment_preview() -> void:
	var line := _segment_line
	if line == null or _segment_index < 0:
		return
	var endpoints := _segment_endpoint_stations(line, _segment_index)
	if endpoints.size() != 2:
		return
	if not _segment_dragging:
		return
	if hover_station == null:
		comparison.clear()
		_preview_key = []
		var plan := _waypoint_plan()
		if plan != null:
			_draw_plan(line, line.stops, line.is_loop, [_segment_index], cursor, plan)
			draw_arc(cursor, 13.0, 0, TAU, 32, Color("#C23634") if works_blocked else line.color, 3, true)
		else:
			works_hint = Loc.t("无法建造 · 途经点超出地图", "Cannot build · waypoint outside map")
			works_blocked = true
		return
	var target := hover_station
	if line.has_station(target):
		comparison.clear()
		_preview_key = []
		return
	var stops := line.stops.duplicate()
	stops.insert(_segment_index + 1, target)
	_draw_plan(line, stops, line.is_loop, [_segment_index, _segment_index + 1], target.pos)
	if hover_station != null and not line.has_station(hover_station):
		draw_arc(hover_station.pos, Shape.STATION_RADIUS + 16.0, 0.0, TAU, 48,
			Color("#C23634") if works_blocked else Color(0.24, 0.55, 0.35, 0.85), 3.0, true)


func _draw_train_drag_preview() -> void:
	var color: Color = _fleet_line.color if _fleet_line != null else Color("#555555")
	var body := Vector2(66.0, 34.0)
	draw_rect(Rect2(cursor - body * 0.5, body), Color(1.0, 1.0, 1.0, 0.55))
	draw_rect(Rect2(cursor - body * 0.5, body), Color(color, 0.85), false, 2.5)
	if _fleet_target_line != null and _fleet_target_line.geometry.is_drawable():
		var offset := _fleet_target_line.geometry.track().nearest_distance(cursor)
		var point := _fleet_target_line.geometry.track().sample(offset).origin
		draw_arc(point, 26.0, 0.0, TAU, 40, Color(_fleet_target_line.color, 0.65), 3.0, true)


func _draw_carriage_drag_preview() -> void:
	var color: Color = _fleet_line.color if _fleet_line != null else Color("#555555")
	var size := TrainView.CARRIAGE_BODY
	var poly := DrawUtil.rounded_rect(Rect2(cursor - size * 0.5, size), size.y * 0.5, 8)
	draw_colored_polygon(poly, Color(1.0, 1.0, 1.0, 0.65))
	draw_polyline(DrawUtil.closed(poly), Color(color, 0.9), 2.5, true)
	if _fleet_target_train != null:
		for line in network.lines:
			if line.geometry.is_drawable() and line.trains.has(_fleet_target_train):
				var point := _train_world_position(line, _fleet_target_train)
				draw_arc(point, 24.0, 0.0, TAU, 40, Color(line.color, 0.7), 3.0, true)
				break


## 正在编辑的线路：所有站点用该线路颜色描边。
func _draw_the_selected_line_stations() -> void:
	var line := selected_line()
	if line == null:
		return
	for st in line.stops:
		draw_arc(st.pos, Shape.STATION_RADIUS + 7.0, 0.0, TAU, 48,
			Color(line.color, 0.22), 10.0, true)
		draw_arc(st.pos, Shape.STATION_RADIUS + 7.0, 0.0, TAU, 48,
			Color(line.color, 0.95), 3.0, true)


func _draw_endpoint_handles() -> void:
	for line in network.lines:
		if focus_id >= 0 and line.id != focus_id:
			continue
		if line.stops.size() < 2:
			continue
		if line.is_loop:
			var loop_hp := _loop_handle_position(line)
			# 手柄落在成环站的站台上：画成空心环，避免把站台图标整个盖掉
			draw_arc(loop_hp, 12.5, 0.0, TAU, 40, Color.WHITE, 5.0, true)
			draw_arc(loop_hp, 12.5, 0.0, TAU, 40, Color(line.color, 0.95), 3.5, true)
			# 合并手柄的长按进度环
			if _loop_hold_line == line and not _loop_hold_broken and _loop_hold_time > 0.0:
				var t: float = clampf(_loop_hold_time / dwell_remove_time, 0.0, 1.0)
				draw_arc(loop_hp, 19.0, -PI * 0.5, -PI * 0.5 + TAU * t, 40,
					Color(0.84, 0.27, 0.27, 0.95), 4.0, true)
			continue
		for at_start in [true, false]:
			var hp := _handle_world_position(line, at_start)
			draw_circle(hp, 9.5, Color.WHITE, true, -1.0, true)
			draw_arc(hp, 9.5, 0.0, TAU, 32, Color(line.color, 0.95), 3.5, true)


## 不在场景树里时（单元测试直接 new 出来）跳过重绘请求。
func _request_redraw() -> void:
	if is_inside_tree():
		queue_redraw()
