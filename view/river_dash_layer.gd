class_name RiverDashLayer
extends Node2D
## 河道上的线路用虚线表现：在实线之上按"水色"间隔涂掉一段，
## 视觉上留下彩色的虚线与水面间隙（桥梁刻度仍由 BridgeLayer 绘制）。

var water_color := MapView.WATER


func set_night_strength(value: float) -> void:
	var next := MapView.WATER.lerp(MapView.TerrainInk.NIGHT_WATER, snappedf(value, 1.0 / 96.0))
	if not water_color.is_equal_approx(next):
		water_color = next
		queue_redraw()


const WATER_WIDTH := 16.0
const PERIOD := 22.0
const GAP := 11.0

var network: MetroNetwork = null
var _version := -1
var _dashes: Array[PackedVector2Array] = []


func setup(p_network: MetroNetwork) -> void:
	network = p_network
	_version = -1
	_rebuild()


func _process(_delta: float) -> void:
	if network != null and network.version != _version:
		_rebuild()


func _rebuild() -> void:
	_version = -1 if network == null else network.version
	_dashes = water_gaps(network)
	queue_redraw()


static func water_gaps(net: MetroNetwork, origin := Vector2.ZERO, scale := Vector2.ONE) -> Array[PackedVector2Array]:
	var gaps: Array[PackedVector2Array] = []
	if net == null:
		return gaps
	net.sync_tracks()
	var step := PERIOD / scale.x
	var gap := GAP / scale.x
	for line in net.lines:
		var path := line.geometry.track()
		for span in net.line_survey(line).water:
			var d := floorf(span.x / step) * step + step - gap
			while d < span.y:
				var a := maxf(span.x, d)
				var b := minf(span.y, d + gap)
				if b - a > 0.1:
					gaps.append(PackedVector2Array([origin + path.sample(a).origin * scale,
						origin + path.sample(b).origin * scale]))
				d += step
	return gaps


func _draw() -> void:
	for dash in _dashes:
		draw_line(dash[0], dash[1], water_color, WATER_WIDTH, true)
