extends RefCounted
class_name SongUiFont

const BODY_SIZE: int = 14
const COMPACT_SIZE: int = 9
static var white: Color = Color8(255, 255, 255, 255)

static var readout_outline: Color = Color8(0, 0, 0, 255)

static var database = null
static var font_atlas: PixelImage = null
static var atlas_tried: bool = false
static var ref_image: Image = null
static var ref_tried: bool = false
static var _host_codes := {}

const FONT_PATH: String = "res://assets/resources/Rom/font.png"
const REFERENCE_FONT_PATH: String = "res://assets/resources/Localization/reference_font.png"
const ATLAS_COLUMNS: int = 32
const REFERENCE_COLUMNS: int = 64  # 1024px / 16px cell（实测五字模验证）
const CELL_SIZE: int = 16
const LINE_HEIGHT: int = 16


static func ensure_atlas() -> PixelImage:
	if not atlas_tried:
		atlas_tried = true
		if ResourceLoader.exists(FONT_PATH):
			font_atlas = RomArt.decode_texture(load(FONT_PATH) as Texture2D, null)
		if font_atlas == null:
			push_error("Missing ROM glyph atlas: font.png")
	return font_atlas


static func ensure_reference_image() -> Image:
	if not ref_tried:
		ref_tried = true
		if ResourceLoader.exists(REFERENCE_FONT_PATH):
			var img := Image.new()
			if img.load(REFERENCE_FONT_PATH) != OK:
				# 导出包无 raw 字节 → 导入纹理回退（同 sanguowai LoadPng 口径）。
				img = null
				var tex: Texture2D = ResourceLoader.load(REFERENCE_FONT_PATH)
				if tex != null:
					img = tex.get_image()
			if img != null:
				if img.get_format() != Image.FORMAT_RGBA8:
					img.convert(Image.FORMAT_RGBA8)
				ref_image = img
		if ref_image == null:
			push_error("Missing reference glyph atlas: reference_font.png")
	return ref_image


static func glyph_atlas_kind(unicode: int) -> int:
	if database == null:
		return -1
	var u := _effective_unicode(unicode)
	if database.reference_glyphs.has(u):
		return 1
	_ensure_host_codes()
	return 0 if _host_codes.has(u) else -1


static func _ensure_host_codes() -> void:
	if not _host_codes.is_empty() or database == null:
		return
	for row in database.data.glyphs:
		_host_codes[row.unicode] = true


## glyphFor 的 +0xFEE0 回退同源：返回字模表实际命中的 unicode 码。
static func _effective_unicode(unicode: int) -> int:
	if database == null:
		return unicode
	if database.glyphs.has(unicode) or database.reference_glyphs.has(unicode):
		return unicode
	if unicode >= 33 and unicode <= 126:
		return unicode + 0xFEE0
	return unicode


static func _columns_for(unicode: int) -> int:
	return REFERENCE_COLUMNS if glyph_atlas_kind(unicode) == 1 else ATLAS_COLUMNS


static func glyph_for(unicode: int):
	if database == null:
		return null
	var glyph = database.glyph(unicode)
	if glyph == null and unicode >= 33 and unicode <= 126:
		glyph = database.glyph(unicode + 0xFEE0)
	return glyph


## 位图推进量（与 RomArt.Advance / RomTextFormatter.Advance 同语义）。
static func glyph_advance(unicode: int) -> int:
	if unicode == 32:  # ' '
		return 8
	if unicode == 0x3000:  # 全角空格
		return 16
	var glyph = glyph_for(unicode)
	return 16 if glyph == null else glyph.advance


## 字模 cell 左上角（atlasIndex → 各自图集坐标；越界返回负值）。
static func glyph_cell(unicode: int) -> Vector2i:
	var glyph = glyph_for(unicode)
	if glyph == null:
		return Vector2i(-1, -1)
	return cell_for(glyph, _columns_for(unicode))


static func cell_for(glyph, columns: int) -> Vector2i:
	@warning_ignore("integer_division")
	return Vector2i((glyph.atlas_index % columns) * CELL_SIZE, (glyph.atlas_index / columns) * CELL_SIZE)


