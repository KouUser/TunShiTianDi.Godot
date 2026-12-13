## Godot --headless --path . -s res://tests/smoke/scenery_alpha_smoke.gd
extends SceneTree

const T := 16
const SOURCE := "res://assets/tilesets/scenery_cutouts.png"
const Cutouts := preload("res://tools/scenery_cutouts.gd")
var atlas: Image
var errors := 0
var patterns := {}


func _expect(ok: bool, message: String) -> void:
	if not ok:
		errors += 1
		push_error(message)


func _alpha(place: int, x: int, y: int) -> int:
	var pattern: TileMapPattern = patterns[place]
	var cell := Vector2i(x / T, y / T)
	var uv := pattern.get_cell_atlas_coords(cell) + Vector2i(0, HdField.STATIC_ROW)
	return atlas.get_pixelv(uv * T + Vector2i(x % T, y % T)).a8


func _check_banks() -> void:
	var p := preload("res://tools/fc2_map_sections.gd").new()
	p.place = 127
	p.category = 5
	# 邪马台村东岸连续转角。仅给出水陆位置，逐像素对照二代 28 图页的原排列。
	var river := ["......~~", "......~~", "....~~~~", "...~~~~~", ".~~~~~~~", "..~~~~~~"]
	p.size = Vector2i(river[0].length(), river.size())
	p.canvas = Image.create_empty(p.size.x * T, p.size.y * T, false, Image.FORMAT_RGBA8)
	for row: String in river:
		for x in row.length():
			p.ids.append(0x40 if row[x] == "~" else 0x69)
	p.owned.resize(p.ids.size())
	p.banks.village_banks(p)
	p.banks.paint(p)
	for sample in [[4, 1, "667b97"], [2, 2, "7f7b806481"], [0, 3, "7f667b8081"],
			[0, 4, "7a806481"], [1, 5, "7d8f63"]]:
		var piece := p.motif(0x28, sample[2])
		var rect := Rect2i(Vector2i(sample[0], sample[1]) * T, piece.get_size())
		_expect(p.canvas.get_region(rect).get_data() == piece.get_data(), "FC2 river " + sample[2])
	var shores: TileSet = load("res://assets/tilesets/world_shore.tres")
	var source := shores.get_source(1) as TileSetAtlasSource
	for rail in [WorldVisualRules.VILLAGE_BRIDGE_N, WorldVisualRules.VILLAGE_BRIDGE_S]:
		_expect(source.has_tile(WorldVisualRules.shore_coords(rail)), "missing bridge rail")


func _check_columns(tiles: TileSet, body: Image, catalog: Dictionary, blocks: PackedByteArray) -> void:
	var columns := 0
	var page_index := 0
	for place in catalog:
		var page: Dictionary = catalog[place][0]
		var pattern := tiles.get_pattern(page_index)
		page_index += catalog[place].size()
		if not String(page.image).begins_with("3_palaces/"):
			continue
		var width := int(page.width)
		var start := int(page.offset)
		var margin := TerrainPage.wall_margin(int(place), 3)
		for i in range(width, (int(page.height) - 1) * width):
			if blocks[start + i] != 0x24 or blocks[start + i - width] != 0x0b:
				continue
			columns += 1
			var foot := Vector2i(i % width, i / width + margin)
			# 右半格避开墙根。柱脚右下这三块地纹不应混入旧黑影。
			for step: Vector2i in [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.ONE]:
				if blocks[start + i + step.y * width + step.x] != 0x7b:
					continue
				var pos := pattern.get_cell_atlas_coords(foot + step) * T
				var quadrant := pos + (Vector2i.ONE - step) * 8
				# 东南一格要与左下角对比，右侧可能已是靠墙的另一组地纹。
				var clean := pos + (Vector2i(0, 8) if step == Vector2i.ONE else Vector2i(8, 8))
				var floor_tile := body.get_region(Rect2i(clean, Vector2i(8, 8)))
				var sample := body.get_region(Rect2i(quadrant, Vector2i(8, 8)))
				_expect(sample.get_data() == floor_tile.get_data(), "old column shadow %s %s %s" % [place, foot, step])
	_expect(columns >= 130, "missing palace columns")
	print("Palace columns checked: ", columns)


func _check_ruins(page: Dictionary, blocks: PackedByteArray) -> void:
	var painter := preload("res://tools/fc2_map_sections.gd").new()
	var size := Vector2i(page.width, page.height)
	var ids := blocks.slice(int(page.offset), int(page.offset) + size.x * size.y)
	var image := painter.compose(113, 6, size, ids, null)
	_expect(painter.owned.count(0) == 0, "Luoyang missing tiles")
	var doors := 0
	var shells := 0
	for i in ids.size():
		var pos := Vector2i(i % size.x, i / size.x + TerrainPage.wall_margin(113, 6))
		var cell := image.get_region(Rect2i(pos * T, Vector2i(T, T)))
		if ids[i] in [0x35, 0x36]:
			_expect(cell.get_data() == painter.motif(0x4f, "28").get_data(), "blocked doorway " + str(pos))
			doors += 1
		elif ids[i] in [0x1e, 0x27] and cell.get_data() == painter.motif(0x4f, "16").get_data():
			shells += 1
	_expect(doors == 2 and shells > 0, "Luoyang entrances or collapsed houses")
	var actual := Image.load_from_file(ProjectSettings.globalize_path("res://assets/maps/" + str(page.image)))
	actual.convert(Image.FORMAT_RGBA8)
	preload("res://tools/map_colors.gd").new().paint(image, 113, 6, ids)
	_expect(image.get_data() == actual.get_data(), "Luoyang map is stale")


