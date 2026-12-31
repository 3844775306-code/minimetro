extends Node
## 程序化音频：启动时合成音效与氛围音乐，零素材依赖。
## 列车、上车、换乘和满载提示单独限频，防止大地图的同时到站事件叠得过响。
const COOLDOWN_MS := {"station": 160, "deliver": 115, "board": 170, "transfer": 220,
	"depart": 110, "warn": 800, "upgrade": 240, "focus": 74, "snap": 45, "stamp": 310, "click": 38}

var _sfx := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _layers: Array[AudioStreamPlayer] = []
var _last_event := {}
var _current := Vector3(0.35, 0.0, 0.0)
var _target := Vector3(0.35, 0.0, 0.0)
var adaptive := true
var _master_volume := 0.8
var _music_volume := 0.7
var _sfx_volume := 1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# headless（CI / 冒烟测试）没有音频设备，跳过合成，也让退出日志更干净
	if DisplayServer.get_name() == "headless":
		return
	_build_sfx()
	_build_music()
	for i in 8:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_players.append(player)


func play(sound: String, variation: int = 0) -> void:
	if not _sfx.has(sound) or _players.is_empty() or _master_volume <= 0.0 or _sfx_volume <= 0.0:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_event.get(sound, -2000)) < int(COOLDOWN_MS.get(sound, 0)):
		return
	_last_event[sound] = now
	var player := _players[_next]
	_next = (_next + 1) % _players.size()
	player.stream = _sfx[sound]
	player.pitch_scale = 1.0 + 0.025 * float(variation % 5)
	player.play()


func follow(sim: Simulation, is_paused: bool) -> void:
	if sim == null or not adaptive:
		_target = Vector3(0.35, 0.0, 0.0)
		return
	var pressure := 0.0
	for st in sim.network.stations:
		pressure = maxf(pressure, st.waiting.size() / float(maxi(st.capacity, 1)))
	_target = WaveGen.mix_levels(sim.network.stations.size(), sim.demand_per_minute(),
		pressure, Simulation.night_strength(sim.hour_of_day()), is_paused, adaptive)


func _process(delta: float) -> void:
	if _layers.is_empty() or _current == _target:
		return
	_current = _current.move_toward(_target, delta * 0.28)
	_mix()


func _mix() -> void:
	for i in _layers.size():
		var gain := _master_volume * _music_volume * _current[i]
		_layers[i].volume_db = linear_to_db(maxf(gain, 0.000001))


## 应用音量设置（0~1 线性）；headless 下播放器为空，直接跳过。
func apply_volumes(master: float, music: float, effects := 1.0) -> void:
	_master_volume = clampf(master, 0.0, 1.0)
	_music_volume = clampf(music, 0.0, 1.0)
	_sfx_volume = clampf(effects, 0.0, 1.0)
	var gain := _master_volume * _sfx_volume
	for player in _players:
		if gain <= 0.0:
			player.stop()
		player.volume_db = linear_to_db(maxf(gain, 0.000001))
	_mix()


## 固定步长下，九帧可能远小于 150 毫秒。音频线程按真实时间混音。
## 弱引用不延长流的生命期。设备停摆时也要允许应用退出。
func finish() -> void:
	var streams: Array[WeakRef] = []
	for player in _layers + _players:
		if player.stream != null:
			streams.append(weakref(player.stream))
	shutdown()
	var deadline := Time.get_ticks_msec() + 450
	while not streams.is_empty() and Time.get_ticks_msec() < deadline:
		if streams.back().get_ref() == null:
			streams.pop_back()
		else:
			await get_tree().process_frame


func _exit_tree() -> void:
	shutdown()


## 关闭前先停止各轨道，让音频线程能在窗口销毁前释放正在播放的声音。
func shutdown() -> void:
	set_process(false)
	for layer in _layers:
		layer.stop()
		layer.stream = null
	_layers.clear()
	for player in _players:
		player.stop()
		player.stream = null
	_players.clear()
	_sfx.clear()


func _build_sfx() -> void:
	_sfx["station"] = WaveGen.chime([660.0, 990.0], 0.30, 0.32)
	_sfx["deliver"] = WaveGen.blip(880.0, 1320.0, 0.14, 0.30)
	_sfx["board"] = WaveGen.blip(520.0, 720.0, 0.065, 0.08)
	_sfx["transfer"] = WaveGen.chime([440.0, 660.0], 0.16, 0.13)
	_sfx["depart"] = WaveGen.blip(260.0, 520.0, 0.21, 0.17)
	_sfx["upgrade"] = WaveGen.chime([523.25, 659.25, 783.99], 0.55, 0.30)
	_sfx["warn"] = WaveGen.blip(240.0, 180.0, 0.30, 0.28)
	_sfx["gameover"] = WaveGen.chime([392.0, 311.13, 246.94], 1.00, 0.32)
	_sfx["click"] = WaveGen.blip(820.0, 540.0, 0.045, 0.10)
	_sfx["focus"] = WaveGen.blip(550.0, 390.0, 0.028, 0.055)
	_sfx["snap"] = WaveGen.blip(730.0, 1040.0, 0.065, 0.125)
	_sfx["stamp"] = WaveGen.blip(490.0, 1260.0, 0.19, 0.16)


func _build_music() -> void:
	var chords := [
		[220.00, 261.63, 329.63],
		[174.61, 220.00, 261.63],
		[196.00, 246.94, 293.66],
	]
	var streams := [WaveGen.chord_loop(chords, 2.2, 0.16),
		WaveGen.transit_layer(chords, 2.2, false), WaveGen.transit_layer(chords, 2.2, true)]
	for i in streams.size():
		var layer := AudioStreamPlayer.new()
		layer.name = ["Music", "Pulse", "Night"][i]
		layer.stream = streams[i]
		add_child(layer)
		_layers.append(layer)
	_mix()
	for layer in _layers:
		layer.play()
