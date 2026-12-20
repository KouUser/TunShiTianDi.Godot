## Godot --headless --path . -s res://tests/smoke/fc2_scenery_smoke.gd
## 核对导入后的整图、分页接合处和水层。需要工程内的制作素材，无需外部文件。
extends SceneTree

const ROOT := "res://assets/maps/"
const Painter := preload("res://tools/fc2_map_sections.gd")
const Palette := preload("res://tools/map_colors.gd")
const Cutouts := preload("res://tools/scenery_cutouts.gd")

var painter := Painter.new()
var colors := Palette.new()
var errors := 0
var count := 0
var cells := 0
var wet := 0
var water: Image
var banks: Image
var bank_tiles := 0
var gates := 0
var bridge_parts := 0
var joins := {}
var min_span := {}
var entrances := 0
var rooms := 0
var stools := Vector2i.ZERO
var room_swatches := {}
var halls := 0
var main_tents := 0
var small_tents := 0
var watchtowers := 0
var cave_pages := 0
var rock_feet := 0
var wall_stairs := 0
var open_shafts := 0
var trimmed_steps := Vector3i.ZERO
var cutout_tables := 0
var screens := 0
var reserved_cells := 0
var roofs := 0
var street_doors := 0
var wide_decks := 0
var bank_tops := 0
var wells := 0
var stone_spans := 0
var camp_trees := 0
var camp_tables := 0
var table_reference: Image


func _initialize() -> void:
	var db: RomDatabase = RomDatabase.load_data()
	# 从一代原图独立取织纹，检查两端收边和木座，不能只比台面中间的一格。
	var cloth := image(RomArt.RESOURCE_ROOT + "maps_4.png").get_region(Rect2i(16, 99, 16, 13))
	table_reference = painter.motif(0x0e, "8384848485/8b8c8c8c8d").duplicate()
	for x in range(3, 76):
		table_reference.blit_rect(cloth, Rect2i(x % 16, 0, 1, 13), Vector2i(x, 3))
	var signs := preload("res://tools/town_signs.gd").new()
	var blocks := FileAccess.get_file_as_bytes(ROOT + "blocks.bytes")
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ROOT + "index.json"))
	banks = image(WorldVisualRules.SHORE_ATLAS)
	water = image(RomArt.MAP_ROOT + "water_animations.png")
	check_eastward_water(water)
	check_unlit_water()
	var atlases: Array[Image] = []
	for category in 7:
		atlases.append(image(RomArt.MAP_ROOT + "maps_%d.png" % category))
	check_world_banks(atlases[0])
	check_landmarks(atlases[0])
	check_cave_entrances()
	var ridge := colors.outdoor_atlas(image(WorldVisualRules.RIDGE_ATLAS))
	check_export(Palette.OUTPUT + "world_ridges.png", ridge)
	var tomb := preload("res://tools/fc2_tomb.gd").new()
	if not tomb.prepare():
		printerr("Missing tomb source")
		quit(1)
		return
	check_export(tomb.COLORED, tomb.painted_atlas)
	var originals := {}
	for id in 256:
		var origin := Vector2i(id % 16, id / 16) * 16
		var tile := tomb.painted_atlas.get_region(Rect2i(origin, Vector2i(16, 16)))
		if tile.detect_alpha() == Image.ALPHA_NONE:
			originals[tile.get_data()] = id
	if originals.size() != 60:
		printerr("Unexpected Jingdi tomb tile set ", originals.size())
		errors += 1
	# 物件的外缘只能露出当前地面，不能带回原场景烘在相邻格里的落影。
	var props := {}
	for block in tomb.Colors.PARTS:
		# 石像上下两格都必须是平砖，不能占用石阶、台沿或墙脚。
		var statue: bool = block in [CaoCaoTomb.STATUE_TOP, CaoCaoTomb.STATUE_BASE]
		var floors: Array = [0x40, 0x90] if statue else [0x38, 0x39, 0x40, 0x85, 0x90]
		for art in tomb.Colors.PARTS[block]:
			var origin := Vector2i(art % 16, art / 16) * 16
			var allowed := {}
			for floor_id in floors:
				var pos := Vector2i(floor_id % 16, floor_id / 16) * 16
				var tile := tomb.painted_atlas.get_region(Rect2i(pos, Vector2i(16, 16)))
				for y in 16:
					for x in 16:
						if tomb.Colors.body(block, x, y):
							tile.set_pixel(x, y, tomb.painted_atlas.get_pixel(origin.x + x, origin.y + y))
				allowed[tile.get_data()] = true
			props[art] = allowed
	for tile in originals.keys():
		if originals[tile] in [0x41, 0x42, 0x43, 0x44, 0x45, 0x53, 0x76, 0x9d, 0x91, 0x92, 0x93, 0x94, 0x95]:
			originals.erase(tile)
	for place in CaoCaoTomb.NAMES:
		if catalog.get(str(place), []).size() != 1:
			printerr("Missing or duplicated tomb ", place)
			errors += 1
	var rift := preload("res://tools/fc2_rift_sites.gd").new()
	if not rift.prepare():
		printerr("Missing rift site atlas")
		quit(1)
		return
	var site_count := 0
	for key in catalog:
		var pages: Array = catalog[key]
		var category := int(pages[0].image[0])
		if TimeRiftMap.SITE_NAMES.has(int(key)):
			# 二代城市和房间自带完整外墙，按其独立图集逐地块核对材质和像素。
			for page in pages:
				var area := bounds(page)
				var id := TimeRiftMap.page_id(int(key), area.position)
				var expected := rift.build(id)
				var offset := int(page.offset)
				if expected.is_empty() or area != expected.area or expected.cells != blocks.slice(offset, offset + area.get_area()):
					printerr("Rift site layout mismatch ", page.image)
					errors += 1
					continue
				check_export(ROOT + page.image, expected.image)
				count += 1
				site_count += 1
				cells += area.get_area()
		elif CaoCaoTomb.contains(int(key)):
			# 陵墓的格子编号只作碰撞用，像素来自景帝陵的独立图集。
			var expected := tomb.build(int(key))
			var page: Dictionary = pages[0]
			var offset := int(page.offset)
			var size := CaoCaoTomb.AREA.get_area()
			if category != 2 or bounds(page) != CaoCaoTomb.AREA or blocks.slice(offset, offset + size) != expected.cells \
					or expected.image.detect_alpha() != Image.ALPHA_NONE:
				printerr("Tomb layout mismatch ", key)
				errors += 1
			check_export(ROOT + page.image, expected.image)
			# 单独核对成品的每个像素，防止在拼图后又盖上其他来源的装饰。
			for i in size:
				var cell := Vector2i(i % CaoCaoTomb.AREA.size.x, i / CaoCaoTomb.AREA.size.x)
				var piece: Image = expected.image.get_region(Rect2i(cell * 16, Vector2i(16, 16)))
				if expected.cells[i] == 1 and originals.get(piece.get_data(), -1) not in [0x40, 0x85, 0x90]:
					printerr("Tomb chest must stand on flat ground ", key, " ", cell)
					errors += 1
					break
				var parts: Array = tomb.Colors.PARTS.get(expected.cells[i], [-1, -1])
				var allowed: Dictionary = props.get(parts[int(int(key) == CaoCaoTomb.CRYPT)], originals)
				if not allowed.has(piece.get_data()):
					printerr("Unknown tomb tile ", key, " ", cell)
					errors += 1
					break
			count += 1
			cells += size
		elif key == "0" or (category == 0 and pages.size() > 1):
			# 从图页各自的坐标重组世界。以整幅连续绘制的山脊、河岸为基准，逐像素检查所有切页。
			var area := bounds(pages[0])
			for page in pages:
				area = area.merge(bounds(page))
			var ids := PackedByteArray()
			ids.resize(area.get_area())
			for page in pages:
				var box := bounds(page)
				for i in box.get_area():
					var p := box.position - area.position + Vector2i(i % box.size.x, i / box.size.x)
					ids[p.y * area.size.x + p.x] = blocks[int(page.offset) + i]
			var world := painter.compose(int(key), category, area.size, ids, atlases[category])
			check_connections(world, ids, area.size.x, category)
			if key == "0":
				# 雪地林腹应当保留双株图案，不能再叠加单株树冠。
				var pine := painter.motif(0, "0e").duplicate() as Image
				Painter.Terrain.replace_grass(pine, atlases[0].get_region(Rect2i(64, 80, 16, 16)))
				var forest := Rect2i((Vector2i(257, 111) - area.position) * 16, Vector2i(16, 16))
				if world.get_region(forest).get_data() != pine.get_data():
					printerr("Snow pine interior overwritten")
					errors += 1
			check_hills(world, ids, area.size.x)
			# 大地图跨页取邻色，必须整幅上色后再按页切开比较。
			var painted := world.duplicate() as Image
			colors.paint(painted, int(key), category, ids)
			for page in pages:
				var box := bounds(page)
				var cut := Rect2i((box.position - area.position) * 16, box.size * 16)
				check_export(ROOT + page.image, painted.get_region(cut))
				check(page, category, blocks, world.get_region(cut))
		else:
			for page in pages:
				var box := bounds(page)
				var ids := blocks.slice(int(page.offset), int(page.offset) + box.get_area())
				var raw := painter.compose(int(key), category, box.size, ids, atlases[category])
				var painted := raw.duplicate() as Image
				var dungeon: bool = category == 3 and page != pages[0]
				Cutouts.paint_page(painted, painter, colors, int(key), category, ids, dungeon)
				signs.paint_page(painted, db, int(key), category, box, ids)
				if category == Palette.Scene.CAVE or int(key) == 17 or dungeon:
					check_step_edges(page.image, raw, painted, ids, dungeon)
				if category == Palette.Scene.ROOM and int(key) not in [17, 34]:
					check_room_colors(page.image, raw, painted, painter.interiors.room_parts, ids)
				if category == 5 and int(key) != PlaceMap.LOU_SANG_PLACE:
					check_clean_river(raw, painted, page.image)
				check_export(ROOT + page.image, painted)
				check(page, category, blocks, raw)
	if site_count != 21:
		printerr("Expected 7 rift sites and 14 interiors, got ", site_count)
		errors += 1
	print("Street roofs: ", roofs, " doors: ", street_doors, " bridge rows: ", wide_decks, " bank tops: ", bank_tops)
	print("City wells: ", wells, " horizontal stone bridges: ", stone_spans)
	if wells != 25 or stone_spans != 1 or roofs != 276 or street_doors != 130 or wide_decks != 16 or bank_tops < 20:
		errors += 1
	print("Single camp trees: ", camp_trees, ", command tables: ", camp_tables)
	if camp_trees == 0 or camp_tables != 5:
		errors += 1
	print("Outposts: ", main_tents, " open, ", small_tents, " closed, ", watchtowers, " towers. Cave pages: ", cave_pages, ", cliff edges: ", rock_feet, ", reserved town edges: ", reserved_cells)
	if catalog.has("74") != catalog.has("75"):
		printerr("The additional cave and world map must be present together")
		errors += 1
	var expected_caves := 46 if catalog.has("74") else 45
	if main_tents != 32 or small_tents != 79 or watchtowers != 17 or cave_pages != expected_caves or rock_feet == 0:
		errors += 1
	print("Cave stairs: ", wall_stairs, " against rock, ", open_shafts, " in open passages")
	if wall_stairs != 114 or open_shafts != 6:
		errors += 1
	print("Town shoreline: ", bank_tiles, " cells, ", bridge_parts, " bridge edges, ", gates, " palace doors")
	if bank_tiles <= 0 or bridge_parts != 4 or gates != 13:
		errors += 1
	print("Interiors: ", rooms, " rooms, ", halls, " complete throne platforms")
	print("Round stools: ", stools.x, " in houses, ", stools.y, " in shops")
	print("Cutouts: stairs (stone, earth, dungeon) ", trimmed_steps, ", tables ", cutout_tables, ", screens ", screens)
	if trimmed_steps != Vector3i(58, 9, 2) or cutout_tables != 14 or screens != 6:
		errors += 1
	if rooms != 30 or halls != 13 or stools != Vector2i(34, 28):
		errors += 1
	print("Entrances ", entrances, " joins ", joins, " minimum widths ", min_span)
	print("Scenery: %d places, %d pages, %d cells, %d water quadrants, %d errors" % [
			catalog.size(), count, cells, wet, errors])
	quit(0 if errors == 0 and cells == blocks.size() and wet > 0 else 1)


