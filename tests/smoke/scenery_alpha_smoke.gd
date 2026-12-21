## Godot --headless --path . -s res://tests/smoke/scenery_alpha_smoke.gd
extends SceneTree

const T := 16
const SOURCE := "res://assets/tilesets/scenery_cutouts.png"
const Cutouts := preload("res://tools/scenery_cutouts.gd")
const Signs := preload("res://tools/town_signs.gd")
var sign_strip := Image.load_from_file(Signs.STRIP)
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


func _check_chests() -> void:
	for category in [1, 2, 4]:
		var sheet := load(Cutouts.Palette.OUTPUT + "maps_%d.png" % category) as Texture2D
		var pixels := sheet.get_image()
		for id in [1, 2]:
			var tag := "chest %d/%d" % [category, id]
			var start := HdField.overlay_coords(category, Vector2i(id, 0)) * T
			var mask := atlas.get_region(Rect2i(start, Vector2i(T, T)))
			var visible := 0
			var mismatch := 0
			for y in T:
				for x in T:
					var alpha := mask.get_pixel(x, y).a8
					visible += int(alpha > 0)
					mismatch += int(alpha != pixels.get_pixel(id * T + x, y).a8)
			_expect(mismatch == 0, tag + " relief mask differs from overlay")
			_expect(visible == (180 if id == 1 else 194), tag + " silhouette")
			_expect(mask.get_pixel(8, 0).a8 == 0 and mask.get_pixel(0, 8).a8 == 0
					and mask.get_pixel(8, 15).a8 == 0, tag + " opaque backdrop")
			_expect(mask.get_pixel(8, 1).a8 == (0 if id == 1 else 255), tag + " lid")
			_expect(mask.get_pixel(8, 7).a8 == 255 and mask.get_pixel(8, 10).a8 == 255,
					tag + " missing interior or clasp")


## 二代石阵的石尖、石座透出原有洞底，移除整块后地面不能再有石壁的投影。
func _check_xu_shu_boulder() -> void:
	var sheet := load(Cutouts.Palette.OUTPUT + "maps_2.png") as Texture2D
	var pixels := sheet.get_image()
	for row in 2:
		var uv := Vector2i(11, 13) if row == 0 else Vector2i(8, 11)
		var start := HdField.overlay_coords(2, uv) * T
		var visible := 0
		var mismatch := 0
		for y in T:
			for x in T:
				var p := Vector2i(x, y)
				var alpha := pixels.get_pixelv(uv * T + p).a8
				visible += int(alpha > 0)
				mismatch += int(atlas.get_pixelv(start + p).a8 != alpha)
				mismatch += int(_alpha(23, 6 * T + x, (6 + row) * T + y) != 0)
		_expect(visible == [134, 225][row] and mismatch == 0, "Xu Shu cave boulder mask %d" % row)


## 纹砖与其他洞窟的岩壁共用阻挡编号，既不能烘进遮罩，也不能写入实时高度图。
func _check_tomb_inlays(place: int, pattern: TileMapPattern, ids: PackedByteArray, size: Vector2i) -> void:
	var blocks: Dictionary[Vector2i, int] = {}
	var tiles: Dictionary[Vector2i, Vector2i] = {}
	for i in ids.size():
		if ids[i] != CaoCaoTomb.FLOOR_INLAY:
			continue
		var cell := Vector2i(i % size.x, i / size.x)
		var uv := pattern.get_cell_atlas_coords(cell) + Vector2i(0, HdField.STATIC_ROW)
		var mask := atlas.get_region(Rect2i(uv * T, Vector2i(T, T)))
		_expect(not mask.get_used_rect().has_area(), "tomb floor mask " + str(cell))
		blocks[cell] = ids[i]
		tiles[cell] = uv
	_expect(tiles.size() == [0, 0, 2 * 4][place - CaoCaoTomb.COURT], "tomb floor count %d" % place)
	var layout := load(PlaceTerrain.scene_path(place)).instantiate() as PlaceTerrain
	HdTerrain.build(layout, blocks, tiles, Vector2.ZERO, func(_kind, rect, _north, _south, _foot):
		_expect(false, "raised tomb floor %d %s" % [place, rect]))
	layout.free()


