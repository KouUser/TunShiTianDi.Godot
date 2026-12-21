## 还原 ROM 表和存档中可能缺失、为 null 或被解析为浮点数的字段。
class_name JsonFields
extends RefCounted


static func array(data: Dictionary, key: String) -> Array:
	var value: Variant = data.get(key)
	return value if value is Array else []


static func ints(data: Dictionary, key: String) -> Array[int]:
	var result: Array[int] = []
	for value in array(data, key):
		result.append(0 if value == null else int(value))
	return result


static func get_str(data: Dictionary, key: String) -> String:
	var value: Variant = data.get(key)
	return "" if value == null else String(value)


static func get_int(data: Dictionary, key: String) -> int:
	var value: Variant = data.get(key)
	return 0 if value == null else int(value)


static func get_bool(data: Dictionary, key: String) -> bool:
	var value: Variant = data.get(key)
	return false if value == null else bool(value)


## JSON 数字通常读成 float。旧档也有用十进制字符串保存的整数。
static func is_integer(value: Variant) -> bool:
	if value is float:
		return is_finite(value) and value == int(value)
	return value is int or (value is String and value.is_valid_int())


## 旧存档和设置还接受数字及 true / yes 字符串。ROM 表不做这种转换。
static func saved_flag(value: Variant, fallback := false) -> bool:
	if value is bool:
		return value
	if value is String:
		match value.to_lower():
			"true", "yes": return true
			"false", "no": return false
		return fallback
	return int(value) != 0 if value is int or value is float else fallback
