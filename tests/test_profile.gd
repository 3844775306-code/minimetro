extends RefCounted
## M6：玩家档案（设置 / 最高分 / 每日成绩 / JSON 持久化）。

static func run(h: TestHarness) -> void:
	_test_defaults(h)
	_test_scores(h)
	_test_roundtrip(h)
	_test_migration(h)
	_test_star_history(h)


static func _test_defaults(h: TestHarness) -> void:
	h.section("profile/defaults")
	var profile := Profile.new()
	h.near(float(profile.get_setting("master_volume", 0.0)), 0.8, 0.001, "默认主音量 80%")
	h.eq(String(profile.get_setting("language", "")), "zh", "默认中文")
	h.eq(String(profile.get_setting("player_name", "")), "玩家", "默认玩家名")
	h.check(not bool(profile.get_setting("has_player_name", true)), "新档案尚未取名")
	h.check(not bool(profile.get_setting("tutorial_done", true)), "新档案尚未完成教程")
	h.eq(profile.best_score("classic"), 0, "默认没有最高分")
	h.eq(profile.daily_best("2026-11-17"), 0, "默认没有每日成绩")
	h.check(not profile.daily_attempt_used("2026-11-17"), "默认没有使用每日机会")


static func _test_scores(h: TestHarness) -> void:
	h.section("profile/scores")
	var profile := Profile.new()
	profile.set_setting("master_volume", 0.4)
	h.near(float(profile.get_setting("master_volume")), 0.4, 0.001, "设置可写入")

	h.check(profile.record_score("classic", 30), "首次成绩刷新纪录")
	h.eq(profile.best_score("classic"), 30, "经典最高分 30")
	h.check(not profile.record_score("classic", 20), "低分不刷新")
	h.eq(profile.best_score("classic"), 30, "纪录仍为 30")
	h.check(profile.record_score("endless", 77), "无尽成绩独立记录")
	h.eq(profile.best_score("endless"), 77, "无尽最高分 77")

	h.check(profile.record_daily("2026-11-17", 12), "每日成绩记录")
	h.eq(profile.daily_best("2026-11-17"), 12, "当日最高 12")
	h.check(not profile.record_daily("", 99), "空日期不记录")
	h.eq(profile.daily_best(""), 0, "空日期没有成绩")

	h.check(not profile.daily_attempt_used("2026-11-17"), "每日机会未使用")
	profile.mark_daily_attempt("2026-11-17")
	h.check(profile.daily_attempt_used("2026-11-17"), "每日机会已使用")
	h.check(not profile.daily_attempt_used("2026-11-18"), "第二天的机会独立")

	h.check(profile.record_map_score("classic", "london", 55), "分地图成绩记录")
	h.eq(profile.map_best_score("classic", "london"), 55, "伦敦经典最高 55")
	h.eq(profile.map_best_score("classic", "paris"), 0, "巴黎独立统计")
	h.check(not profile.record_map_score("classic", "london", 54), "低分不刷新分地图纪录")


static func _test_roundtrip(h: TestHarness) -> void:
	h.section("profile/roundtrip")
	var profile := Profile.new()
	profile.set_setting("language", "en")
	profile.set_setting("fullscreen", true)
	profile.set_setting("music_volume", 0.1)
	profile.set_setting("player_name", "阿明")
	profile.set_setting("has_player_name", true)
	profile.set_setting("tutorial_done", true)
	profile.set_setting("onboarding_version", 1)
	profile.record_score("endless", 88)
	profile.record_daily("2026-11-17", 42)
	profile.mark_daily_attempt("2026-11-17")
	profile.record_map_score("manager", "paper", 61)

	var loaded := Profile.from_json(profile.to_json())
	h.check(loaded != null, "JSON 可解析")
	if loaded != null:
		h.eq(String(loaded.get_setting("language")), "en", "语言持久化")
		h.eq(bool(loaded.get_setting("fullscreen")), true, "全屏持久化")
		h.near(float(loaded.get_setting("music_volume")), 0.1, 0.001, "音乐音量持久化")
		h.eq(String(loaded.get_setting("player_name")), "阿明", "玩家名持久化")
		h.check(bool(loaded.get_setting("has_player_name", false)), "取名标记持久化")
		h.check(bool(loaded.get_setting("tutorial_done", false)), "教程完成标记持久化")
		h.eq(loaded.best_score("endless"), 88, "最高分持久化")
		h.eq(loaded.daily_best("2026-11-17"), 42, "每日成绩持久化")
		h.check(loaded.daily_attempt_used("2026-11-17"), "每日机会持久化")
		h.eq(loaded.map_best_score("manager", "paper"), 61, "分地图纪录持久化")

	h.check(Profile.from_json("not json") == null, "坏存档解析返回 null")
	h.check(Profile.from_json("") == null, "空存档解析返回 null")


