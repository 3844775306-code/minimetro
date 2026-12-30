extends RefCounted
## 元数据仅用 JSON，写后校读。文件替换失败时仍可读取上一次的内容。
static func text(path: String, limit: int) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > limit:
		return ""
	var result := file.get_as_text()
	file.close()
	return result


static func load_dict(path: String, limit := 1024 * 1024) -> Dictionary:
	for suffix in ["", ".bak"]:
		var body := text(path + suffix, limit)
		if body.is_empty():
			continue
		var json := JSON.new()
		if json.parse(body) == OK and json.data is Dictionary:
			return json.data
	return {}


static func write(path: String, body: String, limit := 1024 * 1024, backup := true) -> bool:
	if body.is_empty() or body.to_utf8_buffer().size() > limit:
		return false
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(body)
	file.close()
	if text(path + ".tmp", limit) != body:
		return false
	if backup and FileAccess.file_exists(path):
		var parser := JSON.new()
		var previous := text(path, limit)
		if not previous.is_empty() and parser.parse(previous) == OK and parser.data is Dictionary \
				and DirAccess.copy_absolute(path, path + ".bak") != OK:
			return false
	return DirAccess.rename_absolute(path + ".tmp", path) == OK
