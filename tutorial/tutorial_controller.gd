class_name TutorialController
extends RefCounted
## 新手教程状态机：基础操作 → 改线/环线 → 第二条线/过河/换乘。
## 只读取现有网络/模拟状态，不修改游戏规则；通过正常接口增发资源。

signal step_changed(index: int)
signal finished

const TOTAL_STEPS := 12

var network: MetroNetwork
var simulation: Simulation
var step := 0
var active := false
var completed := false

var station_a: Station
var station_b: Station
var station_c: Station
var station_d: Station
var station_e: Station
var seed_station: Station
var seed_target: int = Shape.Kind.CIRCLE


func setup(net: MetroNetwork, sim: Simulation, a: Station, b: Station,
		c: Station) -> void:
	network = net
	simulation = sim
	station_a = a
	station_b = b
	station_c = c
	station_d = null
	station_e = null
	step = 0
	active = true
	completed = false
	seed_station = null
	# 教程不允许自动配车，否则第 2/8 步会被系统直接完成
	simulation.auto_assign_lines = false


func update() -> void:
	if not active or completed or network == null or simulation == null:
		return
	var advance := false
	match step:
		0:
			advance = _has_line_with_stops(2)
		1:
			advance = _has_line_with_stops(3)
		2:
			advance = _has_train_on_line()
		3:
			advance = _has_carriage()
		4:
			advance = simulation.delivered >= 1
		5:
			advance = _has_line_with_stops(4)
		6:
			advance = station_d != null and not _station_on_any_line(station_d)
		7:
			advance = _has_loop()
		8:
			advance = _second_line() != null
		9:
			advance = _second_line() != null and not _second_line().trains.is_empty()
		10:
			advance = simulation.delivered >= 2
		11:
			advance = not simulation.week_pending
	if advance:
		_advance()


func _advance() -> void:
	step += 1
	match step:
		2:
			simulation.inventory_trains += 1
		3:
			simulation.inventory_carriages += 1
		4:
			_seed_first_passenger()
		5:
			_add_station_d()
		8:
			_add_station_e()
		9:
			simulation.inventory_trains += 1
		10:
			_seed_transfer_passenger()
	if step >= TOTAL_STEPS:
		completed = true
		active = false
		finished.emit()
	else:
		step_changed.emit(step)


func _has_line_with_stops(count: int) -> bool:
	for line in network.lines:
		if line.stops.size() >= count and line.geometry.is_drawable():
			return true
	return false


func _has_train_on_line() -> bool:
	for line in network.lines:
		if not line.trains.is_empty():
			return true
	return false


func _has_carriage() -> bool:
	for line in network.lines:
		for train in line.trains:
			if train.carriages > 0:
				return true
	return false


func _has_loop() -> bool:
	for line in network.lines:
		if line.is_loop and line.stops.size() >= 3:
			return true
	return false


func _station_on_any_line(station: Station) -> bool:
	for line in network.lines:
		if line.stops.has(station):
			return true
	return false


## 第二条线必须同时经过 B 与河对岸的 E。
func _second_line() -> MetroLine:
	if station_b == null or station_e == null:
		return null
	for line in network.lines:
		if line.stops.size() >= 2 and line.stops.has(station_b) \
				and line.stops.has(station_e):
			return line
	return null


func _add_station_d() -> void:
	if station_d != null:
		return
	station_d = network.add_station(Vector2(850, 780), Shape.Kind.PLUS)
	network.touch()


## 第二条线前解锁：多一条线路额度 + 一个桥梁额度 + 河对岸车站 E。
func _add_station_e() -> void:
	if station_e == null:
		station_e = network.add_station(Vector2(1700, 500), Shape.Kind.DIAMOND)
		simulation.level.start_lines = maxi(simulation.level.start_lines, 2)
		simulation.level.start_bridges = maxi(simulation.level.start_bridges, 1)
		network.touch()


## 第 4 步：当前线路首站 → 第二站形状，保证能送达。
func _seed_first_passenger() -> void:
	if network.lines.is_empty():
		return
	var line: MetroLine = network.lines[0]
	if line.stops.size() < 2:
		return
	seed_station = line.stops[0]
	seed_target = line.stops[1].shape
	for i in range(1, line.stops.size()):
		if line.stops[i].shape != seed_station.shape:
			seed_target = line.stops[i].shape
			break
	seed_station.waiting.append(Passenger.new(seed_target, simulation.elapsed, seed_station.pos))
	simulation.ops.generated += 1


## 第 10 步：C 站 → 对岸 E 站，必须经 B 换乘。
func _seed_transfer_passenger() -> void:
	if station_c == null or station_e == null:
		return
	seed_station = station_c
	seed_target = station_e.shape
	station_c.waiting.append(Passenger.new(seed_target, simulation.elapsed, station_c.pos))
	simulation.ops.generated += 1


