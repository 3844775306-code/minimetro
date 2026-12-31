extends "res://ui/transit_panel.gd"
## 调度室的 B 方案一直留在草稿内。切换线路、查看客流和试运营均不提交。
const Schedule := preload("res://sim/schedule.gd")
const Journeys := preload("res://sim/journey_book.gd")
const Trial := preload("res://sim/service_trial.gd")
const PAGE := 6
enum { TIMETABLE, JOURNEY, FLOWS, TRIAL }
var active := false
var resume := false
var tab := TIMETABLE
var sim: Simulation
var line: MetroLine
var train_id := -1
var drafts := {}
var spec := {}
var feedback := ""
var failed := false
var book: Journeys
var person := {}
var trip := {}
var trip_page := 0
var flow_rows := []
var flow_page := 0
var highlight := 0
var regional := true
var waiting := true
var trial: Trial
var duration := 0
var compare_page := 0
var markers := {}
var pick_radius := 0.0
var endpoint := -1
var _map_rect := Rect2()
var source_id := -1
var discarding := false
var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var confirming := false
var explaining := false


func open(world: Simulation, running: bool, selected: MetroLine = null, rider: Passenger = null,
		station: Station = null) -> void:
	active = true
	discarding = false
	_undo.clear()
	_redo.clear()
	hits.clear()
	confirming = false
	explaining = false
	focus_key = ""
	source_id = station.id if station != null else -1
	resume = running
	sim = world
	book = Journeys.new(sim)
	tab = JOURNEY if rider != null else TIMETABLE
	drafts = {}
	feedback = ""
	failed = false
	_map_rect = Rect2()
	waiting = true
	regional = true
	duration = 0
	_set_line(selected if selected != null else (null if sim.network.lines.is_empty() else sim.network.lines[0]))
	_track(book.locate(rider) if rider != null else book.first(station))
	if rider != null and person.is_empty():
		_notify(Loc.t("该乘客已抵达", "This rider has arrived"))


func close() -> void:
	active = false
	discarding = false
	_undo.clear()
	_redo.clear()
	source_id = -1
	confirming = false
	explaining = false
	trial = null
	sim = null
	line = null
	book = null
	spec = {}
	person = {}
	trip = {}
	drafts.clear()
	flow_rows.clear()
	markers.clear()
	hits.clear()


func _notify(message: String, error := false) -> void:
	feedback = message
	failed = error


func _set_line(value: MetroLine) -> void:
	line = value
	spec = {}
	train_id = -1
	endpoint = -1
	if line != null:
		if not drafts.has(line.id):
			drafts[line.id] = Schedule.read(line)
		spec = drafts[line.id]
		if not spec.sections.is_empty():
			train_id = spec.sections.keys()[0]


func _track(where: Dictionary) -> void:
	person = where
	trip_page = 0
	trip = book.inspect(person)


func _flows() -> void:
	flow_page = 0
	highlight = 0
	flow_rows = book.flows(waiting, regional)


func _switch(index: int) -> void:
	tab = index
	feedback = ""
	endpoint = -1
	if tab == FLOWS:
		_flows()
	if tab == TRIAL:
		compare_page = 0


func changes() -> Dictionary:
	var edits := {}
	for id in drafts:
		var original := sim.network.line_by_id(id)
		if original != null and drafts[id] != Schedule.read(original):
			edits[id] = drafts[id]
	return edits


## 只收集真正变更的排班。浏览线路不会制造撤销步，也不保存整个模拟或试跑副本。
func _snapshot() -> Dictionary:
	return {"drafts": changes().duplicate(true), "route": line.id if line != null else -1, "train": train_id}


func _remember(before: Dictionary) -> void:
	if before.drafts == changes():
		return
	_undo.append(before)
	if _undo.size() > 80:
		_undo.pop_front()
	_redo.clear()
	trial = null


func _restore_step(source: Array[Dictionary], target: Array[Dictionary]) -> void:
	if source.is_empty():
		return
	target.append(_snapshot())
	var previous: Dictionary = source.pop_back()
	drafts = previous.drafts
	_set_line(sim.network.line_by_id(previous.route))
	if line != null and spec.sections.has(previous.train):
		train_id = previous.train
	trial = null
	compare_page = 0
	focus_key = ""
	feedback = ""


func problem() -> String:
	for id in drafts:
		var message := Schedule.error(sim.network.line_by_id(id), drafts[id])
		if not message.is_empty():
			return Loc.t("%d 线 · ", "L%d · ") % (int(id) + 1) + message
	return ""


