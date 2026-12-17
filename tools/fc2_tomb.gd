## bake_fc2_tiles.gd -- "<二代 ROM>" --tomb 提取景帝陵，再用 bake_maps.gd -- --tomb 拼接。
## 只在制图期使用。二代出口 568、双向楼梯 569..572 对应地点 84、85、86。
extends RefCounted

const PARTS := "res://tools/map_parts/cao_cao_tomb.bytes"
const COLORED := "res://assets/tilesets/colored/cao_cao_tomb.png"
const SOURCES := [Vector2i(32, 1935), Vector2i(136, 1935), Vector2i(256, 1935)]
const AREA := CaoCaoTomb.AREA
const STONE := 0xb1
const FLOOR := 0xb7
const SIZE := Vector2i(16, 16)
const INK := [0x0f, 0x20, 0x10, 0x00, 0x06, 0x03]
const Colors := preload("res://tools/tomb_colors.gd")
var _pages: PackedByteArray
var painted_atlas: Image


static func write(source) -> bool:
	var file := FileAccess.open_compressed(PARTS, FileAccess.WRITE, FileAccess.COMPRESSION_DEFLATE)
	if not file:
		return false
	var atlas: PackedByteArray = source.decode(84)
	var attributes: int = source.table(84) + 0xc00
	for i in SOURCES.size():
		for y in AREA.size.y:
			for x in AREA.size.x:
				var p: Vector2i = SOURCES[i] + Vector2i(x, y)
				var tile: int = source.map_block(84 + i, p.x / 16, p.y / 15, p.x % 16, p.y % 15)
				# 去掉邻图伸进来的东侧通路，填平原血书架、空箱与机关。
				if i == 2 and x >= 72:
					tile = 0x30 + ((x + y) & 1)
				if tile == 0:
					tile = 0x90 if i == 2 else 0x40
					if i == 2 and y == 2:
						tile = 0x81
					elif i == 0 and y == 10:
						tile = 0x85
				file.store_8(tile)
				file.store_8(STONE if source.rom[attributes + tile] >> 2 >= 6 else FLOOR)
	# 只保存本地图所用的图块行和颜色序号，运行时不依赖外部文件。
	for pixel in atlas.slice(0x3000, 0xb000):
		file.store_8(INK.find(pixel & 0x3f))
	return file.get_error() == OK


## 按原图块编号保存一张图集。三层都从同一个 16×16 源格取色，未用的编号留空。
func prepare() -> bool:
	var file := FileAccess.open_compressed(PARTS, FileAccess.READ, FileAccess.COMPRESSION_DEFLATE)
	if not file or file.get_length() != SOURCES.size() * AREA.get_area() * 2 + 0x8000:
		return false
	_pages = file.get_buffer(SOURCES.size() * AREA.get_area() * 2)
	var atlas := file.get_buffer(0x8000)
	painted_atlas = Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
	var painted := {}
	for i in range(0, _pages.size(), 2):
		var tile := int(_pages[i])
		if not painted.has(tile):
			var pos := Vector2i(tile % 16, tile / 16) * 16
			painted_atlas.blit_rect(Colors.tile(atlas, tile), Rect2i(Vector2i.ZERO, SIZE), pos)
			painted[tile] = true
	return true


func build(place: int) -> Dictionary:
	var length := AREA.get_area() * 2
	var start := (place - CaoCaoTomb.COURT) * length
	var grid := _pages.slice(start, start + length)
	var layout := preload("res://tools/tomb_layout.gd").new()
	layout.arrange(place, grid)
	# 地面和物件只从上色后的景帝陵图集取像素。
	var image := Image.create_empty(AREA.size.x * 16, AREA.size.y * 16, false, Image.FORMAT_RGBA8)
	var cells := PackedByteArray()
	for i in AREA.get_area():
		var p := Vector2i(i % AREA.size.x, i / AREA.size.x)
		var tile := int(grid[2 * i])
		var block := int(grid[2 * i + 1])
		if tile in [0x62, 0x64, 0x68]:
			block = 0xce if tile == 0x64 else 0xc1
		var pos := Vector2i(tile % 16, tile / 16) * 16
		image.blit_rect(painted_atlas, Rect2i(pos, SIZE), p * SIZE)
		if Colors.PARTS.has(block):
			var part: int = Colors.PARTS[block][int(place == CaoCaoTomb.CRYPT)]
			var origin := Vector2i(part % 16, part / 16) * SIZE
			for y in SIZE.y:
				for x in SIZE.x:
					if Colors.body(block, x, y):
						var uv := Vector2i(x, y)
						image.set_pixelv(p * SIZE + uv, painted_atlas.get_pixelv(origin + uv))
		cells.append(block)
	for box: Vector3i in CaoCaoTomb.CHESTS[place]:
		cells[box.x + box.y * AREA.size.x] = 1
	return {"cells": cells, "image": image}
