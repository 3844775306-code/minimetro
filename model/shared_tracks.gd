extends RefCounted
## 同站对以外的共线直段。沿四个轴投影并切分重叠区间，只改变显示坐标。
const MIN_RUN := 44.0


static func collect(lines: Array[MetroLine], lanes: Array[PackedFloat32Array]) -> Array[PackedVector3Array]:
	var result: Array[PackedVector3Array] = []
	var groups := {}
	for i in lines.size():
		result.append(PackedVector3Array())
		var path := lines[i].geometry
		var section := 0
		for j in range(1, path.points.size()):
			var a := path.points[j-1]
			var b := path.points[j]
			var delta := b - a
			if delta.length_squared() < MIN_RUN * MIN_RUN:
				continue
			var axis := posmod(roundi(delta.angle() / (PI / 4)), 4)
			var along := Vector2.from_angle(axis * PI / 4)
			if absf(delta.cross(along)) > 0.15:
				continue
			var key := Vector2i(axis, roundi(a.cross(along) * 2))
			var x := a.dot(along)
			var y := b.dot(along)
			var sign_x := 1.0 if x < y else -1.0
			var offset := path.cumulative[j-1]
			while section + 1 < lanes[i].size() and offset >= path.stop_offsets[section + 1]:
				section += 1
			if not groups.has(key):
				groups[key] = []
			groups[key].append([minf(x, y), maxf(x, y), i, offset, sign_x, x, lanes[i][section] * sign_x])
	for runs: Array in groups.values():
		if runs.size() < 2:
			continue
		var edges := PackedFloat32Array()
		for run in runs:
			edges.append(run[0])
			edges.append(run[1])
		edges.sort()
		for i in range(1, edges.size()):
			var lo := edges[i-1]
			var hi := edges[i]
			if hi - lo < MIN_RUN:
				continue
			var active := {}
			for run in runs:
				if run[0] <= lo + 0.1 and run[1] >= hi - 0.1:
					active[run[2]] = run
			if active.size() < 2:
				continue
			# 一组已分轨的站对中途可能加入其他线。先保留原有左右次序，再检查实际间距。
			var ordered := active.values()
			ordered.sort_custom(_by_lane)
			var required := LineGeometry.render_offset(1, ordered.size()) - LineGeometry.render_offset(0, ordered.size())
			var packed := false
			for j in range(1, ordered.size()):
				if ordered[j][6] - ordered[j - 1][6] < required - 0.1:
					packed = true
					break
			if not packed:
				continue
			for rank in ordered.size():
				var run: Array = ordered[rank]
				var index: int = run[2]
				var start: float = run[3] + (lo - run[5]) * run[4]
				var end: float = run[3] + (hi - run[5]) * run[4]
				var shift: float = LineGeometry.render_offset(rank, active.size()) * run[4]
				result[index].append(Vector3(minf(start, end), maxf(start, end), shift))
	return result


static func _by_lane(a: Array, b: Array) -> bool:
	return a[2] < b[2] if a[6] == b[6] else a[6] < b[6]