func _check_tomb_props(place: int, pattern: TileMapPattern, ids: PackedByteArray, size: Vector2i) -> void:
	const Tomb := preload("res://game/story/cao_cao_tomb.gd")
	var index := place - Tomb.COURT
	_expect(ids.count(Tomb.STATUE_TOP) == [14, 0, 4][index], "tomb statues")
	_expect(ids.count(Tomb.PILLAR_TOP) == [8, 24, 2][index], "tomb pillars")
	if place == Tomb.CRYPT:
		var center := (Tomb.THRONE.y - 2) * size.x + Tomb.THRONE.x
		_expect(ids[center] == 1 and ids[center - size.x] != Tomb.PILLAR_TOP, "tomb center chest")
		_expect(ids[center - 1] == Tomb.FLOOR_INLAY and ids[center + 1] == Tomb.FLOOR_INLAY, "tomb chest flanked by dragons")
	_expect(ids.count(Tomb.LAMP_STAND) == [2, 0, 4][index], "tomb lamp stands")
	_expect(ids.count(Tomb.RED_LAMP) + ids.count(Tomb.BLUE_LAMP) == [10, 24, 10][index], "tomb lights")
	for i in ids.size():
		var part := int(ids[i])
		if not Cutouts.TombColors.PARTS.has(part):
			continue
		var cell := Vector2i(i % size.x, i / size.x)
		var pos := (pattern.get_cell_atlas_coords(cell) + Vector2i(0, HdField.STATIC_ROW)) * T
		if part in [Tomb.STATUE_TOP, Tomb.PILLAR_TOP]:
			_expect(i + size.x < ids.size() and ids[i + size.x] == part + 1, "missing base " + str(cell))
		var mask := atlas.get_region(Rect2i(pos, Vector2i(T, T)))
		for y in T:
			for x in T:
				if (mask.get_pixel(x, y).a8 == 255) != Cutouts.TombColors.body(part, x, y):
					_expect(false, "tomb cutout %d at %s pixel %d,%d" % [place, cell, x, y])
					return
		if part in [Tomb.STATUE_TOP, Tomb.PILLAR_TOP, Tomb.PILLAR_BASE]:
			_expect(mask.get_pixel(0, 0).a8 == 0 and mask.get_pixel(15, 0).a8 == 0, "tomb corners")
			_expect(mask.get_pixel(7, 0).a8 == 255 and mask.get_pixel(7, 15).a8 == 255, "tomb seam")
			if part in [Tomb.PILLAR_TOP, Tomb.PILLAR_BASE]:
				_expect(mask.get_pixel(12, 9).a8 == 255 and mask.get_pixel(13, 9).a8 == 0, "pillar edge")
		elif part == Tomb.STATUE_BASE:
			_expect(mask.get_pixel(0, 10).a8 == 0 and mask.get_pixel(7, 15).a8 == 255, "statue foot")
		else:
			for p in [Vector2i(8, 0), Vector2i(8, 4), Vector2i(1, 3), Vector2i(7, 10), Vector2i(4, 14)]:
				_expect(mask.get_pixelv(p).a8 == 255, "tomb lamp cut " + str(cell))
			for p in [Vector2i(1, 0), Vector2i(14, 3), Vector2i(4, 10), Vector2i(7, 15)]:
				_expect(mask.get_pixelv(p).a8 == 0, "tomb lamp edge " + str(cell))


