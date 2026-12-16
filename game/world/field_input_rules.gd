## 地图按键使用 C29F–C2A8 的按下沿掩码。方向查 E5E4 表，索引取按住状态的低四位。
class_name FieldInputRules
extends RefCounted

const RIGHT := 1
const LEFT := 2
const DOWN := 4
const UP := 8

# E5E4 uses source direction0/1/2/3 = Up/Down/Left/Right.
const DIRECTIONS := [-1, 1, 3, -1, 2, 2, 2, -1, 0, 0, 0, -1, -1, -1, -1, -1]

## Fixed C29F-C2A8 edge mask and E5E4 direction table.


static func direction(held_buttons: int) -> int:
	return DIRECTIONS[held_buttons & 15]


static func new_buttons(previous_buttons: int, held_buttons: int) -> int:
	return held_buttons & (~previous_buttons) & 15
