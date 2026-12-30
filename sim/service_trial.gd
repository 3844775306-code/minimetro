extends RefCounted
## 从同一个内存存档恢复两套运营副本。第三份只抽取客流，不运营、不更新片区，
## 使两套调度接到同一时刻、同一出发站、同一目的地的乘客，且对象互相独立。
const Schedule := preload("res://sim/schedule.gd")
const DURATIONS := [24, 72, 168]
var worlds: Array[Simulation] = []
var results := []
var demand: Simulation
var elapsed_ticks := 0
var target_ticks := 0
var arrivals := 0
var ended := false
var stopped := -1
var _opening := []
var _queues := PackedFloat64Array([0.0, 0.0])
var _expenses := PackedFloat64Array([0.0, 0.0])


static func _copy_level(source: LevelData) -> LevelData:
	# Resource.duplicate 只复制导出项，会丢失山地、禁建区与城市参数。
	var level := LevelData.new()
	for property in source.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var value: Variant = source.get(property.name)
			level.set(property.name, value.duplicate(true) if value is Array or value is Dictionary else value)
	level.no_station_spawn = true
	return level


func start(live: Simulation, city: CityMap, edits: Dictionary, seconds: int) -> bool:
	if not live.is_development() or live.is_over or live.week_pending or not worlds.is_empty() \
			or city == null or not seconds in DURATIONS:
		return false
	var config := RunConfig.campaign() if live.level.campaign else RunConfig.development()
	var data := NetworkCheckpoint.capture(live, config, city, live.rng.seed, 1.0)
	if data.is_empty():
		return false
	for i in 3:
		var level := _copy_level(live.level)
		var copy := Simulation.new(MetroNetwork.new(level), level, RandomNumberGenerator.new())
		if not NetworkCheckpoint.restore(copy, data):
			worlds.clear()
			return false
		if copy.story != null:
			copy.story.rehearsal = true
		copy.auto_spawn = false
		copy.auto_assign_lines = live.auto_assign_lines
		if i == 2:
			demand = copy
			for station in demand.network.stations:
				station.waiting.clear()
			break
		if i == 1:
			for spec in edits.values():
				if not Schedule.apply(copy, spec):
					worlds.clear()
					return false
		worlds.append(copy)
		_opening.append({"boarded": copy.ops.boardings, "delivered": copy.delivered, "fare": copy.coins_earned})
	target_ticks = seconds * 60
	return true


func _spawn_pair() -> void:
	demand.elapsed += Simulation.STEP
	var count := demand.ops.generated
	demand.city.events.sync(demand.network, demand.elapsed)
	demand._update_spawns(Simulation.STEP)
	if count == demand.ops.generated:
		return
	for station in demand.network.stations:
		if station.waiting.is_empty():
			continue
		var p: Passenger = station.waiting.pop_back()
		arrivals += 1
		for world in worlds:
			var same := Passenger.new(p.target_shape, p.spawn_time, p.origin_pos)
			same.destination_id = p.destination_id
			world.network.stations[station.id].waiting.append(same)
			world.ops.generated += 1
		return


## 主线程限时分批执行。中止随时丢弃副本，不写任何存档或成就。
func advance(max_steps := 120, microseconds := 6500) -> void:
	if ended or worlds.size() != 2:
		return
	var deadline := Time.get_ticks_usec() + microseconds
	for i in max_steps:
		_spawn_pair()
		for j in 2:
			var world := worlds[j]
			_queues[j] += world.network.total_waiting() * Simulation.STEP
			world.tick(Simulation.STEP)
			var cost := 0
			for line in world.network.lines:
				cost += Operations.weekly_cost(line)
			_expenses[j] += cost * Simulation.STEP / maxf(1.0, world.level.week_seconds)
			if world.is_over:
				stopped = j if stopped < 0 else 2
		elapsed_ticks += 1
		if elapsed_ticks >= target_ticks or stopped >= 0:
			_finish()
			return
		if microseconds > 0 and Time.get_ticks_usec() >= deadline:
			return


func _finish() -> void:
	ended = true
	for i in 2:
		var world := worlds[i]
		var waiting := world.network.total_waiting()
		var fare: int = world.coins_earned - _opening[i].fare
		# 窗口内的候车人秒除以候车次数。期末没上车的人也占分母和候车时间。
		var attempts: int = world.ops.boardings - _opening[i].boarded + waiting
		results.append({"wait": _queues[i] / maxi(1, attempts), "attempts": attempts,
			"delivered": world.delivered - _opening[i].delivered, "waiting": waiting,
			"fare": fare, "expense": _expenses[i], "net": fare - _expenses[i]})