## 同一地点可以有多页洞窟。沿已导入的 TileSet 逐页读，检查实际显示的底图和投影轮廓。
func _check_torches(tiles: TileSet, body: Image, catalog: Dictionary, blocks: PackedByteArray) -> void:
	var totals := Vector2i.ZERO
	var page_index := 0
	var shift := Vector2i(0, HdField.STATIC_ROW * T)
	for place in catalog:
		for page: Dictionary in catalog[place]:
			var pattern := tiles.get_pattern(page_index)
			page_index += 1
			if int(place) != 17 and not String(page.image).begins_with("2_caves/"):
				continue
			var size := Vector2i(int(page.width), int(page.height))
			var ids := blocks.slice(int(page.offset), int(page.offset) + size.x * size.y)
			if CaoCaoTomb.contains(int(place)):
				_check_tomb_inlays(int(place), pattern, ids, size)
				_check_tomb_props(int(place), pattern, ids, size)
				continue
			var positions := HdLighting.torch_positions(ids, size)
			if int(place) == 74:
				# 扩展洞窟单独校验，原有洞窟少一处也必须报错。
				_expect(positions == [Vector2i(23, 16), Vector2i(26, 37), Vector2i(18, 41),
						Vector2i(10, 42), Vector2i(18, 68)], "torch positions " + page.image)
			else:
				totals[int(ids.has(0xd6))] += positions.size()
			for cell in positions:
				var wall := pattern.get_cell_atlas_coords(cell) * T
				var tag := "%s %s" % [page.image, cell]
				_expect(ids[cell.y * size.x + cell.x] in HdTerrain.CAVE_STONE, "lamp off wall " + tag)
				for offset in [0, 8]:
					var flame := body.get_pixelv(wall + Vector2i(offset + 3, 5))
					var rim := body.get_pixelv(wall + Vector2i(offset + 3, 9))
					_expect(flame.r8 > 200 and flame.g8 < 100 and rim.g8 > 200, "missing lamp " + tag)
				for step in [1, 2]:
					var below: Vector2i = cell + Vector2i(0, step)
					var tile := pattern.get_cell_atlas_coords(below) * T
					_expect(ids[below.y * size.x + below.x] in HdTerrain.CAVE_FLOOR and
							atlas.get_pixelv(tile + shift + Vector2i(2, 7)).a8 == 0, "blocked floor " + tag)
	print("Base cave torches: ", totals.x, " rock, ", totals.y, " earth")
	_expect(totals == Vector2i(85, 20), "missing cave torches")


func _check_banks() -> void:
	var p := preload("res://tools/fc2_map_sections.gd").new()
	p.place = 127
	p.category = 5
	# 邪马台村东岸连续转角。仅给出水陆位置，逐像素核对岸线和未投影的水面。
	var river := ["......~~", "......~~", "....~~~~", "...~~~~~", ".~~~~~~~", "..~~~~~~"]
	p.size = Vector2i(river[0].length(), river.size())
	p.canvas = Image.create_empty(p.size.x * T, p.size.y * T, false, Image.FORMAT_RGBA8)
	for row: String in river:
		for x in row.length():
			p.ids.append(0x40 if row[x] == "~" else 0x69)
	p.owned.resize(p.ids.size())
	p.banks.village_banks(p)
	p.banks.paint(p)
	for sample in [[4, 1, "667b63"], [2, 2, "7f7b636363"], [0, 3, "7f667b6363"],
			[0, 4, "7a636363"], [1, 5, "7d6363"]]:
		var piece := p.motif(0x28, sample[2])
		var rect := Rect2i(Vector2i(sample[0], sample[1]) * T, piece.get_size())
		_expect(p.canvas.get_region(rect).get_data() == piece.get_data(), "FC2 river " + sample[2])
	var shores: TileSet = load("res://assets/tilesets/world_shore.tres")
	var source := shores.get_source(1) as TileSetAtlasSource
	for rail in [WorldVisualRules.VILLAGE_BRIDGE_N, WorldVisualRules.VILLAGE_BRIDGE_S]:
		_expect(source.has_tile(WorldVisualRules.shore_coords(rail)), "missing bridge rail")


