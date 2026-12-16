## 设置、进度和恢复日志共用的文件操作。临时文件由调用方指定，便于回读验证和事务恢复。
class_name SaveFiles
extends RefCounted

static var _crypto: Crypto


static func new_id() -> String:
	if _crypto == null:
		_crypto = Crypto.new()
	var bytes := _crypto.generate_random_bytes(16)
	if bytes.size() != 16:
		bytes.resize(16)
		for i in 16:
			bytes[i] = randi() & 255
	return bytes.hex_encode()


static func ensure_directory(path: String) -> bool:
	return not path.is_empty() and DirAccess.make_dir_recursive_absolute(path) == OK


static func read_text(path: String) -> Array:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return [false, "", "Could not read " + path + ": " + error_string(FileAccess.get_open_error())]
	var text := file.get_as_text()
	var error := file.get_error()
	file.close()
	if error != OK:
		return [false, "", "Could not read " + path + ": " + error_string(error)]
	return [true, text, ""]


static func write_bytes(path: String, bytes: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not write " + path + ": " + error_string(FileAccess.get_open_error()))
		return false
	var written := file.store_buffer(bytes)
	file.flush()
	var error := file.get_error()
	file.close()
	return written and error == OK


## 普通覆盖交给引擎处理。进度存档额外保留上一版，替换失败时尝试还原。
static func replace(temporary: String, path: String, backup := "") -> bool:
	if not FileAccess.file_exists(temporary):
		return false
	if backup.is_empty() or not FileAccess.file_exists(path):
		return DirAccess.rename_absolute(temporary, path) == OK
	if DirAccess.rename_absolute(path, backup) != OK:
		return false
	if DirAccess.rename_absolute(temporary, path) == OK:
		return true
	if DirAccess.rename_absolute(backup, path) != OK:
		push_warning("存档还原失败，已保留备份：" + backup)
	return false
