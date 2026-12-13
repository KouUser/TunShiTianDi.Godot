## 司马懿计策抵抗输入（bank0E B2E3-B31F，D456 确认之后）。
##
##   SimaCounterspell → 本 .gd 的 class_name 取 SimaCounterspell
##   SimaCounterspell.new() / SimaCounterspell.SimaInputResult
##   （无属性系统刚需；调用方仅读取，私有性以注释约束）。
## - static readonly Sequence → const 数组（8,8,4,4,2,1,8,4 原样）。
## - 帧语义逐行保留：先查满 8 再吃本帧输入；第 8 键在帧 255 输入 → 帧 256 判成功；
##   在帧 256 输入 → TimedOut 优先于本帧输入后的状态。
## - `newlyPressedButtons &= 255` 保留；无除法、无 out/ref。

class_name SimaCounterspell
extends RefCounted

enum SimaInputResult { WAITING, SUCCEEDED, TIMED_OUT }

const SEQUENCE := [8, 8, 4, 4, 2, 1, 8, 4]
const WINDOW_FRAMES := 256

var frames := 0
var matched := 0
var result: int = SimaInputResult.WAITING

## Selected ROM bank0E B2E3-B31F, after its D456 confirmation.


func tick(newly_pressed_buttons: int) -> int:
	if result != SimaInputResult.WAITING:
		return result
	frames += 1
	# Original checks completion BEFORE processing this frame's input.
	# The eighth key on frame255 succeeds on256; on256 it is too late.
	if matched == SEQUENCE.size():
		result = SimaInputResult.SUCCEEDED
		return result
	newly_pressed_buttons &= 255
	if newly_pressed_buttons != 0:
		matched = matched + 1 if newly_pressed_buttons == SEQUENCE[matched] else 0
	if frames == WINDOW_FRAMES:
		result = SimaInputResult.TIMED_OUT
	return result
