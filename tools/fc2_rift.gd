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


static func write(source) -> bool:
	var lookup := PackedByteArray()
	lookup.resize(256)
	for key in TILES:
		for tile in TILES[key].hex_decode():
			lookup[tile] = key
	var blocks := PackedByteArray()
	for area: Rect2i in [TimeRiftMap.CAVE_RECT, TimeRiftMap.WORLD_RECT]:
		var cave := area == TimeRiftMap.CAVE_RECT
		for y in range(area.position.y, area.end.y):
			var row: int = y / 15 if cave else 0x44 + y / 15
			var bank := 4 if cave else int(row >= 0x50)
			for x in range(area.position.x, area.end.x):
				if not cave and _is_padding(source.rom, x / 16, row):
					blocks.append(0x04)
					continue
				var tile: int = source.map_block(bank, x / 16, row, x % 16, y % 15)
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
	var file := FileAccess.open(PARTS, FileAccess.WRITE)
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
	return file.get_error() == OK
