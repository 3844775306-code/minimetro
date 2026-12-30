extends SceneTree
## 离线审核。只接受明确指定的文本包，不连接服务器、不运行上传脚本、不自动批准。
const Pack := preload("res://data/creation.gd")
const Gallery := preload("res://data/gallery.gd")
const Store := preload("res://data/local_store.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() != "headless" or args.size() != 1:
		print("godot --headless --path . --script res://tools/review_creation.gd -- FILE.mt12")
		quit(2)
		return
	var code := Store.text(args[0], Pack.MAX_CODE + 8).strip_edges()
	var item := Pack.read(code)
	if item.is_empty():
		_fail("invalid package")
		return
	if item.kind == "puzzle":
		var check := Pack.check(item)
		if check == null:
			_fail("invalid design or layout")
			return
		while not check.done:
			check.advance(600, 25000)
		if not Pack.passed(item, check):
			_fail("solution or reference score did not reproduce")
			return
	var meta := Gallery.summary(item)
	for key in ["mine", "remote", "favorite", "rating", "reason", "reported"]:
		meta.erase(key)
	print("METRO_CHECK_OK ", JSON.stringify(meta))
	quit(0)


func _fail(reason: String) -> void:
	print("METRO_CHECK_FAILED ", reason)
	quit(1)