func _check_throne(body: Image, pattern: TileMapPattern, cell: Vector2i) -> void:
	var start := pattern.get_cell_atlas_coords(cell) * T
	var lower := pattern.get_cell_atlas_coords(cell + Vector2i.DOWN) * T
	var shift := Vector2i(0, HdField.STATIC_ROW * T)
	for y in T:
		for x in T:
			var outside := (y == 0 and x in [0, 1, 14, 15]) or (x in [0, 15] and y in range(10, 14))
			var pos := start + Vector2i(x, y)
			var foreground := atlas.get_pixelv(pos + shift)
			_expect(foreground.a8 == (0 if outside else 255), "throne cutout " + str(pos))
			if outside:
				_expect((body.get_pixelv(pos).to_rgba32() >> 8) in Cutouts.Palette.HALL[0xbc1900],
						"missing red carpet under throne " + str(pos))
			_expect(atlas.get_pixelv(lower + Vector2i(x, y) + shift).a8 == 255, "seat or feet cut out")
	var rail := body.get_pixelv(start + Vector2i(2, 8))
	var cushion := body.get_pixelv(lower + Vector2i(8, 2))
	var back := body.get_pixelv(start + Vector2i(8, 9))
	_expect(rail.r > rail.g and rail.g > rail.b, "throne gold frame")
	for silk: Color in [back, cushion]:
		_expect(silk.r8 > 150 and silk.g8 < 90 and silk.b8 < 100, "red silk on back and seat")
	_expect(body.get_pixelv(start + Vector2i(1, 11)) == Color.BLACK and
			body.get_pixelv(lower + Vector2i(8, 15)) == Color.BLACK, "missing original chair outline")


func _check_couch(body: Image, pattern: TileMapPattern, cell: Vector2i) -> void:
	# 床尾、下缘和两格拼缝都应露出完整的红毯。
	var tail := pattern.get_cell_atlas_coords(cell + Vector2i.RIGHT) * T
	var shift := Vector2i(0, HdField.STATIC_ROW * T)
	_expect(atlas.get_pixelv(tail + shift + Vector2i(6, 7)).a8 == 255, "missing bed cover")
	_expect(atlas.get_pixelv(tail + shift + Vector2i(6, 15)).a8 == 0, "bed shadow in foreground")
	for p: Vector2i in [Vector2i(22, 15), Vector2i(15, 16), Vector2i(16, 16), Vector2i(33, 9),
			Vector2i(36, 9), Vector2i(16, 20)]:
		var pos := pattern.get_cell_atlas_coords(cell + p / T) * T + p % T
		_expect(body.get_pixelv(pos).to_rgba32() >> 8 in Cutouts.Hall.BASE[Cutouts.Hall.RED],
				"baked shadow below bed " + str(p))


func _check_halls(tiles: TileSet, body: Image, catalog: Dictionary, blocks: PackedByteArray) -> void:
	var gold := {}
	for ramp in Cutouts.Hall.COLUMN_GOLD.values():
		for rgb in ramp:
			gold[rgb] = true
	var gold_pixels := 0
	var columns := 0
	var thrones := 0
	var braziers := 0
	var couches := 0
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
			var foot := Vector2i(i % width, i / width + margin)
			if blocks[start + i] == 0x13 and blocks[start + i + 1] == 0x13:
				_check_couch(body, pattern, foot)
				couches += 1
			if blocks[start + i] == 0x2c:
				_check_throne(body, pattern, foot)
				thrones += 1
			if blocks[start + i] == 0x25 and blocks[start + i - width] == 0x7b and blocks[start + i + width] == 0x7b:
				var origin := (pattern.get_cell_atlas_coords(foot) + Vector2i(0, HdField.STATIC_ROW)) * T
				_expect(atlas.get_pixelv(origin).a8 == 0 and atlas.get_pixelv(origin + Vector2i(7, 4)) == Color.BLACK,
						"brazier must keep its dark center only " + str(place))
				var metal := atlas.get_pixelv(origin + Vector2i(7, 10))
				_expect(metal.g > metal.r and metal.b > metal.r, "bronze body " + str(place))
				_expect(atlas.get_pixelv(origin + Vector2i(8, 15)).a8 == 255, "center foot of brazier")
				var right := pattern.get_cell_atlas_coords(foot + Vector2i.RIGHT) * T
				var floor_color := body.get_pixelv(right + Vector2i(1, 10)).to_rgba32() >> 8
				var sample := body.get_pixelv(right + Vector2i(9, 10)).to_rgba32() >> 8
				var clean := false
				for base_color in [0xffda9a, Cutouts.Hall.RED, Cutouts.Hall.GROUND, Cutouts.Hall.PATTERN]:
					var tones: Array = Cutouts.Hall.BASE[base_color]
					if sample in tones and floor_color in tones:
						clean = true
				_expect(clean, "baked brazier shadow %s (%06x, %06x)" % [foot, floor_color, sample])
				braziers += 1
			if blocks[start + i] != 0x24 or blocks[start + i - width] != 0x0b:
				continue
			columns += 1
			var base := (pattern.get_cell_atlas_coords(foot) + Vector2i(0, HdField.STATIC_ROW)) * T
			_expect(atlas.get_pixelv(base + Vector2i(8, 15)).a8 == 0, "column foot matte")
			for cell in [foot + Vector2i.UP, foot]:
				var origin := (pattern.get_cell_atlas_coords(cell) + Vector2i(0, HdField.STATIC_ROW)) * T
				for j in T * T:
					var pixel := atlas.get_pixelv(origin + Vector2i(j % T, j / T))
					if pixel.a8 == 255 and gold.has(pixel.to_rgba32() >> 8):
						gold_pixels += 1
			# 包括西侧靠墙柱，柱脚下一整格都只能出现地砖的两套色阶。
			var below := pattern.get_cell_atlas_coords(foot + Vector2i.DOWN) * T
			var valid := true
			for j in T * T:
				var c := body.get_pixelv(below + Vector2i(j % T, j / T)).to_rgba32() >> 8
				if c not in Cutouts.Hall.BASE[Cutouts.Hall.GROUND] and c not in Cutouts.Hall.BASE[Cutouts.Hall.PATTERN]:
					valid = false
					break
			_expect(valid, "baked column shadow " + str(foot))
	_expect(columns == 130, "missing palace columns")
	_expect(gold_pixels == 422 * columns, "column cap, shaft and foot must share gold tones")
	_expect(thrones == 13 and braziers == 52, "missing throne or brazier")
	_expect(couches == 1, "missing palace bed")
	print("Palace columns=", columns, " thrones=", thrones, " braziers=", braziers, " beds=", couches)


