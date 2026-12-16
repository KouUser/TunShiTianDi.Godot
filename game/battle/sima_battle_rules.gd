## 司马懿战的反制指令在 D456 确认后开始计时，只接受新按下的方向键（0E:B2E3–B31F）。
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
