extends RefCounted
## 二代的入口记录、通行表和图块同源。只读地形和门，不导入人物、事件或原作奖励。
const PARTS := "res://tools/map_parts/rift_sites.bytes"
const SHEET := "res://tools/map_parts/rift_sites.png"
const COLS := 32
const Town := preload("res://tools/town_art.gd")
const Palette := preload("res://tools/map_colors.gd")
const Terrain := preload("res://tools/fc2_terrain.gd")
const Banks := preload("res://tools/fc2_banks.gd")
# 低四位标记与邻树交错的 8×8 象限。单株树、墙下树和连片树共用同一套树干与树梢。
const CITY_TREES := {0x43: 0, 0x44: 8, 0x45: 4, 0x47: 2, 0x4b: 1, 0x4d: 5, 0x4e: 14, 0x5f: 0}
const PASS_TREES := {0x07: 0, 0x27: 15, 0x34: 12, 0x39: 10, 0x3c: 8, 0x3d: 4, 0x40: 2, 0x41: 3,
	0x42: 1, 0x4a: 13, 0x4b: 14, 0x4c: 7, 0x8e: 0, 0x93: 0, 0x94: 0, 0x95: 8, 0x96: 4}
const PASS_SOIL := {0x0f: "764632", 0x07: "985d3e", 0x17: "bd8151", 0x27: "dfa96d"}
const CELL := Rect2i(0, 0, 16, 16)
var painter := Palette.new()
# 地点、挑战关数、入口记录、屋门数、完整外墙范围。关隘记录的 $20 标志带两个附加字节。
const LOCATIONS := [
	[54, 2, 0x6d15e, 11, Rect2i(463, 150, 33, 30)],
	[55, 2, 0x6d1ca, 13, Rect2i(274, 135, 29, 45)],
	[56, 3, 0x6d5cb, 9, Rect2i(16, 1395, 32, 30)],
	[57, 3, 0x6d759, 3, Rect2i(418, 1544, 28, 16)],
	[58, 3, 0x6d77f, 4, Rect2i(288, 494, 16, 31)],
	[59, 4, 0x6c97a, 3, Rect2i(96, 569, 36, 16)],
	[60, 4, 0x6c99e, 3, Rect2i(176, 555, 16, 24)],
]
const PAD := Vector2i(24, 12)
var source
var pages := {}
var blocks := {}
var rooms := {}
var atlases := {}
var pieces := {}
var sheet: Image
var packed := PackedByteArray()


## 三字节一格。材质供 HD-2D 使用，另两字节索引去重后的二代原图，室内和城镇共用。
func prepare() -> bool:
	packed = FileAccess.get_file_as_bytes(PARTS)
	sheet = Image.new()
	return not packed.is_empty() and sheet.load_png_from_buffer(FileAccess.get_file_as_bytes(SHEET)) == OK


func build(id: int) -> Dictionary:
	var page: Dictionary = TimeRiftMap.sites()[str(id)]
	var pad := Vector2i(page.padX, page.padY)
	var size := Vector2i(page.rows[0].length(), page.rows.size()) + pad * 2
	var area := Rect2i(Vector2i(page.x, page.y) - pad, size)
	var ptr := int(page.offset)
	if ptr < 0 or ptr + area.get_area() * 3 > packed.size():
		return {}
	var image := Image.create_empty(size.x * 16, size.y * 16, false, Image.FORMAT_RGBA8)
	var ids := PackedByteArray()
	for i in area.get_area():
		ids.append(packed[ptr])
		var slot := packed.decode_u16(ptr + 1)
		var src := Vector2i(slot % COLS, slot / COLS) * 16
		if src.y >= sheet.get_height():
			return {}
		image.blit_rect(sheet, Rect2i(src, Vector2i(16, 16)), Vector2i(i % size.x, i / size.x) * 16)
		ptr += 3
	if id < TimeRiftMap.FIRST_PASS:
		# 二代城内与主线使用同一组民居和宫殿。用整座楼的轮廓区分下檐、山墙和立柱。
		var parts := Town.layout(ids, size.x)
		var painted := image.duplicate() as Image
		painter.paint(painted, id, 5, ids)
		for i in parts.size():
			if parts[i] != Town.Piece.NONE:
				var pos := Vector2i(i % size.x, i / size.x) * 16
				image.blit_rect(painted, Rect2i(pos, Vector2i(16, 16)), pos)
	return {"image": image, "cells": ids, "area": area}


