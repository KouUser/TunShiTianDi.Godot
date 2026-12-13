extends RefCounted
class_name RomArt

const RESOURCE_ROOT: String = "res://assets/resources/Rom/"
const INDEXED_ROOT: String = "res://assets/resources/Rom/Indexed/"
const MAP_ROOT := "res://assets/tilesets/fc2/"

var database = null
var maps: Array = []  # PixelImage[7]
var characters = null
var water: PixelImage = null
var banks: PixelImage = null
var lousang_map: PixelImage = null
var lousang_water: PixelImage = null
var lousang_shore: PixelImage = null
var prefer_true_color: bool = false
var true_color_asset_count: int = 0
var title: PixelImage = null
var opening_oath: PixelImage = null

func _init(db) -> void:
	database = db
	# Historical colour experiments apply to the original maps and UI.
	prefer_true_color = (OS.get_cmdline_args() + OS.get_cmdline_user_args()).has("--enhanced-colors")
	maps.resize(7)
	for i in maps.size():
		maps[i] = load_data("maps_" + str(i))
	characters = BattleCharacterArt.new(database)
	water = load_data("water_animations")
	if not prefer_true_color:
		banks = decode_texture(load(WorldVisualRules.SHORE_ATLAS) as Texture2D)
		lousang_map = maps[5]
		lousang_water = water
		var shore_path := RESOURCE_ROOT + "LouSang/shore_lousang.png"
		var shore: Texture2D = load(shore_path) as Texture2D if ResourceLoader.exists(shore_path) else null
		if shore == null or shore.get_width() != 64 or shore.get_height() != 16:
			push_error("Invalid Lou Sang shoreline atlas.")
		else:
			lousang_shore = decode_texture(shore, null)
	title = load_data("title", false)
	var oath_path := "res://assets/resources/Opening/oath_background.png"
	if ResourceLoader.exists(oath_path):
		opening_oath = decode_texture(load(oath_path) as Texture2D, null)
	else:
		push_error("Missing original oath scene.")

func load_data(name: String, required: bool = true) -> PixelImage:
	var source: Texture2D = null
	var map_art := name.begins_with("maps_") or name == "water_animations"
	var fc2 := map_art and not prefer_true_color
	if prefer_true_color:
		var true_color_path := RESOURCE_ROOT + "TrueColor/" + name + ".png"
		if ResourceLoader.exists(true_color_path):
			source = load(true_color_path) as Texture2D
			if source != null:
				true_color_asset_count += 1
	if source == null:
		var base_path := (MAP_ROOT if fc2 else RESOURCE_ROOT) + name + ".png"
		if ResourceLoader.exists(base_path):
			source = load(base_path) as Texture2D
	if source == null:
		if required:
			push_error("Missing decoded ROM image: " + name)
		return null
	var indices = null
	var sidecar_path := (MAP_ROOT if fc2 else INDEXED_ROOT) + name + ".bytes"
	if FileAccess.file_exists(sidecar_path):
		indices = FileAccess.get_file_as_bytes(sidecar_path)
	elif map_art:
		push_error("Missing original NES palette index sidecar: " + name)
		return null
	if prefer_true_color and name == "water_animations":
		var palette := Image.create_from_data(source.get_width(), source.get_height(), false, Image.FORMAT_L8, indices)
		indices = eastward_palette_rows(palette).get_data()
		source = ImageTexture.create_from_image(eastward_palette_rows(source.get_image()))
	return decode_texture(source, indices)

# 增强色图集每行独立平铺 8 像素，按首帧向右循环。普通图集的 16 像素水纹在导出前已烘焙。
static func eastward_palette_rows(source: Image) -> Image:
	var height := source.get_height()
	var frames := Image.create_empty(64, height, false, source.get_format())
	for phase in 8:
		var x := phase * 8
		frames.blit_rect(source, Rect2i(0, 0, 8 - phase, height), Vector2i(x + phase, 0))
		if phase > 0:
			frames.blit_rect(source, Rect2i(8 - phase, 0, phase, height), Vector2i(x, 0))
	return frames

