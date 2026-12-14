## 只用于烘焙。取原版房间的整段墙体、陈设与殿堂，再按一代的门位和可走范围调整长度。
extends RefCounted

const WALLS := [0x16, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f, 0x20, 0x21]
const FURNITURE := [0x04, 0x05, 0x06, 0x07, 0x22, 0x23]
const FLOORS := [0x49, 0x57, 0x58, 0x59, 0x5a, 0x5b, 0x5c, 0x5d, 0x5e,
	0x60, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x98, 0x99, 0x9a,
	0x9b, 0x9c, 0x9d]
const HOUSE := 0x13
const SHOP := 0x07
const HALL := 0x0d
const DUNGEON := 0x11
const SIGNS := [0x50, 0x51, 0x52, 0x53]
const SEATS := [0x6c, 0x6d, 0x9e]
const PLANS := "res://tools/map_parts/rooms.json"
const Room := preload("res://tools/room_colors.gd")
var plans: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PLANS))
var hall_tiles := PackedByteArray()
var room_parts := PackedByteArray()
var jar_floors: Dictionary[Vector2i, Image] = {}


func panel(key: String, x: int, y: int, w: int, h: int) -> String:
	var rows := PackedStringArray()
	for i in range(y, y + h):
		rows.append(plans[key][i].substr(x * 2, w * 2))
	return "/".join(rows)


# 先确定各组家具实际占地，再按这份数据画地面和阴影。店员脚下及门前保留原通道。
func fit_room(place: int, area: Rect2i, blocks: PackedByteArray) -> void:
	if place not in [1, 25]:
		return
	var w := area.size.x
	if place == 25:
		# 床头也不可走，防止空屋时走上枕头。
		var pillow := blocks.find(0xab)
		if pillow >= 0:
			blocks[pillow] = 0x14
		return
	if blocks.has(0x51):
		# 客栈床架两格，床影留在下一排可通行地面。
		var start := blocks.find(0xaa) - w
		for row in 6:
			var left := start + row * w
			blocks[left] = 0x14 if row % 2 == 0 else 0x5b
			blocks[left + 1] = 0x14 if row % 2 == 0 else 0x57
	elif blocks.has(0x52):
		for i in blocks.size():
			if blocks[i] == 0x55:
				blocks[i] = 0x15
	elif blocks.has(0x53) or blocks.has(0x50):
		var display := blocks.find(0x54 if blocks.has(0x53) else 0x56)
		blocks[display - 1] = 0x06
		blocks[display] = 0x22
		blocks[display + 1] = 0x07
	elif area.position == Vector2i(16, 435):
		# 记录所原先在墙中间塞了一张凳子。让柜台衔接两侧墙段。
		var desk := blocks.find(0x0b)
		blocks[desk - 1] = 0x06
		blocks[desk] = 0x22
		blocks[desk + 1] = 0x07


func rooms(p) -> void:
	room_parts.clear()
	jar_floors.clear()
	if p.place == 34:
		# 废屋断墙仍保留原来的缺口。砖面、墙脚和室内地面用同一套二代民居。
		var original: PackedByteArray = p.ids
		p.ids = original.duplicate()
		for i in original.size():
			if original[i] in [0xa1, 0xa2, 0xa3, 0xa6, 0xa7]:
				p.ids[i] = 0x1a
		for y in p.size.y:
			for x in p.size.x:
				var block: int = p.at(x, y)
				if block in WALLS:
					p.stamp(x, y, HOUSE, wall(p, x, y))
				elif block in FLOORS or block == 0xa9:
					p.stamp(x, y, HOUSE, floor_piece(p, x, y, HOUSE, false))
		p.ids = original
		return
	var bounds := Rect2i()
	for i in p.ids.size():
		if p.ids[i] != 0:
			var cell := Rect2i(i % p.size.x, i / p.size.x, 1, 1)
			bounds = bounds.merge(cell) if bounds.has_area() else cell
	var bank := HOUSE
	if p.at(bounds.position.x, bounds.position.y) in SIGNS or p.ids.has(0x22):
		bank = SHOP
	room_parts.resize(p.ids.size())
	room_parts.fill(Room.Piece.SHOP if bank == SHOP else Room.Piece.HOME)
	var counter := -1
	var divider := bounds.position.x
	for y in range(bounds.position.y + 1, bounds.end.y - 1):
		for x in range(bounds.position.x, bounds.end.x):
			if (y > bounds.position.y + 1 and p.at(x, y) in FURNITURE + [0x08]) or (p.ids.has(0x52) and p.at(x, y) == 0x0a):
				counter = y
				divider = x
				break
		if counter > 0:
			break
	for y in range(bounds.position.y + 1, bounds.end.y - 1):
		var line := ""
		for x in range(bounds.position.x, bounds.end.x):
			var id: int = p.at(x, y)
			if id in WALLS:
				line += wall(p, x, y)
			elif id in FLOORS or id in Room.JAR_IDS:
				var wood: bool = bank == SHOP and y <= counter and p.place != 13
				if p.ids.has(0x51):
					wood = y <= counter and x >= divider - 2
				var floor_id := floor_piece(p, x, y, bank, wood)
				line += floor_id
				if id in Room.JAR_IDS:
					jar_floors[Vector2i(x, y)] = p.motif(bank, floor_id)
			else:
				line += "09" if bank == SHOP else "11"
		p.stamp(bounds.position.x, y, bank, line)
		partition_caps(p, bounds, bank, y)
	outer_walls(p, bounds, bank)
	furnish(p, bounds, bank)