func _point(at: int) -> Vector2i:
	var rom: PackedByteArray = source.rom
	return Vector2i(rom[at + 3] * 16 + rom[at + 2], rom[at + 1] * 15 + (rom[at] & 15))


func _id(site: int, p: Vector2i) -> int:
	return source.map_block(site, p.x / 16, p.y / 15, p.x % 16, p.y % 15)


# 只沿原版的可通行地面搜索，不穿过门和回程格继续扩张。
func _walk(site: int, start: Vector2i) -> Dictionary:
	var queue: Array[Vector2i] = [start]
	var cells := {start: "."}
	var i := 0
	var table: int = source.table(site) + 0xc00
	while i < queue.size():
		var p := queue[i]
		i += 1
		if i > 3000:
			return {}
		for d: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
			var q := p + d
			if cells.has(q):
				continue
			var kind: int = source.rom[table + _id(site, q)] >> 2
			if kind >= 10:
				continue
			if kind < 8:
				queue.append(q)
				cells[q] = "."
			else:
				cells[q] = "+" if kind == 8 else "-"
	return cells


func _room_bounds(cells: Dictionary) -> Rect2i:
	var bounds := Rect2i(cells.keys()[0], Vector2i.ONE)
	for p: Vector2i in cells:
		bounds = bounds.merge(Rect2i(p, Vector2i.ONE))
	# 屋顶与柜台后方也要保留。部分店铺的柜台后另有五行隔间。
	bounds = bounds.grow_individual(1, 2, 1, 0)
	if bounds.position.y == 620:
		bounds = bounds.grow_side(SIDE_TOP, 5)
	return bounds


func write(reader) -> bool:
	source = reader
	sheet = Image.create_empty(COLS * 16, COLS * 16, false, Image.FORMAT_RGBA8)
	for def in LOCATIONS:
		var place: int = def[0]
		var at: int = def[2]
		var gate := _point(at) - Vector2i(0, 0x44 * 15)
		var start := _point(at + 4)
		var site: int = source.rom[at + 8]
		var cells := _walk(site, start)
		var bounds: Rect2i = def[4]
		var origin := Vector2i(48, 32)
		var doors := {}
		var door_at := at + 9 + (2 if source.rom[at] & 0x20 else 0)
		for i in def[3]:
			var pos := _point(door_at)
			var landing := _point(door_at + 4)
			var interior: int = source.rom[door_at + 8]
			door_at += 9
			if cells.get(pos) != "+":
				push_error("门与通行表不一致 %d %s" % [place, pos])
				return false
			if not rooms.has(landing):
				var index := rooms.size()
				var room := TimeRiftMap.ROOMS + index
				var room_cells := _walk(interior, landing)
				var page := Vector2i(index % TimeRiftMap.PAGE_COLUMNS, index / TimeRiftMap.PAGE_COLUMNS)
				var anchor := page * TimeRiftMap.PAGE_STRIDE + Vector2i(40, 40)
				if room_cells.is_empty() or not _build(room, interior, landing, room_cells, _room_bounds(room_cells), anchor):
					return false
				rooms[landing] = room
			var door := pos - bounds.position + origin
			doors["%d,%d" % [door.x, door.y]] = rooms[landing]
		if doors.size() != cells.values().count("+") or not _build(place, site, start, cells, bounds, origin):
			push_error("出入口不完整 %d" % place)
			return false
		pages[str(place)].merge({"stage": def[1], "gateX": gate.x, "gateY": gate.y,
				"gateWidth": 2 if place >= TimeRiftMap.FIRST_PASS else 1, "doors": doors})
	var file := FileAccess.open(PARTS, FileAccess.WRITE)
	if file == null:
		return false
	for id in range(54, TimeRiftMap.ROOMS + rooms.size()):
		pages[str(id)].offset = file.get_position()
		file.store_buffer(blocks[id])
	file.close()
	sheet.crop(COLS * 16, ceili(float(pieces.size()) / COLS) * 16)
	if sheet.save_png(SHEET) != OK:
		return false
	file = FileAccess.open(TimeRiftMap.SITES, FileAccess.WRITE)
	if file == null:
		return false
	file.store_line(JSON.stringify(pages, "\t"))
	print("Rift maps: ", LOCATIONS.size(), " locations / ", rooms.size(), " interiors")
	return file.get_error() == OK


