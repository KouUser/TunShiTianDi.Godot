## 城镇水面保留动画，岸线作为透明前景。
extends RefCounted

const SIZE := Vector2i(16, 16)
const QUARTER := Vector2i(8, 8)
const EDGES := {1: "42", 2: "45", 4: "43", 8: "44"}
const BENDS := {9: "48", 3: "49", 12: "4a", 6: "4b"}
var atlas: Image
var shadow_water: Image
var palace_backing: Image


# 二代大地图 42 至 4B 的深蓝、浅蓝是水，抠掉后透出原版城镇的青色波纹。
# 只处理透明度，不改岸线的颜色、轮廓或像素位置。
func coastline(p, id: String) -> Image:
	return cut_water(p.motif(0, id).duplicate() as Image)


func cut_water(part: Image) -> Image:
	var deep := PaletteDisplay.color(0x11).to_rgba32()
	var light := PaletteDisplay.color(0x21).to_rgba32()
	for y in 16:
		for x in 16:
			var color := part.get_pixel(x, y).to_rgba32()
			if color == deep or color == light:
				part.set_pixel(x, y, Color.TRANSPARENT)
	return part


## 只从迎水面剥离填底。岩脚按相邻石纹收边，保留两块石头之间的暗缝。
static func trim_ledge(image: Image, start: Vector2i, sides: int, ink := Color.BLACK) -> void:
	for i in 16:
		if sides & 8:
			var inset := 3
			for dx in [-1, 1]:
				if i + dx < 0 or i + dx >= 16:
					continue
				var stone := image.get_pixelv(start + Vector2i(i + dx, 14))
				if stone != ink and stone.a > 0:
					inset -= 1
			_trim_run(image, start + Vector2i(i, 15), Vector2i.UP, inset, ink)
		if sides & 4:
			_trim_run(image, start + Vector2i(i, 0), Vector2i.DOWN, 2, ink)
		if sides & 1:
			_trim_run(image, start + Vector2i(0, i), Vector2i.RIGHT, 3, ink)
		if sides & 2:
			_trim_run(image, start + Vector2i(15, i), Vector2i.LEFT, 3, ink)


static func _trim_run(image: Image, pos: Vector2i, step: Vector2i, limit: int, ink: Color) -> void:
	for i in limit:
		var color := image.get_pixelv(pos)
		if color != ink and color.a > 0:
			break
		image.set_pixelv(pos, Color.TRANSPARENT)
		pos += step


## 邻色参与分色。等色板处理完再抠出陆地岸脚，避免岸面被当成城砖。
static func finish_land(image: Image, place: int, ids: PackedByteArray, width: int) -> void:
	var island := WorldVisualRules.palace_island(ids, width)
	if place != PlaceMap.LOU_SANG_PLACE and place != 96 and not island.has_area():
		return
	var margin := TerrainPage.wall_margin(place, 5)
	for i in ids.size():
		var cell := Vector2i(i % width, i / width)
		var sides := 0
		if island.has_point(cell):
			# 宫岛的挡路树格和门前平地共用同一套岩脚。只裁朝水的一面，桥头和殿门不裁。
			if ids[i] not in [0x2f, 0x69]:
				continue
			if cell.x == island.position.x and ids[i - 1] == 0x40:
				sides |= 1
			if cell.x == island.end.x - 1 and ids[i + 1] == 0x40:
				sides |= 2
			if cell.y == island.position.y and ids[i - width] == 0x40:
				sides |= 4
			if island.size.y == 5 and cell.y == island.end.y - 1 and ids[i + width] == 0x40:
				sides |= 8
		elif place == PlaceMap.LOU_SANG_PLACE or place == 96:
			sides = WorldVisualRules.land_bank_at(place, ids, i, width)
		if WorldVisualRules.exposed_bank(place, ids[i], sides):
			trim_ledge(image, (cell + Vector2i(0, margin)) * 16, sides, Color("181b29"))


# 完整的 16×16 波纹向东循环移动，每帧两像素。先跨中线取样，再拆成四个象限。
# 明水用调色板编号，阴影用 RGBA，两者共用相同的帧位置。
static func water_frames(tile: Image) -> Image:
	var strip := Image.create_empty(32, 16, false, tile.get_format())
	strip.blit_rect(tile, Rect2i(Vector2i.ZERO, SIZE), Vector2i.ZERO)
	strip.blit_rect(tile, Rect2i(Vector2i.ZERO, SIZE), Vector2i(16, 0))
	var frames := Image.create_empty(64, 32, false, tile.get_format())
	for phase in 8:
		for q in 4:
			var origin := Vector2i((q & 1) * 8 + 16 - phase * 2, (q >> 1) * 8)
			frames.blit_rect(strip, Rect2i(origin, QUARTER), Vector2i(phase, q) * 8)
	return frames


