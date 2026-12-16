## 只在制作地图时运行。地块号确定碰撞轮廓，画面从二代的整片地形、房屋和室内陈设合成。
extends RefCounted

const BANKS := [0x00, 0x02, 0x04, 0x06, 0x07, 0x09, 0x0b, 0x0d, 0x11, 0x13, 0x4f, 0x51, 0x0f, 0x28, 0x0e, 0x08]
const LIBRARY := "res://tools/map_parts/scenery.png"
const Terrain := preload("res://tools/fc2_terrain.gd")
const WOODS := [0x06, 0x39]
const HOMES := WorldVisualRules.HOUSE_START
const PATHS := WorldVisualRules.TOWN_PATHS
const LAWNS := [0x3a, 0x69, 0xc6, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78,
	0x79, 0x7a, 0x8b, 0x8c, 0x8d, 0x8e, 0x8f]
const CAVE_STONE := HdTerrain.CAVE_STONE
const CAVE_FLOOR := HdTerrain.CAVE_FLOOR

var outposts := preload("res://tools/fc2_outposts.gd").new()
var settlements := preload("res://tools/fc2_settlements.gd").new()
var banks := preload("res://tools/fc2_banks.gd").new()
var interiors := preload("res://tools/fc2_interiors.gd").new()
var library := Image.load_from_file(ProjectSettings.globalize_path(LIBRARY))
var canvas: Image
var size: Vector2i
var ids: PackedByteArray
var owned: PackedByteArray
var fallback: Image
var pieces := {}
var place: int
var category: int

# 在制图用的内存副本里按原件清理落到地面的暗纹。拼接和单块使用同一份轮廓。
func _init() -> void:
	if library == null:
		return
	var town := _bank_origin(2)
	var dirt := town + Vector2i(6, 2) * 16
	var art := settlements.Art
	for tile in [0x1d, 0x1e, 0x0e, 0x1f, 0x24, 0x2b, 0x33]:
		var base := town + Vector2i(tile & 15, tile >> 4) * 16
		for y in 16:
			for x in 16:
				var clear := false
				match tile:
					0x1d: clear = art.material(art.Piece.FRONT_R, x, y) == art.Surface.GROUND
					0x1e, 0x0e: clear = true
					0x1f: clear = y >= 12 and x >= 11
					_:
						var row := 3 if tile == 0x24 else (2 if tile == 0x33 else 1)
						clear = art.material(art.Piece.PALACE + row * 6 + 5, x, y) == art.Surface.GROUND
				if clear:
					var pos := Vector2i(x, y)
					library.set_pixelv(base + pos, library.get_pixelv(dirt + pos))

	# 帐内陈列架的底座占第二行前四像素。右下的褐色排线属于地面。
	var tent := _bank_origin(0x0e)
	var soil := tent + Vector2i(8, 7) * 16
	# 营帐陶罐沿用自己的口沿和腹部，右下多出的落地像素还原为帐内土面。
	var jar := tent + Vector2i(6, 1) * 16
	const RIM_END := [15, 15, 15, 14, 13, 12, 11]
	for y in RIM_END.size():
		var from := Vector2i(RIM_END[y], 9 + y)
		library.blit_rect(library, Rect2i(soil + from, Vector2i(16 - from.x, 1)), jar + from)
	for x in 3:
		var foot := tent + Vector2i(8 + x, 8) * 16
		library.blit_rect(library, Rect2i(soil + Vector2i(0, 4), Vector2i(16, 12)), foot + Vector2i(0, 4))
		if x == 2:
			library.blit_rect(library, Rect2i(soil + Vector2i(13, 0), Vector2i(3, 4)), foot + Vector2i(13, 0))


static func _bank_origin(bank: int) -> Vector2i:
	var page := BANKS.find(bank)
	assert(page >= 0)
	return Vector2i(page % 4, page / 4) * 256


# 先画连续区域，然后安放整组物件。最后仅给未归类的特殊格补原画。
func compose(site: int, kind: int, bounds: Vector2i, data: PackedByteArray, atlas: Image) -> Image:
	place = site
	category = kind
	size = bounds
	ids = data
	fallback = atlas
	var margin := TerrainPage.wall_margin(site, kind)
	if margin > 0:
		var padding := PackedByteArray()
		padding.resize(bounds.x * margin)
		padding.fill(TerrainPage.margin_block(site, kind))
		ids = padding + data + padding
		var foot := TerrainPage.foot_margin(site, kind)
		if foot > margin:
			ids.append_array(padding)
		size.y += margin + foot
	owned.resize(ids.size())
	owned.fill(0)
	canvas = Image.create_empty(size.x * 16, size.y * 16, false, Image.FORMAT_RGBA8)
	canvas.fill(Color.BLACK)
	match category:
		0: landscape()
		1:
			if place == 17:
				caves()
			else:
				interiors.rooms(self)
		2: caves()
		3: interiors.palace(self)
		4: outposts.compose(self)
		5, 6: town()
	for i in ids.size():
		if not owned[i] and ids[i] != 0:
			var id := ids[i]
			var r := Rect2i((id & 15) * 16, (id >> 4) * 16, 16, 16)
			canvas.blit_rect(fallback, r, Vector2i(i % size.x, i / size.x) * 16)
	if category == 0:
		banks.paint_world_snow(self)
	elif category in [2, 5, 6] or place == 17:
		banks.paint(self)
	return canvas