func _build(id: int, site: int, start: Vector2i, cells: Dictionary, bounds: Rect2i, origin: Vector2i) -> bool:
	var indoor := id >= TimeRiftMap.ROOMS
	var town := id < TimeRiftMap.FIRST_PASS
	var place := TimeRiftMap.ROOMS if indoor else id
	var offset := origin - bounds.position
	for p: Vector2i in cells:
		if not bounds.has_point(p):
			push_error("地图边界遗漏 %s %s" % [id, p])
			return false
	var pad := Vector2i.ZERO if indoor else PAD
	var size := bounds.size + pad * 2
	var ids := PackedByteArray()
	ids.resize(size.x * size.y * 3)
	var rows := PackedStringArray()
	if not atlases.has(site):
		atlases[site] = _atlas(site, indoor, town)
	var atlas: Image = atlases[site]
	var table: int = source.table(site) + 0xc00
	var variants := {}
	for y in size.y:
		var row := ""
		for x in size.x:
			var p := bounds.position + Vector2i(x, y) - pad
			var tile := 0x65 if town else 0x30 + ((p.x + p.y) & 1)
			if bounds.has_point(p):
				tile = _id(site, p)
			if not variants.has(tile):
				var piece: Image = atlas.get_region(source.rect(tile))
				var pixels := piece.get_data()
				if not pieces.has(pixels):
					var n := pieces.size()
					if n >= COLS * COLS:
						return false
					pieces[pixels] = n
					sheet.blit_rect(piece, Rect2i(0, 0, 16, 16), Vector2i(n % COLS, n / COLS) * 16)
				var wet: bool = not indoor and (source.rom[table + tile] >> 2) == 10
				var material_id := 0x40 if wet else _visual_block(indoor, town, tile)
				variants[tile] = Vector2i(material_id, pieces[pixels])
			var kind: String = cells.get(p, "#")
			if x >= pad.x and x < size.x - pad.x:
				row += "+" if kind == "-" else kind
			var slot := (y * size.x + x) * 3
			ids[slot] = variants[tile].x
			ids.encode_u16(slot + 1, variants[tile].y)
		if y >= pad.y and y < size.y - pad.y:
			rows.append(row)
	var name := "%s/%03d_rift_%02d.png" % ["1_rooms" if indoor else "5_towns", place, id]
	var spawn := start + offset
	pages[str(id)] = {"place": place, "image": name, "x": origin.x, "y": origin.y, "padX": pad.x, "padY": pad.y,
			"spawnX": spawn.x, "spawnY": spawn.y, "rows": rows}
	blocks[id] = ids
	return true