static func _test_migration(h: TestHarness) -> void:
	h.section("profile/migration")
	var legacy := Profile.from_json('{"settings":{"player_id":"local-123","language":"en"},"best":{"classic":380}}')
	h.eq(legacy.get_setting("player_id"), "local-123", "保留旧版匿名标识")
	h.eq(legacy.best_score("classic"), 380, "保留旧版分数")
	h.check(legacy.get_setting("show_tips"), "缺少新增字段时补默认值")
	var mixed := Profile.from_json(JSON.stringify({
		"settings": {"language": 123, "player_name": ["wrong"], "master_volume": 1.25,
			"station_remove_time": null, "player_id": {}, "show_tips": false,
			"puzzle_stars": {"orbit": 2, "rush": [5], "lean": 4, "junction": 1.5},
			"puzzle_best": {"orbit": 95.4, "lean": -18, "rush": "invalid"}},
		"best": {"classic": 300, "bad": {}}, "daily_attempts": {"day1": true, "day2": "false"}
	}))
	h.eq(mixed.get_setting("language"), "zh", "无效语言回退")
	h.eq(mixed.get_setting("player_name"), "玩家", "忽略错误类型的玩家名")
	h.eq(mixed.get_setting("player_id"), "", "无效标识留待首次启动重建")
	h.eq(mixed.get_setting("master_volume"), 1.0, "音量限制在合法范围")
	h.eq(mixed.get_setting("station_remove_time"), 0.8, "空值使用默认时间")
	h.check(not mixed.get_setting("show_tips"), "保留有效的提示开关")
	h.eq(mixed.get_setting("legacy_puzzle_stars"), {"orbit": 2}, "只保留有效星级")
	h.eq(mixed.get_setting("legacy_puzzle_best"), {"orbit": 95.4}, "只保留有效时间")
	h.eq(mixed.best_score("classic"), 300, "保留未损坏的分数")
	h.eq(mixed.best_score("bad"), 0, "坏分数不影响其他成绩")
	h.check(mixed.daily_attempt_used("day1") and not mixed.daily_attempt_used("day2"), "每日机会过滤错误字段")

	var old := Profile.from_json(JSON.stringify({
		"best": {"classic_endless": 101, "endless": 42, "classic_manager": 7},
		"map_best": {"classic_manager|paper": 80, "manager|paper": 111},
		"settings": {"player_name":"旅人", "autosave_interval": 0, "campaigns":{"london":2, "paris":4},
			"font_step": 99, "pause_on_blur": "on"}}))
	h.eq(old.source_version, 0, "无版本号识别为早期档案")
	h.check(old.get_setting("has_player_name") and not legacy.get_setting("has_player_name"), "旧版自定义署名和默认游客分开")
	h.eq(old.best_score("endless"), 101, "合并旧版模式时保留最高分")
	h.eq(old.best_score("manager"), 7, "兼容旧版经典管理模式")
	h.eq(old.map_best_score("manager", "paper"), 111, "合并分地图纪录")
	h.eq(old.get_setting("campaigns"), {"london": 2}, "忽略超出战役阶段的值")
	h.eq(old.get_setting("autosave_interval"), 60, "忽略非法自动保存周期")
	h.eq(old.get_setting("font_step"), 0, "忽略无效字号")
	h.check(old.get_setting("pause_on_blur"), "暂停设置要求布尔值")
	old.set_setting("font_step", 2)
	old.set_setting("autosave_interval", 30)
	old.set_setting("submit_scores", false)
	old.set_setting("seen_release", Profile.RELEASE)
	var next := Profile.from_json(old.to_json())
	h.eq(next.source_version, Profile.VERSION, "新档写入版本号")
	h.eq(next.get_setting("font_step"), 2, "字号按整数保存")
	h.eq(next.get_setting("autosave_interval"), 30, "自动保存间隔")
	h.check(not next.get_setting("submit_scores"), "不上传成绩持久化")
	h.eq(next.get_setting("seen_release"), Profile.RELEASE, "记住已读的版本")
	h.check(Profile.from_json('{"version":"next"}') == null, "无效的版本类型")
	h.check(Profile.from_json('{"version":300}').source_version > Profile.VERSION, "新版档案标记为只读")