func _check_ruined_floor(body: Image, page: Dictionary, blocks: PackedByteArray) -> void:
	var pattern: TileMapPattern = patterns[0x22]
	var cell := Vector2i(76 - int(page.x), ViewportRules.encoded_tile_y_to_continuous_tile_y(418) - int(page.y))
	_expect(blocks[int(page.offset) + cell.y * int(page.width) + cell.x] == 0x58, "ruined room floor ID")
	var red := pattern.get_cell_atlas_coords(cell) * T
	var normal := pattern.get_cell_atlas_coords(cell + Vector2i.LEFT) * T
	var strokes := 0
	for y in T:
		for x in T:
			var pos := Vector2i(x, y)
			var c := body.get_pixelv(red + pos)
			if c != body.get_pixelv(normal + pos):
				strokes += 1
				_expect(c.r8 > 2 * c.g8 and c.r8 > 2 * c.b8, "ruined room red ornament")
	_expect(strokes > 40 and strokes < T * T / 2, "ruined room must retain the shared floor texture")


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
	# 两扇门只有东南这扇通往客栈。
	image.blend_rect(sign_strip, Rect2i(Signs.Sign.INN * T, 0, T, T), Vector2i(20 * T, 24 * T + 1))
	_expect(image.get_data() == actual.get_data(), "Luoyang map is stale")