# 只借用本作的材质分类，碰撞由上面的二代通行表决定。
func _visual_block(indoor: bool, town: bool, tile: int) -> int:
	if indoor:
		if tile == 8:
			return 0
		# 07 在民居中是杂物，在兵器铺中是交叉兵器。只有 02～06 是连续砖墙。
		if tile in [2, 3, 4, 5, 6]:
			return 0x16
		return 0x03
	if town:
		if tile == 0x09:
			return 0x31
		if CITY_TREES.has(tile):
			return 0x2f
		if tile in [0x06, 0x07]:
			return 0x39
		if tile in [0x02, 0x03, 0x0b, 0x0f]:
			return 0x38
		if tile >= 0x10 and tile <= 0x15:
			return [0x24, 0x25, 0x26, 0x4f, 0x21, 0x22][tile - 0x10]
		if tile in [0x18, 0x19, 0x1a, 0x1d, 0x6f, 0x95]:
			return {0x18: 0x27, 0x19: 0x2c, 0x1a: 0x36, 0x1d: 0x2e, 0x6f: 0x2c, 0x95: 0x2c}[tile]
		return 0x3a
	if tile >= 0x50 and tile <= 0x52:
		return [0x24, 0x25, 0x26][tile - 0x50]
	if tile >= 0x90 and tile <= 0x92:
		return [0x4f, 0x21, 0x22][tile - 0x90]
	if tile in [0x58, 0x98, 0x9e]:
		return 0x27
	if tile in [0x59, 0x9f]:
		return 0x2c
	if tile in [0x4f, 0x99]:
		return 0x36
	if tile in [0x5a, 0x9a]:
		return 0x2e
	if tile == 0x82:
		return 0x39
	if tile in [0x83, 0x84]:
		return 0x38
	if tile == 0xd0:
		return TimeRiftMap.LAMP_TOP
	if tile == 0xd8:
		return TimeRiftMap.LAMP_BASE
	if PASS_TREES.has(tile):
		return 0x2f
	return 0x3a


# 保留四格子图案和原有明暗分区，按城墙、屋瓦、林木、水面和室内地面分别换色。
func _atlas(site: int, indoor: bool, town: bool) -> Image:
	var data: PackedByteArray = source.decode(site)
	var palette := {0x0f: "18131c", 0x20: "fff0cd", 0x10: "bdb5ab", 0x00: "766b68",
			0x1c: "33558c", 0x2c: "68a8d5", 0x27: "e9ac6c", 0x17: "9c512e",
			0x07: "643026", 0x29: "a8c868", 0x19: "54753e", 0x37: "ffdf9b",
			0x25: "d95641", 0x15: "8d2335", 0x35: "ff9077", 0x16: "ad2927",
			0x3b: "91c6bb", 0x2b: "518885", 0x1b: "2b5360", 0x3c: "f0d9be",
			0x22: "759eb0", 0x1a: "51716c", 0x23: "8b86b1", 0x13: "504773"}
	if town:
		var indexed := Image.create_from_data(256, 256, false, Image.FORMAT_L8, data)
		Town.trim_shadows(indexed, Vector2i.ZERO)
		data = indexed.get_data()
	var original: Image = source.as_image(data, 256)
	var image := original.duplicate() as Image
	for id in 256:
		if town and (id in [0x09, 0x4c, 0x6f, 0x95] or (id >= 0x10 and id <= 0x15) or \
				id in [0x18, 0x19, 0x1a, 0x1d, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x28, 0x29,
					0x2a, 0x2b, 0x30, 0x32, 0x33, 0x38, 0x39, 0x3a, 0x3b]):
			continue
		var colors := palette
		if not indoor:
			colors = palette.duplicate()
			if town and (id < 0x10 or id in [0x2d, 0x2e, 0x2f, 0x34, 0x5f]) or \
					not town and id in [0x82, 0x83, 0x84, 0x88, 0xa2, 0xa3, 0xa4]:
				colors.merge({0x20: "e1e5e0", 0x1c: "48566e", 0x2c: "8e9caf"}, true)
			elif not town and id in [0x50, 0x51, 0x52]:
				colors.merge({0x20: "c4f4e4", 0x27: "4698b0", 0x17: "295279"}, true)
			elif not town and id in [0x90, 0x91, 0x92]:
				colors.merge({0x27: "ffd28b", 0x07: "741a25", 0x17: "cd4124"}, true)
			elif town and id in [0x35, 0x37, 0x31]:
				colors.merge({0x20: "e6d6c0", 0x10: "b9aca6", 0x00: "807477"}, true)
			if town and id in [0x65, 0x26]:
				colors[0x0f] = "7f9951" if id == 0x65 else "ba8049"
			if not town and id in [0x18, 0x19, 0x30, 0x31, 0x32, 0x33, 0x3a, 0x3b, 0x66, 0x67, 0x6f, 0x79, 0x7a, 0x7b, 0x7c,
					0x7d, 0x7e, 0x7f, 0x8b, 0x8c, 0x8d, 0xb0, 0xb1, 0xb2, 0xb8, 0xb9]:
				colors.merge(PASS_SOIL, true)
		elif id == 8:
			colors = {0x0f: "000000"}
		var at: Vector2i = source.rect(id).position
		for y in range(at.y, at.y + 16):
			for x in range(at.x, at.x + 16):
				var color: int = data[y * 256 + x] & 63
				# 关隘的青瓦与楼桑村同源。斜面外的山墙和院土不能跟着瓦片变蓝。
				var u := x - at.x
				var v := y - at.y
				if not town and not indoor and id in [0x50, 0x51, 0x52] and color == 0x17 and \
						((id == 0x50 and u < Palette.HUT_TILE_LEFT[v]) or (id == 0x52 and u > Palette.HUT_TILE_RIGHT[v]) or v == 0):
					var gable: bool = id == 0x52 and u <= Palette.HUT_GABLE_RIGHT[v] and v > 0
					image.set_pixel(x, y, Color.html("87322a" if gable else PASS_SOIL[0x17]))
				elif colors.has(color):
					image.set_pixel(x, y, Color.html(colors[color]))
	if not indoor:
		_plant_trees(image, original, town)
		if not town:
			_clean_pass(image)
	return image