# 原图顶角逐行的黑底宽度。只允许这些外角、门槛下黑底和原草底透出坡面。
func check_cave_entrances() -> void:
	const LEFT := [5, 3, 2, 2, 1, 0]
	const RIGHT := [4, 3, 3, 2, 1, 1]
	var atlas := image(WorldVisualRules.RIDGE_ATLAS)
	var grass := PaletteDisplay.color(0x29)
	for block in [0x07, 0x67]:
		for mask in 16:
			var sides := mask & 3
			var arch := painter.motif(0, "1d" if sides == 1 else ("1b" if sides == 2 else "16"))
			var start := WorldVisualRules.ridge_coords(block, mask) * 16
			var slope := start - Vector2i(0, 32)
			for y in 16:
				for x in 16:
					var pos := Vector2i(x, y)
					var expected := arch.get_pixelv(pos)
					var corner: bool = y < LEFT.size() and (x < LEFT[y] or x >= 16 - RIGHT[y])
					if expected == grass or (expected == Color.BLACK and (corner or y == 15)):
						expected = atlas.get_pixelv(slope + pos)
					if atlas.get_pixelv(start + pos) != expected:
						printerr("Broken cave entrance ", block, " mask ", mask, " at ", pos)
						errors += 1
						return


# 从原图逐像素核对所有含水地块，包括旧掩码为零的细河。前景只能去掉两种水色。
func check_world_banks(source: Image) -> void:
	var blue := [PaletteDisplay.color(0x11), PaletteDisplay.color(0x21)]
	var grass := PaletteDisplay.color(0x29)
	var mixed := 0
	for id in 256:
		var origin := Vector2i(id & 15, id >> 4) * 16
		var slot := WorldVisualRules.WORLD_BANKS.find(id)
		var snow_slot := WorldVisualRules.WORLD_SNOW_TILES.find(id)
		var snow := WorldVisualRules.shore_coords(WorldVisualRules.WORLD_SNOW_RIM + snow_slot) * 16
		var wet_pixels := 0
		for y in 16:
			for x in 16:
				var original := source.get_pixelv(origin + Vector2i(x, y))
				var liquid := original in blue
				wet_pixels += int(liquid)
				if snow_slot >= 0:
					var pixel := banks.get_pixelv(snow + Vector2i(x, y))
					var expected := source.get_pixel(64 + x, 80 + y) if original == grass else original
					if (pixel.a > 0.0 if liquid else pixel != expected):
						printerr("Snow edge mismatch ", id, " ", x, " ", y)
						errors += 1
						return
				if slot >= 0:
					var foreground := banks.get_pixel(slot * 16 + x, WorldVisualRules.WORLD_RIM + y)
					if (foreground.a > 0.0 if liquid else foreground != original):
						printerr("Wrong coast mask ", id, " ", x, " ", y)
						errors += 1
						return
		var has_bank := wet_pixels > 0 and wet_pixels < 256
		if has_bank != (slot >= 0):
			printerr("Missing or unexpected coast ", id)
			errors += 1
		mixed += int(has_bank)
	print("World shore patterns: ", mixed)