static func _test_star_history(h: TestHarness) -> void:
	h.section("profile/tiers")
	const Medals := preload("res://sim/milestones.gd")
	var old := Profile.from_json(JSON.stringify({
		"version": 1, "best": {"classic": 5000},
		"map_best": {"manager|wuhan": 730, "classic|paper": 415, "endless|london": 2000,
			"classic|custom-a": 3200, "development|paris": 2360, "development_manager|paper": 2510,
			"development_endless|paper": 6100, "daily|paper": 10000},
		"settings": {"honors": {"first": 1, "hundred": 100, "loop": 6, "wuhan": 6, "fares": 500},
			"puzzle_stars": {"crossing": 3, "orbit": 2, "lean": 1, "workshop": 3},
			"puzzle_best": {"crossing": 35.0, "orbit": 75.2}, "campaigns": {"wuhan": 2}}
	}))
	var history: Dictionary = old.settings.honors
	h.eq(old.source_version, 1, "升级前原版本号可用于备份")
	h.eq(history.first, 50, "首班车封顶")
	h.eq(history.hundred, 730, "客运量只读内置常规生存城市，不把票款、每日或自制分算作人数")
	h.eq(history.thousand, 730, "未解锁的进度也能继承")
	h.eq(history.fares, 2510, "票款单独继承")
	h.eq(Medals.rank_for("hundred", history.hundred), 2, "已达二星")
	h.eq(Medals.rank_for("wuhan", history.wuhan), 1, "旧城市目标保留一星")
	h.eq(history.loop, 6, "不凭分数推断线路长度")
	h.eq(old.settings.campaigns, {"wuhan": 2}, "战役进度不受影响")
	h.check(old.settings.puzzle_stars.is_empty() and old.settings.puzzle_best.is_empty(), "新规则下重置可比较的成绩")
	h.eq(history.puzzles, 3, "历史通关数")
	h.eq(history.stars, 6, "旧星级只算内置关")
	old.record_puzzle("crossing", 2, 89.5)
	old.record_puzzle("orbit", 3, 87.3)
	old.record_puzzle("rush", 1, 102.0)
	old.record_puzzle("workshop", 3, 33.0)
	var totals := Medals.puzzle_totals(old.medal_ratings())
	h.eq(totals, {"stars": 8, "puzzles": 4}, "按关取跨版本最高星，不重复计数")
	Medals.merge(history, totals)
	var loaded := Profile.from_json(old.to_json())
	h.eq(loaded.settings.puzzle_stars, {"crossing": 2, "orbit": 3, "rush": 1}, "本版最佳星级单独保存")
	h.eq(loaded.settings.puzzle_best.get("crossing"), 89.5, "本版最快时间独立")
	h.eq(loaded.settings.legacy_puzzle_best.get("crossing"), 35.0, "旧版最快时间仍在")
	h.eq(loaded.settings.legacy_puzzle_stars.get("orbit"), 2, "新版更高星级不覆盖旧记录")
	h.eq(loaded.settings.honors, history, "再次载入不重复迁移")
	var partial := Profile.from_json('{"version":1,"settings":{"honors":{"thousand":1000}}}')
	h.eq(partial.settings.honors.hundred, 1000, "没有单图成绩也可按旧千人成就追溯")
