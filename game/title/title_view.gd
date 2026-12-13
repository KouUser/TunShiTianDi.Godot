extends RefCounted
class_name TitleView

class TitleInputWindow extends RefCounted:
	var start_frame: int = 0
	var end_frame: int = 0
	var kind: int = 0

class TitleMusicRequest extends RefCounted:
	var frame: int = 0
	var id: int = 0

class IntroGlyph extends RefCounted:
	var code: int = 0
	var x: int = 0
	var y: int = 0
	var advance: int = 0
	var load_frame: int = 0
	var space: bool = false

class IntroTextRow extends RefCounted:
	var index: int = 0
	var page: int = 0
	var load_frame: int = 0
	var fade_frame: int = 0
	var palette_group: int = 0
	var glyphs: Array = []

class IntroFade extends RefCounted:
	var start_frame: int = 0
	var end_frame: int = 0
	var hold_frames: int = 0

class IntroGroup extends RefCounted:
	var index: int = 0
	var start_frame: int = 0
	var display_frame: int = 0
	var slide_frame: int = 0
	var portraits: Array = []

class TitleData extends RefCounted:
	var schema_version: int = 0
	var first_frame: int = 0
	var last_frame: int = 0
	var loop_start_frame: int = 0
	var loop_end_frame: int = 0
	var title_ready_frame: int = 0
	var title_wait_start_frame: int = 0
	var attract_start_frame: int = 0
	var source_sha256: String = ""
	var title_resource: String = ""
	var scan_parameter_resource: String = ""
	var input_windows: Array = []
	var music_requests: Array = []
	var text_rows: Array = []
	var global_fades: Array = []
	var groups: Array = []

const REFERENCE_SHA256: String = "d3b1eaf05069ab82796b66593f7d0b2fe6bf888718fcfa00bf527270d4df9e2e"

const _ROOT := "res://assets/resources/"
const _SCRIPT_PATH := "res://assets/resources/Opening/title_script.json"

var data: TitleData = null

var _art: RomArt = null
var _card: PixelImage = null
var _scan: Array = []

static var scan_exit: ScreenFade = ScreenFade.new(140, 8, true)
static var logo_reveal: ScreenFade = ScreenFade.new(148, 40, false)
static var caption_reveal: ScreenFade = ScreenFade.new(188, 40, false)


func _init(art: RomArt) -> void:
	_art = art
	var source := FileAccess.get_file_as_string(_SCRIPT_PATH)
	if source == "":
		push_error("Missing native opening script.")
		return
	var parsed = JSON.parse_string(source)
	if not (parsed is Dictionary):
		push_error("Missing native opening script.")
		return
	data = _parse_data(parsed)
	validate(data)
	var texture: Texture2D = load(_ROOT + data.title_resource + ".png") as Texture2D
	var indices_path := _ROOT + data.title_resource + ".bytes"
	var packed_path := _ROOT + data.scan_parameter_resource + ".bytes"
	var indices: Variant = FileAccess.get_file_as_bytes(indices_path) if FileAccess.file_exists(indices_path) else null
	var packed: Variant = FileAccess.get_file_as_bytes(packed_path) if FileAccess.file_exists(packed_path) else null
	if texture == null or indices == null or packed == null or indices.size() != 256 * 240:
		push_error("Missing static original title art/parameters.")
		return
	_card = RomArt.decode_texture(texture, indices)
	_scan.resize(32)
	for stage in range(32):
		_scan[stage] = TitleRasterRules.build(packed, stage)


static func validate(data: TitleData) -> void:
	if data == null or data.schema_version != 1 or data.source_sha256 != REFERENCE_SHA256 \
			or data.input_windows == null or data.music_requests == null \
			or data.text_rows == null or data.text_rows.size() != 53 \
			or data.groups == null or data.groups.size() != 6 \
			or data.global_fades == null or data.global_fades.size() != 7 \
			or data.last_frame + 1 != data.loop_end_frame:
		push_error("Invalid native opening source script.")
	if data == null:
		return
	var previous: int = 0
	if data.input_windows != null:
		for window in data.input_windows:
			if window.kind < 1 or window.kind > 3 or window.end_frame < window.start_frame \
					or window.start_frame <= previous:
				push_error("Original title input windows overlap or are invalid.")
			previous = window.end_frame
	if data.text_rows != null:
		for i in data.text_rows.size():
			if data.text_rows[i].index != i or data.text_rows[i].glyphs == null:
				push_error("Original intro text records are incomplete.")


static func text_color(brightness: float) -> Color:
	return Color.hex(Color.BLACK.lerp(PaletteDisplay.color(0x20), brightness).to_rgba32())


static func _parse_data(d: Dictionary) -> TitleData:
	var data := TitleData.new()
	data.schema_version = int(d.get("schemaVersion", 0))
	data.first_frame = int(d.get("firstFrame", 0))
	data.last_frame = int(d.get("lastFrame", 0))
	data.loop_start_frame = int(d.get("loopStartFrame", 0))
	data.loop_end_frame = int(d.get("loopEndFrame", 0))
	data.title_ready_frame = int(d.get("titleReadyFrame", 0))
	data.title_wait_start_frame = int(d.get("titleWaitStartFrame", 0))
	data.attract_start_frame = int(d.get("attractStartFrame", 0))
	data.source_sha256 = str(d.get("sourceSha256", ""))
	data.title_resource = str(d.get("titleResource", ""))
	data.scan_parameter_resource = str(d.get("scanParameterResource", ""))
	for w in _as_array(d.get("inputWindows")):
		var window := TitleInputWindow.new()
		window.start_frame = int(w.get("startFrame", 0))
		window.end_frame = int(w.get("endFrame", 0))
		window.kind = int(w.get("kind", 0))
		data.input_windows.append(window)
	for m in _as_array(d.get("musicRequests")):
		var request := TitleMusicRequest.new()
		request.frame = int(m.get("frame", 0))
		request.id = int(m.get("id", 0))
		data.music_requests.append(request)
	for r in _as_array(d.get("textRows")):
		var row := IntroTextRow.new()
		row.index = int(r.get("index", 0))
		row.page = int(r.get("page", 0))
		row.load_frame = int(r.get("loadFrame", 0))
		row.fade_frame = int(r.get("fadeFrame", 0))
		row.palette_group = int(r.get("paletteGroup", 0))
		for g in _as_array(r.get("glyphs")):
			var glyph := IntroGlyph.new()
			glyph.code = int(g.get("code", 0))
			glyph.x = int(g.get("x", 0))
			glyph.y = int(g.get("y", 0))
			glyph.advance = int(g.get("advance", 0))
			glyph.load_frame = int(g.get("loadFrame", 0))
			glyph.space = bool(g.get("space", false))
			row.glyphs.append(glyph)
		data.text_rows.append(row)
	for f in _as_array(d.get("globalFades")):
		var fade := IntroFade.new()
		fade.start_frame = int(f.get("startFrame", 0))
		fade.end_frame = int(f.get("endFrame", 0))
		fade.hold_frames = int(f.get("holdFrames", 0))
		data.global_fades.append(fade)
	for grp in _as_array(d.get("groups")):
		var group := IntroGroup.new()
		group.index = int(grp.get("index", 0))
		group.start_frame = int(grp.get("startFrame", 0))
		group.display_frame = int(grp.get("displayFrame", 0))
		group.slide_frame = int(grp.get("slideFrame", 0))
		for p in _as_array(grp.get("portraits")):
			group.portraits.append(int(p))
		data.groups.append(group)
	return data


static func _as_array(value: Variant) -> Array:
	return value if value is Array else []