func check_landmarks(source: Image) -> void:
	var field := image(Palette.OUTPUT + "maps_0.png")
	var ids := PackedByteArray()
	for id in 256:
		ids.append(id)
	var expected := source.duplicate() as Image
	colors.paint(expected, -1, 0, ids)
	check_export(Palette.OUTPUT + "maps_0.png", expected)
	# 与烘焙器同读原始 PNG，避开导入器对透明像素 RGB 的补边。
	var snow := Image.new()
	if snow.load_png_from_buffer(FileAccess.get_file_as_bytes(WorldVisualRules.SHORE_ATLAS)) != OK:
		printerr("Unreadable world shore atlas")
		errors += 1
		return
	colors.paint(snow, -1, -1, PackedByteArray())
	check_export(Palette.OUTPUT + "town_banks.png", snow)
	# 村庄两座屋顶和灰泥墙原来共用麦色，不能都退回野外地面配色。
	var village := Vector2i(12, 2) * 16
	var thatch := field.get_pixelv(village + Vector2i(4, 5))
	var roof := field.get_pixelv(village + Vector2i(12, 3))
	var plaster := field.get_pixelv(village + Vector2i(4, 14))
	if thatch.r <= thatch.b or roof.b <= roof.r or plaster in [thatch, roof]:
		printerr("Missing village detail: ", [thatch, roof, plaster])
		errors += 1


func water_sample(atlas: Image, band: int, phase: int, x: int, y: int) -> Color:
	return atlas.get_pixel((phase & 7) * 8 + (x & 7), band * 32 + (y >> 3) * 16 + (x & 8) + (y & 7))


# 从象限拼回整块水，跨象限和末帧回绕时也应向东平移两像素。
func check_eastward_water(atlas: Image) -> void:
	for band in (atlas.get_height() >> 5):
		for phase in 8:
			for y in 16:
				for x in 16:
					if water_sample(atlas, band, phase, x, y) != water_sample(atlas, band, phase - 1, (x - 2) & 15, y):
						printerr("Water flow mismatch: ", [band, phase, x, y])
						errors += 1
						return


# 两种水面图源只含明水帧。岸影由运行时根据岸线和桥面绘制。
func check_unlit_water() -> void:
	var source := painter.motif(2, "54")
	var crest := source.get_pixel(0, 0)
	var trough := source.get_pixel(1, 0)
	# 岸线中残留的蓝色会盖住水层，即使底层逐帧更新，画面仍然静止。
	for y in banks.get_height():
		for x in banks.get_width():
			var color := banks.get_pixel(x, y)
			if color == crest or color == trough:
				printerr("Static water on bank layer: ", Vector2i(x, y))
				errors += 1
				return
	var tiles := load("res://assets/tilesets/world_water.tres") as TileSet
	if tiles.get_source_count() != 2 or not tiles.has_source(0) or not tiles.has_source(WorldScene.LOUSANG_WATER_SOURCE):
		printerr("Unexpected source for animated water")
		errors += 1
	for category in [1, 2, 5, 6]:
		for y in 32:
			for x in 64:
				if water.get_pixel(x, category * 32 + y) not in [crest, trough]:
					printerr("Baked shadow in water: ", [category, x, y])
					errors += 1
					return


# 纯水格即使紧贴桥和宫墙也应保持同一帧，不能因相邻白色石砖改变颜色。
func check_clean_river(raw: Image, painted: Image, path: String) -> void:
	var normal := painter.motif(2, "54").get_data()
	for y in raw.get_height() / 16:
		for x in raw.get_width() / 16:
			var tile := Rect2i(x * 16, y * 16, 16, 16)
			if raw.get_region(tile).get_data() == normal and painted.get_region(tile).get_data() != normal:
				printerr("Water recolored as wall ", path, " ", Vector2i(x, y))
				errors += 1


func bounds(page: Dictionary) -> Rect2i:
	return Rect2i(int(page.x), int(page.y), int(page.width), int(page.height))


func image(path: String) -> Image:
	var texture: Texture2D = load(path)
	var img := texture.get_image()
	img.convert(Image.FORMAT_RGBA8)
	return img


# PNG 与烘焙结果逐字节比较。导入器会填补全透明像素的 RGB，另对比合成后的实际可见像素。
func check_export(path: String, expected: Image) -> void:
	var png := Image.new()
	if png.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		printerr("Unreadable map: ", path)
		errors += 1
		return
	png.convert(Image.FORMAT_RGBA8)
	if expected.get_size() != png.get_size() or expected.get_data() != png.get_data():
		printerr("Map mismatch: ", path)
		errors += 1
	var imported := image(path)
	var rect := Rect2i(Vector2i.ZERO, png.get_size())
	var canvas := Image.create_empty(rect.size.x, rect.size.y, false, Image.FORMAT_RGBA8)
	canvas.blend_rect(png, rect, Vector2i.ZERO)
	var reference := canvas.get_data()
	canvas.fill(Color(0, 0, 0, 0))
	canvas.blend_rect(imported, rect, Vector2i.ZERO)
	if imported.get_size() != rect.size or reference != canvas.get_data():
		printerr("Imported texture mismatch: ", path)
		errors += 1