func _plant_trees(image: Image, original: Image, town: bool) -> void:
	var trees := CITY_TREES if town else PASS_TREES
	var single := 0x43 if town else 0x07
	var crown := Terrain.tree_crown(original.get_region(source.rect(single)), 0x27 if town else 0x17)
	var dirt: Rect2i = source.rect(0x26 if town else 0x18)
	for tile: int in trees:
		var leaves := crown.duplicate() as Image
		var at: Vector2i = source.rect(tile).position
		for q in 4:
			if trees[tile] & (1 << q):
				var pos := Vector2i(q & 1, q >> 1) * 8
				leaves.blit_rect(original, Rect2i(at + pos, Vector2i(8, 8)), pos)
		painter.paint(leaves, -1, 5, PackedByteArray([0x2f]))
		image.blit_rect(image, dirt, at)
		image.blend_rect(leaves, CELL, at)


func _clean_pass(image: Image) -> void:
	# 这些图块只有落在地上的旧影。用同图页的土路和砖路接齐，保留原始通行表。
	for tile in [0x57, 0x5e, 0x5f, 0x85, 0x86, 0x87, 0x88, 0xa2, 0xa3, 0xa4, 0xd1, 0xd2, 0xd9]:
		image.blit_rect(image, source.rect(0x18 + (tile & 1)), source.rect(tile).position)
	for tile in [0x8c, 0x8d]:
		image.blit_rect(image, source.rect(0x8b), source.rect(tile).position)
	for tile in [0xd0, 0xd8]:
		var rect: Rect2i = source.rect(tile)
		var lamp := image.get_region(rect)
		image.blit_rect(image, source.rect(0x18), rect.position)
		for y in 16:
			var row := Town.lamp_row(tile == 0xd0, y)
			image.blit_rect(lamp, row, rect.position + row.position)
	# 与楼桑村共用的土岸保留石缝，仅剥掉边缘的填底，下面显示动态水面。
	for sides: int in WorldVisualRules.VILLAGE_BANKS:
		var tile := String(WorldVisualRules.VILLAGE_BANKS[sides]).hex_to_int()
		Banks.trim_ledge(image, source.rect(tile).position, sides, Color.html(PASS_SOIL[0x0f]))
