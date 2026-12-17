extends RefCounted
## 景帝陵 0x54..0x56 共用一套图案。保持 16×16 像素，按部件和原色选择明、中、暗三阶。
const Paint := preload("res://tools/map_colors.gd")
const Hall := Paint.Hall
const Room := Paint.Room
const Tomb := preload("res://game/story/cao_cao_tomb.gd")
# 数组依次为红砖区、青砖区的原件。同款物件只差原版色号和背景，轮廓共用。
const PARTS := {
	Tomb.STATUE_TOP: [0x74, 0x74], Tomb.STATUE_BASE: [0x7c, 0x7c],
	Tomb.PILLAR_TOP: [0x75, 0xa2], Tomb.PILLAR_BASE: [0x7d, 0xaa],
	Tomb.LAMP_STAND: [0x78, 0x79], Tomb.RED_LAMP: [0x78, 0x78], Tomb.BLUE_LAMP: [0x79, 0x79],
}
const VOID := [0x211d2e, 0x18172a, 0x101223]
const TILE := [0x93584a, 0x895046, 0x703e39]
const SLATE := [0x49727e, 0x3e6777, 0x315668]
const BRICK := [Room.MORTAR, [0x9fa3b7, 0x8890a8, 0x727c97],
	[0x78829e, 0x657391, 0x525f7e], [0x515f7b, 0x45526c, 0x34435e]]
const STONE := [[0x443842, 0x302636, 0x201927], Hall.BASE[Hall.WHITE], Hall.BASE[Hall.LIGHT], Hall.BASE[Hall.DARK]]
const BRONZE := [VOID, Hall.GOLD[Hall.WHITE], Hall.GOLD[Hall.LIGHT], Hall.GOLD[Hall.DARK]]
const JADE := [VOID, Hall.JADE[Hall.WHITE], Hall.JADE[Hall.LIGHT], Hall.JADE[Hall.DARK]]
const RED := [0x6c3836, 0x593038, 0x4c2934]
const BLUE := [0x2d5064, 0x263e56, 0x1f3047]
const VERMILION := [0xa43727, 0x872625, 0x59182a]
const BRASS := [0xffe787, 0xe7a04b, 0x965426]
const AMBER := [0xffcf53, 0xff811b, 0xd63b13]
const CYAN := [0xbaffff, 0x49e9ff, 0x1796b0]


## 按原画的黑线和像素边界取前景，避免地砖与俑身、柱身共色时误删边缘。
static func body(part: int, x: int, y: int) -> bool:
	if part == Tomb.STATUE_TOP:
		const LEFT := [5,4,3,3,3,3,3,1,0,0,0,0,0,0,0,0]
		const RIGHT := [10,11,12,11,12,12,11,13,15,15,15,15,15,15,15,15]
		return x >= LEFT[y] and x <= RIGHT[y]
	if part == Tomb.STATUE_BASE:
		if y < 8 or y >= 14:
			return true
		return x >= 1 and x <= (13 if y in [11, 12] else 14)
	if part in [Tomb.PILLAR_TOP, Tomb.PILLAR_BASE]:
		# 第 13 列只在柱头、柱脚属于柱子，柱身旁的红黑交替是原来的砖缝。
		var cap := part == Tomb.PILLAR_TOP and y < 8
		var foot := part == Tomb.PILLAR_BASE and y >= 12
		return absi(x - 7) <= (6 if cap or foot else 5)
	if part not in [Tomb.RED_LAMP, Tomb.BLUE_LAMP, Tomb.LAMP_STAND]:
		return false
	if y < 9:
		return absi(x - 7) <= (4 if y == 0 else (5 if y in [1, 7, 8] else 6))
	if y < 12:
		return absi(x - 7) <= (4 if y == 9 else 2)
	return y < 15 and absi(x - 7) <= (3 if y == 14 else 4)


static func _clay(ink: int) -> Array:
	return RED if ink == 0 else TILE


static func _slate(ink: int) -> Array:
	return BLUE if ink == 0 else SLATE


static func _ramp(id: int, ink: int, x: int, y: int) -> Array:
	# 墙和甬道共用黑色，必须让红砖、青砖各自的地缝延续到物件下方。
	if id in [0x30, 0x31, 0x38, 0x39, 0x3a, 0x98]:
		return BRICK[ink]
	if id in [0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x53, 0x76] or (id == 0x9d and y >= 8):
		return _clay(ink)
	if id >= 0x90 and id <= 0x97:
		return _slate(ink)
	# 侍俑的头肩与脚边可见原来的菱砖，俑身的同一色号则是暗红甲片。
	if id in [0x74, 0x7c]:
		if not body(Tomb.STATUE_TOP if id == 0x74 else Tomb.STATUE_BASE, x, y):
			return _clay(ink)
		return VERMILION if ink == 4 else BRONZE[ink]
	if id in [0x75, 0x7d, 0xa2, 0xaa]:
		if not body(Tomb.PILLAR_TOP if id in [0x75, 0xa2] else Tomb.PILLAR_BASE, x, y):
			return _slate(ink) if id >= 0xa2 else _clay(ink)
		return VERMILION if ink >= 4 else BRONZE[ink]
	if id in [0x62, 0x63, 0x64, 0x65, 0x68, 0x69, 0x6a, 0x6b]:
		if ink >= 4:
			return TILE if ink == 4 else SLATE
		return BRONZE[ink] if x < 3 or x > 12 or y < 3 else STONE[ink]
	if id in [0x78, 0x79]:
		if not body(Tomb.LAMP_STAND, x, y):
			return _clay(ink) if id == 0x78 else _slate(ink)
		if ink == 0:
			return VOID
		if ink >= 4:
			if y in [3, 4, 5]:
				return AMBER if id == 0x78 else CYAN
			return JADE[3]
		return BRONZE[ink] if y < 4 or y >= 8 else JADE[ink]
	if id in [0x80, 0x81, 0x82, 0x83, 0x88, 0x89, 0x8a, 0x8b, 0x9d, 0xa0, 0xa1, 0xa3, 0xa4, 0xa8, 0xa9, 0xab, 0xac]:
		if ink == 4:
			return VERMILION
		if ink == 5:
			return Hall.JADE[Hall.DARK]
		return BRASS if ink == 3 else BRONZE[ink]
	if ink >= 4:
		return SLATE if ink == 5 else TILE
	if id in [0x7e, 0x7f, 0x84, 0x85, 0x86, 0x87, 0x8c, 0x8d, 0x8e, 0x8f]:
		return STONE[ink]
	return BRONZE[ink] if id in [0x7a, 0x7b] else JADE[ink]


static func tile(atlas: PackedByteArray, id: int) -> Image:
	var result := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	var offset := (id / 16 - 3) * 4096 + (id % 16) * 16
	for y in 16:
		for x in 16:
			var i := offset + y * 256 + x
			var c := atlas[i]
			var tone := Paint.pixel_tone(c, atlas[i - 256] if y else c, atlas[i - 1] if x else c,
					atlas[i + 256] if y < 15 else c, atlas[i + 1] if x < 15 else c)
			var rgb: int = _ramp(id, c, x, y)[tone]
			result.set_pixel(x, y, Color.hex((rgb << 8) | 255))
	return result
