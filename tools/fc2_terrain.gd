## 离线合成二代林冠、山脉与洞口。跨地图分页先合成，地块只用于确定区域边界。
extends RefCounted

const PEAKS := WorldVisualRules.WORLD_PEAKS
const CELL := Rect2i(0, 0, 16, 16)


# 以原版 8×8 的树梢、林腹、枝叶和树脚重排。斜角外没有树时使用带完整外缘的图案。
static func pine_forest(p, group: Array, ground: int = 0x02) -> void:
	var tiles := {}
	var snow: Image = p.fallback.get_region(Rect2i(64, 80, 16, 16)) if ground == 0x54 else null
	if snow != null:
		p.tile_surface([ground], snow)
	for i in p.ids.size():
		if p.ids[i] not in group:
			continue
		var x: int = i % p.size.x
		var y: int = i / p.size.x
		var key := ""
		for q in 4:
			var sx := 1 if (q & 1) else -1
			var sy := 1 if (q & 2) else -1
			if p.at(x, y + sy) not in group:
				key += "0d"
			elif p.at(x + sx, y) in group and p.at(x + sx, y + sy) in group:
				key += "0e"
			else:
				key += "5d"
		if not tiles.has(key):
			var piece := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
			for q in 4:
				var pos := Vector2i(q & 1, q >> 1) * 8
				piece.blit_rect(p.motif(0, key.substr(q * 2, 2)), Rect2i(pos, Vector2i(8, 8)), pos)
			if snow != null:
				replace_grass(piece, snow)
			tiles[key] = piece
		p.canvas.blit_rect(tiles[key], CELL, Vector2i(x, y) * 16)
		p.owned[i] = 1
	# 沿斜坡把原版的单株松树错开半格，让两排林梢在草地一侧自然会合。
	# 只落在三侧有林的凹角，不占道路、门洞或相邻地图的空地。
	var fir := p.motif(0, "0d").get_region(Rect2i(0, 0, 8, 16)) as Image
	clear_ground(fir, 0x29)
	for i in p.ids.size():
		if p.ids[i] != ground:
			continue
		var pos := Vector2i(i % p.size.x, i / p.size.x)
		for dx in [-1, 1]:
			if p.at(pos.x + dx, pos.y) not in group:
				continue
			for dy in [-1, 1]:
				if p.at(pos.x, pos.y + dy) in group and p.at(pos.x + dx, pos.y + dy) in group:
					var anchor := pos * 16 + Vector2i(0 if dx < 0 else 8, dy * 8)
					p.canvas.blend_rect(fir, Rect2i(0, 0, 8, 16), anchor)


# 大地图的道路用原版草土交界和斜向收口。桥和城门方向保持连接。
static func tracks(p) -> void:
	var lanes := [0x03, 0x0a, 0x0b, 0x0f, 0x2c, 0x2d, 0x3c, 0x64]
	var ends := {0:"22", 1:"21", 2:"20", 3:"2a", 4:"22", 5:"59", 6:"58", 7:"29",
			8:"22", 9:"57", 10:"56", 11:"28", 12:"22", 13:"21", 14:"20", 15:"02"}
	for i in p.ids.size():
		if p.ids[i] != 0x03:
			continue
		var x: int = i % p.size.x
		var y: int = i / p.size.x
		p.stamp(x, y, 0, ends[p.mask(x, y, lanes)])


static func clear_ground(image: Image, ground: int) -> void:
	var clear := PaletteDisplay.color(ground).to_rgba32()
	for y in image.get_height():
		for x in image.get_width():
			if image.get_pixel(x, y).to_rgba32() == clear:
				image.set_pixel(x, y, Color.TRANSPARENT)


# 铺树和分离前景用同一轮廓。岸壁与树干共用深色，按颜色抠图会把岸壁也抬高。
static func tree_silhouette(source: Image) -> Image:
	const LEFT := [4, 3, 2, 2, 1, 1, 0, 1, 1, 0, 1, 2, 3, 5, 6]
	const RIGHT := [10, 11, 12, 13, 13, 12, 13, 14, 14, 13, 13, 12, 11, 10, 9]
	var crown := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	for y in LEFT.size():
		var row := Rect2i(LEFT[y], y, RIGHT[y] - LEFT[y] + 1, 1)
		crown.blit_rect(source, row, row.position)
	return crown


# 单株的第 13 行以下混有土点和向右延伸的旧影子，只保留树干。
static func tree_crown(source: Image, ground: int) -> Image:
	var crown := tree_silhouette(source)
	clear_ground(crown, ground)
	var bark := PaletteDisplay.color(0x0f)
	crown.fill_rect(Rect2i(5, 13, 6, 1), bark)
	crown.fill_rect(Rect2i(6, 14, 4, 1), bark)
	return crown


static func grove(p, group: Array, source: Image, ground: int, landscaped: Dictionary = {}) -> void:
	var crown := tree_crown(source, ground)
	for i in p.ids.size():
		if p.ids[i] not in group:
			continue
		var cell := Vector2i(i % p.size.x, i / p.size.x)
		if not landscaped.has(cell):
			p.canvas.blend_rect(crown, CELL, cell * 16)
			p.owned[i] = 1