# 一格厚的横隔墙只占原来的 16 像素。用二代上沿和墙面各两排砖，
# 与竖墙相交处保留整列，柱脚和两格厚的横墙仍按原排列。
func partition_caps(p, bounds: Rect2i, bank: int, y: int) -> void:
	for x in range(bounds.position.x + 1, bounds.end.x - 1):
		if p.at(x, y) not in WALLS or p.at(x, y - 1) in WALLS or p.at(x, y + 1) in WALLS:
			continue
		var left: bool = p.at(x - 1, y) in WALLS
		var right: bool = p.at(x + 1, y) in WALLS
		if not left and not right:
			continue
		var join_left: bool = left and p.at(x - 1, y + 1) in WALLS
		var join_right: bool = right and p.at(x + 1, y + 1) in WALLS
		var cap := "02" if right else "03"
		var face := "06" if join_left else ("05" if join_right or not right else "04")
		var pair: Image = p.motif(bank, cap + "/" + face)
		var pos := Vector2i(x, y) * 16
		p.canvas.blit_rect(pair, Rect2i(0, 8, 16, 8), pos)
		p.canvas.blit_rect(pair, Rect2i(0, 24, 16, 8), pos + Vector2i(0, 8))


# 用原版的上沿和墙面构成横墙。竖墙贯穿横梁时，砖缝与下面一列对齐。
func outer_walls(p, bounds: Rect2i, bank: int) -> void:
	var y := bounds.position.y
	var bottom := bounds.end.y - 1
	var cap := ""
	var face := ""
	var sill := ""
	var foot := ""
	for x in range(bounds.position.x, bounds.end.x):
		var end := x == bounds.end.x - 1
		var column: bool = p.at(x, y + 1) in WALLS
		var left: bool = p.at(x - 1, y + 1) in WALLS
		var right: bool = p.at(x + 1, y + 1) in WALLS
		cap += "03" if end else "02"
		face += "03" if column else ("06" if left else ("05" if right else "04"))
		if p.at(x, bottom) in WALLS:
			var corner: bool = end or p.at(x + 1, bottom) not in WALLS
			sill += "03" if corner else "02"
			foot += "05" if corner else "04"
		else:
			var door := "09" if bank == SHOP else panel("small", 7, 8, 1, 1)
			sill += door
			foot += ("0b" if bank == SHOP else "13") if p.at(x - 1, bottom) in WALLS else door
	p.stamp(bounds.position.x, y - 1, bank, cap + "/" + face)
	p.stamp(bounds.position.x, bottom, bank, sill + "/" + foot)
	# 一代各店独有的招牌位于门楣两头。
	for x in [bounds.position.x, bounds.end.x - 1]:
		if p.at(x, y) in SIGNS:
			p.owned[y * p.size.x + x] = 0
			room_parts[y * p.size.x + x] = Room.Piece.SIGN


func wall(p, x: int, y: int) -> String:
	var right: bool = p.at(x + 1, y) in WALLS
	var left: bool = p.at(x - 1, y) in WALLS
	var down: bool = p.at(x, y + 1) in WALLS
	if down:
		return "02" if right and p.at(x + 1, y + 1) in WALLS else "03"
	if not right and not left:
		return "05"
	return "04" if right else "05"


func floor_piece(p, x: int, y: int, bank: int, wood: bool) -> String:
	var above: int = p.at(x, y - 1)
	var top := above in WALLS or above in SIGNS or above in FURNITURE \
			or above in [0x0c, 0x0d, 0x0e, 0x0f, 0x54, 0x56]
	var left: bool = p.at(x - 1, y) in WALLS
	if bank == SHOP:
		if wood:
			return "23" if top and left else ("21" if top else ("22" if left else "20"))
		return "0c" if top and left else ("0a" if top else ("0b" if left else "09"))
	if top and left:
		return "14"
	if top:
		return "12" if p.at(x - 1, y - 1) in WALLS else "15"
	if left:
		return "13"
	return "17" if p.at(x - 1, y - 1) in WALLS else "11"