# 原始拼图仍与原版素材逐块比较，避免分色掩盖错位。
func check(page: Dictionary, category: int, blocks: PackedByteArray, actual: Image) -> void:
	count += 1
	var size := bounds(page).size
	var place := String(page.image).get_file().left(3).to_int()
	if category in [3, 6] or (category == 4 and place in TerrainPage.TENT_ROOMS):
		if actual.get_size() != Vector2i(size.x, size.y + 2) * 16:
			printerr("Truncated walls ", page.image)
			errors += 1
		actual = actual.get_region(Rect2i(Vector2i(0, 16), size * 16))
	if category in [1, 3]:
		var ids := blocks.slice(int(page.offset), int(page.offset) + size.x * size.y)
		check_room(actual, page.image, ids, size)
	if page.image.contains("126_xuzhou"):
		for start in [Vector2i(14, 0), Vector2i(13, 30)]:
			check_panel(actual, page.image, start, 2, "043d3f05/0c31350d")
	if category == 5 and place != 127:
		reserved_cells += painter.settlements.reserved_edges.size()
		if actual.get_height() != (size.y + 3) * 16:
			printerr("South wall margin ", page.image)
			errors += 1
		actual = actual.get_region(Rect2i(Vector2i(0, 16), size * 16))
	var grid := blocks.slice(int(page.offset), int(page.offset) + size.x * size.y)
	if category == 4:
		check_outpost(actual, page.image, grid, size.x)
	if category == 2 or place == 17:
		check_cave(actual, page.image, grid, size.x)
	if category == 5 and place != 127:
		check_town(actual, page.image, place, grid, size.x)
		if place == 101:
			check_changsha(actual, grid, size.x)
	elif place == 127:
		check_village(actual, page.image, grid, size.x)
	var stride := size.x + 2
	var padded := PackedByteArray()
	if category in [2, 5, 6] or place == 17:
		padded.resize(stride * (size.y + 2))
		padded.fill(TerrainPage.margin_block(place, category))
		var island := WorldVisualRules.palace_island(grid, size.x) if category == 5 else Rect2i()
		for i in grid.size():
			var id := grid[i]
			if category == 5 and place != 127 and id == 0x2f:
				id = WorldVisualRules.shore_neighbor(id, Vector2i(i % size.x, i / size.x), island, place)
			padded[(i / size.x + 1) * stride + i % size.x + 1] = id
			if category == 5 and grid[i] == 0x31:
				gates += 1
				check_palace(actual, page.image, place, Vector2i(i % size.x - 2, i / size.x - 3))
		if place == 101:
			# 西口和南口接向屏外，这里的参考掩码按实际河宽计算。
			for y in range(6, 9):
				padded[(y + 1) * stride] = 0x40
			for x in range(22, 25):
				padded[(size.y + 1) * stride + x + 1] = 0x40
		if page.image.contains("127_lousang"):
			var deck := painter.motif(0x28, "4848/4949")
			if actual.get_region(Rect2i(16 * 16, 16 * 16 - 8, 32, 32)).get_data() != deck.get_data():
				printerr("Lou Sang bridge differs from original 32x32 source")
				errors += 1
		if page.image.contains("126_xuzhou"):
			for y in range(1, size.y - 1):
				for x in [0, size.x - 1]:
					check_panel(actual, page.image, Vector2i(x, y), 2, "06")
	cells += size.x * size.y
	for i in size.x * size.y:
		var mask := WorldVisualRules.water_mask(category, blocks[int(page.offset) + i])
		if mask == 0:
			continue
		var shoreline := 0
		if not padded.is_empty():
			shoreline = WorldVisualRules.shore_mask(padded, (i / size.x + 1) * stride + i % size.x + 1,
					stride, place if category in [5, 6] else -1)
			if shoreline > 0:
				bank_tiles += 1
			if place == 105:
				# 同一条河，城外接雪岸，桥东接绿岸并保留桥柱的投影。
				var tile := Vector2i(i % size.x, i / size.x)
				if tile in [Vector2i(5, 15), Vector2i(24, 16)]:
					var outside := tile.x == 5
					if WorldVisualRules.shore_coords(shoreline).y != (20 if outside else 0) \
							or WorldVisualRules.water_shadow_mask(shoreline) != (3 if outside else 7):
						printerr("Bohai bank mismatch ", tile)
						errors += 1
			if shoreline >= 256 and shoreline < WorldVisualRules.CAVE_RIM:
				bridge_parts += 1
		for q in 4:
			if (mask & (1 << q)) == 0:
				continue
			wet += 1
			var p := Vector2i(i % size.x, i / size.x) * 16 + Vector2i(q & 1, q >> 1) * 8
			var src := Rect2i(0, (category * 4 + q) * 8, 8, 8)
			var animated := water.get_region(src)
			if place == PlaceMap.LOU_SANG_PLACE:
				var tile := painter.motif(0x28, "63")
				animated = tile.get_region(Rect2i((q & 1) * 8, (q >> 1) * 8, 8, 8))
			if shoreline >= WorldVisualRules.PALACE_RIM and shoreline < WorldVisualRules.PALACE_RIM + 9:
				var origin := Vector2i((shoreline - WorldVisualRules.PALACE_RIM) * 16 + (q & 1) * 8, (q >> 1) * 8)
				animated.blend_rect(painter.banks.palace_backing, Rect2i(origin, Vector2i(8, 8)), Vector2i.ZERO)
			elif shoreline != 0 and (place != 127 or (shoreline >= WorldVisualRules.VILLAGE_BRIDGE_N \
					and shoreline < WorldVisualRules.CAVE_RIM)):
				var origin := WorldVisualRules.shore_coords(shoreline) * 16 + Vector2i(q & 1, q >> 1) * 8
				animated.blend_rect(banks, Rect2i(origin, Vector2i(8, 8)), Vector2i.ZERO)
			if actual.get_region(Rect2i(p, Vector2i(8, 8))).get_data() != animated.get_data():
				printerr("Water mismatch: ", page.image, " ", p)
				errors += 1
				return


# 门洞、檐口以及相邻台沿直接与原版排列比。四面贴水的小岛用无侧树的殿堂版本。
func check_palace(actual: Image, path: String, place: int, pos: Vector2i) -> void:
	var tree := "26" if place in [81, 90, 93, 96, 100, 101, 106, 111] else "4c"
	check_panel(actual, path, pos, 2, "202125252223/" + tree + "2829292a2b/301414143233/3839093a3b24")
	if place == 126:
		check_panel(actual, path, pos + Vector2i.LEFT, 2,
				"632021252522234a/6c4c2829292a2b48/433014141432331f/1f3839093a3b240e/817e7e3f7e7e7f83")
	elif place in [100, 101, 106]:
		check_panel(actual, path, pos + Vector2i.LEFT, 2,
				"782021252522237a/80262829292a2b7b/803014141432337b/803839093a3b240e/817e7e3f7e7e7e83")
	elif place in [90, 93]:
		var apron := "817e7e3f7e7e7f83" if place == 90 else "817e7e70707e7f83"
		check_panel(actual, path, pos + Vector2i.LEFT, 2,
				"782021252522237a/80262829292a2b7b/803014141432337b/803839093a3b240e/" + apron)
	elif place == 96:
		check_panel(actual, path, pos + Vector2i(-1, -1), 2,
				"787979797979797a/802021252522237b/80262829292a2b7b/803014141432337b/803839093a3b240e/817e7e70707e7f83")
		check_panel(actual, path, pos + Vector2i(2, 5), 2, "6061/6061")


