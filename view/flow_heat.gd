extends Node2D
## 客流层在轨道下方绘制，保留原线色和拾取。读实际发车数据，不推进模拟。
var sim: Simulation
var _refresh_in := 0.0
var _version := -1

const COOL := Color("#008579")
const WARM := Color("#E39B21")
const HOT := Color("#D32E38")


func _process(delta: float) -> void:
	if not visible or sim == null:
		_refresh_in = 0.0
		return
	_refresh_in -= delta
	if _refresh_in <= 0.0 or sim.network.version != _version:
		_refresh_in = 0.2
		_version = sim.network.version
		queue_redraw()


static func _tint(ratio: float) -> Color:
	if ratio >= 0.82:
		return HOT
	return WARM if ratio >= 0.52 else COOL


func _draw() -> void:
	if sim == null:
		return
	for line in sim.network.lines:
		var path := line.geometry.track()
		for i in line.segment_count():
			var start := path.stop_offsets[i]
			var end := path.stop_offsets[i + 1] if i + 1 < path.stop_offsets.size() else path.total_length
			var counts := line.traffic(i, sim.elapsed)
			if end - start < 1.0 or counts.y == 0:
				continue
			var tint := _tint(float(counts.x) / counts.y)
			var width := 21.0 + minf(27.0, counts.x * 1.5)
			var points := path.points_between(start, end)
			draw_polyline(points, Color(tint, 0.16), width + 11.0, true)
			draw_polyline(points, Color(tint, 0.50), width, true)
	for st in sim.network.stations:
		var info := ServiceReport.inspect(sim, st)
		var pressure := float(info.queue) / float(info.capacity)
		var size := 31.0 + 13.0 * minf(1.55, pressure)
		var tint := _tint(pressure)
		draw_circle(st.pos, size + 9.0, Color(tint, 0.16), true, -1.0, true)
		draw_circle(st.pos, size, Color(tint, 0.35), true, -1.0, true)
		if info.cause != "ok":
			for slice in 12:
				var base := slice * TAU / 12.0
				draw_arc(st.pos, size + 2.0, base, base + 0.34, 6, HOT, 5, true)
		else:
			draw_arc(st.pos, size, 0, TAU, 48, tint, 3.5, true)


func station_label(station: Station) -> String:
	var info := ServiceReport.inspect(sim, station)
	return Loc.t("%d 号站   候车 %d / %d   ·   %s", "Stop %d   Queue %d / %d   ·   %s") % [
		station.id + 1, info.queue, info.capacity, ServiceReport.diagnosis(info)]


func section_label(hit: Dictionary) -> String:
	if hit.is_empty():
		return ""
	var line: MetroLine = hit.line
	var counts := line.traffic(hit.segment, sim.elapsed)
	if counts.y == 0:
		return Loc.t("%d 号线   近 30 秒暂无班次", "Line %d   No service in the last 30 s") % (line.id + 1)
	return Loc.t("%d 号线   近 30 秒 %d 人次   满载率 %d%%", "Line %d   %d riders in 30 s   %d%% full") % [
		line.id + 1, counts.x, roundi(100.0 * counts.x / counts.y)]
