## 按二代徐州洞窟、樊城东洞窟的岩面和投影组合铺设地形。
extends RefCounted

# 同一种岩石的两种纹理。依次为内部、左侧、右侧、双侧、顶边、左上、右上、窄顶、壁脚、内凹壁脚。
const ROCK := [0x04, 0x02, 0x10, 0x14, 0x06, 0x0a, 0x12, 0x16, 0x0c, 0x0e]
const MOSS := [0x80, 0x84, 0x86, 0x80, 0x82, 0x8c, 0x8e, 0x82, 0x88, 0x8a]
const EAST := [0x30, 0x34, 0x36, 0x30, 0x32, 0x3c, 0x3e, 0x32, 0x38, 0x3a]
const FLOOR := [0x18, 0x1c, 0x19, 0x1d, 0x18, 0x1c, 0x1a, 0x1d]
# 二代洞窟另一套地表与地面共用同一组 8 像素边影。保留一代特殊地形的范围和辨识度。
const MARSH := [0xe9, 0xea, 0xeb, 0xec]
const STAIRS := [0x34, 0xc1, 0xce, 0xd9, 0xdc, 0xdf, 0xe0, 0xe1, 0xe2, 0xe7, 0xf3]
const SHAFTS := [0xce, 0xe1]


# 原图中 CE、E1 有方形井沿，其余是露出的台阶。两套岩洞均有左右各一幅，
# 北面靠墙的明梯另有上半格带壁影的版本。只选朝向，不移动传送格。
static func stair_tile(p, x: int, y: int, earth: bool) -> int:
	var base := 0x62 if earth else 0x48
	if p.at(x, y) in SHAFTS:
		base += 2
	elif p.at(x, y - 1) in p.CAVE_STONE:
		base += 4
	# 通廊中间的井口取较近一侧。等距时保留一代方井的朝向。
	for step in range(1, p.size.x):
		var west: int = p.at(x - step, y)
		var east: int = p.at(x + step, y)
		if east in p.CAVE_STONE or west in p.CAVE_STONE:
			return base + int(east in p.CAVE_STONE)
		# 宝箱开关不改变梯口的朝向，越过箱子继续找最近的侧墙。
		if (west != 0x01 and west not in p.CAVE_FLOOR) or (east != 0x01 and east not in p.CAVE_FLOOR):
			break
	return base + 1


static func compose(p) -> void:
	var earth: bool = p.ids.has(0xd6)
	var moss: bool = p.ids.has(0xdd) or p.ids.has(0xe4)
	var bank := 0x51 if earth else 4
	var faces := EAST if earth else (MOSS if moss else ROCK)
	var floor_base := 0x28 if earth else 0
	p.surface([0xbf], 0x11, "3030/3030")
	for i in p.ids.size():
		var x: int = i % p.size.x
		var y: int = i / p.size.x
		var id: int = p.ids[i]
		var tile: int
		if id in p.CAVE_STONE:
			var m: int = p.mask(x, y, p.CAVE_STONE)
			var form := (m ^ 15) & 7
			if not (m & 8):
				# 下沿始终用立面，不能拿竖直侧壁截断横向的岩脚。
				form = 9 if p.at(x - 1, y + 1) in p.CAVE_STONE else 8
			tile = faces[form] + ((x + y) & 1)
		elif id in p.CAVE_FLOOR or id in MARSH or WorldVisualRules.is_chest(p.category, id):
			var north: bool = p.at(x, y - 1) in p.CAVE_STONE
			var west: bool = p.at(x - 1, y) in p.CAVE_STONE
			var corner: bool = p.at(x - 1, y - 1) in p.CAVE_STONE
			var bits := int(west) | (int(north) << 1) | (int(corner) << 2)
			tile = floor_base + (0x1b if bits == 4 else FLOOR[bits])
			if id in MARSH:
				# 5a～5f 与 18～1d 的角、边一一对应。
				p.stamp(x, y, 4, "%02x" % (0x42 + (0x1b if bits == 4 else FLOOR[bits])))
				continue
			if bits == 0 and (x * 23 + y * 17 + x * y) % 61 == 6:
				tile = 0x46 if earth else (0x1e if x & 1 else 0x1f)
		elif id in STAIRS:
			tile = stair_tile(p, x, y, earth)
		else:
			# 机关等特殊格保留原有状态切换。
			continue
		p.stamp(x, y, bank, "%02x" % tile)
	accents(p, bank, earth, moss)


static func accents(p, bank: int, earth: bool, moss: bool) -> void:
	# 原版的苔斑是成片排列的组合，只出现在四面都有岩石的内侧。
	for y in range(1, p.size.y - 2, 2):
		for x in range(1, p.size.x - 2, 2):
			if earth or moss or (x * 7 + y * 17 + x * y) % 13 > 1:
				continue
			var solid := true
			for dy in range(-1, 3):
				for dx in range(-1, 3):
					if p.at(x + dx, y + dy) not in p.CAVE_STONE:
						solid = false
			if solid:
				p.stamp(x, y, 4, "2324/2421")
	# 火把与支架来自同一组原图。只沿宽阔长廊放置，避开楼梯、宝箱和窄通道。
	for cell in HdLighting.torch_positions(p.ids, p.size):
		p.stamp(cell.x, cell.y, bank, "47/4f" if earth else "20/28")