func check_town(actual: Image, path: String, place: int, grid: PackedByteArray, width: int) -> void:
	if place == 125:
		check_panel(actual, path, Vector2i(12, 17), 2, "3735373e")
	elif place == 81:
		check_panel(actual, path, Vector2i(20, 8), 2, "3e3e3e")
	var ground := painter.motif(2, "65")
	if place in MapSceneryRules.SNOW_TOWNS:
		var lawn: Vector2i = {102: Vector2i(12, 20), 103: Vector2i(15, 7), 105: Vector2i(21, 3)}[place]
		check_panel(actual, path, lawn, 2, "65")
		var outside := Vector2i(0, 13) if place == 103 else Vector2i.ZERO
		if actual.get_region(Rect2i(outside * 16, Vector2i(16, 16))).get_data() != \
				painter.fallback.get_region(Rect2i(144, 176, 16, 16)).get_data():
			printerr("Missing exterior snow ", path)
			errors += 1
	var terrain := grid.duplicate()
	for pos: Vector2i in painter.settlements.landscaped:
		var cell := (pos.y - 1) * width + pos.x
		if terrain[cell] == 0x2f:
			# 这些一代树位已经换成原版整座前庭或石灯，只有保留下的树才检测冠间连接。
			terrain[cell] = 0
	for i in grid.size():
		var pos := Vector2i(i % width, i / width)
		if grid[i] == 0x43:
			# 井架和井口必须与二代陈家村一致。临屋檐可往后让三个像素。
			var source := painter.motif(0x0f, "2d").get_region(Rect2i(2, 5, 9, 9)).get_data()
			var core := Rect2i(pos * 16 + Vector2i(2, 5), Vector2i(9, 9))
			if actual.get_region(core).get_data() != source:
				core.position.y -= 3
				if actual.get_region(core).get_data() != source:
					printerr("Missing village well ", path, pos)
					errors += 1
			wells += 1
		elif grid[i] == 0x7d:
			check_panel(actual, path, pos, 2, "68")
			stone_spans += 1
		elif grid[i] == 0xb0:
			var end := i + 1
			while grid[end] == 0xb2:
				end += 1
			if grid[end] != 0xb1:
				printerr("Missing bridge rail ", path, pos)
				errors += 1
			check_panel(actual, path, pos, 2, "60")
			check_panel(actual, path, pos + Vector2i(end - i, 0), 2, "61")
			wide_decks += 1
		elif grid[i] in [0x35, 0x36, 0xc3]:
			check_panel(actual, path, pos, 2, "1a")
			street_doors += 1
		elif grid[i] in Painter.HOMES:
			var n := 0
			while grid[i + n + 1] in [0x25, 0x21, 0xc4]:
				n += 1
			var roof := "13" + "14".repeat(n) + "15" if grid[i] == 0x4f else "10" + "11".repeat(n) + "12"
			check_panel(actual, path, pos, 2, roof)
			roofs += 1
		# 城内的草地一直延伸到水边，岸上不能有重复半截土崖。
		if grid[i] == 0x40 and i >= width and place in [101, 102, 105, 126]:
			var above := pos + Vector2i.UP
			var tile: Vector2i = pos
			if painter.settlements.roads.has(tile) or painter.settlements.solid.has(tile) \
					or painter.settlements.yards.has(tile) or grid[i - width] not in Painter.LAWNS + Painter.PATHS + [0xab]:
				continue
			var start := above * 16 + Vector2i(0, 8)
			if actual.get_region(Rect2i(start, Vector2i(16, 8))).get_data() != ground.get_region(Rect2i(0, 8, 16, 8)).get_data():
				printerr("Clipped bank ", path, above)
				errors += 1
			bank_tops += 1
	if place == 126:
		# 街屋之间两块连院的北边，阴影下方要接完整的草土过渡。
		var fringe := painter.motif(2, "1717").get_region(Rect2i(0, 8, 32, 8))
		for x in [20, 25]:
			if actual.get_region(Rect2i(x * 16, 22 * 16 + 8, 32, 8)).get_data() != fringe.get_data():
				printerr("Straight courtyard edge ", path, " ", x)
				errors += 1
		check_panel(actual, path, Vector2i(26, 4), 2, "13141415/181a191d")
		check_panel(actual, path, Vector2i(14, 3), 2, "17/1f/1e")
		for corner in [Vector2i(8, 9), Vector2i(17, 9), Vector2i(8, 15)]:
			check_panel(actual, path, corner, 2, "54")
		check_panel(actual, path, Vector2i(10, 28), 2, "65")
	elif place == 102:
		check_panel(actual, path, Vector2i(22, 2), 2, "10111112/18191a1d")
		# 冀州南门两侧，树梢之间应能看见草地，主树的叶尖仍然完整。
		var top := ground.get_region(Rect2i(0, 0, 16, 4))
		var crown := painter.motif(2, "43").duplicate() as Image
		Painter.Terrain.clear_ground(crown, 0x27)
		top.blend_rect(crown, Rect2i(0, 0, 16, 4), Vector2i.ZERO)
		for x in [8, 9, 10, 11, 12, 13, 18, 19, 20, 21]:
			if actual.get_region(Rect2i(x * 16, 39 * 16, 16, 4)).get_data() != top.get_data():
				printerr("Sealed treetop ", path, " ", x)
				errors += 1
	elif place == 87:
		check_panel(actual, path, Vector2i(15, 13), 2, "6061/6061/6061/6061")
	check_connections(actual, terrain, width, 5)


# 逐座比对原版图案末行，单独检查整组碰撞范围和开门帐的门洞。
func check_outpost(actual: Image, path: String, ids: PackedByteArray, width: int) -> void:
	const SOURCE := {
		"open": "20212223/28292a2b/575f5f56", "closed": "2425265e/575f5618",
		"watch": "3519/3637/3e3f", "supplies": "242526c8/c85fc6c7",
		"grass": "b0b1/b8b9", "meadow": "3233/3a3b",
	}
	if 0x17 in ids:
		var corner := ids.find(0x18)
		var end := ids.find(0x19, corner)
		check_panel(actual, path, Vector2i(corner % width + 1, corner / width), 0x0e,
				"78".repeat(end - corner - 1))
		for i in ids.size() - 1:
			if ids[i] == 0x84 and ids[i + 1] == 0x64:
				check_panel(actual, path, Vector2i(i % width, i / width), 0x0e, "8082/888a")
			if ids[i] == 0x61 and ids[i - 1] != 0x61:
				var start := Vector2i(i % width, i / width)
				var table := actual.get_region(Rect2i(start * 16, table_reference.get_size()))
				if table.get_data() != table_reference.get_data():
					printerr("Command table differs from FC tiles ", path)
					errors += 1
				check_panel(actual, path, start + Vector2i(5, 0), 0x0e, "78/78")
				camp_tables += 1
	# 山寨是一棵一棵的行道树，直接核对完整树冠和树脚之间应露出的土色。
	for i in ids.size():
		if ids[i] == 0x51:
			check_tree(actual, path, Vector2i(i % width, i / width), 6, 6)
			camp_trees += 1
	if path.get_file().begins_with("104_"):
		check_panel(actual, path, Vector2i(9, 0), 6, "c3/c0/c0/c0/c2")
		check_tree(actual, path, Vector2i(6, 6), 6, 6)
		check_tree(actual, path, Vector2i(6, 7), 6, 6)
		var tee := painter.motif(6, "c4").duplicate() as Image
		tee.blit_rect(painter.motif(6, "c5"), Rect2i(0, 8, 16, 8), Vector2i(0, 8))
		if actual.get_region(Rect2i(240, 64, 16, 16)).get_data() != tee.get_data():
			printerr("Broken fence join ", path)
			errors += 1
	var zones: Array[Rect2i] = []
	var tents := 0
	var towers := 0
	var doors := 0
	for record in painter.outposts.structures:
		var key: String = record.name
		var area: Rect2i = record.rect
		var src: Image = painter.motif(6, SOURCE[key])
		var required := src.get_size()
		if key == "watch":
			required.y = 40
			towers += 1
		elif key == "open":
			doors += 1
			var point := area.position / 16 + Vector2i.ONE
			if ids[point.y * width + point.x] != 0x12:
				printerr("Tent door offset ", path, point)
				errors += 1
		elif key in ["closed", "supplies"]:
			tents += 1
		if area.size != required or actual.get_region(area).get_data() != src.get_region(Rect2i(Vector2i.ZERO, required)).get_data():
			printerr("Covered panel or shadow ", path, " ", key, " ", area)
			errors += 1
		for earlier in zones:
			if earlier.intersects(area):
				printerr("Overlapping shadows ", path, area)
				errors += 1
		zones.append(area)
	if doors != ids.count(0x12) or towers != ids.count(0x0c) or tents != ids.count(0x05):
		printerr("Missing tent or tower ", path)
		errors += 1
	main_tents += doors
	small_tents += tents
	watchtowers += towers


# 只走看得见的石路和桥。即使底层草地能走，也不能靠草地绕过断开的路。
func check_changsha(actual: Image, ids: PackedByteArray, width: int) -> void:
	var street := {}
	for pos: Vector2i in painter.settlements.roads:
		var cell := pos + Vector2i.UP
		street[cell] = true
		if ids[cell.y * width + cell.x] != 0xab and cell != Vector2i(25, 6):
			printerr("Changsha paving off the street ", cell)
			errors += 1
	for i in ids.size():
		var cell := Vector2i(i % width, i / width)
		if ids[i] == 0x9d:
			street[cell] = true
			check_panel(actual, "Changsha bridge", cell, 2, "69")
		elif ids[i] in [0x31, 0x35, 0x36, 0xc3] and not street.has(cell + Vector2i.DOWN):
			printerr("Changsha missing doorstep ", cell)
			errors += 1
	for bank in [Vector2i(16, 10), Vector2i(20, 10), Vector2i(21, 10), Vector2i(21, 15)]:
		if street.has(bank):
			printerr("Changsha bank covered ", bank)
			errors += 1
	var queue: Array[Vector2i] = [Vector2i(10, 14)]
	while not queue.is_empty():
		var pos: Vector2i = queue.pop_back()
		if street.erase(pos):
			for step in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				queue.append(pos + step)
	if not street.is_empty():
		printerr("Changsha disconnected streets ", street.keys())
		errors += 1