func _apply() -> bool:
	var issue := problem()
	if issue != "":
		_notify(issue, true)
		return false
	var edits := changes()
	if edits.is_empty():
		_notify(Loc.t("没有待应用的改动", "No pending changes"))
		return false
	for edit in edits.values():
		if not Schedule.apply(sim, edit):
			_notify(Loc.t("车队已变，请重新打开调度室", "Fleet changed. Reopen dispatch."), true)
			return false
	book = Journeys.new(sim)
	if not person.is_empty():
		_track(book.locate(person.passenger))
	trial = null
	_switch(TIMETABLE)
	_notify(Loc.t("已应用 %d 条线路的调度方案", "Applied schedules to %d route(s)") % edits.size())
	return true


func _run() -> void:
	if line == null:
		_notify(Loc.t("请先在地图上建一条线路", "Build a route first"), true)
		return
	var issue := problem()
	if issue != "":
		_notify(issue, true)
		return
	trial = Trial.new()
	if not trial.start(sim, Game.city, changes(), Trial.DURATIONS[duration]):
		trial = null
		_notify(Loc.t("无法试运营，请先完成当前线路编辑", "Finish track edits before starting a trial"), true)


func advance() -> void:
	if active and trial != null and not trial.ended:
		trial.advance()


func _span() -> Vector2i:
	if line == null:
		return Vector2i.ZERO
	return line.bounds(spec.sections.get(train_id, Train.FULL))


func _change_span(first: int, last: int) -> void:
	if train_id < 0 or line == null or line.is_loop:
		return
	if first < 0 or first >= last or last >= line.stops.size():
		_notify(Loc.t("起点应在终点之前，请重选", "Start must precede end"), true)
		return
	var section := Train.FULL
	if first != 0 or last != line.stops.size() - 1:
		section = Vector2i(line.stops[first].id, line.stops[last].id)
	spec.sections[train_id] = section
	endpoint = -1
	trial = null


## 从 30 秒实测断面客流和站台积压中，找一段连续的繁忙区间。
func _suggest() -> void:
	if line == null or train_id < 0 or line.is_loop or line.stops.size() < 3 or spec.sections.size() < 2:
		_notify(Loc.t("区间车需要非环线、至少三站两车", "Use an open line with 3+ stops and 2+ trains"), true)
		return
	var span := maxi(1, line.stops.size() / 2)
	var winner := 0
	var best := -1
	for i in line.stops.size() - span:
		var score := 0
		for j in range(i, i + span):
			score += line.traffic(j, sim.elapsed).x * 2 + line.stops[j].waiting.size() + line.stops[j+1].waiting.size()
		if score > best:
			winner = i
			best = score
	if best == 0:
		_notify(Loc.t("尚无断面客流，请手动选择折返站", "No flow sample yet. Choose turnbacks manually."), true)
		return
	if spec.sections[train_id] == Train.FULL and spec.sections.values().count(Train.FULL) == 1:
		_notify(Loc.t("这列车负责全程，请先选一列区间车", "Keep this full train. Select a short train first."), true)
		return
	_change_span(winner, winner + span)


func _select_marker(pos: Vector2) -> void:
	var best := pick_radius
	var selected: Station
	for st in markers:
		var dist := pos.distance_to(markers[st])
		if dist < best:
			best = dist
			selected = st
	if selected == null:
		return
	if tab == TIMETABLE and line != null and line.has_station(selected):
		var idx := line.index_of(selected)
		var span := _span()
		if endpoint == 0:
			_change_span(idx, span.y)
		elif endpoint == 1:
			_change_span(span.x, idx)
	elif tab == JOURNEY:
		if selected.waiting.is_empty():
			_notify(Loc.t("本站暂无候车乘客", "No one waiting at this stop"))
		else:
			_track(book.locate(selected.waiting[0]))


## 每列改过折返站的车占一行，同样的区间车数量也能看清具体变化。
func _comparisons(edits: Dictionary) -> Array:
	var rows := []
	var routes := edits.keys()
	if routes.is_empty() and line != null:
		routes.append(line.id)
	for id in routes:
		var route := sim.network.line_by_id(id)
		var a := Schedule.read(route)
		var b: Dictionary = edits.get(id, a)
		var added := false
		for car in a.sections:
			if a.sections[car] != b.sections[car]:
				rows.append([route, a, b, car])
				added = true
		if not added:
			rows.append([route, a, b, -1])
	return rows


func _cycle(step: int) -> void:
	match tab:
		TIMETABLE:
			if line != null:
				var lines := sim.network.lines
				_set_line(lines[posmod(lines.find(line) + step, lines.size())])
		JOURNEY:
			if not person.is_empty():
				var index: int = person.group.find(person.passenger)
				_track(book.locate(person.group[posmod(index + step, person.group.size())]))
		FLOWS:
			flow_page = posmod(flow_page + step, maxi(1, ceili(flow_rows.size() / float(PAGE))))
			highlight = flow_page * PAGE
		TRIAL:
			compare_page = posmod(compare_page + step, maxi(1, _comparisons(changes()).size()))


