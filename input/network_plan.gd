extends RefCounted
## 蓝图只持有站点引用和候选测量结果。确认前不创建线路、不调车、不占库存。
const Planner := preload("res://model/route_planner.gd")
var editor: LineEditor
var net: MetroNetwork
var sim: Simulation
var rows := []
var selected := 0
var candidates: Array[TerrainSurvey] = []
var reserve := Vector2i.ZERO
var strategy := -1
var _version := -1
var _serial := 0
var _steps := []
var _future := []
var _edited := 0


func _init(owner: LineEditor) -> void:
	editor = owner
	net = editor.network
	sim = editor.simulation
	_version = net.version
	_serial = net.next_line_id
	reserve = net.reserve
	strategy = net.strategy
	for line in net.lines:
		if line.id == editor.focus_id:
			selected = rows.size()
		rows.append({"id": line.id, "color": line.color, "stops": line.stops.duplicate(),
			"loop": line.is_loop, "plan": net.route_survey(line.stops, line.is_loop, line.bend_flips, line.detours),
			"policy": -1, "original": line})
	if rows.is_empty():
		_blank()
	_refresh(false)


func current() -> Dictionary:
	return rows[selected]


func _blank() -> void:
	var stops: Array[Station] = []
	selected = rows.size()
	rows.append({"id": _serial, "color": net.pick_color(rows), "stops": stops, "loop": false,
		"plan": null, "policy": maxi(0, strategy), "original": null})
	_serial += 1


func _capture() -> Array:
	return [rows.duplicate(true),selected,reserve,strategy,_serial,_edited]


func _keep() -> void:
	_future.clear()
	_steps.append(_capture())
	_edited += 1
	if _steps.size() > 96:
		_steps.pop_front()


func changed() -> bool:
	return _edited > 0


func undo() -> void:
	_swap(_steps,_future)


func redo() -> void:
	_swap(_future,_steps)


func _swap(source: Array, target: Array) -> void:
	if source.is_empty():
		return
	target.append(_capture())
	var step: Array = source.pop_back()
	rows = step[0]
	selected = step[1]
	reserve = step[2]
	strategy = step[3]
	_serial = step[4]
	_edited = step[5]
	_refresh(false)


func add_route() -> bool:
	for i in rows.size():
		if rows[i].stops.size() < 2:
			select(i)
			return false
	if not net.level.unlimited and rows.size() >= net.level.start_lines:
		return false
	_keep()
	_blank()
	candidates.clear()
	return true


func select(index: int) -> void:
	selected = posmod(index, rows.size())
	_refresh(false)


func remove_route() -> void:
	_keep()
	rows.remove_at(selected)
	if rows.is_empty():
		_blank()
	selected = mini(selected, rows.size() - 1)
	_refresh(false)


func visit(st: Station) -> bool:
	var row := current()
	if row.loop or st == null or not net.stations.has(st):
		return false
	if row.stops.has(st):
		if row.stops.size() >= 3 and row.stops[0] == st:
			toggle_loop()
			return true
		return false
	_keep()
	row.stops.append(st)
	_refresh(true)
	return true


func toggle_loop() -> void:
	var row := current()
	if row.stops.size() >= 3:
		_keep()
		row.loop = not row.loop
		_refresh(true)


func shorten() -> void:
	var row := current()
	if row.loop:
		toggle_loop()
	elif not row.stops.is_empty():
		_keep()
		row.stops.pop_back()
		_refresh(true)


func adjust(axis: int, delta: int) -> void:
	if net.level.unlimited:
		return
	var cap := Vector2i(net.level.start_bridges, net.level.start_tunnels)
	var n := clampi(reserve[axis] + delta, 0, cap[axis])
	if reserve[axis] != n:
		_keep()
		reserve[axis] = n
		_refresh(current().policy >= 0)


func use_default() -> void:
	if strategy != -1:
		_keep()
		strategy = -1


func choose(policy: int) -> void:
	if policy < 0 or policy >= Planner.NAMES.size() or (strategy == policy and current().policy == policy):
		return
	_keep()
	current().policy = policy
	if not candidates.is_empty():
		current().plan = candidates[policy]
	strategy = policy