func check_cave(actual: Image, path: String, ids: PackedByteArray, width: int) -> void:
	cave_pages += 1
	var earth := ids.has(0xd6)
	var moss := ids.has(0xdd) or ids.has(0xe4)
	for i in ids.size():
		if ids[i] in preload("res://tools/fc2_caverns.gd").STAIRS:
			var cell := Vector2i(i % width, i / width)
			var left := cell.x > 0 and ids[i - 1] in Painter.CAVE_STONE
			var right := cell.x + 1 < width and ids[i + 1] in Painter.CAVE_STONE
			var shaft := ids[i] in [0xce, 0xe1]
			if not left and not right:
				if not shaft:
					errors += 1
				# 无贴墙格的六处，按实测左右墙距核对。前两处泥地密道共用同一张地图。
				var side := 1 if path.ends_with("_016_660.png") or path.ends_with("_304_540.png") else 0
				check_panel(actual, path, cell, 0x51 if earth else 4, "%02x" % ((0x64 if earth else 0x4a) + side))
				open_shafts += 1
				continue
			var entry := ids[i + 1] if left else ids[i - 1]
			if left == right or entry not in Painter.CAVE_FLOOR:
				printerr("Blocked stair ", path, cell)
				errors += 1
			var base := 0x64 if earth else 0x4a
			if not shaft:
				base -= 2
			check_panel(actual, path, cell, 0x51 if earth else 4, "%02x" % (base + int(right)))
			wall_stairs += 1
		if ids[i] not in Painter.CAVE_STONE or (i + width < ids.size() and ids[i + width] in Painter.CAVE_STONE):
			continue
		var pos := Vector2i(i % width, i / width)
		var start := 0x38 if earth else (0x88 if moss else 0x0c)
		var code := start + ((pos.x + pos.y) & 1)
		if pos.x and i + width - 1 < ids.size() and ids[i + width - 1] in Painter.CAVE_STONE:
			code += 2
		check_panel(actual, path, pos, 0x51 if earth else 4, "%02x" % code)
		rock_feet += 1


## 从原图高端的位置读朝向，独立核对每级的踏面和裸露的地纹。方井不能被抠成斜梯。
func check_step_edges(path: String, raw: Image, painted: Image, ids: PackedByteArray, dungeon: bool) -> void:
	var width := raw.get_width() / 16
	var earth := ids.has(0xd6)
	var ground := painter.motif(0x11, "78") if dungeon else painter.motif(0x51 if earth else 4, "40" if earth else "18")
	ground = ground.duplicate()
	colors.paint(ground, -1, Palette.Scene.CELL if dungeon else Palette.Scene.CAVE, PackedByteArray([0x78 if dungeon else 0xbe]))
	for i in ids.size():
		var cell := Vector2i(i % width, i / width + int(dungeon))
		if dungeon and ids[i] != 0x03:
			continue
		if not dungeon and ids[i] not in Palette.CAVERNS.STAIRS:
			continue
		var pos := cell * 16
		if ids[i] in Palette.CAVERNS.SHAFTS:
			if painted.get_pixelv(pos + Vector2i(7, 3)) != Color.BLACK:
				printerr("Lost shaft interior ", path, cell)
				errors += 1
			continue
		trimmed_steps[2 if dungeon else int(earth)] += 1
		var right := raw.get_pixelv(pos) != Color.BLACK
		var valid := true
		for x in 16:
			var column := 15 - x if right else x
			const TOP := [0,0,0,2, 2,2,2,4, 4,4,4,6, 6,6,6,16]
			var tread: int = [0, 2, 4, 6][column / 4]
			var top: int = tread if dungeon else TOP[column]
			for y in 16:
				var pixel := painted.get_pixelv(pos + Vector2i(x, y))
				if y < top or y > tread + (7 if dungeon else 8):
					valid = valid and pixel == ground.get_pixel(x, y)
				elif column % 4 == 1 and y == tread + 1:
					valid = valid and pixel.r8 > 140 and pixel.g8 > 90
		if not valid:
			printerr("Stair backdrop or missing tread ", path, cell)
			errors += 1


## 逐像素核对罐口与外沿，去掉罐底右侧超出轮廓的一层投影。
func check_jar_floor(raw: Image, tile: Image, jar: Image, shop: bool, origin: Vector2i, path: String) -> void:
	const Room := Palette.Room
	var floor_id := ("20" if origin.y == 32 else "09") if shop else "11"
	var ground := painter.motif(7 if shop else 0x13, floor_id).duplicate() as Image
	var part := Room.Piece.SHOP if shop else Room.Piece.HOME
	colors.paint(ground, -1, Palette.Scene.ROOM, PackedByteArray([0]), false, PackedByteArray([part]))
	for y in 16:
		for x in 16:
			var bg := (raw.get_pixel(x, y).to_rgba32() >> 8) == Room.EARTH
			if y >= 9 and x >= [15, 15, 14, 14, 13, 12, 11][y - 9]:
				bg = true
			if bg != (jar.get_pixel(x, y).a8 == 0) or (bg and tile.get_pixel(x, y) != ground.get_pixel(x, y)):
				printerr("Jar edge or floor mismatch ", path, " ", origin + Vector2i(x, y))
				errors += 1
				return


