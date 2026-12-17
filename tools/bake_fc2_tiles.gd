## Godot --headless --path . -s res://tools/bake_fc2_tiles.gd -- "<FC 二代原版文件路径>"
## 仅烘焙地图。保留一代索引作回退，索引与贴图同步生成，无需在运行时读取外部文件。
extends SceneTree

# 每行依次是二代地点号、一代图块号串、对应的二代图块号串。每两位十六进制为一个 16×16 图块。
# 以一代格子的用途、方向和组合为准。没有同尺寸对应件时，不动原图和行为编号。
const WORLD := [
	# 草地、沙地、水、林、洞口、丘陵、山脉、桥梁
	"00 020304060708090a0b 010250231626044140",
	# 城池上、下排以及隐藏入口
	"00 0c0d110e0f105c 10111218191a19",
	# 浅水、窄河与岸角，顺序与 waterMasks 一致
	"00 151617182e4f 4643474d4e4c",
	"00 2425262728292a2b 48494a4b44454243",
	# 村庄、城墙、山峰和关隘
	"00 2c2d 3031",
	"00 31323334 04060a0c",
	"00 393b3c3d3e3f4059 23393a3b3c383d01",
	"00 1214191a1b2f304e 3434353435343468",
	"00 56575867636465665a 10181253393a3b3c40",
]
const ROOMS := [
	"07 04 18",
	# 店铺与民居，保留一代店招和专用剧情陈设
	"07 062207 18191a",
	"13 0c0d0e0f 36373637",
	"13 0a0b15 1e1f20",
	"07 161718191a1b1c1d 0405030304050302",
	"13 1e1f2021 04050302",
	"07 05080923 1a1c1b19",
	"13 5556 1f18",
	"14 575a5b5c5d5e6c 11121325121121",
	"14 495960616263646d 1111121325121120",
	"13 586566676869 111213251211",
	"13 98999a9b9c9d9e 1112132512111e",
]
const CAVES := [
	# 徐州洞窟，荆州密道，樊城石洞。明暗面、壁脚和地面分别对齐。
	"04 2c33d1b7 040c1a18",
	"04 324ab1b2b3b4b5b6c0c7c8cb 0d06040505040405050c0707",
	"04 b9babbbcbdbec4c5c6c9 0405051e1f181d1b1a1a",
	"04 edeeeff0f1 0e06070405",
	"04 e3e4e5e6 0c181a18",
	"04 cacccdcf 04181818",
	"51 d2d3d6d7d8f2 747823242378",
	"04 ddde 828e",
	"11 bf 30",
]
const STAIRS := [
	# 进出楼梯与宝箱是一代的可交互格，打开后的图块也须一起替换
	"04 0102 0001",
	"51 34c1ced9dcdfe0e1e2e7f3 6463656266636465646263",
]
const PALACES := [
	# 大殿地砖、红毯、砖墙、立柱。整幅御座由房间合成器取徐州殿堂原有布局。
	"0d 25262728 02030405",
	"0d 507b7c 483431",
	"0d 0b24 6869",
	# 宫内为下行梯。涪水地牢开锁后，原事件将栅门替换成相同的石地。
	"0d 363132 6b451b",
	"11 a8 78",
	"13 f4 0c",
]
const FORTS := [
	# 小帐、主帐、栅栏及土地
	"06 050607 202122",
	"06 08090a0b10111213 242525262825292a",
	"06 0e0f141516 2cc12cc12e",
	"06 0490919251 1819191807",
	"13 010288 000120",
]
const TOWNS := [
	# 两类民居、门与承重柱
	"02 4f2122242526 131415101112",
	"02 272c2d2e3536 186f191d1a1a",
	# 宫殿重檐四行
	"02 2a20a9aa5a282946 2021222328292a2b",
	"02 303233454b4831494a4c 301432333839093a3b24",
	# 树、城墙、池水、草地、土路、石道及桥
	"02 2f38393b3c3d3e3f 5f0b0d0c0b0b0405",
	"02 424d50555e5faeafb4b5 0d0d0c0d0b0b0b0b0d0b",
	"0f 43 2d",
	"02 3a4069 655427",
	"28 37 07",
	# 城镇未使用的两格，供楼桑村边界外的宽屏补景使用。
	"0f 8283 1819",
	"02 686a6b6c6d6e6f7071727b 2678792679782678787926",
	"02 737475767778797a 6565656565656565",
	"02 8b8c8d8e8f 6551656565",
	"02 ab 35",
	"02 7d9d9eb0b1b2 686935606160",
	"02 bebfc0c1c2c3c4c6 1012181d191a1165",
]
const RUINS := [
	# 二代火烧关隘的断墙、焦梁和破路。补景与主图共用灰土地表。
	"4f 1e2426272e575859 582022582a212921",
	"4f 3536383c3f4d525355565e5f 282883838282838282828382",
	"4f 5a5b5c2022459899 252626292a292526",
	"4f 686a6b6c6d6e6f707178825d 2b2c35362b2c35362b2c1818",
	"02 40 54",
]