## 用真图字模量墨迹包围盒（宽, 高）；按来源二选一图集；无字模/无墨 → (0,0)。
static func glyph_pixel_extents(unicode: int) -> Vector2i:
	var glyph = glyph_for(unicode)
	if glyph == null:
		return Vector2i(0, 0)
	var kind := glyph_atlas_kind(unicode)
	if kind < 0:
		return Vector2i(0, 0)
	var cell := cell_for(glyph, REFERENCE_COLUMNS if kind == 1 else ATLAS_COLUMNS)
	var width := 0
	var height := 0
	var min_x := CELL_SIZE
	var min_y := CELL_SIZE
	var max_x := -1
	var max_y := -1
	for row in CELL_SIZE:
		for col in CELL_SIZE:
			if _cell_alpha(kind, cell.x + col, cell.y + row) > 0:
				min_x = mini(min_x, col)
				min_y = mini(min_y, row)
				max_x = maxi(max_x, col)
				max_y = maxi(max_y, row)
	if max_x < 0:
		return Vector2i(0, 0)
	width = max_x - min_x + 1
	height = max_y - min_y + 1
	return Vector2i(width, height)


static func _cell_alpha(kind: int, source_x: int, source_y: int) -> int:
	if kind == 1:
		var ref_image := ensure_reference_image()
		if ref_image == null or source_x < 0 or source_y < 0 or source_x >= ref_image.get_width() \
				or source_y >= ref_image.get_height():
			return 0
		return ref_image.get_pixel(source_x, source_y).a8
	var atlas := ensure_atlas()
	if atlas == null or source_x < 0 or source_y < 0 or source_x >= atlas.width or source_y >= atlas.height:
		return 0
	return atlas.pixels[source_y * atlas.width + source_x].a8


## 保留同名同形入口（GameApplication 调用点不动）。
static func prepare_snapshot(commands: Array) -> void:
	pass


static func rasterize_snapshot(screen: PixelScreen, command: PixelDrawCommand, clipping = null) -> void:
	if screen == null or command == null or command.text == "":
		return
	if database == null:
		return
	if command.layer == BattleView.ARMY_READOUT_LAYER:
		var outline_color := readout_outline
		outline_color.a8 = command.color.a8
		for offset in PixelTextOutline.OFFSETS:
			draw_text_bitmap(screen, command, clipping, outline_color, offset.x, offset.y)
	draw_text_bitmap(screen, command, clipping, command.color, 0, 0)


static func draw_text_bitmap(screen: PixelScreen, command: PixelDrawCommand, clipping,
 color: Color, offset_x: int, offset_y: int) -> void:
	var lines := command.text.split("\n")
	var total_height := lines.size() * LINE_HEIGHT
	var band := 0
	var anchor_column: int = command.horizontal  # 0=Left 1=Center 2=Right（TextAnchor 行内列）
	for line in lines:
		var line_width := 0
		for i in line.length():
			line_width += glyph_advance(line.unicode_at(i))
		var start_x: int = command.x
		if anchor_column == 1:
			@warning_ignore("integer_division")
			start_x += (command.width - line_width) / 2
		elif anchor_column == 2:
			start_x = command.x + command.width - line_width
		var base_y: int = command.y
		@warning_ignore("integer_division")
		var anchor_row: int = command.vertical  # 0=Upper 1=Middle 2=Lower
		if anchor_row == 1:
			@warning_ignore("integer_division")
			base_y += (command.height - total_height) / 2
		elif anchor_row == 2:
			base_y += command.height - total_height
		var glyph_y := base_y + band * LINE_HEIGHT
		var x := start_x
		for i in line.length():
			var unicode: int = line.unicode_at(i)
			var glyph = glyph_for(unicode)
			if glyph != null:
				draw_glyph_cell(screen, command, clipping, unicode, glyph, x, glyph_y, color, offset_x, offset_y)
			x += glyph_advance(unicode)
		band += 1


static func draw_glyph_cell(screen: PixelScreen, command: PixelDrawCommand, clipping,
 unicode: int, glyph, x: int, y: int, color: Color, offset_x: int, offset_y: int) -> void:
	var kind := glyph_atlas_kind(unicode)
	if kind < 0:
		return
	var cell := cell_for(glyph, REFERENCE_COLUMNS if kind == 1 else ATLAS_COLUMNS)
	var cols := mini(CELL_SIZE, glyph.width)
	var rows := mini(CELL_SIZE, glyph.height)
	for row in rows:
		for col in cols:
			var coverage: int = _cell_alpha(kind, cell.x + col, cell.y + row)
			if coverage == 0:
				continue
			draw_snapshot_pixel(screen, command, clipping, x + col + offset_x, y + row - offset_y, color, coverage)


static func draw_snapshot_pixel(screen: PixelScreen, command: PixelDrawCommand, clipping,
 x: int, y: int, color: Color, coverage: int) -> void:
	if clipping == null or clipping.owns_pixel(command.frozen_text_owner, x, y):
		screen.blend_text_pixel(x, y, color, coverage)