func title() -> String:
	match step:
		0:
			return Loc.t("画一条线路", "Draw a line")
		1:
			return Loc.t("接入第三座车站", "Connect the third station")
		2:
			return Loc.t("把列车放上线路", "Put a train on the line")
		3:
			return Loc.t("给列车加挂车厢", "Add a carriage")
		4:
			return Loc.t("送达第一位乘客", "Deliver one passenger")
		5:
			return Loc.t("插入第四座车站", "Insert the fourth station")
		6:
			return Loc.t("拆掉一座车站", "Remove a station")
		7:
			return Loc.t("把线路闭合成环线", "Close the loop")
		8:
			return Loc.t("跨河建第二条线", "Build a second line across the river")
		9:
			return Loc.t("给第二条线发车", "Put a train on line 2")
		10:
			return Loc.t("完成一次换乘", "Make one transfer")
		11:
			return Loc.t("选择一张升级卡", "Choose an upgrade")
		_:
			return Loc.t("教程完成", "Tutorial complete")


func body() -> String:
	match step:
		0: return Loc.t("按住圆形站，拖到方形站后松手。", "Drag from the circle to the square.")
		1: return Loc.t("把线路末端的小圆柄拖到剩下的车站。", "Drag an end handle to the remaining stop.")
		2: return Loc.t("把底栏的列车拖到刚画好的线路上。", "Drag a train from the bottom bar onto your route.")
		3: return Loc.t("把底栏的车厢拖到列车上。", "Drag a carriage from the bottom bar onto the train.")
		4: return Loc.t("小图形代表目的地。让列车把乘客送到同形状的站。", "The small symbol shows the rider’s destination.")
		5: return Loc.t("按住一段线路，拖到新出现的十字站后松手。", "Pull a segment onto the new cross-shaped stop.")
		6: return Loc.t("按住十字站旁的线段，拖到十字站并停留。", "Drag a nearby segment onto the cross and hold.")
		7: return Loc.t("从线路末端的小圆柄拖回另一端的车站。", "Drag one end handle to the opposite stop.")
		8: return Loc.t("从河对岸的菱形站画第二条线，接到方形站。", "Draw from the diamond across the river to the square.")
		9: return Loc.t("把底栏的新列车拖到第二条线路上。", "Drag a new train from the bottom bar to line 2.")
		10: return Loc.t("三角站的乘客会在方形站换乘，前往对岸的菱形站。", "Watch a rider transfer at the square to reach the diamond.")
		11: return Loc.t("每周会暂停发放奖励，选择一项升级。", "Choose a weekly upgrade to resume service.")
		_: return Loc.t("已完成全部教程。", "All lessons complete.")


func hint() -> String:
	match step:
		0: return Loc.t("线路至少需要两座车站。", "A route needs at least two stops.")
		1: return Loc.t("也可以把线段拖到车站上来插站。", "You can also pull a segment onto a stop.")
		2: return Loc.t("列车会自动接送乘客。", "Trains pick up and drop off riders automatically.")
		3: return Loc.t("每节车厢增加 6 个座位。", "Each carriage adds six seats.")
		4: return Loc.t("等待第一位乘客抵达。", "Wait for the first rider to arrive.")
		5: return Loc.t("也可以从端点延长线路。", "Extending an end works too.")
		6: return Loc.t("等红色进度环填满再松手。", "Release when the red ring fills.")
		7: return Loc.t("闭环后，列车会沿原来的方向绕行。", "Trains keep their direction on a loop.")
		8: return Loc.t("已增加一条线路和一座桥，过河会自动用桥。", "One new route and one bridge are ready.")
		9: return Loc.t("共用一座站就能换乘，无需升级。", "A shared stop allows transfers without an upgrade.")
		10: return Loc.t("等待换乘的乘客抵达。", "Wait for the transfer to finish.")
		11: return Loc.t("升级后就能继续运营。", "Service resumes after you choose.")
		_: return ""


func highlights() -> Array[Vector2]:
	var result: Array[Vector2] = []
	match step:
		0:
			if station_a != null:
				result.append(station_a.pos)
			if station_b != null:
				result.append(station_b.pos)
		1:
			for st in [station_a, station_b, station_c]:
				if st != null and not _station_on_any_line(st):
					result.append(st.pos)
		4:
			if seed_station != null:
				result.append(seed_station.pos)
		5:
			if station_d != null:
				result.append(station_d.pos)
		6:
			if station_d != null:
				result.append(station_d.pos)
		7:
			if network != null and not network.lines.is_empty() \
					and not network.lines[0].stops.is_empty():
				result.append(network.lines[0].stops[0].pos)
		8:
			if station_b != null:
				result.append(station_b.pos)
			if station_e != null:
				result.append(station_e.pos)
		10:
			if station_c != null:
				result.append(station_c.pos)
			if station_e != null:
				result.append(station_e.pos)
	return result


func skip() -> void:
	active = false