# 徐州上岸和邪马台村岸脚各有半格暗纹，合起来与明水同相。
func build_shadow_water(p) -> Image:
	var tile := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	tile.blit_rect(p.motif(2, "55"), Rect2i(0, 0, 16, 8), Vector2i.ZERO)
	tile.blit_rect(p.motif(0x28, "64"), Rect2i(0, 0, 16, 8), Vector2i(0, 8))
	return water_frames(tile)


func build(p) -> Image:
	if atlas != null:
		return atlas
	var rows := (WorldVisualRules.WORLD_SNOW_TILES.size() + 15) / 16
	atlas = Image.create_empty(256, WorldVisualRules.WORLD_SNOW_RIM + rows * 16, false, Image.FORMAT_RGBA8)
	# 斜岸和细河还含半格拼成的原画，以最终地块为准，只挖掉两种水色。
	var terrain: Image = load(RomArt.MAP_ROOT + "maps_0.png").get_image()
	terrain.convert(Image.FORMAT_RGBA8)
	var snow := terrain.get_region(Rect2i(64, 80, 16, 16))
	for slot in WorldVisualRules.WORLD_SNOW_TILES.size():
		var id: int = WorldVisualRules.WORLD_SNOW_TILES[slot]
		var src := Vector2i(id & 15, id >> 4) * 16
		var coast := cut_water(terrain.get_region(Rect2i(src, SIZE)))
		if slot < WorldVisualRules.WORLD_BANKS.size():
			atlas.blit_rect(coast, Rect2i(Vector2i.ZERO, SIZE), Vector2i(slot * 16, WorldVisualRules.WORLD_RIM))
		# 只替换陆地的草底。水仍然透明，城楼、关口和岸线的黑边保留。
		p.Terrain.replace_grass(coast, snow)
		var dst := WorldVisualRules.shore_coords(WorldVisualRules.WORLD_SNOW_RIM + slot) * 16
		atlas.blit_rect(coast, Rect2i(Vector2i.ZERO, SIZE), dst)
	shadow_water = build_shadow_water(p)
	var shore := {}
	for key in EDGES:
		shore[key] = coastline(p, EDGES[key])
	for key in BENDS:
		shore[key] = coastline(p, BENDS[key])
	for mask in range(1, 16):
		var base := WorldVisualRules.shore_coords(mask) * 16
		var sides := mask & 15
		var moat := WorldVisualRules.shore_coords(WorldVisualRules.CITY_RIM + mask) * 16
		for q in 4:
			var pos := Vector2i(q & 1, q >> 1) * 8
			var horizontal := 1 if q < 2 else 4
			var vertical := 2 if q & 1 else 8
			var corner := (horizontal | vertical) & sides
			var crop := Rect2i(pos, QUARTER)
			# 城内直堤仅在水层投影，两岸相交的弯角保留二代斜岸。
			if BENDS.has(sides):
				atlas.blend_rect(shore[sides], crop, moat + pos)
				atlas.blend_rect(shore[sides], crop, base + pos)
			elif corner:
				atlas.blend_rect(shore[corner], crop, base + pos)
	# 邪马台村横桥中心在通行格，上下各半格栏杆覆盖流动的水面。
	var bridge: Image = p.motif(0x28, "48/49")
	atlas.blit_rect(bridge, Rect2i(0, 0, 16, 8), Vector2i(0, WorldVisualRules.VILLAGE_BRIDGE_N + 8))
	atlas.blit_rect(bridge, Rect2i(0, 24, 16, 8), Vector2i(0, WorldVisualRules.VILLAGE_BRIDGE_S))
	build_palace_rim(p)
	build_rims(p)
	return atlas


# 先铺土岸，原来的村道仍然可以叠上去，树冠要避开这些格。
func village_banks(p) -> Dictionary:
	var reserved := {}
	for i in p.ids.size():
		var sides := WorldVisualRules.land_bank_at(p.place, p.ids, i, p.size.x)
		if sides:
			var cell := Vector2i(i % p.size.x, i / p.size.x)
			p.stamp(cell.x, cell.y, 0x28, WorldVisualRules.VILLAGE_BANKS[sides])
			reserved[cell] = true
	return reserved


