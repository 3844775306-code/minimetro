extends RefCounted
## 调度方案仅含站号、车号与数值，可安全地应用到同一存档的独立副本。


static func read(line: MetroLine) -> Dictionary:
	var spans := {}
	for train in line.trains:
		if not train.peak_extra and not train.relocating and not train.legacy_active:
			spans[train.id] = train.section
	return {"id": line.id, "sections": spans, "headway": line.headway, "tide": line.tide,
		"peak": line.peak_enabled, "service": line.service}


static func error(line: MetroLine, spec: Dictionary) -> String:
	if line == null or line.id != spec.id or line.stops.size() < 2:
		return Loc.t("线路不可用", "Route unavailable")
	if spec.headway < 0 or spec.headway > MetroLine.MAX_HEADWAY or spec.tide not in [-1, 0, 1] \
			or spec.service not in MetroLine.SERVICES or (spec.tide != 0 and (line.is_loop or not spec.peak)):
		return Loc.t("请检查发车间隔和潮汐方向", "Check headway and peak direction")
	var full := false
	var seen := 0
	for train in line.trains:
		if train.relocating or train.peak_extra or train.legacy_active:
			continue
		seen += 1
		if not spec.sections.has(train.id):
			return Loc.t("车队已变化，请重选", "Fleet changed. Select again.")
		var section: Vector2i = spec.sections[train.id]
		if section == Train.FULL:
			full = true
			continue
		var span := line.bounds(section)
		if line.is_loop or span.x < 0 or span.x >= span.y or span == Vector2i(0, line.stops.size() - 1):
			return Loc.t("区间车需要两个不同的折返站", "Select two distinct turnback stops")
	if spec.sections.size() != seen:
		return Loc.t("调车或收尾中的列车暂不排班", "Wait for trains to finish moving")
	if seen > 0 and not full:
		return Loc.t("至少保留一列全程车，保障两端车站", "Keep a full-route train to serve both ends")
	return ""


static func apply(sim: Simulation, spec: Dictionary) -> bool:
	if not sim.is_development():
		return false
	var line := sim.network.line_by_id(spec.id)
	if not error(line, spec).is_empty():
		return false
	if spec == read(line):
		return true
	line.service = spec.service
	line.peak_enabled = spec.peak
	line.tide = spec.tide
	line.headway = spec.headway
	if line.headway == 0:
		line.departures.clear()
	for train in line.trains:
		if not spec.sections.has(train.id):
			continue
		var section: Vector2i = spec.sections[train.id]
		if section != train.section:
			train.section = section
			recheck_stop(train, line)
	sync_priority(line, sim.peak_direction())
	sim.routing.version = -1
	return true


## 不瞬移。停站列车先丢弃未发生的上下车预约，下一帧用新交路重新判断。
## 在途列车开到下一站，若不在新交路内则正常下客并空驶至区间。
static func recheck_stop(train: Train, line: MetroLine) -> void:
	train.ready_since = -1.0
	if train.state == Train.State.DWELL and not train.relocating and not train.legacy_active:
		train.stop_actions.clear()
		line.stops[train.stop_index].boarding = false
		train.target_index = train.stop_index
		train.target_dist = train.dist
		train.state = Train.State.MOVING
		train.dwell_left = 0.0


static func sync_priority(line: MetroLine, peak: int) -> bool:
	var priority := 0
	if peak and line.tide != 0 and line.peak_enabled and not line.is_loop:
		for train in line.trains:
			if not train.peak_extra and not train.relocating and not train.legacy_active and train.section == Train.FULL:
				priority = line.tide * peak
				break
	if line.priority == priority:
		return false
	line.priority = priority
	return true


## 唯一全程车改线或调走时，提升另一列车为全程，避免边缘车站被永久漏掉。
static func ensure_full(line: MetroLine) -> bool:
	var replacement: Train
	for train in line.trains:
		if train.relocating or train.legacy_active or train.peak_extra:
			continue
		if train.section == Train.FULL:
			return false
		if replacement == null or train.id < replacement.id:
			replacement = train
	if replacement == null:
		return false
	replacement.section = Train.FULL
	recheck_stop(replacement, line)
	return true


## 同一站台同向发车按到达可发条件的时间排队，同时就绪按车号排。
static func held(train: Train, line: MetroLine, now: float) -> bool:
	if not line.control_point(train.stop_index):
		return false
	var direction := line.departure_direction(train, train.stop_index, train.dir)
	if not line.carries(train, train.stop_index, direction) or line.skips(train, train.stop_index):
		return false
	if train.ready_since < 0:
		train.ready_since = now
	if line.hold_time(train, train.stop_index, now) > 0.00001:
		return true
	for other in line.trains:
		if other == train or other.legacy_active or other.relocating or other.ready_since < 0.0 \
				or other.state != Train.State.DWELL or other.stop_index != train.stop_index:
			continue
		if other.ready_since > train.ready_since or (other.ready_since == train.ready_since and other.id > train.id):
			continue
		if line.departure_direction(other, other.stop_index, other.dir) == direction:
			return true
	return false