func at(x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= size.x or y >= size.y:
		return -1
	return ids[y * size.x + x]


# 一个组合只拼一次。每行都是二代连续的图案序列，可按原生 8 像素边界裁取。
func motif(bank: int, rows: String) -> Image:
	var key := str(bank) + "/" + rows
	if pieces.has(key):
		return pieces[key]
	var lines := rows.split("/")
	var part := Image.create_empty(lines[0].length() * 8, lines.size() * 16, false, Image.FORMAT_RGBA8)
	var origin := _bank_origin(bank)
	for row in lines.size():
		var pattern := lines[row].hex_decode()
		assert(pattern.size() * 16 == part.get_width())
		for col in pattern.size():
			var id := pattern[col]
			var src := origin + Vector2i(id & 15, id >> 4) * 16
			part.blit_rect(library, Rect2i(src, Vector2i(16, 16)), Vector2i(col, row) * 16)
	pieces[key] = part
	return part


func cover(x: int, y: int, w: int, h: int) -> void:
	for row in range(y, y + h):
		for col in range(x, x + w):
			owned[row * size.x + col] = 1


func stamp(x: int, y: int, bank: int, rows: String) -> void:
	var part := motif(bank, rows)
	var dims := part.get_size() / 16
	assert(x >= 0 and y >= 0 and x + dims.x <= size.x and y + dims.y <= size.y)
	canvas.blit_rect(part, Rect2i(Vector2i.ZERO, part.get_size()), Vector2i(x, y) * 16)
	cover(x, y, dims.x, dims.y)


# 连续面共享同一纹理坐标系。先将重复纹理展开为大面，再按区域轮廓截取，
# 建筑、山体和林地被道路切开时纹理起点不会重置。
func surface(kinds: Array, bank: int, rows: String) -> void:
	tile_surface(kinds, motif(bank, rows))


func tile_surface(kinds: Array, texture: Image) -> void:
	var stride := texture.get_size()
	var sheet := Image.create_empty(size.x * 16, stride.y, false, Image.FORMAT_RGBA8)
	for x in range(0, sheet.get_width(), stride.x):
		sheet.blit_rect(texture, Rect2i(Vector2i.ZERO, stride), Vector2i(x, 0))
	for y in size.y:
		var x := 0
		while x < size.x:
			var first := x
			while x < size.x and ids[y * size.x + x] in kinds:
				x += 1
			if x > first:
				var rect := Rect2i(first * 16, (y * 16) % stride.y, (x - first) * 16, 16)
				canvas.blit_rect(sheet, rect, Vector2i(first, y) * 16)
				cover(first, y, x - first, 1)
			x += 1


func span(x: int, y: int, kinds: Array) -> int:
	var end := x
	while at(end, y) in kinds:
		end += 1
	return end - x


func mask(x: int, y: int, group: Array) -> int:
	return int(at(x - 1, y) in group) | (int(at(x + 1, y) in group) << 1) \
			| (int(at(x, y - 1) in group) << 2) | (int(at(x, y + 1) in group) << 3)


# 上下左右邻接共同决定山脊和树冠。只有宽度不足一整座山的孤峰才用单峰。
func landscape() -> void:
	surface([0x02, 0x59], 0, "0101/0101")
	Terrain.tracks(self)
	surface([0x04], 0, "5050/5050")
	surface(WOODS, 0, "0101/0101")
	Terrain.mountains(self)
	Terrain.hills(self)
	if place == TimeRiftMap.WORLD:
		surface([TimeRiftMap.RUBBLE], 0, "52")
	Terrain.pine_forest(self, WOODS)
	# 北地松林与草原松林共用双株的林缘、林腹和树脚。
	Terrain.pine_forest(self, [0x53], 0x54)
	for y in size.y:
		var x := 0
		while x < size.x:
			var v := at(x, y)
			if v in [0x0c, 0x56] and at(x + 1, y) == 0x0d and at(x + 1, y + 1) in [0x0f, 0x5c]:
				stamp(x, y, 0, "101112/18191a")
			elif v == 0x2c and at(x + 1, y) == 0x2d:
				stamp(x, y, 0, "3031")
			elif v in [0x3b, 0x63] and at(x + 1, y) in [0x3c, 0x64]:
				# 狭窄关口只占三格。第四格可能是延长的栅栏，也可能已是山体。
				var end := "3c" if at(x + 3, y) in [0x3e, 0x66] else ""
				stamp(x, y, 0, "393a3b" + end)
			x += 1


func caves() -> void:
	preload("res://tools/fc2_caverns.gd").compose(self)


func town() -> void:
	surface([0x40], 2, "54")
	if category == 6:
		ruins()
	elif place == 127:
		village()
	else:
		settlements.compose(self)
	if category == 5:
		Terrain.grouped_trees(self)


# 二代绵竹关、巴关火烧后的 4F 图页。保留一代四座城门、两处能进的屋子和护城河。
func ruins() -> void:
	var roads := PATHS + [0x78, 0xab]
	surface([0x82, 0x5d], 0x4f, "1819/1918")
	for y in size.y:
		for x in size.x:
			var id := at(x, y)
			if id in roads:
				stamp(x, y, 0x4f, _ruined_road(x, y))
			elif id in [0x98, 0x99]:
				# 断梁顺着原障碍物分布，避免给可走的路面摆放木料。
				var debris: String = ["25", "c3", "26", "2d", "c1", "26", "c4"][(3 * x + y) % 7]
				stamp(x, y, 0x4f, debris)
	_ruined_walls()
	# 角落的焦木与墙脚相连，避免空院落中均匀铺散碎屑。
	for patch in [[1, 2, "c0c1c426c3/c2"], [7, 2, "c5c3"], [17, 2, "c0c4c3c6"],
			[28, 2, "c325c0/c4c1c2"], [30, 4, "c6/c1"], [1, 6, "c4/c2/c5"],
			[1, 10, "c3c2c4"], [28, 10, "c526c0/c3c1c2"], [29, 12, "c4c6"],
			[12, 15, "c2c4c6"], [27, 20, "c425c5"], [1, 23, "c2/c6"],
			[1, 28, "c3c1c5c4/c0c225c1"], [8, 29, "c3c4c2"], [20, 29, "c526c1c6"],
			[28, 27, "c5c3c2/c6c025/c1c2c0"]]:
		var y: int = patch[1]
		for line in patch[2].split("/"):
			for x in line.length() / 2:
				if at(patch[0] + x, y) == 0x82:
					stamp(patch[0] + x, y, 0x4f, line.substr(x * 2, 2))
			y += 1
	# 同一片废城中混排只剩地基的残垣和仍立着半面土墙的空壳。
	for y in size.y:
		for x in size.x:
			if at(x, y) == 0x5a:
				# 内城正殿只剩烧黑的檐口和倾倒的梁架。
				stamp(x, y, 0x4f, "c12526c2/20212122/5829292a")
			if at(x, y) != 0x24:
				continue
			var n := span(x + 1, y, [0x57, 0x59])
			if n < 1 or at(x + n + 1, y) != 0x26:
				continue
			var facade := "58"
			var doorway := false
			for i in n:
				var open := at(x + 1 + i, y + 1) in [0x35, 0x36]
				doorway = doorway or open
				facade += "28" if open else "29"
			if doorway or Vector2i(x, y) in [Vector2i(16, 7), Vector2i(24, 16), Vector2i(3, 20)]:
				stamp(x, y, 0x4f, "20" + "21".repeat(n) + "22/" + facade + "2a")
			else:
				var fallen := "c326c5" if n == 1 else ("c025c5c4" if x < 14 else "c5c326c2")
				stamp(x, y, 0x4f, fallen + "/16" + "12".repeat(n) + "13")


## 以城墙缺口和焚毁的街区为中心，越靠近火场，露在灰里的砖越少。
func _ruined_road(x: int, y: int) -> String:
	if at(x, y - 1) in [0x35, 0x36] or x in [0, size.x - 1] or y in [1, size.y - 2]:
		return "8b"
	var distance := 2.0
	for scar: Rect2 in [Rect2(8, 4, 4, 3), Rect2(20, 3, 3, 5), Rect2(2, 10, 4, 3),
			Rect2(14, 10, 3, 2), Rect2(25, 12, 4, 3), Rect2(6, 17, 3, 4),
			Rect2(21, 18, 3, 2), Rect2(11, 23, 4, 2), Rect2(26, 24, 5, 3), Rect2(16, 28, 3, 2)]:
		distance = minf(distance, ((Vector2(x, y) - scar.position) / scar.size).length())
	var pattern := (x * 17 + y * 7 + x * y * 3) % 13
	distance += (pattern - 6) * 0.045
	if distance < 0.75:
		return "18" if (x + y) & 1 else "19"
	if distance < 1.1:
		return "35" if x & 1 else "36"
	return "2b" if (x + y) & 1 else "2c"


func _ruined_walls() -> void:
	# 墙体被烧断的地方仍有砖基和瓦砾，只有原来的出口能直接穿过。
	for x in size.x:
		for y in [0, size.y - 2]:
			var row: int = 1 if y == 0 else y
			var id := at(x, row)
			if id in [0x6e, 0x6f, 0x78, 0x70]:
				continue
			var broken := x in [4, 5, 6, 11, 19, 23, 24, 25, 26] if y == 0 else x in [2, 7, 8, 17, 18, 19, 27]
			stamp(x, y, 0x4f, ("c2/25" if x & 1 else "c1/c0") if broken else "82/83")
	for y in range(2, size.y - 2):
		for x in [0, size.x - 1]:
			if at(x, y) not in [0x53, 0x55, 0x4d, 0x56]:
				continue
			var gap := y in [6, 7, 19, 20, 21] if x == 0 else y in [3, 4, 10, 11, 23, 24]
			stamp(x, y, 0x4f, ("c2" if y & 1 else "26") if gap else "1f")


# 楼桑村的两座房子分别用二代瓦房、茅屋的完整屋面，门位对准原入口。
# 河道保持可通行范围，地面用邪马台村的土岸、陈家庄的林缘和草丛。
func village() -> void:
	# 西屋原宽五格，东屋原宽三格。两间都以门为锚点，
	# 只改变外观占地。碰撞、出入口以及后续的岸线仍然用原始地图。
	var blocks := ids
	ids = blocks.duplicate()
	ids[8 * size.x + 14] = 0x2f
	ids[9 * size.x + 14] = 0x69
	for y in [15, 16]:
		ids[y * size.x + 22] = 0x24
	surface(LAWNS + PATHS + [0x2f, 0x37, 0x7d], 0x0f, "1819/1918")
	var bank_cells := banks.village_banks(self)
	for pos in [Vector2i(6, 9), Vector2i(7, 12), Vector2i(16, 8), Vector2i(22, 5),
			Vector2i(26, 12), Vector2i(23, 12), Vector2i(26, 22)]:
		if at(pos.x, pos.y) == 0x69 and at(pos.x + 1, pos.y) == 0x69 \
				and at(pos.x, pos.y + 1) == 0x69 and at(pos.x + 1, pos.y + 1) == 0x69:
			stamp(pos.x, pos.y, 0x0f, "3233/3a3b")
	village_paths()
	for i in ids.size():
		if ids[i] not in [0x35, 0x36]:
			continue
		var door := Vector2i(i % size.x, i / size.x)
		var roof := "50515152" if ids[i] == 0x35 else "53545455"
		var origin := door - Vector2i(2, 1)
		stamp(origin.x, origin.y, 0x0f, roof + "/58594f5a")
	Terrain.grove(self, [0x2f], motif(0x0f, "07"), 0x17, bank_cells)
	Terrain.grove(self, [0x37], motif(0x28, "07"), 0x17, bank_cells)
	ids = blocks


# 村道在二代的 8 像素网格上放样。门前接双列路，桥心比普通地块错半行。
# 下方窄路只穿过桃林原有的空隙，路口的四个角分别使用完整的转角图案。
func village_paths() -> void:
	var path := {}
	for rect: Rect2i in [
			Rect2i(23, 20, 4, 15), Rect2i(23, 31, 18, 4), Rect2i(37, 31, 4, 14),
			Rect2i(37, 34, 23, 4), Rect2i(58, 35, 2, 19), Rect2i(21, 42, 19, 4),
			Rect2i(21, 43, 3, 9), Rect2i(21, 50, 21, 2), Rect2i(40, 50, 2, 4),
			Rect2i(40, 52, 20, 2), Rect2i(43, 52, 4, 4)]:
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				if at(x / 2, y / 2) in PATHS + [0x72, 0x7b, 0x69]:
					path[Vector2i(x, y)] = true
	for cell: Vector2i in path:
		var sx := int(not path.has(cell + Vector2i.RIGHT))
		var sy := int(not path.has(cell + Vector2i.DOWN))
		var across := sx or not path.has(cell + Vector2i.LEFT)
		var along := sy or not path.has(cell + Vector2i.UP)
		# 桥头与两间房的门槛都是连通面，不能再画一条横边。
		if cell.y >= 31 and cell.y < 35 and cell.x in [31, 36]:
			across = false
		if (cell.y == 20 and cell.x in [24, 25]) or (cell.y == 34 and cell.x in [48, 49]):
			along = false
		var piece := "68"
		if across and along:
			piece = "%02x" % (0x74 + sx + 2 * sy)
		elif across:
			piece = "73" if sx else "72"
		elif along:
			piece = "71" if sy else "70"
		var src := Vector2i(sx if across else cell.x % 2, sy if along else cell.y % 2)
		canvas.blit_rect(motif(9, piece), Rect2i(src * 8, Vector2i(8, 8)), cell * 8)