## 导入资源直接作为纹理使用，按需读取像素。
static func decode_texture(source: Texture2D, palette_indices = null) -> PixelImage:
	if source == null:
		return null
	return PixelImage.new(source, palette_indices)


func uses_lousang_art(place: int, category: int) -> bool:
	return place == 0x7F and category == 5 and lousang_map != null

## 二代每格水的四个象限各占一行。旧版增强色图集仍按四组调色板排列。
func water_row(category: int, block: int, quadrant: int, village := false) -> int:
	if prefer_true_color:
		return category * 4 + WorldVisualRules.water_palette(category, block)
	return category * 4 + (quadrant ^ 2 if village else quadrant)

# 旧掩码只包含整块的水象限。混合地块让四个象限同相播放，再盖回固定岸线。
func world_bank(category: int, block: int) -> int:
	if category != 0 or banks == null:
		return 0
	var slot := WorldVisualRules.WORLD_BANKS.find(block)
	return WorldVisualRules.WORLD_RIM + slot if slot >= 0 else 0


func map_block(screen, block: int, category: int, x: int, y: int, frame: int = 0, place: int = -1, shore_edges: int = 0) -> void:
	category = clampi(category, 0, 6)
	var lousang := uses_lousang_art(place, category)
	screen.blit(lousang_map if lousang else maps[category], (block & 15) * 16, (block >> 4) * 16, 16, 16, x, y)
	var bank := world_bank(category, block)
	var mask := 15 if bank else WorldVisualRules.water_mask(category, block)
	var source_x := WorldVisualRules.water_source_x(WorldVisualRules.water_phase(frame))
	for quadrant in 4:
		if (mask & (1 << quadrant)) != 0:
			var source_y := water_row(category, block, quadrant, lousang) * 8
			screen.blit(lousang_water if lousang else water, source_x, source_y, 8, 8, x + (quadrant & 1) * 8, y + (quadrant >> 1) * 8)
	if bank:
		var pos := WorldVisualRules.shore_coords(bank) * 16
		screen.blit(banks, pos.x, pos.y, 16, 16, x, y)
	if lousang and shore_edges != 0:
		for edge in 4:
			if (shore_edges & (1 << edge)) != 0:
				screen.blit(lousang_shore, edge * 16, 0, 16, 16, x, y)

func character(screen, id: int, direction: int, animation: int, x: int, y: int, mirror_override = null, tint: Variant = null) -> void:
	draw_character(screen, characters.walk(id), direction, animation, x, y, mirror_override, tint)

func fallen_battle_character(screen, id: int, side: int, position: Vector2i) -> void:
	var source_id := BattleCharacterArt.battle_source_id(id)
	if BattleFallenArt.get_shared().try_draw(screen, source_id, side, position, id, character_battle_colors(id)):
		return
	var fallen: PixelImage = characters.fallen_frame(characters.walk(id))
	var previous_layer: String = screen.draw_layer
	screen.draw_layer = "Actor"
	screen.blit(fallen, 0, 0, fallen.width, fallen.height, position.x, position.y, side == 0)
	screen.draw_layer = previous_layer

func character_battle_colors(id: int):
	return characters.get_battle_colors(id)

func world_character(screen, id: int, direction: int, animation: int, x: int, y: int, mirror_override = null) -> void:
	draw_character(screen, characters.field_walk(id), direction, animation, x, y, mirror_override, null)

func draw_character(screen, sheet: PixelImage, direction: int, animation: int, x: int, y: int, mirror_override, tint: Variant) -> void:
	var frame := (2 if direction == 0 else 0 if direction == 2 else 4) + (animation & 1)
	var flip: bool = bool(mirror_override) if mirror_override != null else direction == 3
	# Sanguowai authored profile frames face left.
	if frame >= 4:
		flip = !flip
	elif (animation & 1) != 0 and characters.frame_pair_duplicated(sheet, frame):
		flip = !flip
	draw_actor_frame(screen, sheet, frame, x, y, flip, tint)

