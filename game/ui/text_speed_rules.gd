## 会话字节 4F 控制逐字显示的间隔（DC63–DC77）。换行、翻页和菜单的等待独立计算。
class_name TextSpeedRules
extends RefCounted

const DEFAULT_RAW := 2
# Verified D1240292 FB example. Other caller/page controls must not
# be inferred from this one newline timing observation.
const RECORD_QUESTION_FB_EXTRA_FRAMES := 3

## FixedDC63..DC77 tile delay controlled by session byte4F.
## This governs paced text, independently of walking or animation time.
## Caller-owned newline, page and menu preparation waits remain separate.


static func validate_raw(raw: int) -> int:
	if raw != 0 and raw != 2 and raw != 4:
		push_error("ArgumentOutOfRangeException: raw (Expected source text speed0,2,4.)")
		return -1
	return raw


static func from_selection(selection: int) -> int:
	if selection < 0 or selection > 2:
		push_error("ArgumentOutOfRangeException: selection")
		return -1
	return selection * 2


static func glyph_frames(raw: int, pixel_advance: int, blank: bool = false) -> int:
	var checked_raw := validate_raw(raw)
	if checked_raw < 0:
		return 0
	if pixel_advance <= 0:
		push_error("ArgumentOutOfRangeException: pixelAdvance")
		return 0
	var tiles: int = (pixel_advance + 7) / 8
	return tiles * (checked_raw + 1 + (2 if blank else 0))
