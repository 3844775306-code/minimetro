extends RefCounted
## 轻量提示只读局面。一次给一个可操作目标，玩家可随时关闭本局提示。
var key := ""
var shown := {}
var hidden := false
var remaining := 0.0


func advance(sim: Simulation, delta: float, bridges: int) -> void:
	if hidden or sim == null or sim.is_over:
		return
	var net := sim.network
	remaining = maxf(0.0, remaining - delta)
	if net.lines.is_empty() and sim.elapsed < 30.0:
		_show("first", 0.0)
		return
	if key == "first":
		key = ""
	var needs_extension: bool = not sim.level.manager_mode and net.stations.size() > 3 \
		and net.stations.back().line_ids.is_empty()
	if key == "extend" and not needs_extension:
		remaining = 0.0
	if (key == "crowd" or not shown.has("crowd")) and not sim.level.endless:
		var crowded := false
		for st in net.stations:
			if st.waiting.size() > st.capacity and st.overload_timer > 0.0:
				crowded = true
				break
		if crowded and not shown.has("crowd"):
			_show("crowd", 9.0)
			return
		if key == "crowd" and not crowded:
			remaining = 0.0
	if remaining > 0.0:
		return
	key = ""
	# 长期运营读档时不从头播放基础操作提示，仍允许即时过载提示。
	if net.lines.is_empty() or sim.elapsed >= 90.0:
		return
	if not shown.has("passengers") and sim.elapsed < 40.0:
		_show("passengers", 6.0)
	elif not shown.has("extend") and needs_extension:
		_show("extend", 7.0)
	elif not shown.has("hills") and not sim.level.mountain_zones.is_empty():
		_show("hills", 7.0)
	elif not shown.has("reserve") and not sim.level.restricted_zones.is_empty():
		_show("reserve", 7.0)
	elif not shown.has("water") and bridges > 0:
		_show("water", 6.0)
	elif not shown.has("fare") and sim.is_development() and sim.coins_earned > 0:
		_show("fare", 7.0)
	elif not shown.has("transfer") and net.lines.size() > 1:
		_show("transfer", 6.0)
	elif not shown.has("stock") and sim.elapsed > 24.0:
		_show("stock", 6.0)
	elif not shown.has("waypoint") and sim.elapsed >= 26.0:
		_show("waypoint", 7.0)
	elif not shown.has("heat") and sim.elapsed >= 36.0:
		_show("heat", 7.0)
	elif not shown.has("manage") and sim.is_development() and sim.elapsed >= 46.0:
		_show("manage", 7.0)


func _show(id: String, seconds: float) -> void:
	key = id
	shown[id] = true
	remaining = seconds


func message() -> String:
	if hidden:
		return ""
	match key:
		"first": return Loc.t("从一座站拖到另一座站，库存充足时会自动发车。", "Drag between two stops. A spare train will start automatically.")
		"passengers": return Loc.t("普通乘客按形状到站。蓝点乘客有指定目的站，悬停查看蓝圈。", "Match shapes. Blue dots need a specific stop. Hover to see its ring.")
		"waypoint": return Loc.t("拖轨道到空地设置途经点。按住 Shift 拖动可保留旧折点。", "Drag track to set a waypoint. Shift-drag to keep existing bends.")
		"heat": return Loc.t("按 H 看客流，悬停查看区间满载率或车站压力。", "Press H for rider flow. Hover to see loads and queues.")
		"manage": return Loc.t("按 I 再按 4，升级车站、设置快慢车或启用高峰加班车。", "Press I, then 4 for upgrades, rapid service and peak trains.")
		"extend": return Loc.t("新站出现了。拖动线路端点延伸，或把线段拖向新站。", "Extend from an endpoint or pull a segment onto the new stop.")
		"water": return Loc.t("跨水用桥，桥用完后会自动寻找绕行路线。", "Water crossings use bridges. Out of bridges? Tracks try to go around.")
		"hills": return Loc.t("穿山需要隧道。隧道用完后，轨道会尝试绕山。", "Cross hills with tunnels. Without one, tracks try to go around.")
		"reserve": return Loc.t("斜纹区禁建，轨道会自动绕行。点按可查看原因。", "Tracks detour around striped areas. Tap to see why.")
		"crowd": return Loc.t("车站正在过载。点开运营，查看原因和增援方案。", "Crowding detected. Open Reports for a diagnosis.")
		"fare": return Loc.t("用票款在商店扩建。点运营查看本周任务并存档。", "Spend fares in the shop. Open Reports for goals and saves.")
		"transfer": return Loc.t("让两条有车的线路共用一站，乘客就能换乘。", "Share a stop between two running routes for transfers.")
		"stock": return Loc.t("从左上角拖列车到线路，拖车厢到列车上。", "Drag a train onto a route or a carriage onto a train.")
	return ""
