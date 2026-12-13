extends RefCounted
class_name CharacterAppearance

var frames: Array = [null, null, null, null, null, null]
## 侧面两帧在原图里朝左（三国外传素材为是）。
var side_frames_face_left: bool = true

## Direction 0 up, 1 right, 2 down, 3 left, matching GameState.
static func frame(direction: int, step: int) -> int:
	return (2 if (direction & 3) == 0 else 0 if (direction & 3) == 2 else 4) + (step & 1)

func flip(direction: int, frame: int, mirror_override) -> bool:
	var flip: bool = bool(mirror_override) if mirror_override != null else (direction & 3) == 3
	return !flip if frame >= 4 and side_frames_face_left else flip
