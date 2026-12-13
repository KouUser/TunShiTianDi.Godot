extends RefCounted
class_name PaletteDisplay

static var colors = null
static var indices: Dictionary = {}

static func ensure_loaded() -> void:
	if colors != null:
		return
	var text := FileAccess.get_file_as_string("res://assets/resources/Rom/Indexed/palette.json")
	if text == "":
		push_error("Missing original NES display palette.")
		return
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null or not (parsed is Dictionary) or not parsed.has("colors"):
		push_error("Missing original NES display palette.")
		return
	var packed: Array = parsed["colors"]
	if packed == null or packed.size() != 64:
		push_error("Expected 64 NES palette colours.")
		return
	colors = []
	colors.resize(64)
	indices = {}
	for i in colors.size():
		var v := int(packed[i])
		colors[i] = Color8(v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, 255)
		var key: int = colors[i].to_rgba32() >> 8
		if not indices.has(key):
			indices[key] = i
	indices[0] = 0x0F
	# Original text/UI palette uses 0x20. Art with ambiguous RGB white
	# carries its exact source index in the decoded .bytes sidecar.
	indices[Color8(255, 255, 255, 255).to_rgba32() >> 8] = 0x20
	indices[Color8(248, 248, 248, 255).to_rgba32() >> 8] = 0x20

static func color(code: int) -> Color:
	ensure_loaded()
	if colors == null:
		return Color(0, 0, 0, 0)
	return colors[code & 63]

static func index(color: Color) -> int:
	ensure_loaded()
	if colors == null:
		return 0
	var key := color.to_rgba32() >> 8
	if indices.has(key):
		return int(indices[key])
	var closest := 0x0F
	var distance := 0x7FFFFFFF
	for i in colors.size():
		var dr: int = color.r8 - colors[i].r8
		var dg: int = color.g8 - colors[i].g8
		var db: int = color.b8 - colors[i].b8
		var d: int = dr * dr + dg * dg + db * db
		if d < distance:
			distance = d
			closest = i
	indices[key] = closest
	return closest