# 民居和洞窟在一代共用部分编号。04 在民居中为柜台，在洞窟中为岩壁。
const MAPPING := [
	WORLD, ROOMS + CAVES + STAIRS + ["04 b8db 1313"],
	# 徐庶洞的两格障碍单独取二代石阵的石尖和石座，不能再接成洞壁。
	CAVES + STAIRS + ["04 04 80", "5f dbb8 595a"],
	PALACES, FORTS, TOWNS, RUINS,
]
const WATER := [0x04, 0xbf, 0xbf, 0xbf, 0x40, 0x40, 0x40]
const Banks := preload("res://tools/fc2_banks.gd")
const TownSigns := preload("res://tools/town_signs.gd")
const OUTPUT := "res://assets/tilesets/fc2/"
const SHA256 := "99ca1831810638f4260490c04d1c980f9b9bca9891b9782bdf8c8b99f6fea15a"

var rom: PackedByteArray
var decoded := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var rift := args.has("--rift")
	var tomb := args.has("--tomb")
	if tomb:
		args.remove_at(args.find("--tomb"))
	if rift:
		args.remove_at(args.find("--rift"))
	if args.size() != 1 or FileAccess.get_sha256(args[0]) != SHA256:
		printerr("请传入匹配的 FC 二代中文原版文件。不同版本的图块表和调色板地址可能不同。")
		quit(1)
		return
	rom = FileAccess.get_file_as_bytes(args[0]).slice(16)
	if tomb:
		quit(0 if preload("res://tools/fc2_tomb.gd").write(self) else 1)
		return
	if rift:
		quit(0 if preload("res://tools/fc2_rift.gd").write(self) else 1)
		return
	var out := PackedByteArray()
	var maps: Array[Image] = []
	for category in MAPPING.size():
		var atlas := build_atlas(category)
		if atlas == null:
			quit(1)
			return
		maps.append(atlas)
		out.append_array(Banks.water_frames(atlas.get_region(rect(WATER[category]))).get_data())
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT)) != OK:
		quit(1)
		return
	for category in maps.size():
		if not write_pair("maps_%d" % category, maps[category].get_data(), 256):
			quit(1)
			return
	if not write_library() or not write_rooms() or not write_outpost() or not write_city():
		quit(1)
		return
	if TownSigns.bake_strip(rom).save_png(TownSigns.STRIP) != OK:
		quit(1)
		return
	quit(0 if write_pair("water_animations", out, 64) else 1)


# 仅供整图合成器取用，不随游戏分发。
func write_library() -> bool:
	var parts = preload("res://tools/fc2_map_sections.gd")
	var library := Image.create_empty(1024, 1024, false, Image.FORMAT_RGBA8)
	for i in parts.BANKS.size():
		var codes := decode(parts.BANKS[i])
		library.blit_rect(as_image(codes, 256), Rect2i(0, 0, 256, 256), Vector2i(i % 4, i / 4) * 256)
	return library.save_png(parts.LIBRARY) == OK