func _check_signs(catalog: Dictionary, blocks: PackedByteArray) -> void:
	# 从实际前景图集读回字面，避免门牌在拆分屋顶、门楣时被裁掉。
	var faces := {}
	var counts := [0, 0, 0, 0, 0, 0]
	for sign in Signs.Sign.size():
		faces[sign_strip.get_region(Rect2i(sign * T, 1, T, 14)).get_data()] = sign
	_expect(faces.size() == counts.size(), "distinct town signs")
	for key in catalog:
		var page: Dictionary = catalog[key][0]
		var category := int(page.image[0])
		if category not in [5, 6] or int(key) == PlaceMap.LOU_SANG_PLACE:
			continue
		var w := int(page.width)
		var pattern: TileMapPattern = patterns[int(key)]
		for i in int(page.height) * w:
			if blocks[int(page.offset) + i] not in [0x35, 0x36, 0xc3]:
				continue
			var roof := Vector2i(i % w, i / w + TerrainPage.wall_margin(int(key), category) - 1)
			var uv := pattern.get_cell_atlas_coords(roof) + Vector2i(0, HdField.STATIC_ROW)
			var face := atlas.get_region(Rect2i(uv * T + Vector2i(0, 2), Vector2i(T, 14)))
			var sign: int = faces.get(face.get_data(), -1)
			if sign >= 0:
				counts[sign] += 1
	print("Town signs (inn, roster, record, grain, weapon, item): ", counts)
	_expect(counts == [25, 9, 15, 16, 13, 23], "town sign coverage")
	# 帐顶的牌子同时跨四格，右下角也应在前景里。
	for place in [89, 120]:
		var pattern: TileMapPattern = patterns[place]
		var origin := Vector2i(8, 6) * T + Vector2i(2, 2)
		for y in T:
			for x in T:
				var ink := sign_strip.get_pixel(Signs.Sign.INN * T + x, y)
				if ink.a8 == 0:
					continue
				var p := origin + Vector2i(x, y)
				var uv := pattern.get_cell_atlas_coords(p / T) + Vector2i(0, HdField.STATIC_ROW)
				_expect(atlas.get_pixelv(uv * T + p % T) == ink, "camp inn sign %d at %s" % [place, p])


func _check_blue_roofs(body: Image, catalog: Dictionary, blocks: PackedByteArray) -> void:
	var count := 0
	var rift_count := 0
	for key in catalog:
		var page: Dictionary = catalog[key][0]
		if not str(page.image).begins_with("5_towns/"):
			continue
		var place := int(key)
		var village := place == PlaceMap.LOU_SANG_PLACE
		var width := int(page.width)
		var pattern: TileMapPattern = patterns[place]
		for i in range(width * int(page.height)):
			var id := blocks[int(page.offset) + i]
			if (id != 0x35 if village else id not in [0x26, 0xbf]):
				continue
			# 村屋按门定位，街屋直接取右端瓦片。检查成品图集上的瓦、侧墙和院土。
			var cell := Vector2i(i % width, i / width)
			cell += Vector2i(1, -1) if village else Vector2i(0, TerrainPage.wall_margin(place, 5))
			var pos := pattern.get_cell_atlas_coords(cell) * T
			var tag := "%s %s" % [page.image, cell]
			var pass_roof := place >= TimeRiftMap.FIRST_PASS and place < TimeRiftMap.ROOMS
			var ridge := Vector2i(9, 2) if pass_roof else Vector2i(4, 2)
			_expect(body.get_pixelv(pos + ridge).to_rgba32() >> 8 in Cutouts.Palette.ROOF[Cutouts.Palette.WHITE],
					"missing roof ridge " + tag)
			for p in [Vector2i(10, 4), Vector2i(9, 8), Vector2i(8, 11), Vector2i(12, 15)]:
				var rgb := body.get_pixelv(pos + p).to_rgba32() >> 8
				_expect(rgb in Cutouts.Palette.WOOD[Cutouts.Palette.EARTH], "blue gable " + tag)
			_expect(_alpha(place, cell.x * T + 14, cell.y * T + 12) == 0, "raised yard " + tag)
			if TimeRiftMap.SITE_NAMES.has(place):
				rift_count += 1
			else:
				count += 1
	print("Blue roofs checked: ", count)
	_expect(count == 203, "street and village roof coverage")
	_expect(rift_count == 22, "rift blue roof coverage")