## 同一原件在不同房间、不同邻格下必须使用相同的像素配色。
func check_room_colors(path: String, raw: Image, painted: Image, parts: PackedByteArray, ids: PackedByteArray) -> void:
	const Room := Palette.Room
	var width := raw.get_width() / 16
	var roles := Cutouts.page_roles(Palette.Scene.ROOM, ids, width, path.get_file().left(3).to_int())
	for i in parts.size():
		var origin := Vector2i(i % width, i / width) * 16
		# 房间原画比地块表多一行墙顶。既检查真屏风，也检查空地上是否多出投影。
		var slot := i - width
		if slot >= 0 and slot < roles.size():
			var screen := roles[slot] in [Cutouts.Kind.SCREEN_LEFT, Cutouts.Kind.SCREEN_CENTER, Cutouts.Kind.SCREEN_RIGHT]
			if screen != (parts[i] == Room.Piece.SCREEN):
				printerr("Screen and shadow disagree ", path, origin)
				errors += 1
			if ids[slot] in [0x57, 0x5a] and parts[i] == Room.Piece.HOME and roles[slot] != Cutouts.Kind.NONE:
				printerr("Empty carpet casts a shadow ", path, origin)
				errors += 1
		var rect := Rect2i(origin, Vector2i(16, 16))
		var source := raw.get_region(rect)
		var key := source.get_data()
		key.append(parts[i])
		var tile := painted.get_region(rect)
		var data := tile.get_data()
		if parts[i] in [Room.Piece.TEA, Room.Piece.BENCH, Room.Piece.SCREEN]:
			var role := roles[i - width]
			var prop := Cutouts.extract(tile, role)
			var foot := Vector2i(2, 14)
			var opening := Vector2i(8, 14)
			var has_foot := role not in [Cutouts.Kind.SCREEN_CENTER, Cutouts.Kind.LONG_CENTER]
			if role in [Cutouts.Kind.LONG_RIGHT, Cutouts.Kind.SCREEN_RIGHT]:
				foot.x = 13
				opening.x = 6
			if role in [Cutouts.Kind.SMALL_TABLE, Cutouts.Kind.LONG_LEFT]: cutout_tables += 1
			if role == Cutouts.Kind.SCREEN_CENTER: screens += 1
			if prop.get_pixelv(opening).a8 != 0 or tile.get_pixelv(opening) == Color.BLACK \
					or (has_foot and prop.get_pixelv(foot).a8 == 0):
				printerr("Furniture feet or backing ", path, origin)
				errors += 1
			data = prop.get_data()
		if parts[i] in [Room.Piece.JAR, Room.Piece.SHOP_JAR]:
			var jar := Cutouts.extract(tile, Cutouts.Kind.JAR)
			check_jar_floor(source, tile, jar, parts[i] == Room.Piece.SHOP_JAR, origin, path)
			data = jar.get_data()
		elif parts[i] in [Room.Piece.STOOL, Room.Piece.SHOP_STOOL]:
			var shop := parts[i] == Room.Piece.SHOP_STOOL
			stools[int(shop)] += 1
			var role := Cutouts.Kind.SHOP_STOOL if shop else Cutouts.Kind.STOOL
			var seat := Cutouts.extract(tile, role)
			var side: Array = Room.TIMBER if shop else Room.SEAT_SIDE
			var edge := 9 if shop else 10
			var intact := roles[i - width] == role and seat.get_pixel(5, 5).a8 == 255
			for y in [9, 10]:
				intact = intact and seat.get_pixel(edge, y).to_rgba32() >> 8 in side
				intact = intact and seat.get_pixel(edge + 1, y) == Color.BLACK
			if not intact or seat.get_pixel(14, 11).a8 != 0 or tile.get_pixel(14, 11) == Color.BLACK:
				printerr("Missing stool side or baked shadow ", path, " ", origin)
				errors += 1
			data = seat.get_data()
		if room_swatches.has(key):
			if room_swatches[key] != data:
				printerr("Room part with inconsistent colors ", path, " ", origin)
				errors += 1
			continue
		room_swatches[key] = data
		var valid := true
		match parts[i]:
			Room.Piece.JAR, Room.Piece.SHOP_JAR:
				valid = tile.get_pixel(5, 8).to_rgba32() >> 8 in Room.GLAZE
				valid = valid and tile.get_pixel(6, 3) == Color.BLACK
			Room.Piece.TEA:
				valid = tile.get_pixel(3, 0).to_rgba32() >> 8 in Room.GLAZE_SHADE
				valid = valid and tile.get_pixel(3, 3).to_rgba32() >> 8 in Room.GLAZE
				valid = valid and tile.get_pixel(5, 3).to_rgba32() >> 8 in Room.GLAZE_SHADE
				valid = valid and tile.get_pixel(8, 3).to_rgba32() >> 8 in Room.LACQUER
			Room.Piece.BED_HEAD, Room.Piece.BED:
				var x := 11 if parts[i] == Room.Piece.BED_HEAD else 7
				var cloth := tile.get_pixel(x, 4)
				valid = cloth.to_rgba32() >> 8 in Room.QUILT and mini(cloth.r8, cloth.b8) >= 230
			Room.Piece.DISPLAY, Room.Piece.GOODS:
				var product := Room.SILVER if parts[i] == Room.Piece.DISPLAY else Room.SILK
				var sample := Vector2i(9, 3) if parts[i] == Room.Piece.DISPLAY else Vector2i(4, 4)
				valid = tile.get_pixelv(sample).to_rgba32() >> 8 in product
				for end in [0, 15]:
					valid = valid and tile.get_pixel(end, 7).to_rgba32() >> 8 in Room.BRASS
		if not valid:
			printerr("Wrong room material ", path, " ", origin)
			errors += 1


# 对照从原版独立读出的行序，避免两次合成都重复了同一处错误。
func check_room(actual: Image, path: String, ids: PackedByteArray, size: Vector2i) -> void:
	if path.begins_with("1_rooms/") and not (path.contains("/017_") or path.contains("/034_")):
		rooms += 1
		if actual.get_size() != Vector2i(size.x, size.y + 2) * 16:
			printerr("Room wall clipping: ", path)
			errors += 1
		if int(path.get_file().left(3)) in [5, 7, 8, 20, 30, 49]:
			check_panel(actual, path, Vector2i(10, 2), 0x13, "1b1c1d/111e11/1e281e/111e11")
			check_panel(actual, path, Vector2i(3, 0), 0x13, "0202020202020202020203/0306040405030604040503")
			for x in [3, 8, 13]:
				check_panel(actual, path, Vector2i(x, 2), 0x13, "03/03/03")
			check_panel(actual, path, Vector2i(8, 5), 0x13, "05")
			var short_wall := painter.motif(0x13, "0203/0605")
			for band in 2:
				var segment := actual.get_region(Rect2i(64, 80 + band * 8, 32, 8))
				if segment.get_data() != short_wall.get_region(Rect2i(0, 8 + band * 16, 32, 8)).get_data():
					printerr("Broken half-height partition ", path)
					errors += 1
			check_panel(actual, path, Vector2i(7, 9), 0x13, "031102/051104")
		elif path.ends_with("001_112_015.png") or path.ends_with("001_016_015.png"):
			check_panel(actual, path, Vector2i(7, 4), 7, "18191a/090909")
			var item := "10" if path.ends_with("001_016_015.png") else "12"
			var display := painter.motif(8, "18" + item + "1a")
			var top := actual.get_region(Rect2i(112, 32, 48, 16))
			for y in 16:
				for x in 48:
					var expected := display.get_pixel(x, y)
					if y == 7 and x >= 16 and x < 32 and expected == display.get_pixel(8, 6):
						expected = display.get_pixel(8, 7)
					if top.get_pixel(x, y) != expected:
						printerr("Counter discontinuity ", path, Vector2i(x, y))
						errors += 1
						return
		elif path.ends_with("001_016_435.png"):
			check_panel(actual, path, Vector2i(5, 5), 7, "18191a")
		elif path.ends_with("001_048_015.png"):
			check_panel(actual, path, Vector2i(3, 3), 7, "2a2b09/090909/2a2b09/090909/2a2b09/090909")
			# 掌柜正前方保留柜台两侧的收边，右侧是货架下方的木地板。
			var desk := painter.motif(7, "6061")
			for half in 2:
				var edge := desk.get_region(Rect2i(half * 24, 0, 8, 16))
				if actual.get_region(Rect2i(160 + half * 8, 48, 8, 16)).get_data() != edge.get_data():
					printerr("Inn counter edge mismatch: ", path)
					errors += 1
			check_panel(actual, path, Vector2i(11, 3), 7, "20")
	elif path.begins_with("3_palaces/") and ids.has(0x39):
		check_panel(actual, path, Vector2i(0, 7), 0x13, "ad")
		check_panel(actual, path, Vector2i(2, 5), 0x13, "0c0c09")
		check_panel(actual, path, Vector2i(6, 5), 0x13, "090c0c")
		var locked := ids[5 * size.x + 5] == 0xf4
		check_panel(actual, path, Vector2i(5, 5), 0x13 if locked else 0x11, "0c" if locked else "78")
	elif path.begins_with("3_palaces/") and ids.has(0x2c):
		halls += 1
		var t := ids.find(0x2c)
		var pos := Vector2i(t % size.x - 4, t / size.x - 1)
		# 独立读取 FC 原版分屏所得的行序校验值，包含左厢、屏间廊道、立柱到门外的全图。
		var plans := {
			27: ["west_chamber", "3b3950a983f4588beb58b8debff28113972c296f581fa7b66b524abcdadb8683"],
			25: ["west_stairs", "19979f9e68a4dd5878c51c5fee88b0e13592157e6571f5f1d37345db9c126bcf"],
			15: ["hall", "50d62d82b339c0125987e5b4cc78cf1a759906478f6e5854032ba09ca5ab691e"],
		}
		var plan: Array = plans[size.x]
		var rows: Array = painter.interiors.plans[plan[0]]
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update("".join(rows).hex_decode())
		if hash.finish().hex_encode() != plan[1]:
			printerr("Invalid original hall ", path)
			errors += 1
		var expected := PackedStringArray(rows)
		if size.x == 25:
			# 原版殿堂保持不变，唯独通往地牢的一格换成下行梯。
			expected[3] = "036b" + expected[3].substr(4)
		# 布局和原件校验独立，只有带落影的地砖应替换为对应的净色原件。
		for y in expected.size():
			var tiles := expected[y].hex_decode()
			for x in tiles.size():
				match tiles[x]:
					0x35, 0x36, 0x37, 0x3d, 0x3e, 0x3f: tiles[x] = 0x34
					0x32, 0x33: tiles[x] = 0x31
					0x43, 0x49, 0x4a, 0x4b: tiles[x] = 0x48
			expected[y] = tiles.hex_encode()
		check_panel(actual, path, Vector2i.ZERO, 0x0d, "/".join(expected))
		check_panel(actual, path, pos, 0x0d, "5d73746c6d6e74755d/5d414831463148305d/" +
				"5d414831473148305d/5d415831313158305d/5d3c3a3939393a385d/" +
				"5e3b3a3939393a385e/343448313131483434")
		if size.x == 27:
			check_panel(actual, path, Vector2i(6, 4), 0x0d, "7071")
			check_panel(actual, path, Vector2i(11, 6), 0x0d, "34343434")


