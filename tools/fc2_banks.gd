## 城镇水面保留动画，岸线作为透明前景。
extends RefCounted

const SIZE := Vector2i(16, 16)
const QUARTER := Vector2i(8, 8)
const EDGES := {1: "42", 2: "45", 4: "43", 8: "44"}
const BENDS := {9: "48", 3: "49", 12: "4a", 6: "4b"}
var atlas: Image
var shadow_water: Image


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


# 邪马台村的岸壁画在陆地格，水影在下一格。先铺原画，再叠村道和树。
# mask 的四位依次为左、右、上、下临水。7E、7F 是凹角内侧的半段土边。
func village_banks(p) -> void:
	const BANK := {1: "67", 2: "7a", 4: "79", 8: "66", 5: "7c", 6: "7d", 9: "6f", 10: "7b"}
	for y in p.size.y:
		for x in p.size.x:
			if p.at(x, y) in WorldVisualRules.TOWN_CHANNEL:
				continue
			var sides: int = p.mask(x, y, WorldVisualRules.TOWN_CHANNEL)
			var tile: String = BANK.get(sides, "")
			if sides == 0:
				if p.at(x + 1, y + 1) in WorldVisualRules.TOWN_CHANNEL:
					tile = "7f"
				elif p.at(x - 1, y + 1) in WorldVisualRules.TOWN_CHANNEL:
					tile = "7e"
			if not tile.is_empty():
				p.stamp(x, y, 0x28, tile)


# 临水小台沿按原版 8×8 的四角和直边组合。南沿下面再接一段水影。
func build_palace_rim(p) -> void:
	# 二代徐州宫后的岸顶与坡脚，中间的平草地在窄河道缩短八像素。
	for i in 6:
		var bank := WorldVisualRules.shore_coords(WorldVisualRules.PALACE_REAR + i) * 16
		var src: Image = p.motif(2, ["50", "42", "52"][i % 3])
		atlas.blit_rect(src, Rect2i(0, 0, 16, 3), bank + Vector2i(0, 8))
		atlas.blit_rect(src, Rect2i(0, 11, 16, 5), bank + Vector2i(0, 11))
	var start := WorldVisualRules.shore_coords(WorldVisualRules.PALACE_RIM) * 16
	for row in [
			[0, "79", Rect2i(0, 0, 16, 8), 0, 8],
			[1, "7e", Rect2i(0, 8, 16, 8), 0, 0],
			[2, "7e", Rect2i(0, 8, 16, 8), 0, 0],
			[3, "80", Rect2i(0, 0, 8, 16), 8, 0],
			[4, "7b", Rect2i(8, 0, 8, 16), 0, 0],
			[5, "78", Rect2i(0, 0, 8, 8), 8, 8], [6, "7a", Rect2i(8, 0, 8, 8), 0, 8],
			[7, "81", Rect2i(0, 8, 8, 8), 8, 0], [8, "83", Rect2i(8, 8, 8, 8), 0, 0]]:
		atlas.blit_rect(p.motif(2, row[1]), row[2], start + Vector2i(row[0] * 16 + row[3], row[4]))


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
	for i in p.ids.size():
		var center: int = (i / width + 1) * stride + (i % width) + 1
		cells[center] = p.ids[i]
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
		if code:
			var src := WorldVisualRules.shore_coords(code) * 16
			p.canvas.blend_rect(borders, Rect2i(src, SIZE), pos * 16)