func draw_actor_frame(screen, sheet: PixelImage, frame: int, x: int, y: int, flip: bool, tint: Variant, transpose: bool = false) -> void:
	var previous_layer: String = screen.draw_layer
	screen.draw_layer = "Actor"
	screen.blit(sheet, frame * 16, 0, 16, 16, x, y, flip, tint, transpose)
	screen.draw_layer = previous_layer

func portrait(screen, id: int, x: int, y: int, flip_x: bool = false) -> void:
	var portrait = character_portrait(id)
	if portrait == null:
		return
	screen.blit(portrait, 0, 0, 48, 48, x, y, flip_x)

func portrait_bounds(screen, id: int, bounds: Rect2i, flip_x: bool) -> void:
	var portrait = characters.full_size_portrait(id)
	if portrait == null:
		return
	screen.blit_ui_sprite(portrait.source_texture, 0, bounds, UiSkin.untinted, true, flip_x)


func dialogue_portrait(screen, id: int, on_left: bool) -> void:
	portrait(screen, id, 24 if on_left else 184, 160, not on_left)

func bed_character(screen, id: int, x: int, y: int) -> void:
	draw_actor_frame(screen, characters.walk(id), 0, x, y, false, null, true)

func character_portrait(id: int):
	return characters.portrait(id)

func reference_glyph(target, code: int, x: int, y: int, color: Color) -> void:
	target.draw_text(String.chr(database.reference_character(code)), x, y, 16, 16, UiSkin.BODY_SIZE, color)

func advance(unicode: int) -> int:
	if unicode == 32:  # ' '
		return 8
	if unicode == 0x3000:  # 全角空格
		return 16
	var glyph = database.glyph(unicode)
	if glyph == null and unicode >= 33 and unicode <= 126:  # '!'..'~' 全角回退
		glyph = database.glyph(unicode + 0xFEE0)
	return 16 if glyph == null else glyph.advance

func measure(text) -> int:
	var width := 0
	for character in "" if text == null else text:
		if character != "\n":
			width += advance(character.unicode_at(0))
	return width

## Compact counters retain their original number columns.
func number(screen, text, x: int, y: int, tint: Variant = null) -> void:
	for character in "" if text == null else text:
		if character != " " and character != "\u3000":
			screen.draw_text(character, x, y - 1, 8, 10, UiSkin.COMPACT_SIZE, UiSkin.untinted if tint == null else tint)
		x += advance(character.unicode_at(0))

func text_line(screen, text: String, x: int, y: int, width: int, color: Color) -> void:
	var length := 0
	var used := 0
	for character in text:
		used += advance(character.unicode_at(0))
		if used > width:
			break
		length += 1
	screen.draw_text(text.substr(0, length), x, y, width, 16, UiSkin.BODY_SIZE, color)

func label_value_line(screen, label: String, value: int, x: int, y: int, width: int, color: Color) -> void:
	var number := str(value)
	# SimSun uses equal advances for ASCII spaces and decimal digits.
	var cells: int = width / (UiSkin.BODY_SIZE / 2)
	var label_cells: int = (measure(label) + 7) / 8
	var row: String = label + number.lpad(maxi(number.length() + 1, cells - label_cells))
	screen.draw_text(row, x, y, width, 16, UiSkin.BODY_SIZE, color)

func text(screen, text, x: int, y: int, tint: Variant = null, maximum_width: int = 256, font_size: int = UiSkin.BODY_SIZE) -> void:
	var origin_x := x
	for character in "" if text == null else text:
		if character == "\n":
			x = origin_x
			y += 18
			continue
		var advance := self.advance(character.unicode_at(0))
		if x + advance > origin_x + maximum_width:
			break
		if character != " " and character != "\u3000":
			screen.draw_text(character, x, y, advance, 16, font_size, UiSkin.untinted if tint == null else tint)
		x += advance

func cursor(screen, x: int, y: int) -> void:
	for row in 7:
		screen.fill(x, y + row, row + 1 if row <= 3 else 7 - row, 1, Color8(255, 255, 255, 255))