# 二代地图按 16×15 分屏。每屏 64 个 2×2 组合，共用 8 字节的高位表。
# 最后一行只取组合上半部。下一屏重新从偶数行开始。
func write_rooms() -> bool:
	var plans := {}
	const PLANS := {"home": [0x13, 8, 45, 15], "small": [0x13, 12, 45, 15],
			"shop": [7, 2, 41, 15], "inn": [7, 6, 41, 15], "herbs": [7, 10, 41, 15],
			"hall": [0x0d, 14, 41, 30, 0, 15],
			"west_chamber": [0x0d, 14, 37, 30, 4, 27],
			"west_stairs": [0x0d, 26, 41, 30, 6, 25]}
	for key in PLANS:
		var plan: Array = PLANS[key]
		var rows := PackedStringArray()
		var base := table(plan[0])
		for y: int in plan[3]:
			var row := PackedByteArray()
			var first: int = plan[4] if plan.size() > 4 else 0
			var width: int = plan[5] if plan.size() > 5 else 16
			# 徐州和带侧阶的殿堂横跨两屏。按原版分屏表顺序取整行，保留两屏交界的廊口。
			for screen in (first + width + 15) / 16:
				var ptr: int = 0x65000 + (plan[2] + y / 15) * 64 + (plan[1] + screen) * 2
				var addr := rom[ptr + 1] * 8192 + rom[ptr] * 72
				var by := (y % 15) / 2
				for bx in 8:
					var high := (rom[addr + 64 + by] >> (7 - bx)) & 1
					var group := rom[addr + by * 8 + bx] | (high << 8)
					var block := base + group * 4 + (y % 15 & 1) * 2
					row.append(rom[block])
					row.append(rom[block + 1])
			rows.append(row.slice(first, first + width).hex_encode())
		plans[key] = rows
	var file := FileAccess.open("res://tools/map_parts/rooms.json", FileAccess.WRITE)
	if file == null:
		return false
	file.store_line(JSON.stringify(plans, "\t"))
	return file.get_error() == OK


# 廖化山寨第 14、15 屏的完整组合。保存原排列，制图时整座取出，禁止按一代帐篷宽度拉伸。
func write_outpost() -> bool:
	var plans := {}
	# 左上角在二代地图的分屏坐标及屏内偏移，最后两项为块数。
	const PARTS := {
		"open": [14, 2, 4, 4, 3], "closed": [14, 4, 2, 4, 2],
		"supplies": [14, 6, 10, 4, 2], "watch": [14, 12, 10, 2, 3],
		"meadow": [15, 10, 4, 2, 2], "grass": [15, 4, 10, 2, 2],
	}
	for key in PARTS:
		var bounds: Array = PARTS[key]
		var rows := PackedStringArray()
		for y in range(bounds[2], bounds[2] + bounds[4]):
			var row := PackedByteArray()
			for x in range(bounds[1], bounds[1] + bounds[3]):
				row.append(map_block(6, bounds[0], 34, x, y))
			rows.append(row.hex_encode())
		plans[key] = "/".join(rows)
	var file := FileAccess.open("res://tools/map_parts/outpost.json", FileAccess.WRITE)
	if file == null:
		return false
	file.store_line(JSON.stringify(plans, "\t"))
	return file.get_error() == OK


# 二代城内的完整宅院。以 16 像素块的全图坐标取样，跨分屏的组合仍按实际行序读取。
func write_city() -> bool:
	const PARTS := {
		"xuzhou": Rect2i(23, 26, 8, 5), "island": Rect2i(93, 20, 8, 5),
		"grove": Rect2i(165, 213, 8, 6), "terrace": Rect2i(227, 20, 8, 5),
		"shops": Rect2i(26, 37, 8, 4), "house": Rect2i(38, 22, 8, 4),
		"lamps": Rect2i(84, 35, 8, 4), "market": Rect2i(232, 80, 8, 4),
	}
	var plans := {}
	for key in PARTS:
		var area: Rect2i = PARTS[key]
		var rows := PackedStringArray()
		for y in range(area.position.y, area.end.y):
			var row := PackedByteArray()
			for x in range(area.position.x, area.end.x):
				row.append(map_block(2, x / 16, y / 15, x % 16, y % 15))
			rows.append(row.hex_encode())
		plans[key] = rows
	var file := FileAccess.open("res://tools/map_parts/city.json", FileAccess.WRITE)
	if file == null:
		return false
	file.store_line(JSON.stringify(plans, "\t"))
	return file.get_error() == OK


func map_block(site: int, rx: int, ry: int, x: int, y: int) -> int:
	var ptr := 0x65000 + ry * 64 + rx * 2
	var addr := rom[ptr + 1] * 8192 + rom[ptr] * 72
	var bx := x / 2
	var by := y / 2
	var high := (rom[addr + 64 + by] >> (7 - bx)) & 1
	var group := rom[addr + by * 8 + bx] | (high << 8)
	return rom[table(site) + group * 4 + (y & 1) * 2 + (x & 1)]


func rect(id: int) -> Rect2i:
	return Rect2i((id & 15) * 16, (id >> 4) * 16, 16, 16)