# 临水小台沿按原版 8×8 的四角和直边组合。南沿下面再接一段水影。
func build_palace_rim(p) -> void:
	# 二代徐州宫后的岸顶与坡脚，中间的平草地在窄河道缩短八像素。
	for i in 6:
		var bank := WorldVisualRules.shore_coords(WorldVisualRules.PALACE_REAR + i) * 16
		var src: Image = p.motif(2, ["50", "42", "52"][i % 3])
		atlas.blit_rect(src, Rect2i(0, 0, 16, 3), bank + Vector2i(0, 8))
		atlas.blit_rect(src, Rect2i(0, 11, 16, 5), bank + Vector2i(0, 11))
	var start := WorldVisualRules.shore_coords(WorldVisualRules.PALACE_RIM) * 16
	# 静态预览保留分色所需的原图，游戏里用独立的透明岸线盖在整格水面上。
	palace_backing = Image.create_empty(9 * 16, 16, false, Image.FORMAT_RGBA8)
	for row in [
			[0, "79", Rect2i(0, 0, 16, 8), 0, 8],
			[1, "7e", Rect2i(0, 8, 16, 8), 0, 0],
			[2, "7e", Rect2i(0, 8, 16, 8), 0, 0],
			[3, "80", Rect2i(0, 0, 8, 16), 8, 0],
			[4, "7b", Rect2i(8, 0, 8, 16), 0, 0],
			[5, "78", Rect2i(0, 0, 8, 8), 8, 8], [6, "7a", Rect2i(8, 0, 8, 8), 0, 8],
			[7, "81", Rect2i(0, 8, 8, 8), 8, 0], [8, "83", Rect2i(8, 8, 8, 8), 0, 0]]:
		var part: Image = p.motif(2, row[1]).duplicate()
		var offset := Vector2i(row[0] * 16 + row[3], row[4])
		palace_backing.blit_rect(part, row[2], offset)
		trim_ledge(part, Vector2i.ZERO, [4, 8, 8, 1, 2, 5, 6, 9, 10][row[0]])
		atlas.blit_rect(part, row[2], start + offset)
	# 窄护城河的上半格取原版台沿和两端圆角。下半格保留对岸的草边及桥头转角。
	for j in 5:
		var dest := WorldVisualRules.shore_coords(WorldVisualRules.PALACE_MOAT + j) * 16
		var rock: Image = p.motif(2, ["7e", "7e", "7e", "81", "83"][j]).duplicate()
		trim_ledge(rock, Vector2i.ZERO, [8, 8, 8, 9, 10][j])
		atlas.blit_rect(rock, Rect2i(0, 8, 16, 8), dest)
		var grass := WorldVisualRules.shore_coords(4) * 16
		atlas.blit_rect(atlas, Rect2i(grass + Vector2i(0, 8), Vector2i(16, 8)), dest + Vector2i(0, 8))
		if j in [1, 2]:
			# 石路两边的斜岸向下接到直岸，尖端避开岩脚，给水面留出缝隙。
			var bend := WorldVisualRules.shore_coords(6 if j == 1 else 12) * 16
			var crop := Rect2i(bend + Vector2i(0 if j == 1 else 3, 0), Vector2i(13, 11))
			atlas.blend_rect(atlas, crop, dest + Vector2i(3 if j == 1 else 0, 5))


# 岸线沿用原版轮廓和水影，露出的陆地只从对应洞窟的地面或一代雪地取样。
func build_rims(p) -> void:
	var snow := (load(RomArt.MAP_ROOT + "maps_5.png") as Texture2D).get_image()
	var surface := {
		WorldVisualRules.CAVE_RIM: p.motif(4, "18"),
		WorldVisualRules.EARTH_RIM: p.motif(0x51, "40"),
		WorldVisualRules.RUINS_RIM: p.motif(0x4f, "18"),
		WorldVisualRules.SNOW_RIM: snow.get_region(Rect2i(144, 176, 16, 16)),
	}
	var grass := PaletteDisplay.color(0x29).to_rgba32()
	var leaf := PaletteDisplay.color(0x19).to_rgba32()
	for bits in range(1, 16):
		for rim: int in surface:
			var patch := atlas.get_region(Rect2i(bits * 16, 0, 16, 16))
			var ground: Image = surface[rim]
			for y in 16:
				for x in 16:
					var pixel := patch.get_pixel(x, y).to_rgba32()
					if pixel == grass or pixel == leaf:
						patch.set_pixel(x, y, ground.get_pixel(x, y))
			atlas.blit_rect(patch, Rect2i(Vector2i.ZERO, SIZE), Vector2i(bits * 16, rim))
	_build_wall_rims(WorldVisualRules.CAVE_RIM, WorldVisualRules.CAVE_WALL_RIM, p.motif(4, "1c"))
	_build_wall_rims(WorldVisualRules.EARTH_RIM, WorldVisualRules.EARTH_WALL_RIM, p.motif(0x51, "44"))


