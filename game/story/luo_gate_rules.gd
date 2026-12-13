## 洛阳城门暗号（Fixed F2B0-F2F1：门前 6 次 fresh Up）。
##
##   Step(pushCount, …) 的都是标量字段（PushCount/MapVariant9/Opened 拆开传），
##   不存在依赖 struct 拷贝的别名写回；返回引用安全，另提供 clone()。
## - UpButton=8 与 FieldInputRules.Up（8）一致（照抄，不引用以免跨文件耦合）。
## - `& 255` 收口逐行保留；无除法、无 out/ref。

class_name LuoGateRules
extends RefCounted

const DOOR_X := 196
const DOOR_Y := 710
const REQUIRED_PUSHES := 6
const UP_BUTTON := 8

## Fixed F2B0-F2F1: six fresh Up edges at the Luo fortress door.


static func step(push_count: int, already_open: bool, x: int, y: int, new_buttons: int, map_variant9: int):
	var result := LuoGateStep.new()
	result.push_count = push_count & 255
	result.map_variant9 = map_variant9 & 255
	if already_open or x != DOOR_X or y != DOOR_Y or (new_buttons & UP_BUTTON) == 0:
		return result
	result.push_count = (result.push_count + 1) & 255
	if result.push_count != REQUIRED_PUSHES:
		return result
	result.push_count = 0
	result.map_variant9 = (result.map_variant9 + 1) & 255
	result.opened = true
	return result


# AECC is the deployed door guard's scene-load condition. Pausing,
# releasing a button, another direction and walking away do not reset8C.
static func on_guard_deployment(push_count: int, already_open: bool) -> int:
	return push_count & 255 if already_open else 0


class LuoGateStep extends RefCounted:
	var push_count := 0
	var map_variant9 := 0
	var opened := false

	func clone():
		var v := LuoGateStep.new()
		v.push_count = push_count
		v.map_variant9 = map_variant9
		v.opened = opened
		return v
