extends RefCounted
## 一次提交一条增量。站点只追加，线路按 id 更新或移除。
## 不持有 Station、MetroLine 或视图节点，纯值记录可以随续局保存。
var entries := []
var _current := {}
var _station_count := 0
var _revision := -1
var _cursor := -1
var _stops := []
var _lines := {}
var _snapshots := {}


func capture(net: MetroNetwork, time: float) -> bool:
	if net.version == _revision:
		return false
	_revision = net.version
	var stops := []
	for i in range(_station_count, net.stations.size()):
		var st := net.stations[i]
		stops.append([st.pos, st.shape])
	_station_count = net.stations.size()
	var changed := []
	var live := {}
	var removed := PackedInt32Array()
	for line in net.lines:
		if line.stops.size() < 2 or not line.geometry.is_drawable():
			continue
		var ids := PackedInt32Array()
		for st in line.stops:
			ids.append(st.id)
		var record := [line.id, line.color, line.geometry.track().points, ids, line.is_loop]
		live[line.id] = record
		if _current.get(line.id, []) != record:
			changed.append(record)
	for id in _current:
		if not live.has(id):
			removed.append(id)
	_current = live
	if not entries.is_empty() and stops.is_empty() and changed.is_empty() and removed.is_empty():
		return false
	entries.append({"time": time, "stops": stops, "up": changed, "gone": removed})
	return true


func restore(saved: Array) -> void:
	entries = saved.duplicate(true)
	_revision = -1
	_cursor = -1
	_snapshots.clear()
	_current = {}
	_lines = {}
	_stops = []
	if not entries.is_empty():
		frame(entries.size() - 1)
		_current = _lines.duplicate()
	_station_count = _stops.size()


func frame(index: int) -> Dictionary:
	if entries.is_empty():
		return {"time": 0.0, "stops": [], "lines": []}
	index = clampi(index, 0, entries.size() - 1)
	var anchor := index - index % 64
	if index < _cursor or (_cursor < anchor and _snapshots.has(anchor)):
		if _snapshots.has(anchor):
			_lines = _snapshots[anchor][0].duplicate()
			_stops = _snapshots[anchor][1].duplicate()
			_cursor = anchor
		else:
			_cursor = -1
			_lines = {}
			_stops = []
	while _cursor < index:
		_cursor += 1
		var step: Dictionary = entries[_cursor]
		_stops.append_array(step.stops)
		for id in step.gone:
			_lines.erase(id)
		for row in step.up:
			_lines[row[0]] = row
		if _cursor % 64 == 0 and not _snapshots.has(_cursor):
			_snapshots[_cursor] = [_lines.duplicate(), _stops.duplicate()]
	var ids := _lines.keys()
	ids.sort()
	var routes := []
	for id in ids:
		routes.append(_lines[id])
	return {"time": entries[index].time, "stops": _stops.duplicate(), "lines": routes}


static func valid(log: Variant, maximum: int, seconds: float) -> bool:
	if not log is Array:
		return false
	var count := 0
	var last := 0.0
	for step in log:
		if not step is Dictionary or not step.get("time") is float or not is_finite(step.time) \
				or step.time < last or step.time > seconds + 0.001 or not step.get("stops") is Array \
				or not step.get("up") is Array or not step.get("gone") is PackedInt32Array:
			return false
		last = step.time
		count += step.stops.size()
		if count > maximum:
			return false
		for stop in step.stops:
			if not stop is Array or stop.size() != 2 or not stop[0] is Vector2 or not stop[0].is_finite() \
					or not stop[1] is int or stop[1] < 0 or stop[1] >= Shape.Kind.size():
				return false
		for route in step.up:
			if not route is Array or route.size() != 5 or not route[0] is int or route[0] < 0 \
					or not route[1] is Color or not route[2] is PackedVector2Array or route[2].size() < 2 \
					or not route[3] is PackedInt32Array or route[3].size() < 2 or not route[4] is bool:
				return false
			for pos in route[2]:
				if not pos.is_finite() or pos.abs().x > 10000 or pos.abs().y > 10000:
					return false
			for id in route[3]:
				if id < 0 or id >= count:
					return false
	return true