func _check_town_parts(body: Image, catalog: Dictionary, blocks: PackedByteArray) -> void:
	var red := 0
	var homes := 0
	var palaces := 0
	var wells := 0
	var shared := {}
	var rift_parts := Vector3i.ZERO
	for key in catalog:
		var page: Dictionary = catalog[key][0]
		if not str(page.image).begins_with("5_towns/") or int(key) == PlaceMap.LOU_SANG_PLACE:
			continue
		var place := int(key)
		var rift := TimeRiftMap.SITE_NAMES.has(place)
		var fort := rift and place >= TimeRiftMap.FIRST_PASS
		var w := int(page.width)
		var pattern: TileMapPattern = patterns[place]
		var ids := blocks.slice(int(page.offset), int(page.offset + page.width * page.height))
		for i in ids.size():
			var cell := Vector2i(i % w, i / w + TerrainPage.wall_margin(place, 5))
			var uv := pattern.get_cell_atlas_coords(cell)
			var at := cell * T
			var tag := "%d %s" % [place, cell]
			if ids[i] in WorldVisualRules.HOUSE_START:
				if rift:
					rift_parts.x += 1
				else:
					homes += 1
				var left := pattern.get_cell_atlas_coords(cell + Vector2i.DOWN)
				_expect(_alpha(place, at.x + 1, at.y + 27) == 0, "yard below eave " + tag)
				_expect(_alpha(place, at.x + 4, at.y + 27) == 255, "missing left pillar " + tag)
				# 关内的民居、庙门与城内民居使用不同的原版墙面。
				var art := "front"
				if fort:
					art = "pass%d" % ids[i] if place != 59 or ids[i] != 0x4f else "temple"
				_expect(left == shared.get(art, left), "house left wall duplicated " + tag)
				shared[art] = left
				if ids[i] == 0x4f:
					if rift:
						rift_parts.y += 1
					else:
						red += 1
					var px := body.get_pixelv(uv * T + Vector2i(9, 2))
					_expect(px.to_rgba32() >> 8 in Cutouts.Palette.TILE[Cutouts.Palette.WHITE], "red ridge " + tag)
					_expect(_alpha(place, at.x + 7, at.y + 2) == 0, "red spill " + tag)
			elif ids[i] in WorldVisualRules.HOUSE_END:
				_expect(_alpha(place, at.x + 14, at.y + 11) == 0, "ground raised at gable " + tag)
				_expect(_alpha(place, at.x + 7, at.y + 31) == 255 and _alpha(place, at.x + 8, at.y + 31) == 0,
						"side wall foot " + tag)
			elif ids[i] == 0x31:
				if rift:
					rift_parts.z += 1
				else:
					palaces += 1
				var roof := pattern.get_cell_atlas_coords(cell + Vector2i(0, -3)) * T
				var wall := pattern.get_cell_atlas_coords(cell + Vector2i(0, -2)) * T
				var yellow := body.get_pixelv(roof + Vector2i(3, 7))
				var red_post := body.get_pixelv(wall + Vector2i(2, 7))
				_expect(yellow.r8 >= 245 and yellow.g8 >= 170 and yellow.b8 < 80, "yellow glaze " + tag)
				_expect(red_post.r8 >= 195 and red_post.g8 < 90 and red_post.b8 < 65, "vermilion post " + tag)
				var upper := at - Vector2i(32, 48)
				_expect(_alpha(place, upper.x + 8, upper.y + 12) == 255, "upper eave " + tag)
				_expect(_alpha(place, upper.x + 93, upper.y + 48) == 255, "east wall " + tag)
				for dy in range(-3, 1):
					for dx in range(-1, 4):
						var off := Vector2i(dx, dy)
						var source := pattern.get_cell_atlas_coords(cell + off)
						_expect(source == shared.get(off, source), "palace core duplicated " + tag)
						shared[off] = source
			elif ids[i] == 0x43:
				wells += 1
				var y := at.y - WorldVisualRules.well_lift(ids, i, w)
				_expect(_alpha(place, at.x + 1, y) == 255 and _alpha(place, at.x, y) == 0 and
						_alpha(place, at.x + 6, y + 15) == 255, "well frame cut " + tag)
	print("Town art houses=", homes, " red=", red, " wells=", wells, " palace exteriors=", palaces)
	_expect(homes == 276 and red == 74 and wells == 25 and palaces == 13, "town parts coverage")
	_expect(rift_parts == Vector3i(43, 20, 3), "rift house, red roof and palace coverage " + str(rift_parts))


