extends RefCounted
## 作者解法只记录实际参与运营的线路、车辆和投放操作。消息按照固定模拟步排序。
## 不写入乘客、列车运动状态、随机序列、库存余额或计分状态。
const T := preload("res://data/shared_terrain.gd")
const CAP := 160
const MAX_ID := 1000000
var steps := []
var _revision := -1
var _orders := []
var _overflow := false


static func layout_of(simulation: Simulation) -> Dictionary:
	var layout := {"routes": [], "hubs": []}
	for st in simulation.network.stations:
		if st.is_hub():
			layout.hubs.append(st.id)
	for line in simulation.network.lines:
		if line.stops.size() < 2:
			continue
		var row := {"stops": [], "loop": line.is_loop, "flips": [], "bends": [], "fleet": []}
		for st in line.stops:
			row.stops.append(st.id)
		for i in range(line.stops.size() if line.is_loop else line.stops.size() - 1):
			var key := LineGeometry.segment_key(line.stops[i].id, line.stops[(i + 1) % line.stops.size()].id)
			if line.detours.has(key):
				row.bends.append([i, T.points(line.detours[key])])
			elif line.bend_flips.has(key):
				row.flips.append(i)
		for train in line.trains:
			var p := train.deployment.clamp(Vector2.ZERO, simulation.level.world_size)
			row.fleet.append([train.high_speed, train.carriages, roundi(p.x * T.SCALE), roundi(p.y * T.SCALE)])
		layout.routes.append(row)
	return layout


func mark() -> void:
	_revision = -1


func move(train: Train, target: MetroLine, point: Vector2) -> void:
	mark()
	var p := point.clamp(Vector2.ZERO, Vector2(2400,1200))
	_orders.append([train.id, target.id, roundi(p.x * T.SCALE), roundi(p.y * T.SCALE)])


func sample(sim: Simulation) -> void:
	if _overflow or _revision == sim.network.version:
		return
	_revision = sim.network.version
	var ids := []
	for line in sim.network.lines:
		if line.stops.size() < 2:
			continue
		var units := []
		for train in line.trains:
			units.append(train.id)
		ids.append([line.id, units])
	if ids.is_empty() and steps.is_empty():
		_orders.clear()
		return
	var layout := layout_of(sim)
	if not steps.is_empty() and _orders.is_empty() and steps.back()[1] == ids and steps.back()[2] == layout:
		return
	if steps.size() >= CAP:
		_overflow = true
		steps.clear()
		return
	steps.append([roundi(sim.elapsed / Simulation.STEP) - 1, ids, layout, _orders])
	_orders = []


func plan() -> Dictionary:
	if _overflow or steps.is_empty():
		return {}
	if steps.size() == 1 and steps[0][0] == 0 and steps[0][3].is_empty():
		return steps[0][2]
	return {"timeline": steps}


## 先用空白路网校验一整次施工的资源上限和全部几何。再把改动应用到运营中的副本。
## 新旧线路同号时保留原有列车，让列车按正常改线规则先跑完旧线。
static func _reshape(world: Simulation, route: MetroLine, source: MetroLine) -> void:
	var stops: Array[Station] = []
	for stop in source.stops:
		stops.append(world.network.stations[stop.id])
	if route.stops == stops and route.is_loop == source.is_loop and route.bend_flips == source.bend_flips \
			and route.detours == source.detours:
		return
	route.edit_legacy_valid = route.stops.size() >= 2 and route.geometry.is_drawable()
	if route.edit_legacy_valid:
		route.edit_legacy_stops = route.stops.duplicate()
		route.edit_legacy_geometry = route.geometry.clone()
		route.edit_legacy_flips = route.bend_flips.duplicate()
		route.edit_legacy_detours = route.detours.duplicate()
	route.stops = stops
	route.is_loop = source.is_loop
	route.bend_flips = source.bend_flips
	route.detours = source.detours
	route.rebuild()
	world.on_line_edited(route)


static func _routes(world: Simulation, fresh: Simulation, tags: Array) -> bool:
	var live := {}
	for i in tags.size():
		var entry: Variant = tags[i]
		if not entry is Array or entry.size() != 2 or not T.integer(entry[0], 0, MAX_ID) \
				or not entry[1] is Array or entry[1].size() != fresh.network.lines[i].trains.size() \
				or live.has(int(entry[0])):
			return false
		live[int(entry[0])] = true
	var net := world.network
	for line in net.lines.duplicate():
		if not live.has(line.id):
			world.cancel_line(line, false)
	var after: Array[MetroLine] = []
	for i in tags.size():
		var id := int(tags[i][0])
		var route := net.line_by_id(id)
		if route == null:
			route = MetroLine.new(id, fresh.network.lines[i].color)
			net.next_line_id = maxi(net.next_line_id, id + 1)
		_reshape(world, route, fresh.network.lines[i])
		after.append(route)
	net.lines.assign(after)
	net.touch()
	return true


static func _fleet(world: Simulation, fresh: Simulation, tags: Array, vehicles: Dictionary) -> bool:
	var left := {}
	for line in world.network.lines:
		for train in line.trains:
			left[train.id] = train
	var spare := world.inventory_carriages
	for i in tags.size():
		var line := world.network.lines[i]
		for j in tags[i][1].size():
			var raw: Variant = tags[i][1][j]
			if not T.integer(raw, 0, MAX_ID) or vehicles.has(int(raw)):
				return false
			var id := int(raw)
			var spec := fresh.network.lines[i].trains[j]
			var train: Train = left.get(id)
			if train == null:
				if not world.place_train(line, spec.deployment, spec.high_speed):
					return false
				train = line.trains.back()
				train.id = id
				world._train_id = maxi(world._train_id, id + 1)
			elif not line.trains.has(train) or train.high_speed != spec.high_speed:
				# 既有列车必须走完真实调车过程，不能借用下个节点瞬移。
				return false
			left.erase(id)
			spare += train.carriages - spec.carriages
			train.carriages = spec.carriages
			train.refresh_capacity()
			if train.riders.size() > train.capacity:
				return false
			vehicles[id] = train
	if not left.is_empty() or spare < 0 or spare > world.inventory_carriages:
		return false
	world.inventory_carriages = spare
	return true


static func apply(world: Simulation, fresh: Simulation, step: Array) -> bool:
	var tags: Array = step[1]
	if tags.size() != fresh.network.lines.size() or not _routes(world, fresh, tags):
		return false
	var vehicles := {}
	if not _fleet(world, fresh, tags, vehicles):
		return false
	for stop in fresh.network.stations:
		var old := world.network.stations[stop.id]
		if not stop.is_hub() and old.is_hub():
			return false
		if stop.is_hub() and not old.is_hub() and not world.place_interchange(old):
			return false
	if step[3].size() > vehicles.size():
		return false
	for order in step[3]:
		if not order is Array or order.size() != 4 or not T.integer(order[0], 0, MAX_ID) \
				or not T.integer(order[1], 0, MAX_ID) or not T.integer(order[2], 0, 2400 * 4096) \
				or not T.integer(order[3], 0, 1200 * 4096) or not vehicles.has(int(order[0])):
			return false
		var train: Train = vehicles[int(order[0])]
		var target := world.network.line_by_id(int(order[1]))
		var point := Vector2(order[2]/T.SCALE, order[3]/T.SCALE)
		if not world.request_train_relocation(train, world.network.line_by_id(train.line_id), target, point):
			return false
	world.mission.refresh(world.network)
	return true