func build_atlas(category: int) -> Image:
	var data := FileAccess.get_file_as_bytes(RomArt.INDEXED_ROOT + "maps_%d.bytes" % category)
	if data.size() != 65536:
		printerr("缺少一代底图 ", category)
		return null
	var atlas := Image.create_from_data(256, 256, false, Image.FORMAT_L8, data)
	var mapped := {}
	for line: String in MAPPING[category]:
		var parts := line.split(" ")
		var place := parts[0].hex_to_int()
		var targets := parts[1].hex_decode()
		var sources := parts[2].hex_decode()
		if targets.is_empty() or targets.size() != sources.size():
			printerr("图块映射数量不一致 ", line)
			return null
		if not decoded.has(place):
			decoded[place] = Image.create_from_data(256, 256, false, Image.FORMAT_L8, decode(place))
		for i in targets.size():
			var target := targets[i]
			if mapped.has(target):
				printerr("重复映射 %d/%02x" % [category, target])
				return null
			mapped[target] = true
			atlas.blit_rect(decoded[place], rect(sources[i]), rect(target).position)
	if category == 0:
		# 一代有单格山峰。取二代左右山坡紧邻的两个 8×16 半格，保持原始像素比例。
		atlas.blit_rect(decoded[0], Rect2i(0x48, 0, 8, 16), rect(9).position)
		atlas.blit_rect(decoded[0], Rect2i(0x60, 0, 8, 16), rect(9).position + Vector2i(8, 0))
	elif category == 5:
		# 四列石桥的中缝从左右两栏之间取样，单格回退也不能带半边栏杆。
		atlas.blit_rect(decoded[2], Rect2i(8, 96, 16, 16), rect(0xb2).position)
	elif category == 4:
		# 原版的寨墙只有右侧立柱，左侧用同一格镜像对接。
		var post := atlas.get_region(rect(0x0f))
		post.flip_x()
		atlas.blit_rect(post, Rect2i(0, 0, 16, 16), rect(0x0f).position)
	print("maps_%d: %d tiles" % [category, mapped.size()])
	return atlas


func write_pair(key: String, data: PackedByteArray, width: int) -> bool:
	var file := FileAccess.open(OUTPUT + key + ".bytes", FileAccess.WRITE)
	if file == null or not file.store_buffer(data):
		printerr("无法写入地图调色板索引 ", key)
		return false
	file.close()
	return as_image(data, width).save_png(OUTPUT + key + ".png") == OK


func palette(place: int) -> PackedByteArray:
	var pal := PackedByteArray()
	pal.resize(32)
	pal.fill(15)
	for site in [0, place]:
		var at := 0x60000 + rom[0x6b820 + site] + (rom[0x6b900 + site] << 8)
		var slot := rom[at]
		at += 1
		while slot < 32 and rom[at] < 128:
			pal[slot] = rom[at] & 63
			slot += 1
			at += 1
	return pal



# 地点高低半字节分别索引图块表，CHR 图案库由独立表选择。
func table(place: int) -> int:
	var category := (rom[0x6b700 + (place >> 1)] >> (0 if place & 1 else 4)) & 15
	return 0x3c000 + (category >> 2) * 0x4000 + (category & 3) * 0xd00



func decode(place: int) -> PackedByteArray:
	var colors := palette(place)
	var bank := 0x20000 + (rom[0x6b760 + place] & 31) * 2048
	var base := table(place) + 0x800
	var output := PackedByteArray()
	output.resize(256 * 256)
	for block in 256:
		var sub := (rom[base + 1024 + block] & 3) * 4
		for q in 4:
			var tile := rom[base + q * 256 + block]
			var src := bank + (tile - 128) * 16
			var dst := (block >> 4) * 4096 + (block & 15) * 16 + (q >> 1) * 2048 + (q & 1) * 8
			for y in 8:
				for x in 8:
					var index := 0
					if tile >= 128:
						index = ((rom[src + y] >> (7 - x)) & 1) | (((rom[src + y + 8] >> (7-x)) & 1) << 1)
					output[dst + y * 256 + x] = colors[0 if index == 0 else sub + index] | (0x80 if tile >= 128 else 0)
	return output


func as_image(data: PackedByteArray, width: int) -> Image:
	var pixels := PackedByteArray()
	pixels.resize(data.size() * 4)
	for i in data.size():
		var color := PaletteDisplay.color(data[i])
		pixels.encode_u32(i * 4, color.r8 | (color.g8 << 8) | (color.b8 << 16) | (255 << 24))
	return Image.create_from_data(width, data.size() / width, false, Image.FORMAT_RGBA8, pixels)