# 沿墙的一格里把两条直岸接成短弯。原来的整格对角线会让两格宽的河道收成尖头。
func _build_wall_rims(source: int, target: int, west_shadow: Image) -> void:
	for bits in range(1, 16):
		var pos := Vector2i(bits * 16, target)
		var rim := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
		for edge: int in EDGES:
			if bits & edge:
				rim.blend_rect(atlas, Rect2i(edge * 16, source, 16, 16), Vector2i.ZERO)
		for bend: int in BENDS:
			if (bits & bend) != bend:
				continue
			var corner := atlas.get_region(Rect2i(bend * 16, source, 16, 16))
			corner.resize(10, 10, Image.INTERPOLATE_NEAREST)
			var start := Vector2i(6 if bend & 2 else 0, 6 if bend & 4 else 0)
			rim.blend_rect(corner, Rect2i(0, 0, 10, 10), start)
		if bits & 8:
			# 西墙脚下的半格暗纹和岸上相连，透明区域仍然露出动态水面。
			for y in 16:
				for x in 8:
					var pixel := rim.get_pixel(x, y)
					if pixel.a > 0.0 and pixel != Color.BLACK:
						rim.set_pixel(x, y, west_shadow.get_pixel(x, y))
		atlas.blit_rect(rim, Rect2i(Vector2i.ZERO, SIZE), pos)


func paint_world_snow(p) -> void:
	var borders := build(p)
	var width: int = p.size.x
	for i in p.ids.size():
		var code := WorldVisualRules.world_snow_cover(p.ids, i, width)
		if code:
			var src := WorldVisualRules.shore_coords(code) * 16
			p.canvas.blend_rect(borders, Rect2i(src, SIZE), Vector2i(i % width, i / width) * 16)


func paint(p) -> void:
	var borders := build(p)
	var width: int = p.size.x
	var stride := width + 2
	var cells := PackedByteArray()
	cells.resize(stride * (p.size.y + 2))
	cells.fill(TerrainPage.margin_block(p.place, p.category))
	var town: bool = p.category == 5 and p.place != PlaceMap.LOU_SANG_PLACE
	var island := WorldVisualRules.palace_island(p.ids, width) if town else Rect2i()
	for i in p.ids.size():
		var center: int = (i / width + 1) * stride + (i % width) + 1
		cells[center] = p.ids[i]
		if town and p.ids[i] == 0x2f:
			cells[center] = WorldVisualRules.shore_neighbor(p.ids[i], Vector2i(i % width, i / width), island, p.place)
		if p.place == 101 and p.ids[i] == 0x40:
			if i % width == 0:
				cells[center - 1] = 0x40
			if i + width >= p.ids.size():
				cells[center + stride] = 0x40
	for i in p.ids.size():
		var pos := Vector2i(i % width, i / width)
		if p.place == 127 and p.ids[i] == 0x7d:
			var bridge: Image = p.motif(0x28, "48/49")
			p.canvas.blit_rect(bridge, Rect2i(0, 8, 16, 16), pos * 16)
		# 同一个 BF 在洞窟是水，在冀州城外是屋檐。
		if WorldVisualRules.water_mask(p.category, p.ids[i]) != 15:
			continue
		var code := WorldVisualRules.shore_mask(cells, (pos.y + 1) * stride + pos.x + 1,
				stride, p.place if p.category in [5, 6] else -1)
		# 底图直接取二代明水或暗水原画，运行时由同相位的水纹接替。
		var shade := WorldVisualRules.water_shadow_mask(code)
		if p.place == 127:
			p.stamp(pos.x, pos.y, 0x28, WorldVisualRules.VILLAGE_WATER[shade])
			if code < WorldVisualRules.VILLAGE_BRIDGE_N or code >= WorldVisualRules.CAVE_RIM:
				continue
		elif shade:
			for q in 4:
				if shade & (1 << q):
					var row := WorldVisualRules.shadow_row(p.category, q)
					p.canvas.blit_rect(shadow_water, Rect2i(0, row * 8, 8, 8), pos * 16 + Vector2i(q & 1, q >> 1) * 8)
		if code >= WorldVisualRules.PALACE_RIM and code < WorldVisualRules.PALACE_RIM + 9:
			var x := (code - WorldVisualRules.PALACE_RIM) * 16
			p.canvas.blend_rect(palace_backing, Rect2i(x, 0, 16, 16), pos * 16)
		elif code:
			var src := WorldVisualRules.shore_coords(code) * 16
			p.canvas.blend_rect(borders, Rect2i(src, SIZE), pos * 16)