func _check_rift_yards(body: Image, catalog: Dictionary, blocks: PackedByteArray) -> void:
	var trees := 0
	var lamps := 0
	for place in range(54, TimeRiftMap.ROOMS):
		var page: Dictionary = catalog[str(place)][0]
		var w := int(page.width)
		var pattern: TileMapPattern = patterns[place]
		for i in range(w * int(page.height)):
			var id := blocks[int(page.offset) + i]
			if id not in [0x2f, TimeRiftMap.LAMP_TOP, TimeRiftMap.LAMP_BASE]:
				continue
			var cell := Vector2i(i % w, i / w)
			var tag := "%s %s" % [place, cell]
			var origin := pattern.get_cell_atlas_coords(cell) * T
			_expect(WorldVisualRules.water_mask(5, id) == 0, "water covering prop " + tag)
			_expect(_alpha(place, cell.x * T + 7, cell.y * T + 7) == 255, "missing prop " + tag)
			if id != 0x2f:
				var top := id == TimeRiftMap.LAMP_TOP
				if top:
					lamps += 1
					_expect(blocks[int(page.offset) + i + w] == TimeRiftMap.LAMP_BASE, "missing lamp base " + tag)
				_expect(_alpha(place, cell.x * T + 15, cell.y * T + 15) == 0, "square lamp shadow " + tag)
				continue
			trees += 1
			# 树冠即使被错误换成浅色也仍然不透明，另查暗部和枝叶像素。
			var ink := 0
			var leaves := 0
			for y in T:
				for x in T:
					var rgb := body.get_pixelv(origin + Vector2i(x, y)).to_rgba32() >> 8
					ink += int(rgb == Cutouts.INK)
					leaves += int(rgb in Cutouts.LEAVES)
			_expect(ink >= 12 and leaves >= 50, "faded tree " + tag)
	_expect(trees == 438 and lamps == 5, "rift tree and lamp coverage %d/%d" % [trees, lamps])
	# 鲁城南关的两处转角、灯边及桥头应与未遮挡的土面共用一组颜色。
	var gate: TileMapPattern = patterns[57]
	var soil := {}
	var ground := gate.get_cell_atlas_coords(Vector2i(24 + 5, 12 + 9)) * T
	for y in T:
		for x in T:
			soil[body.get_pixelv(ground + Vector2i(x, y)).to_rgba32()] = true
	for cell: Vector2i in [Vector2i(3, 10), Vector2i(22, 10), Vector2i(9, 9), Vector2i(19, 9), Vector2i(12, 14)]:
		var origin := gate.get_cell_atlas_coords(cell + Vector2i(24, 12)) * T
		for y in T:
			for x in T:
				var c := body.get_pixelv(origin + Vector2i(x, y))
				_expect(c.a8 == 0 or soil.has(c.to_rgba32()), "different soil " + str(cell))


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
	# 25 号民居右上方只有两组柜子。桌子贴着隔墙，柜前的三格地毯不能投出屏风影子。
	for x in range(9, 12):
		var uv: Vector2i = patterns[25].get_cell_atlas_coords(Vector2i(x, 3))
		var carpet := atlas.get_region(Rect2i(uv * T + offset, Vector2i(T, T)))
		_expect(not carpet.get_used_rect().has_area(), "phantom screen on carpet " + str(x))
	_expect(_alpha(25, 10 * T + 8, 2 * T + 8) == 255, "shelf above carpet must still cast a shadow")
	_expect(_alpha(127, 22 * T, 15 * T) == 0 and _alpha(127, 22 * T + 8, 15 * T + 6) == 255,
			"thatch roof must extend into the neighboring cell without carrying soil")
	_expect(_alpha(127, 24 * T + 8, 16 * T + 9) == 255, "dark doorway lost")
	_expect(_alpha(127, 10 * T, 6 * T) == 0 and _alpha(127, 10 * T + 6, 6 * T + 3) == 255,
			"tree crown and soil")
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/maps/index.json"))
	var village: Dictionary = catalog["127"][0]
	var blocks := FileAccess.get_file_as_bytes("res://assets/maps/blocks.bytes")
	_check_chests()
	_check_xu_shu_boulder()
	_check_torches(tiles, body, catalog, blocks)
	_check_blue_roofs(body, catalog, blocks)
	_check_town_parts(body, catalog, blocks)
	_check_rift_yards(body, catalog, blocks)
	_check_signs(catalog, blocks)
	_check_halls(tiles, body, catalog, blocks)
	_check_ruins(catalog["113"][0], blocks)
	_check_ruined_floor(body, catalog["34"][0], blocks)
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