func _initialize() -> void:
	_check_banks()
	var tiles: TileSet = load("res://assets/tilesets/field_ground.res")
	var foreground: Texture2D = load(SOURCE)
	atlas = foreground.get_image()
	atlas.convert(Image.FORMAT_RGBA8)
	var body := (tiles.get_source(0) as TileSetAtlasSource).texture.get_image()
	body.convert(Image.FORMAT_RGBA8)
	for i in tiles.get_patterns_count():
		var pattern := tiles.get_pattern(i)
		patterns[pattern.resource_name.left(3).to_int()] = pattern
	var offset := Vector2i(0, HdField.STATIC_ROW * T)
	_expect(atlas.get_size() == body.get_size() + offset, "ground and foreground atlas size")
	# 检查导入后的像素。透明区的 RGB 可由 Godot 扩边，不应影响绘制。
	var pixels := atlas.get_data()
	var colors := body.get_data()
	var base := offset.y * atlas.get_width() * 4
	var partial := 0
	var changed := 0
	var visible := 0
	for i in range(0, pixels.size(), 4):
		if pixels[i + 3] == 0:
			continue
		visible += 1
		if pixels[i + 3] != 255:
			partial += 1
		if i >= base:
			var k := i - base
			if pixels[i] != colors[k] or pixels[i + 1] != colors[k + 1] or pixels[i + 2] != colors[k + 2]:
				changed += 1
	_expect(partial == 0 and changed == 0, "semi-transparent or discolored foreground")
	_expect(_alpha(127, 22 * T, 15 * T) == 0 and _alpha(127, 22 * T + 8, 15 * T + 6) == 255,
			"thatch roof must extend into the neighboring cell without carrying soil")
	_expect(_alpha(127, 24 * T + 8, 16 * T + 9) == 255, "dark doorway lost")
	_expect(_alpha(127, 10 * T, 6 * T) == 0 and _alpha(127, 10 * T + 6, 6 * T + 3) == 255,
			"tree crown and soil")
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/maps/index.json"))
	var village: Dictionary = catalog["127"][0]
	var blocks := FileAccess.get_file_as_bytes("res://assets/maps/blocks.bytes")
	_check_columns(tiles, body, catalog, blocks)
	_check_ruins(catalog["113"][0], blocks)
	# 东屋屋檐有两格沿用树的碰撞编号，按实际前景归属检查。
	var ids := blocks.slice(int(village.offset), int(village.offset + village.width * village.height))
	var roles := Cutouts.page_roles(Cutouts.Scene.VILLAGE, ids, int(village.width))
	for i in roles.size():
		if roles[i] != Cutouts.Kind.VILLAGE_TREE:
			continue
		var tile := Vector2i(i % int(village.width), i / int(village.width))
		for col in T:
			_expect(_alpha(127, tile.x * T + col, tile.y * T + 15) == 0,
					"tree clipped at bottom " + str(tile))
	for row in range(15 * T, 18 * T):
		var inside := row >= 15 * T + 8 and row < 17 * T + 8
		_expect(_alpha(127, 16 * T + 1, row) == (255 if inside else 0), "bridge or water at row %d" % row)
	_expect(_alpha(124, 7 * T, 6 * T) == 0 and _alpha(124, 7 * T + 26, 6 * T + 28) == 255,
			"camp cloth and opening")
	_expect(_alpha(124, 2 * T + 13, 4 * T + 3) == 255, "shifted tent skirt lost")
	_expect(_alpha(40, T + 12, 3 * T) == 0, "snow raised with mountain")
	_expect(_alpha(32, T + 8, 8) == 255, "rock face missing")
	_expect(HdField.overlay_coords(WorldScene.LOUSANG_MAP_SOURCE, Vector2i.ZERO)
			== HdField.overlay_coords(5, Vector2i.ZERO), "village alias")
	var ridge := HdField.overlay_coords(WorldScene.RIDGE_MAP_SOURCE, Vector2i(15, 3))
	_expect(ridge.y < HdField.STATIC_ROW and atlas.get_pixelv(ridge * T + Vector2i(8, 8)).a8 == 255,
			"dynamic mountain")
	print("Scenery alpha ", atlas.get_size(), " visible=", visible, " translucent=", partial,
			" color mismatches=", changed, " errors=", errors)
	quit(0 if errors == 0 else 1)