# 组合家具可能跨到相邻地面，按实际贴图顺序写每一格的用途，保留外围墙顶的偏移。
func _furniture(p, x: int, y: int, bank: int, rows: String) -> void:
	p.stamp(x, y, bank, rows)
	for row in rows.split("/"):
		var tiles := row.hex_decode()
		for col in tiles.size():
			room_parts[y * p.size.x + x + col] = Room.furniture(bank, tiles[col])
		y += 1


# 08 是二代武器所的浅木色调色板。道具所的柜面也用这套颜色，地毯保持原色。
# 只在后排摆商品，前排留出与店员对话的柜面。
func display_counter(p, x: int, y: int) -> void:
	var row := "18101a" if p.ids.has(0x53) else "18121a"
	_furniture(p, x, y, 0x08, row)
	# 商品所在格的浅木色同时占用桌沿的金线，用同一套柜面的边线接续两头。
	var edge: Image = p.motif(SHOP, "19")
	var gold := edge.get_pixel(0, 7)
	var wood := edge.get_pixel(0, 6)
	for col in 16:
		var at := Vector2i((x + 1) * 16 + col, y * 16 + 7)
		if p.canvas.get_pixelv(at) == wood:
			p.canvas.set_pixelv(at, gold)


func furnish(p, bounds: Rect2i, bank: int) -> void:
	var inn := bank == SHOP and bool(p.ids.has(0x51))
	if inn:
		var first: int = p.ids.find(0x14)
		if first >= 0:
			var start := Vector2i(first % p.size.x, first / p.size.x)
			_furniture(p, start.x, start.y, SHOP, panel("inn", 2, 3, 3, 6))
	for y in range(bounds.position.y + 1, bounds.end.y - 1):
		var x := bounds.position.x + 1
		while x < bounds.end.x - 1:
			var v: int = p.at(x, y)
			if v in FURNITURE:
				var n: int = p.span(x, y, FURNITURE)
				if n == 3 and y == bounds.position.y + 1 and (p.ids.has(0x50) or p.ids.has(0x53)):
					display_counter(p, x, y)
				elif n >= 3 and p.place == 13:
					_furniture(p, x, y, SHOP, "1b" + "1c".repeat(n - 2) + "1d")
				elif n > 1:
					_furniture(p, x, y, SHOP, "18" + "19".repeat(n - 2) + "1a")
				else:
					_furniture(p, x, y, SHOP, "1e")
				x += n
				continue
			if not inn and v == 0x14 and p.at(x + 1, y) == 0x14:
				var h := 2 if p.span(x, y + 1, FLOORS) >= 2 else 1
				var w := 3 if p.at(x + 2, y) in FLOORS and (h == 1 or p.at(x + 2, y + 1) in FLOORS) else 2
				_furniture(p, x, y, HOUSE, panel("home", 2, 4, w, h))
				x += 2
				continue
			if v in [0x0c, 0x0e] and p.at(x + 1, y) in [0x0d, 0x0f]:
				var shelf := panel("herbs", 1, 1, 2, 1) if bank == SHOP else "3637"
				_furniture(p, x, y, bank, shelf)
				x += 2
				continue
			if v in SEATS and p.at(x + 1, y) in [0x09, 0x0a, 0x0b] and p.at(x + 2, y) in SEATS:
				if bank == HOUSE:
					var full: bool = y == bounds.position.y + 3 and p.span(x, y - 2, FLOORS) >= 3 \
							and p.span(x, y - 1, FLOORS) >= 3 and p.span(x, y + 1, FLOORS) >= 3
					if full:
						_furniture(p, x, y - 2, HOUSE, panel("home", 11, 2, 3, 4))
					else:
						_furniture(p, x, y, HOUSE, panel("home", 11, 4, 3, 1))
				else:
					_furniture(p, x, y, SHOP, "1f1e1f")
				x += 3
				continue
			if v in Room.JAR_IDS:
				_furniture(p, x, y, bank, "16" if bank == SHOP else "20")
			elif v in SEATS or v in [0x0a, 0x0b]:
				if bank == SHOP:
					_furniture(p, x, y, SHOP, "1f" if v in SEATS else "1e")
				else:
					_furniture(p, x, y, HOUSE, "1e")
			elif v == 0x08 and inn:
				room_parts[y * p.size.x + x] = Room.Piece.INN_DESK
				# 掌柜正前方只有一格。各取原柜台外侧八像素，保留两端收边和桌腿。
				var desk: Image = p.motif(SHOP, panel("inn", 10, 4, 2, 1))
				var pos := Vector2i(x, y) * 16
				p.canvas.blit_rect(desk, Rect2i(0, 0, 8, 16), pos)
				p.canvas.blit_rect(desk, Rect2i(24, 0, 8, 16), pos + Vector2i(8, 0))
			x += 1


