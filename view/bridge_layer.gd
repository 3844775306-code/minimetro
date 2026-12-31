class_name BridgeLayer
extends Node2D
## 桥台与隧道洞口复用计费区间。并线时在各自的显示轨道上采样。

var network: MetroNetwork = null
var _version := -1
var focus_id := -1
var _drawn_focus := -1
var markings := Markings.new()
var _entrances: Node2D


## 选城示例和实际对局共享桥台与洞门。缩略图只换坐标，符号始终保持可辨认的尺寸。
class Markings:
	var marks: Array[Dictionary] = []
	var rails: Array[PackedVector2Array] = []
	var joints: Array[PackedVector2Array] = []
	var portals: Array[Dictionary] = []
	var bores: Array[Dictionary] = []


	func rebuild(network: MetroNetwork, origin := Vector2.ZERO, scale := Vector2.ONE, only_line := -1) -> void:
		marks.clear()
		rails.clear()
		joints.clear()
		portals.clear()
		bores.clear()
		network.sync_tracks()
		for line in network.lines:
			if only_line >= 0 and line.id != only_line:
				continue
			var path := line.geometry.track()
			var survey := network.line_survey(line)
			for span in survey.water:
				if span.y - span.x > 28.0 and scale.x > 0.9:
					for side in [-1.0, 1.0]:
						var rail := PackedVector2Array()
						var steps := ceili((span.y - span.x) / 9.0)
						for k in steps + 1:
							var xf := path.sample(lerpf(span.x, span.y, float(k) / steps))
							rail.append(origin + (xf.origin + xf.y * side * 9.0) * scale)
						# 直线段只保留两端，弯道和并轨段保持原采样。
						if rail.size()>2 and rail[0].distance_to(rail[-1])>1.0:
							var flat := true
							for n in range(1,rail.size()-1):
								if rail[n].distance_squared_to(Geometry2D.get_closest_point_to_segment(rail[n],rail[0],rail[-1]))>0.01:
									flat = false
									break
							if flat:
								rail = PackedVector2Array([rail[0],rail[-1]])
						rails.append(rail)
					var n := floori((span.y - span.x) / 55.0)
					for k in n:
						var xf := path.sample(lerpf(span.x, span.y, float(k + 1) / (n + 1)))
						for side in [-1.0, 1.0]:
							joints.append(PackedVector2Array([origin + (xf.origin + xf.y * side * 7) * scale,
								origin + (xf.origin + xf.y * side * 12) * scale]))
				for d in [span.x, span.y]:
					var hit := path.sample(d)
					marks.append({"pos": origin + hit.origin * scale, "dir": hit.x, "color": line.color})
			for span in survey.tunnels:
				var section := path.points_between(span.x, span.y)
				for i in section.size():
					section[i] = origin + section[i] * scale
				bores.append({"path": section, "color": line.color})
				for d in [span.x, span.y]:
					var hit := path.sample(d)
					portals.append({"pos": origin + hit.origin * scale, "dir": hit.x if d == span.x else -hit.x})


	func draw(surface: CanvasItem, separate_gates := false) -> void:
		var dark := Color("#32433E")
		var rim := Color("#FCF9F1")
		for rail in rails:
			if rail.size()==2:
				surface.draw_line(rail[0],rail[1],Color("#F7FAF8"),4.8,true)
				surface.draw_line(rail[0],rail[1],Color("#497385"),2.1,true)
			else:
				surface.draw_polyline(rail,Color("#F7FAF8"),4.8,true)
				surface.draw_polyline(rail,Color("#497385"),2.1,true)
		for joint in joints:
			surface.draw_line(joint[0],joint[1],Color("#436779"),3.0,true)
		for bore in bores:
			surface.draw_polyline(bore.path, dark, 16.0, true)
			surface.draw_polyline(bore.path, rim, 11.5, true)
			surface.draw_polyline(bore.path, bore.color, 7.5, true)
		if not separate_gates:
			draw_gates(surface)
		for mark in marks:
			var pos: Vector2 = mark["pos"]
			var dir: Vector2 = mark["dir"]
			var perp := Vector2(-dir.y, dir.x)
			# 纸色粗底 + 线路色细线，像一段横跨河面的桥面
			surface.draw_line(pos - perp * 14.0, pos + perp * 14.0, Color("#F3EFE6"), 6.0, true)
			surface.draw_line(pos - perp * 13.0, pos + perp * 13.0, mark["color"], 2.5, true)


	func draw_gates(surface: CanvasItem) -> void:
		for portal in portals:
			var at: Vector2 = portal.pos
			var dir: Vector2 = portal.dir
			var perp := Vector2(-dir.y, dir.x)
			var gate := PackedVector2Array([at + perp * 17 - dir * 5, at + perp * 17,
				at + perp * 10 + dir * 6, at - perp * 10 + dir * 6,
				at - perp * 17, at - perp * 17 - dir * 5])
			surface.draw_polyline(gate, Color("#FCF9F1"), 9, true)
			surface.draw_polyline(gate, Color("#243E39"), 5.0, true)
			for side in [-1, 1]:
				surface.draw_circle(at + perp * side * 17 - dir * 5, 3, Color("#B48341"), true, -1, true)


func setup(net: MetroNetwork) -> void:
	network = net
	if _entrances == null:
		_entrances = Node2D.new()
		_entrances.name = "Portals"
		_entrances.z_index = 55
		_entrances.draw.connect(markings.draw_gates.bind(_entrances))
		add_child(_entrances)
	_version = -1


func _process(_delta: float) -> void:
	if network == null:
		return
	if network.version != _version or _drawn_focus != focus_id:
		_drawn_focus = focus_id
		_version = network.version
		_rebuild()
		queue_redraw()


func _rebuild() -> void:
	markings.rebuild(network, Vector2.ZERO, Vector2.ONE, focus_id)
	if _entrances != null:
		_entrances.queue_redraw()


func _draw() -> void:
	markings.draw(self, true)