func input(event: InputEvent) -> bool:
	var action := ""
	if event is InputEventKey and event.pressed and not event.echo:
		action = nav_key(event)
		if action == "@focus":
			return false
		match event.keycode:
			KEY_ESCAPE, KEY_D: action = "close"
			KEY_Z: action = "redo" if event.shift_pressed else "undo"
			KEY_Y: action = "redo"
			KEY_1, KEY_2, KEY_3, KEY_4: action = "tab%d" % (event.keycode - KEY_1)
			KEY_LEFT: action = "prev"
			KEY_RIGHT: action = "next"
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		focus_key = ""
		action = hit(event.position)
		if action == "" and not confirming and not explaining and not discarding:
			feedback = ""
			var before := _snapshot()
			_select_marker(event.position)
			_remember(before)
			return false
	if action.is_empty():
		return false
	if discarding:
		if action == "discard":
			close()
			return true
		if action in ["dismiss", "close"]:
			discarding = false
			focus_key = ""
			hits.clear()
		return false
	if confirming or explaining:
		if confirming and action == "confirm":
			confirming = false
			focus_key = ""
			if _apply():
				var message := feedback
				close()
				h.show_toast(message)
				return true
		elif action in ["close", "dismiss"]:
			confirming = false
			explaining = false
			focus_key = ""
		return false
	feedback = ""
	if trial != null and not trial.ended:
		if action in ["cancel", "close"]:
			trial = null
			_notify(Loc.t("已停止试运营，原局未变", "Trial stopped. Live game unchanged."))
		return false
	if action == "close":
		if endpoint >= 0:
			endpoint = -1
			return false
		if not changes().is_empty():
			discarding = true
			focus_key = "dismiss"
			hits.clear()
			return false
		close()
		return true
	if action in ["undo","redo"]:
		if tab == TIMETABLE:
			if action == "undo":
				_restore_step(_undo, _redo)
			else:
				_restore_step(_redo, _undo)
		return false
	if action.begins_with("tab"):
		_switch(int(action.substr(3)))
		return false
	if action in ["prev", "next"]:
		_cycle(1 if action == "next" else -1)
		return false
	if action == "watch" and not person.is_empty():
		var watch = h.controls.watch
		watch.set_rider(null if watch.rider == person.passenger else person.passenger)
		if watch.rider != null:
			h.controls.select_station(-1)
		if changes().is_empty():
			close()
			return true
		return false
	if action == "apply":
		var issue := problem()
		if not issue.is_empty():
			_notify(issue, true)
		elif changes().is_empty():
			_notify(Loc.t("没有待应用的改动", "No pending changes"))
		else:
			confirming = true
			focus_key = "dismiss"
		return false
	if action == "why":
		explaining = true
		focus_key = "dismiss"
		return false
	match tab:
		TIMETABLE:
			var before := _snapshot()
			_edit(action)
			_remember(before)
		JOURNEY:
			if action == "trip_page":
				trip_page = posmod(trip_page + 1, maxi(1, ceili(trip.legs.size() / 4.0)))
			elif action.begins_with("rider"):
				_track(book.locate(person.group[int(action.substr(5))]))
		FLOWS:
			if action.begins_with("pair"):
				highlight = int(action.substr(4))
			else:
				if action in ["area", "station"]:
					regional = action == "area"
				if action in ["waiting", "delivered"]:
					waiting = action == "waiting"
				_flows()
		TRIAL:
			if action.begins_with("duration"):
				var choice := int(action.substr(8))
				if choice != duration:
					duration = choice
					if trial != null:
						_run()
			elif action == "start":
				_run()
	return false


func _edit(action: String) -> void:
	if line == null:
		return
	if action in ["car-", "car+"]:
		var ids: Array = spec.sections.keys()
		if not ids.is_empty():
			train_id = ids[posmod(ids.find(train_id) + (1 if action == "car+" else -1), ids.size())]
			endpoint = -1
		return
	var span := _span()
	if action.begins_with("stop"):
		var axis := int(action[4])
		if action.length() == 5:
			endpoint = -1 if endpoint == axis else axis
			return
		span[axis] += 1 if action.ends_with("+") else -1
		_change_span(span.x, span.y)
		return
	trial = null
	match action:
		"reset":
			drafts.clear()
			_set_line(line)
		"full": _change_span(0, line.stops.size() - 1)
		"suggest": _suggest()
		"gap-", "gap+":
			spec.headway = clampi(spec.headway + (1 if action == "gap+" else -1), 0, MetroLine.MAX_HEADWAY)
		"off", "boost", "out", "in":
			spec.peak = action != "off"
			spec.tide = 1 if action == "out" else (-1 if action == "in" else 0)
		"local", "rapid", "custom": spec.service = action
