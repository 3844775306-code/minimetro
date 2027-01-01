extends RefCounted
const Board := preload("res://data/live_dispatch.gd")
const NOW := 1800000000


static func run(h: TestHarness) -> void:
	h.section("调度公告/筛选与边界")
	var item := {"id":"1234567890abcdef12345678","city":"wuhan","seed":1214,"target":25,"seconds":180,
		"bonus":"train","title":"三镇接力","title_en":"","starts":NOW,"ends":NOW+3600}
	var notice := {"tone":"news","title":"早班车","title_en":"First train","body":"正文","body_en":"Details",
		"starts":NOW,"ends":NOW+3600}
	var raw := {"schema":1,"now":NOW,"platforms":["windows","android"],"percent":40,
		"min_version":"1.2.0","notice":notice,"event":item}
	var data := Board.decode(JSON.parse_string(JSON.stringify(raw)),"windows",40)
	h.check(data.has("notice") and data.has("event"),"合法公告和活动")
	h.eq(Board.decode(raw,"web",1),{"now":NOW},"平台过滤")
	h.eq(Board.decode(raw,"android",41),{"now":NOW},"分组上界")
	h.eq(Board.decode(raw,"android",1,"1.1.99"),{"now":NOW},"旧版本不展示")
	h.check(Board.decode(raw,"android",1,"1.10.0").has("event"),"逐段对比版本")
	h.check(Board.decode({},"android",1).is_empty(),"拒绝空响应")
	var malformed := raw.duplicate(true)
	malformed.schema = 2
	h.check(Board.decode(malformed,"windows",1).is_empty(),"未知协议")
	for pair in [["seed",-1],["bonus","coins"],["city","custom"],["target",61],["seconds",180.5],
			["title","<b>"],["title_en","z".repeat(49)],["starts",NOW+1],["ends",NOW],["id","../other"],["extra",true]]:
		malformed = raw.duplicate(true)
		malformed.event[pair[0]] = pair[1]
		h.check(Board.decode(malformed,"android",1).is_empty(),"拒绝错误参数 "+pair[0])
	var old := Loc.language
	Loc.set_language("en")
	h.eq(Board.text(item,"title"),item.title,"英文缺省使用中文")
	h.eq(Board.text(notice,"body"),notice.body_en,"英文正文")
	Loc.set_language(old)
	h.section("调度公告/独立活动成绩")
	var path := "user://dispatch_%d_%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var group := Board.group(path)
	h.check(group >= 1 and group <= 100,"本机分组")
	h.check(Board.record(item.id,28,path) and Board.record(item.id,8,path),"写入成绩")
	h.eq(Board.best(item.id,path),28,"只保留同一活动最高值")
	h.eq(Board.best("000000000000000000000000",path),0,"不同活动不互相覆盖")
	h.eq(Board.group(path),group,"成绩写入不改变分组")
	for suffix in ["",".bak"]:
		if FileAccess.file_exists(path+suffix):
			DirAccess.remove_absolute(path+suffix)
	var cfg := RunConfig.challenge(item)
	var copy := cfg.duplicate_config()
	cfg.event.seed = 90001
	h.eq(copy.event.seed,1214,"规则快照不受外部改动")
	h.check(copy.is_special() and copy.is_challenge() and not copy.is_daily(),"独立挑战")
	h.check(not RunConfig.from_key("challenge").is_challenge(),"普通模式键不能创建活动")
	for key in preload("res://data/campaigns.gd").CITIES:
		var city := CityMaps.get_city(key)
		h.check(not city.is_custom and city.id == key,"活动使用内置城市")
		for kind in Board.BONUSES:
			var level := LevelData.new()
			city.configure(level)
			var b := level.start_bridges
			var t := level.start_tunnels
			var stock := level.start_trains
			var cars := level.start_carriages
			Board.configure(level,{"bonus":kind})
			h.eq(level.start_bridges,b + int(kind == "crossings" and not level.rivers.is_empty()),"桥梁补给")
			h.eq(level.start_tunnels,t + int(kind == "crossings" and not level.mountain_zones.is_empty()),"隧道补给")
			h.eq(level.start_trains,stock + int(kind == "train"),"列车补给")
			h.eq(level.start_carriages,cars + int(kind == "carriage"),"车厢补给")
