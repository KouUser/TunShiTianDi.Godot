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


## 旧存档和设置还接受数字及 true / yes 字符串。ROM 表不做这种转换。
static func saved_flag(value: Variant) -> bool:
	if value is bool:
		return value
	if value is String:
		return value.to_lower() in ["true", "yes"]
	return value != null and int(value) != 0