func total() -> Vector2i:
	return Vector2i(1000000, 1000000) if net.level.unlimited else Vector2i(net.level.start_bridges, net.level.start_tunnels)


func used(exclude := -1) -> Vector2i:
	var cost := Vector2i.ZERO
	for i in rows.size():
		if i != exclude and rows[i].plan != null:
			cost += rows[i].plan.cost()
	return cost


func _refresh(apply: bool) -> void:
	candidates.clear()
	var row := current()
	var stops: Array[Station] = row.stops
	if stops.size() < 2:
		row.plan = null
		return
	var budget := total() - reserve - used(selected)
	var changes := range(stops.size() if row.loop else stops.size() - 1)
	candidates = editor.planner.compare(stops, row.loop, {}, {}, budget, changes)
	if not apply:
		return
	if row.policy < 0:
		row.policy = maxi(0, strategy)
	if not candidates.is_empty():
		row.plan = candidates[row.policy]
	else:
		# 保留红色草稿，玩家可以减少预留、先改其他线或撤回末站。
		row.plan = net.plan_route(stops, row.loop, {}, budget.max(Vector2i.ZERO), changes)


func quote(plan: TerrainSurvey) -> int:
	return sim.construction_delta(current().original, plan) if sim != null else 0


func _capital(row: Dictionary) -> int:
	var original: MetroLine = row.original
	var capital := original.capital if original != null else 0
	if sim != null:
		capital += sim.construction_delta(original, row.plan)
	return capital


func balance() -> int:
	var due := 0
	for row in rows:
		if row.plan != null:
			due += _capital(row)
	for line in net.lines:
		due -= line.capital
	return due


func error() -> String:
	if editor.is_busy() or net.version != _version:
		return Loc.t("路网已有变动，请重新打开蓝图", "Network changed. Reopen plans.")
	var built := 0
	for i in rows.size():
		var row: Dictionary = rows[i]
		if row.stops.is_empty() and row.original == null:
			continue
		if row.stops.size() < 2 or row.plan == null:
			return Loc.t("%d 线还需至少两站", "Line %d needs two stops") % (row.id + 1)
		built += 1
		var reason: String = row.plan.obstruction(net.level, (total() - reserve - used(i)).max(Vector2i.ZERO))
		if not reason.is_empty():
			return Loc.t("%d 线 · ", "Line %d · ") % (row.id + 1) + reason
	if not net.level.unlimited and built > net.level.start_lines:
		return Loc.t("没有可用的线路了", "No spare lines")
	if sim != null and balance() > sim.coins:
		return Loc.t("施工还差 %d 金币", "Short by %d coins") % (balance() - sim.coins)
	return ""


## 将全部变更转成编辑器的一次事务，走原有旧线收尾、退款、撤销与建设回放。
func commit() -> String:
	var reason := error()
	if reason != "":
		return reason
	var before := editor._snapshot()
	var after := {"lines": [], "capital": 0}
	var next_id := net.next_line_id
	for row in rows:
		if row.plan == null:
			continue
		var entry := {}
		for previous in before.lines:
			if previous.id == row.id:
				entry = previous.duplicate(true)
				break
		if entry.is_empty():
			entry = {"id": row.id, "color": row.color, "color_slot": net.level.line_colors.find(row.color),
				"service": "local", "skip_ids": PackedInt32Array(), "peak_enabled": false, "tide": 0, "headway": 0, "sections": {}, "loop_seam": -1}
			next_id = maxi(next_id, row.id + 1)
		entry.stops = []
		for st in row.stops:
			entry.stops.append(st.id)
		entry.loop = row.loop
		if not row.loop:
			entry.loop_seam = -1
		elif not entry.stops.has(entry.loop_seam):
			entry.loop_seam = entry.stops[0]
		entry.flips = row.plan.flips
		entry.detours = row.plan.detours
		entry.capital = _capital(row)
		after.lines.append(entry)
		after.capital += entry.capital
	if sim != null:
		reason = editor._history_restriction(after)
		if reason != "":
			return reason
	net.reserve = reserve
	net.strategy = strategy
	if before != after:
		editor._push_undo()
		net.next_line_id = next_id
		editor._apply_snapshot(after)
		editor._commit_undo()
		editor._request_redraw()
	return ""