## 五株原件与四株单树的差异恰好在中央四个 8×8 象限。外缘继续沿用抠好底的单株。
static func grouped_trees(p) -> void:
	for i in WorldVisualRules.grove_origins(p.ids, p.size.x):
		var bank := 0x28 if p.ids[i] == 0x37 else (0x0f if p.place == PlaceMap.LOU_SANG_PLACE else 2)
		var cluster: Image = p.motif(bank, "4445/474b" if bank == 2 else "3c3d/4042")
		var pos := Vector2i(i % p.size.x, i / p.size.x) * 16 + Vector2i(8, 8)
		p.canvas.blit_rect(cluster, Rect2i(8, 8, 16, 16), pos)


# 灰山先按山脊轮廓独立收坡。褐色丘陵是可行走的草地，不能延续灰山的岩壁。
static func mountains(p, group: Array = PEAKS) -> void:
	var atlas := ridge_atlas(p)
	for i in p.ids.size():
		var id: int = p.ids[i]
		if id not in group:
			continue
		var cell := Vector2i(i % p.size.x, i / p.size.x)
		var mask: int = p.mask(cell.x, cell.y, group)
		var offset := WorldVisualRules.ridge_coords(0x07 if id == 0xc6 else id, mask) * 16
		p.canvas.blit_rect(atlas, Rect2i(offset, CELL.size), cell * 16)
		p.owned[i] = 1


# 整张底图和开洞、地震后的 TileMapLayer 都在这套邻接图里取样。位序为左、右、上、下。
static func ridge_atlas(p) -> Image:
	# 双向连山直接用二代的完整坡面。单行、单列和独峰才从两侧山脚拼出窄轮廓。
	const SLOPES := {5: "0c", 6: "0a", 7: "0b", 9: "06", 10: "04",
			11: "05", 13: "09", 14: "07", 15: "03"}
	var snow: Image = p.fallback.get_region(Rect2i(64, 80, 16, 16))
	var atlas := Image.create_empty(256, 64, false, Image.FORMAT_RGBA8)
	# 原图的草底露出同向坡面。先复制再处理，避免改动城内密道复用的原图。
	var arches := [p.motif(0, "16").duplicate(), p.motif(0, "1d").duplicate(), p.motif(0, "1b").duplicate()]
	for side in [1, 2]:
		clear_ground(arches[side], 0x29)
	if p.category == 0:
		for arch in arches:
			clear_arch_shadow(arch)
	for m in 16:
		var ridge: Image = p.motif(0, SLOPES[m]).duplicate() if SLOPES.has(m) else narrow_ridge(p, m)
		var sides := m & 3
		var arch: Image = arches[sides] if sides in [1, 2] else arches[0]
		for snowy in 2:
			if snowy:
				replace_grass(ridge, snow)
			var dest := Vector2i(m, snowy) * 16
			atlas.blit_rect(ridge, CELL, dest)
			dest.y += 32
			atlas.blit_rect(ridge, CELL, dest)
			atlas.blend_rect(arch, CELL, dest)
	return atlas


# 只抠掉拱顶外侧和门槛下的黑色底影。内壁也用黑色，不能整格按颜色抠图。
static func clear_arch_shadow(arch: Image) -> void:
	for y in 6:
		for edge in [0, 15]:
			var x: int = edge
			while x >= 0 and x < 16 and arch.get_pixel(x, y) == Color.BLACK:
				arch.set_pixel(x, y, Color.TRANSPARENT)
				x += 1 if edge == 0 else -1
	for x in 16:
		if arch.get_pixel(x, 15) == Color.BLACK:
			arch.set_pixel(x, 15, Color.TRANSPARENT)


static func narrow_ridge(p, links: int) -> Image:
	var ridge := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	for q in 4:
		var u := q & 1
		var v := q >> 1
		var target := Vector2i(u, v) * 8
		# 单行山只能取相邻峰的内半边，单列接上下山体时改用外侧坡脚。
		var src := target + Vector2i(8, v * 16)
		var pattern := "0406/0a0c"
		if links & (1 << u):
			pattern = "0505/0b0b"
		elif links & (4 << v):
			pattern = "0709"
			src = Vector2i(u * 24, v * 8)
		ridge.blit_rect(p.motif(0, pattern), Rect2i(src, Vector2i(8, 8)), target)
	return ridge


# 取二代大地图的草地、独峰和成组丘陵原排列。窄带和孤峰保留原位置，
# 宽处按 2×2 地形组留出草地，不再像密林一样补画半格山头。
static func hills(p) -> void:
	const SCATTER := ["0126/2626", "2601/2601", "2601/2626", "0126/0126", "0126/0101"]
	for y in range(0, p.size.y, 2):
		for x in range(0, p.size.x, 2):
			if p.at(x, y) == 0x08 and p.at(x + 1, y) == 0x08 \
					and p.at(x, y + 1) == 0x08 and p.at(x + 1, y + 1) == 0x08:
				var layout := ((x * 17) ^ (y * 29) ^ (x * y)) % SCATTER.size()
				p.stamp(x, y, 0, SCATTER[layout])
				continue
			for q in 4:
				var col := x + (q & 1)
				var row := y + (q >> 1)
				if p.at(col, row) in [0x08, 0x40]:
					p.stamp(col, row, 0, "26")


static func replace_grass(art: Image, snow: Image) -> void:
	var grass := PaletteDisplay.color(0x29).to_rgba32()
	for y in 16:
		for x in 16:
			if art.get_pixel(x, y).to_rgba32() == grass:
				art.set_pixel(x, y, snow.get_pixel(x, y))
