extends RefCounted
class_name ScreenFade

var start_frame: int = 0
var duration: int = 0
var fading_out: bool = false

func _init(start_frame: int, fade_duration: int, _fading_out: bool) -> void:
	self.start_frame = start_frame
	duration = fade_duration
	fading_out = _fading_out

var active: bool:
	get: return duration > 0

func brightness_at(frame: float) -> float:
	if not active:
		return 1.0
	var t := clampf((frame - start_frame) / duration, 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	return (1.0 - t) if fading_out else t

static func tint(brightness: float) -> Color:
	var level := roundi(clampf(brightness, 0.0, 1.0) * 255.0) & 0xFF
	return Color8(level, level, level, 255)
