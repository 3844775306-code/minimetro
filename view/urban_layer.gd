extends Node2D
## 地标随地图缩放。站区徽记避开候车环，封站与轮渡由正在运行的模拟时钟驱动。
const D := preload("res://sim/districts.gd")
const WATER := Color("#075678")
const PAPER := Color("#FFFDF6")
const RED := Color("#B33D2A")
var sim: Simulation
var _stamp := -1
var _version := -1


func _process(_dt: float) -> void:
	if sim == null:
		return
	var frame := floori(sim.elapsed * (30 if sim.level.ferry.x >= 0 else 4))
	if frame != _stamp or _version != sim.network.version:
		_stamp = frame
		_version = sim.network.version
		queue_redraw()


func _draw() -> void:
	if sim == null:
		return
	var piers := sim.level.ferry
	if piers.x >= 0 and sim.network.stations.size() > piers.y:
		_ferry(sim.network.stations[piers.x].pos, sim.network.stations[piers.y].pos)
	for st in sim.network.stations:
		var site := D.site(sim.level, st.id)
		if st.closed:
			draw_circle(st.pos, 22, RED, true, -1.0, true)
			for i in [-1,1]:
				draw_line(st.pos - Vector2(10,10*i), st.pos + Vector2(10,10*i), PAPER, 5, true)
		elif site != D.Site.NONE:
			var pos := st.pos + Vector2(-44, 44)
			var color := Color("#155D5D") if site < D.Site.CAMPUS else Color("#5C4691")
			draw_circle(pos, 17, PAPER, true, -1, true)
			draw_circle(pos, 15, color, true, -1, true)
			_icon(site, pos)


func _icon(site: int, pos: Vector2) -> void:
	draw_set_transform(pos)
	match site:
		D.Site.RAIL:
			draw_rect(Rect2(-7,-9,14,13), PAPER, true)
			draw_rect(Rect2(-5,-7,10,6), Color("#155D5D"))
			draw_line(Vector2(-3,4), Vector2(-7,9), PAPER, 2.5, true)
			draw_line(Vector2(3,4), Vector2(7,9), PAPER, 2.5, true)
		D.Site.NEW_TOWN:
			draw_polyline(PackedVector2Array([Vector2(-10,0),Vector2(0,-9),Vector2(10,0)]), PAPER, 3, true)
			draw_rect(Rect2(-7,0,14,8), PAPER)
			draw_rect(Rect2(-2,3,4,5), Color("#155D5D"))
		D.Site.CAMPUS:
			draw_colored_polygon(PackedVector2Array([Vector2(-12,-3), Vector2(0,-9), Vector2(12,-3), Vector2(0,2)]), PAPER)
			draw_polyline(PackedVector2Array([Vector2(-6,2), Vector2(-6,5), Vector2(0,8), Vector2(6,5), Vector2(6,2)]), PAPER, 2.4, true)
		D.Site.AIRPORT:
			draw_line(Vector2(0,-11),Vector2(0,9),PAPER,3.5,true)
			draw_polyline(PackedVector2Array([Vector2(-10,3), Vector2(0,-4), Vector2(10,3)]), PAPER, 3.4, true)
			draw_line(Vector2(-5,8),Vector2(5,8),PAPER,2.5,true)
	draw_set_transform(Vector2.ZERO)


func _ferry(a: Vector2, b: Vector2) -> void:
	draw_dashed_line(a, b, WATER, 4.0, 9.0)
	var progress := pingpong(sim.elapsed / Routing.CROSSING, 1.0)
	var pos := a.lerp(b, progress)
	if minf(pos.distance_to(a), pos.distance_to(b)) < 29.0:
		return
	draw_circle(pos, 18, PAPER, true, -1, true)
	draw_circle(pos, 16, WATER, true, -1, true)
	draw_rect(Rect2(pos+Vector2(-6,-8), Vector2(12,5)), PAPER)
	draw_colored_polygon(DrawUtil.offset(PackedVector2Array([Vector2(-11,-1),Vector2(11,-1),
		Vector2(6,6),Vector2(-6,6)]), pos), PAPER)
	for i in sim.story.aboard.size():
		draw_circle(pos + Vector2(i*5-10,10), 1.9, Color("#FFCC68"), true, -1, true)
