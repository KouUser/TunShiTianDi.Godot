extends RefCounted
## 制作时把二代组合块译成工程地形，交由同一套山脊、岸线、岩壁和地表着色器处理。
## Godot --headless -s res://tools/bake_fc2_tiles.gd -- "<二代 ROM>" --rift
const PARTS := "res://tools/map_parts/time_rift.bytes"
const TROOPS := "res://assets/resources/Rom/time_rift.json"
# 二代的五人战役记录，洛阳先触发司马师的援军，再打司马懿。
const ARMIES := [2, 83, 109, 124, 123]
const TILES := {
	0x02: "01", 0x03: "0220212228292a56575859", 0x04: "5051",
	0x06: "0e0f131415171c1e1f23242527", 0x07: "161b1d3253546c", TimeRiftMap.RUBBLE: "52",
	0x08: "263d", 0x09: "030405060708090a0b0c0d",
	0x0a: "4168", 0x0b: "40", 0x0c: "10", 0x0d: "11", 0x11: "12",
	0x0e: "18", 0x0f: "19", 0x10: "1a",
	0x2c: "30", 0x2d: "31", 0x12: "33", 0x14: "34",
	0x19: "35", 0x1a: "36", 0x1b: "37",
	0x3f: "38", 0x3b: "39", 0x3c: "3a6d", 0x3d: "3b", 0x3e: "3c",
	0x24: "48", 0x25: "49", 0x26: "4a", 0x27: "4b", 0x28: "44",
	0x29: "45", 0x2a: "42", 0x2b: "43", 0x15: "46", 0x17: "47",
	0x59: "5b626364656667696a6b6e", 0x39: "2b2c2d2e2f3e3f5a5c5d5e5f"
}


# 两图块组都把未使用的外围屏指向本组第一个有内容的屏。只保留它们在陆地上的原位。
static func _is_padding(rom: PackedByteArray, rx: int, ry: int) -> bool:
	var addr := 0x65000 + ry * 64 + rx * 2
	match rom.decode_u16(addr):
		0x242f: return rx != 13 or ry != 0x45
		0x2600: return rx != 5 or ry != 0x5a
		_: return false


# FC2 $D76C 取属性字节右移两位，$F67C 步行允许小于 $0A 的地形。
# 08/09 是换场格。关口左半扇和右半扇共用入口提示，洞内 08 号图块是空白。
static func _route_tile(source, bank: int, tile: int, point: Vector2i) -> String:
	if bank == 4:
		if tile == 8:
			return TimeRiftMap.BLOCKED
		if point in [TimeRiftMap.ENTRANCE, TimeRiftMap.ENTRANCE + Vector2i.LEFT, TimeRiftMap.EXIT]:
			return TimeRiftMap.TRANSFER
	var kind: int = source.rom[source.table(bank) + 0xc00 + tile] >> 2
	if kind in [8, 9] or (bank != 4 and tile == 0x35):
		return TimeRiftMap.TRANSFER
	return TimeRiftMap.FLOOR if kind < 0x0a else TimeRiftMap.BLOCKED


# 从出生点走到山、水、城门或关隘为止。入口只记位置，不穿过它继续搜索。
static func _connected_area(stage: int, cells: PackedByteArray, area: Rect2i) -> Dictionary:
	var start: Vector2i = TimeRiftMap.START[stage]
	var queue: Array[Vector2i] = [start]
	var seen := {start: TimeRiftMap.FLOOR}
	var bounds := Rect2i(start, Vector2i.ONE)
	var cursor := 0
	while cursor < queue.size():
		var current := queue[cursor]
		cursor += 1
		for dir: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
			var pos := current + dir
			if not area.has_point(pos) or seen.has(pos):
				continue
			var offset := pos - area.position
			var kind := String.chr(cells[offset.y * area.size.x + offset.x])
			if kind == TimeRiftMap.BLOCKED:
				continue
			seen[pos] = kind
			bounds = bounds.merge(Rect2i(pos, Vector2i.ONE))
			if kind == TimeRiftMap.FLOOR:
				queue.append(pos)
	if seen.get(TimeRiftMap.GATES[stage]) != TimeRiftMap.TRANSFER:
		printerr("无法从起点抵达第 %d 关出口" % stage)
		return {}
	var rows := PackedStringArray()
	for y in range(bounds.position.y, bounds.end.y):
		var row := ""
		for x in range(bounds.position.x, bounds.end.x):
			row += seen.get(Vector2i(x, y), TimeRiftMap.BLOCKED)
		rows.append(row)
	return {"x": bounds.position.x, "y": bounds.position.y, "rows": rows}


static func write(source) -> bool:
	var lookup := PackedByteArray()
	lookup.resize(256)
	for key in TILES:
		for tile in TILES[key].hex_decode():
			lookup[tile] = key
	var blocks := PackedByteArray()
	var routes := {}
	for area: Rect2i in [TimeRiftMap.CAVE_RECT, TimeRiftMap.WORLD_RECT]:
		var cave := area == TimeRiftMap.CAVE_RECT
		var cells := PackedByteArray()
		for y in range(area.position.y, area.end.y):
			var row: int = y / 15 if cave else 0x44 + y / 15
			var bank := 4 if cave else int(row >= 0x50)
			for x in range(area.position.x, area.end.x):
				if not cave and _is_padding(source.rom, x / 16, row):
					blocks.append(0x04)
					cells.append(TimeRiftMap.BLOCKED.unicode_at(0))
					continue
				var tile: int = source.map_block(bank, x / 16, row, x % 16, y % 15)
				cells.append(_route_tile(source, bank, tile, Vector2i(x, y)).unicode_at(0))
				if cave:
					# 原图南口和东北横向通道都是普通地面，传送只按洞口坐标触发。
					if tile == 0:
						blocks.append(1)
					elif tile == 8:
						blocks.append(0)
					else:
						blocks.append(0xb7 if tile >= 0x18 and tile <= 0x1f else 0xb1)
				elif lookup[tile] > 0:
					blocks.append(lookup[tile])
				else:
					printerr("Unmapped tile %02x at %d,%d" % [tile, x, y])
					return false
		for stage: int in ([1] if cave else [2, 3, 4]):
			var route := _connected_area(stage, cells, area)
			if route.is_empty():
				return false
			routes[str(stage)] = route
	var file := FileAccess.open(TimeRiftMap.ROUTES, FileAccess.WRITE)
	if file == null:
		return false
	file.store_line(JSON.stringify(routes, "\t"))
	if file.get_error() != OK:
		return false
	file.close()
	file = FileAccess.open(PARTS, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(blocks)
	file.close()
	var armies := []
	var rom: PackedByteArray = source.rom
	for battle in ARMIES:
		var units := []
		for i in 5:
			var id := int(rom[0x6ad80 + 5 * battle + i])
			var at := 0x64000 + rom[0x6de00 + id] + rom[0x6df00 + id] * 256
			units.append({"id": id, "intelligence": rom[at + 2], "strength": rom[at + 3], "agility": rom[at + 4]})
		armies.append(units)
	file = FileAccess.open(TROOPS, FileAccess.WRITE)
	if file == null:
		return false
	file.store_line(JSON.stringify(armies, "\t"))
	print("Time rift: ", blocks.size(), " cells / ", armies.size(), " armies")
	return file.get_error() == OK and preload("res://tools/fc2_rift_sites.gd").new().write(source)