# 二代三种完整正殿。统一以王座为锚点，使用连续坐标，保留原版两屏的全部行列。
func hall_plan(place: int) -> String:
	if place == 3:
		return "west_chamber"
	return "west_stairs" if place in [9, 35] else "hall"


func hall_bounds(place: int) -> Rect2i:
	var origin := Vector2i(481, 271)
	match place:
		3: origin = Vector2i(5, 50)
		9: origin = Vector2i(7, 361)
		35: origin = Vector2i(135, 661)
	var rows: Array = plans[hall_plan(place)]
	return Rect2i(origin, Vector2i(rows[0].length() / 2, rows.size() + 1))


# 从同一张原版平面图生成碰撞和地板，防止角色被旧柱位挡住。门外一行是返回格。
func hall_blocks(place: int) -> PackedByteArray:
	var rows: Array = plans[hall_plan(place)]
	var cells := PackedByteArray()
	for row: String in rows:
		for id in row.hex_decode():
			match id:
				0x08: cells.append(0)
				0x46: cells.append(0x2c)
				0x6a, 0x6b: cells.append(0x36)
				0x70, 0x71: cells.append(0x13)
				0x68: cells.append(0x0b)
				0x69: cells.append(0x24)
				0x02, 0x03, 0x04, 0x05, 0x06, 0x44, 0x45, 0x58, 0x5b, 0x5c, \
				0x5d, 0x5e, 0x6c, 0x6d, 0x6e, 0x73, 0x74, 0x75:
					cells.append(0x25)
				_: cells.append(0x7b)
	var bottom: String = rows.back()
	for id in bottom.hex_decode():
		cells.append(0x03 if id in [0x31, 0x32] else 0)
	return cells


func palace(p) -> void:
	hall_tiles.clear()
	if p.ids.has(0x39):
		dungeon(p)
		return
	var rows := PackedStringArray(plans[hall_plan(p.place)])
	assert(p.size.x * 2 == rows[0].length() and p.size.y == rows.size() + 3)
	p.owned.fill(1)
	if p.place in [9, 35]:
		# 原版偏殿里这格通往楼上，扬州和涪水则是下地牢。
		rows[3] = rows[3].replace("6a", "6b")
	hall_tiles = "".join(rows).hex_decode()
	p.stamp(0, 1, HALL, "/".join(rows))


# 扬州和涪水共用同一座牢房。西侧落梯、栏门及狱内三个障碍均对应原来的行为格。
func dungeon(p) -> void:
	var top: int = p.ids.find(0x39) / p.size.x - 2
	assert(p.at(0, top + 7) == 0x03 and p.at(5, top + 5) in [0xa8, 0xf4])
	p.owned.fill(1)
	# 暗砖外墙、后壁两扇气窗。墙下和栏下各接半格石地阴影。
	var wall := "09".repeat(9)
	p.stamp(1, top, HOUSE, wall + "/090a0f0a0a0a0f0a09")
	p.stamp(1, top + 9, HOUSE, wall + "/" + "0a".repeat(9))
	for y in range(2, 9):
		if y != 7:
			p.stamp(1, top + y, HOUSE, "09")
		p.stamp(9, top + y, HOUSE, "09")
		if y == 5:
			continue
		var floor_row := "7c" + "78".repeat(6)
		if y == 2 or y == 6:
			floor_row = "7a" + "7b".repeat(6)
		elif y == 7:
			floor_row = "78".repeat(7)
		p.stamp(2, top + y, DUNGEON, floor_row)
		if p.at(8, top + y) in [0x25, 0x27]:
			p.stamp(8, top + y, HOUSE, "09")
	p.stamp(0, top + 6, HOUSE, "09/ad/0a")
	p.stamp(1, top + 7, DUNGEON, "78")
	p.stamp(2, top + 5, HOUSE, "0c0c09")
	p.stamp(6, top + 5, HOUSE, "090c0c")
	if p.at(5, top + 5) == 0xf4:
		p.stamp(5, top + 5, HOUSE, "0c")
	else:
		p.stamp(5, top + 5, DUNGEON, "78")
	p.stamp(2, top + 2, DUNGEON, "59")
	p.stamp(2, top + 4, 6, "c8")
	p.stamp(7, top + 4, DUNGEON, "59")