func check_tree(actual: Image, path: String, pos: Vector2i, bank: int, soil: int, corner := -1) -> void:
	var patch := painter.motif(soil, "18" if (pos.x + pos.y) % 2 == 0 else "19").duplicate() as Image
	patch.blend_rect(Painter.Terrain.tree_crown(painter.motif(bank, "07"), 0x17), Painter.Terrain.CELL, Vector2i.ZERO)
	if corner >= 0:
		# 四棵一组时只有朝向林心的一个象限变成连冠，外沿仍然保留单株轮廓。
		var src := Vector2i(1 + (corner & 1), 1 + (corner >> 1)) * 8
		var dest := Vector2i(1 - (corner & 1), 1 - (corner >> 1)) * 8
		patch.blit_rect(painter.motif(bank, "3c3d/4042"), Rect2i(src, Vector2i(8, 8)), dest)
	if actual.get_region(Rect2i(pos * 16, Vector2i(16, 16))).get_data() != patch.get_data():
		printerr("Tree mismatch ", path, " ", pos)
		errors += 1


func check_village(actual: Image, path: String, grid: PackedByteArray, width: int) -> void:
	var trees := grid.duplicate()
	trees[8 * width + 14] = 0x2f
	for y in [15, 16]:
		trees[y * width + 22] = 0x24
	check_panel(actual, path, Vector2i(10, 8), 0x0f, "50515152/58594f5a")
	check_panel(actual, path, Vector2i(22, 15), 0x0f, "53545455/58594f5a")
	var count := 0
	var outside := 0
	var corners := {}
	for start in WorldVisualRules.grove_origins(grid, width):
		for q in 4:
			corners[start + (q & 1) + (q >> 1) * width] = q
	for i in trees.size():
		var pos := Vector2i(i % width, i / width)
		var soil := trees[i] == 0x3a or trees[i] in range(0x73, 0x7b)
		var tree := trees[i] in [0x2f, 0x37]
		var sides := WorldVisualRules.land_bank_at(127, trees, i, width)
		if soil:
			outside += 1
		if tree:
			count += 1
		if (soil or tree) and sides:
			check_panel(actual, path, pos, 0x28, WorldVisualRules.VILLAGE_BANKS[sides])
		elif soil:
			check_panel(actual, path, pos, 0x0f, "18" if (pos.x + pos.y) % 2 == 0 else "19")
		elif tree:
			check_tree(actual, path, pos, 0x0f if trees[i] == 0x2f else 0x28, 0x0f, corners.get(i, -1))
	print("Lou Sang complete trees ", count, ", earth margin ", outside)
	if count != 241 or outside == 0:
		errors += 1


func check_hills(actual: Image, grid: PackedByteArray, width: int) -> void:
	var grass := painter.motif(0, "01").get_data()
	var peak := painter.motif(0, "26").get_data()
	var gaps := 0
	var hills := 0
	for i in grid.size():
		if grid[i] not in [0x08, 0x40]:
			continue
		var pos := Vector2i(i % width, i / width)
		var patch := actual.get_region(Rect2i(pos * 16, Vector2i(16, 16))).get_data()
		if patch == peak:
			hills += 1
		elif patch == grass and grid[i] == 0x08:
			gaps += 1
		else:
			printerr("Cropped hill ", pos)
			errors += 1
	print("World hills ", hills, ", clearings ", gaps)
	if hills == 0 or gaps == 0:
		errors += 1


func check_panel(actual: Image, path: String, pos: Vector2i, bank: int, rows: String) -> void:
	var reference := painter.motif(bank, rows)
	var area := Rect2i(pos * 16, reference.get_size())
	if actual.get_region(area).get_data() != reference.get_data():
		printerr("Original panel mismatch: ", path, " at ", pos)
		errors += 1


# 统计相邻格交界两侧同时被树冠或山体覆盖的像素数。不把草地和泥土算成连接。
# 整张世界图上检查，所以也包括相邻分页之间的边。
func check_connections(img: Image, ids: PackedByteArray, width: int, kind: int) -> void:
	var groups := {}
	var ink := {}
	if kind == 0:
		for id in Painter.Terrain.PEAKS:
			groups[id] = "mountain"
		for id in Painter.WOODS:
			groups[id] = "pine"
		ink["mountain"] = [0x00, 0x0f, 0x20, 0x17, 0x37]
		ink["pine"] = [0x19, 0x0f]
		groups[0x53] = "snow_pine"
		ink["snow_pine"] = ink["pine"]
	var colors := {}
	for key in ink:
		colors[key] = {}
		for code in ink[key]:
			colors[key][PaletteDisplay.color(code).to_rgba32()] = true
	for i in ids.size():
		if not groups.has(ids[i]):
			continue
		var group: String = groups[ids[i]]
		var pos := Vector2i(i % width, i / width)
		var cave := kind == 0 and ids[i] in [0x07, 0x67]
		if cave:
			entrances += 1
		for dir in [Vector2i.RIGHT, Vector2i.DOWN]:
			var j: int = i + dir.x + dir.y * width
			if pos.x + dir.x >= width or j >= ids.size() or groups.get(ids[j], "") != group:
				continue
			var name := "cave" if cave or (kind == 0 and ids[j] in [0x07, 0x67]) else group
			var first: Vector2i = pos * 16 + dir * 15
			var span := 0
			for n in 16:
				var p := first + Vector2i(dir.y, dir.x) * n
				if colors[group].has(img.get_pixelv(p).to_rgba32()) and colors[group].has(img.get_pixelv(p + dir).to_rgba32()):
					span += 1
			joins[name] = joins.get(name, 0) + 1
			min_span[name] = mini(min_span.get(name, 16), span)
			if span == 0:
				if errors < 6:
					printerr("Open seam ", name, " at ", pos, " ", dir)
				errors += 1
