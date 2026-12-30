extends RefCounted
## 只从地形、线路和合法投放重新开局。永远不读取分享者的分数、时间、队列或模拟快照。
const Work := preload("res://data/workshop.gd")
const T := preload("res://data/shared_terrain.gd")
const History := preload("res://sim/solution_history.gd")
const SEED := 48200
const MAX_SEGMENTS := 1920
const MAX_BENDS := 4096
var sim: Simulation
var ticks := 0
var limit := 0
var done := false
var score := {}
var _bends := 0
var _segments := 0
var _timeline := []
var _cursor := 0
var _total_segments := 0
var _total_bends := 0


## 只有这份设计实际获胜时才保存作者方案。保留快车、编组、折向和绕行。
static func winning_plan(simulation: Simulation) -> Dictionary:
	if simulation.mission == null or simulation.mission.id != "workshop" or not simulation.is_over \
			or not simulation.mission.won or simulation.mission.progress < simulation.mission.spec.goal:
		return {}
	if simulation.solution_history != null:
		return simulation.solution_history.plan()
	return History.layout_of(simulation)


func _line(raw: Variant) -> bool:
	var net := sim.network
	if not raw is Dictionary or raw.size() != 5 or not raw.get("stops") is Array \
			or not raw.get("loop") is bool or not raw.get("fleet") is Array \
			or not raw.get("flips") is Array or not raw.get("bends") is Array:
		return false
	var count: int = raw.stops.size()
	var legs := count if raw.loop else count - 1
	_segments += legs
	if count > net.stations.size() or legs < (3 if raw.loop else 1) or _segments > MAX_SEGMENTS \
			or raw.fleet.size() > sim.inventory_trains + sim.inventory_high_speed \
			or raw.bends.size() + raw.flips.size() > legs or net.available_lines() < 1:
		return false
	var route := net.create_line()
	var seen := {}
	for value in raw.stops:
		if not T.integer(value, 0, net.stations.size() - 1) or seen.has(int(value)):
			return false
		seen[int(value)] = true
		route.stops.append(net.stations[int(value)])
	route.is_loop = raw.loop
	for i in raw.flips:
		if not T.integer(i, 0, legs - 1):
			return false
		var key := LineGeometry.segment_key(route.stops[int(i)].id, route.stops[(int(i)+1) % count].id)
		if route.bend_flips.has(key):
			return false
		route.bend_flips[key] = true
	for item in raw.bends:
		if not item is Array or item.size() != 2 or not T.integer(item[0], 0, legs - 1):
			return false
		var i := int(item[0])
		var a := route.stops[i]
		var b := route.stops[(i + 1) % count]
		var key := LineGeometry.segment_key(a.id, b.id)
		var points := T.unpack(item[1], mini(256, MAX_BENDS - _bends))
		if points.is_empty() or route.detours.has(key) or route.bend_flips.has(key):
			return false
		_bends += points.size()
		var path := PackedVector2Array([a.pos])
		for point in points:
			if not Rect2(Vector2.ZERO, sim.level.world_size).has_point(point):
				return false
			path.append(point)
		path.append(b.pos)
		if not LineGeometry.is_octilinear(path):
			return false
		route.detours[key] = points
	route.rebuild()
	net.touch()
	if not route.geometry.is_drawable() or not net.line_survey(route).allowed(net.available_works(route)):
		return false
	for vehicle in raw.fleet:
		if not vehicle is Array or vehicle.size() != 4 or not vehicle[0] is bool \
				or not T.integer(vehicle[1], 0, mini(sim.inventory_carriages, sim.level.max_carriages)) \
				or not T.integer(vehicle[2], 0, 2400 * 4096) or not T.integer(vehicle[3], 0, 1200 * 4096):
			return false
		var point := Vector2(vehicle[2] / T.SCALE, vehicle[3] / T.SCALE)
		if not sim.place_train(route, point, vehicle[0]):
			return false
		var train: Train = route.trains.back()
		train.carriages = int(vehicle[1])
		train.refresh_capacity()
		sim.inventory_carriages -= train.carriages
	return true


func _new_world(level: LevelData) -> Simulation:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var world := Simulation.new(MetroNetwork.new(level), level, rng)
	world.auto_assign_lines = false
	world.mission.populate(world.network)
	return world


func start(draft: Variant, layout: Variant) -> bool:
	if sim != null or not layout is Dictionary:
		return false
	var d := Work.validated(draft)
	if d.is_empty() or not d.puzzle or not Work.play_error(d).is_empty():
		return false
	var level := LevelData.new()
	Work.source(d).configure(level)
	Work.configure(level, d)
	sim = _new_world(level)
	limit = d.time * 60
	if not layout.has("timeline"):
		return _build(layout) and not layout.routes.is_empty() and sim.mission.condition == ""
	if layout.size() != 1 or not layout.timeline is Array or layout.timeline.is_empty() or layout.timeline.size() > History.CAP:
		return false
	var last := -1
	for step in layout.timeline:
		if not step is Array or step.size() != 4 or not T.integer(step[0], last + 1, limit - 1) \
				or not step[1] is Array or not step[2] is Dictionary or not step[3] is Array:
			return false
		last = int(step[0])
	_timeline = layout.timeline
	return _due()


func _build(layout: Dictionary) -> bool:
	if layout.size() != 2 or not layout.get("routes") is Array or not layout.get("hubs") is Array \
			or layout.routes.size() > sim.level.start_lines or layout.hubs.size() > sim.inventory_interchanges:
		return false
	_segments = 0
	_bends = 0
	for id in layout.hubs:
		if not T.integer(id, 0, sim.network.stations.size() - 1) or not sim.place_interchange(sim.network.stations[int(id)]):
			return false
	for row in layout.routes:
		if not _line(row):
			return false
	_total_segments += _segments
	_total_bends += _bends
	sim.mission.refresh(sim.network)
	return _total_segments <= 16384 and _total_bends <= 24576


func _due() -> bool:
	if _cursor >= _timeline.size() or _timeline[_cursor][0] != ticks:
		return true
	var step: Array = _timeline[_cursor]
	_cursor += 1
	var active := sim
	sim = _new_world(active.level)
	var accepted := _build(step[2]) and History.apply(active, sim, step)
	sim = active
	return accepted


## 每帧分批复算，校验过程中可以取消。时间来自固定步数，与真实帧率无关。
func advance(steps := 160, usec := 5500) -> void:
	if sim == null or done:
		return
	var until := Time.get_ticks_usec() + usec
	for i in steps:
		if not _due():
			done = true
			return
		sim.tick(Simulation.STEP)
		ticks += 1
		if sim.is_over or ticks >= limit:
			done = true
			if sim.mission.won and _cursor == _timeline.size():
				score = {"ticks": ticks, "delivered": sim.mission.progress, "stars": sim.mission.stars}
			break
		if Time.get_ticks_usec() >= until:
			break
