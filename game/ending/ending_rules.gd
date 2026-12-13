extends RefCounted
class_name EndingRules

const REFERENCE_SHA256: String = "d3b1eaf05069ab82796b66593f7d0b2fe6bf888718fcfa00bf527270d4df9e2e"
const TAIL_CALLBACK: int = 0xB469

static var ending_data = null


class EndingActorPose extends RefCounted:
	var source_index: int = 0
	var general_id: int = 0
	var direction: int = 0
	var animation: int = 0
	var flip_x: bool = false
	var pixel_x: float = 0.0
	var pixel_y: float = 0.0

	static func from_dict(d: Dictionary) -> EndingActorPose:
		var v := EndingActorPose.new()
		v.source_index = int(d.get("sourceIndex", 0))
		v.general_id = int(d.get("generalId", 0))
		v.direction = int(d.get("direction", 0))
		v.animation = int(d.get("animation", 0))
		v.flip_x = bool(d.get("flipX", false))
		v.pixel_x = float(d.get("pixelX", 0.0))
		v.pixel_y = float(d.get("pixelY", 0.0))
		return v


class EndingMap extends RefCounted:
	var index: int = 0
	var x: int = 0
	var y: int = 0
	var place: int = 0
	var category: int = 0
	var direction: int = 0
	var source_frame: int = 0
	var world_clock: int = 0
	var actors: Array = []  # 元素 EndingActorPose

	static func from_dict(d: Dictionary) -> EndingMap:
		var v := EndingMap.new()
		v.index = int(d.get("index", 0))
		v.x = int(d.get("x", 0))
		v.y = int(d.get("y", 0))
		v.place = int(d.get("place", 0))
		v.category = int(d.get("category", 0))
		v.direction = int(d.get("direction", 0))
		v.source_frame = int(d.get("sourceFrame", 0))
		v.world_clock = int(d.get("worldClock", 0))
		for a in d.get("actors", []):
			v.actors.append(EndingActorPose.from_dict(a))
		return v


class EndingStage extends RefCounted:
	var key: String = ""
	var content: String = ""
	var frames: int = 0
	var scene: int = -1
	var card: int = -1
	var palette_offset: int = 0
	var music: int = -2
	var source_frame: int = 0
	var frozen: bool = false
	var black: bool = false
	var fade: ScreenFade = ScreenFade.new(0, 0, false)

	static func from_dict(d: Dictionary) -> EndingStage:
		var v := EndingStage.new()
		v.key = String(d.get("key", ""))
		v.content = String(d.get("content", ""))
		v.frames = int(d.get("frames", 0))
		v.scene = int(d.get("scene", -1))
		v.card = int(d.get("card", -1))
		v.palette_offset = int(d.get("paletteOffset", 0))
		v.music = int(d.get("music", -2))
		v.source_frame = int(d.get("sourceFrame", 0))
		v.frozen = bool(d.get("frozen", false))
		v.black = bool(d.get("black", false))
		return v


class EndingData extends RefCounted:
	var schema_version: int = 0
	var total_frames: int = 0
	var source_sha256: String = ""
	var method: String = ""
	var maps: Array = []    # 元素 EndingMap
	var stages: Array = []  # 元素 EndingStage

	static func from_dict(d: Dictionary) -> EndingData:
		var v := EndingData.new()
		v.schema_version = int(d.get("schemaVersion", 0))
		v.total_frames = int(d.get("totalFrames", 0))
		v.source_sha256 = String(d.get("sourceSha256", ""))
		v.method = String(d.get("method", ""))
		for m in d.get("maps", []):
			v.maps.append(EndingMap.from_dict(m))
		for s in d.get("stages", []):
			v.stages.append(EndingStage.from_dict(s))
		return v


static func data() -> EndingData:
	if ending_data == null:
		var text := FileAccess.get_file_as_string("res://assets/resources/Rom/Ending/ending_data.json")
		if text == "":
			push_error("Missing original ending timeline.")
			return null
		var parsed: Variant = JSON.parse_string(text)
		if parsed == null or not (parsed is Dictionary):
			push_error("Missing original ending timeline.")
			return null
		ending_data = EndingData.from_dict(parsed)
		if not validate(ending_data):
			return null
	return ending_data


static func validate(data: EndingData) -> bool:
	if data == null or data.schema_version != 1 or data.source_sha256 != REFERENCE_SHA256 \
			or data.maps.size() != 8 or data.stages.is_empty():
		push_error("Invalid original ending data.")
		return false
	var frame: int = 0
	for stage in data.stages:
		if stage.source_frame != frame or stage.frames < 0 or stage.palette_offset < 0 \
				or stage.palette_offset > 64 or stage.palette_offset % 16 != 0:
			push_error("Ending timeline is not contiguous or has invalid palette stages.")
			return false
		frame += stage.frames
	if frame != data.total_frames or data.total_frames != 6288 \
			or data.stages[data.stages.size() - 1].key != "Terminal":
		push_error("Ending must reach the original persistent thank-you card.")
		return false
	# Each ROM fade contains four timing records. Give the entire group
	# one curve while keeping every scene and music cue on its own frame.
	var i := 0
	while i < data.stages.size():
		var first = data.stages[i]
		if not first.frozen:
			i += 1
			continue
		var fading_out: bool = first.palette_offset == 16
		var duration: int = 0
		for step in range(4):
			var offset: int = (step + 1 if fading_out else 3 - step) * 16
			if i + step >= data.stages.size() or not data.stages[i + step].frozen \
					or data.stages[i + step].palette_offset != offset \
					or data.stages[i + step].frames <= 0:
				push_error("Incomplete ending fade at " + first.key)
				return false
			duration += data.stages[i + step].frames
		var fade := ScreenFade.new(first.source_frame, duration, fading_out)
		for step in range(4):
			data.stages[i + step].fade = fade
		i += 4
	return true


static func stage_at(data: EndingData, frame: int) -> Array:
	var f: int = maxi(0, frame)
	for i in data.stages.size():
		var stage = data.stages[i]
		if stage.frames == 0 or f < stage.frames:
			return [i, f]
		f -= stage.frames
	return [data.stages.size() - 1, 0]


## actor 4 still disappears when story bit 10 is set; other seven views have
## no conditional NPC deployment callbacks.
static func actor_visible(scene: int, source_index: int, kong_ming_joined: bool, general_state: int = 0x80) -> bool:
	if source_index >= 3 and general_state != 0x80:
		return false
	return scene != 4 or source_index != 4 or not kong_ming_joined
