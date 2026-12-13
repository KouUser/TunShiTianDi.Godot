extends RefCounted
class_name BattleFallenArt

const SOURCE_SHA256 := "8c2d24803049a9a834a81050137cab17734eec6943e3a3a3ab41946796768c94"

static var shared = null

static func get_shared() -> BattleFallenArt:
	if shared == null:
		shared = BattleFallenArt.new()
	return shared

class Cell:
	var x: int = 0
	var y: int = 0
	var tile: int = 0
	var flip_x: bool = false

	static func from_dict(d: Dictionary) -> Cell:
		var v := Cell.new()
		v.x = int(d.get("x", 0))
		v.y = int(d.get("y", 0))
		v.tile = int(d.get("tile", 0))
		v.flip_x = bool(d.get("flipX", false))
		return v

class Profile:
	var group: int = 0
	var ally = null
	var enemy = null

	static func from_dict(d: Dictionary) -> Profile:
		var v := Profile.new()
		v.group = int(d.get("group", 0))
		v.ally = Profile.cells(d.get("ally", null))
		v.enemy = Profile.cells(d.get("enemy", null))
		return v

	static func cells(raw: Variant) -> Variant:
		if not (raw is Array):
			return null
		var arr: Array[Cell] = []
		for c in raw:
			arr.append(Cell.from_dict(c) if c is Dictionary else null)
		return arr

class Unit:
	var group: int = 0
	var palette: int = 0
	var walking_group: int = 0

	static func from_dict(d: Dictionary) -> Unit:
		var v := Unit.new()
		v.group = int(d.get("group", 0))
		v.palette = int(d.get("palette", 0))
		v.walking_group = int(d.get("walkingGroup", 0))
		return v

var source_units = []
var source_palette: Array = []
var profiles: Array = []
var tiles = []
var colors: Array[Color] = []
var sprites: Dictionary = {}

func _init() -> void:
	profiles.resize(256)
	var text := FileAccess.get_file_as_string("res://assets/resources/Rom/Battle/sanguowai_death_poses.json")
	var parsed: Variant = JSON.parse_string(text)
	var source: Variant = parsed if parsed is Dictionary else null
	if source != null and (int(source.get("schemaVersion", 0)) != 1 or \
		str(source.get("sourceSha256", "")) != SOURCE_SHA256):
		source = null
	var palette: Variant = source.get("palette", null) if source != null else null
	var units: Variant = source.get("units", null) if source != null else null
	var profiles_raw: Variant = source.get("profiles", null) if source != null else null
	var tiles_raw: Variant = source.get("tiles", null) if source != null else null
	if source == null or not (palette is Array) or palette.size() != 16 or \
		not (units is Array) or units.size() != 256 or not (profiles_raw is Array) or \
		not (tiles_raw is Array):
		push_error("Missing or invalid Sanguowai defeat graphics.")
		source_units = null
		return
	source_units.resize(units.size())
	for i in units.size():
		source_units[i] = Unit.from_dict(units[i])
	for profile in profiles_raw:
		var p := Profile.from_dict(profile)
		profiles[p.group] = p
	tiles.resize(tiles_raw.size())
	for i in tiles_raw.size():
		var s := str(tiles_raw[i])
		var tile: Array[int] = []
		tile.resize(16)
		for b in 16:
			tile[b] = s.substr(b * 2, 2).hex_to_int()
		tiles[i] = tile
	source_palette.resize(palette.size())
	for i in palette.size():
		source_palette[i] = int(palette[i])
		colors.append(PaletteDisplay.color(source_palette[i]))

func palette(source_id: int) -> int:
	if source_units == null:
		return 0
	return source_units[source_id].palette

func try_draw(screen, source_id: int, side: int, position: Vector2i,
	character_id: int, character_colors: Variant) -> bool:
	if source_units == null or source_id < 0 or source_id >= source_units.size():
		return false
	var unit: Unit = source_units[source_id]
	var group: int = unit.group if unit.walking_group == 0 else unit.walking_group
	if group < 0:
		return false
	var key := [(group * 4 + unit.palette) * 2 + side, character_id, character_colors]
	if not sprites.has(key):
		var profile: Profile = profiles[group]
		sprites[key] = decode(profile.ally if side == 0 else profile.enemy, unit.palette,
			character_colors, character_id)
	var sprite: Dictionary = sprites[key]
	if sprite.image == null:
		return false
	var previous_layer: String = screen.draw_layer
	screen.draw_layer = "Actor"
	screen.blit(sprite.image, 0, 0, sprite.image.width, sprite.image.height,
		position.x + sprite.Offset.x, position.y + sprite.Offset.y)
	screen.draw_layer = previous_layer
	return true

func decode(cells, palette: int, character_colors: Variant, character_id: int = -1) -> Dictionary:
	if cells == null or cells.size() == 0:
		push_error("Missing Sanguowai defeat sprite cells.")
		return {image = null, Offset = Vector2i.ZERO}
	var left: int = cells[0].x
	var top: int = cells[0].y
	var right: int = left + 8
	var bottom: int = top + 8
	for cell in cells:
		left = mini(left, cell.x)
		top = mini(top, cell.y)
		right = maxi(right, cell.x + 8)
		bottom = maxi(bottom, cell.y + 8)
	var width: int = right - left
	var height: int = bottom - top
	var pixels := PixelImage.transparent_pixels(width * height)
	var indices: Array = []
	indices.resize(width * height)
	indices.fill(0)
	for i in range(cells.size() - 1, -1, -1):
		var cell: Cell = cells[i]
		var tile: Array = tiles[cell.tile]
		var swatch := ActorColors.action_tile(character_id, ActorColors.FALLEN_POSE, i)
		for row in 8:
			for column in 8:
				var bit: int = column if cell.flip_x else 7 - column
				var color: int = (tile[row] >> bit & 1) | ((tile[row + 8] >> bit & 1) << 1)
				if color == 0:
					continue
				var x: int = cell.x - left + column
				var y: int = cell.y - top + row
				var color_index: int = palette * 4 + color
				var display: Color = colors[color_index] if character_colors == null else character_colors[color - 1]
				if character_id >= 0 and character_colors == null:
					var painted := ActorColors.action_pixel(swatch, 7 - bit, row)
					if painted.a8 != 0:
						display = painted
				pixels[y * width + x] = display
				indices[y * width + x] = PaletteDisplay.index(display)
	return {image = PixelImage.from_sprite_pixels(width, height, pixels, indices), Offset = Vector2i(left, top)}
