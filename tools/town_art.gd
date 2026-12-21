extends RefCounted
## 城镇原图逐行的材质边界。分色和前景共用，坐标均相对于原件，与地点无关。
enum Piece { NONE, BLUE_L, BLUE, BLUE_R, RED_L, RED, RED_R, FRONT_L, FRONT, FRONT_R,
	WELL, RAISED_WELL, WELL_TIP, DOOR, PALACE }
enum Surface { GROUND, BLUE, RED, WOOD, GOLD, LACQUER, WINDOW, EAVE, WELL, POST,
	PLASTER, FRAME, DOOR }

# 02 图页 10..12 和 13..15。首行只有起翘的脊头，中段露出院土。
const BLUE_LEFT := [6,5,4,4,5,5,5,3,3,2,2,3,1,0,0,0]
const BLUE_RIGHT := [10,9,8,8,9,9,8,8,8,7,7,7,6,5,5,4]
const GABLE_RIGHT := [10,11,11,11,12,13,14,15,14,13,13,13,13,13,13,13]
const RED_LEFT := [8,8,8,8,8,7,8,8,6,5,4,3,0,0,0,0]
const RED_RIGHT := [8,7,7,7,7,5,4,4,4,5,6,8,9,9,8,8]
const RED_GABLE := [8,7,7,8,10,12,15,15,15,14,14,13,13,13,13,13]
const WALL_LEFT := [3,3,3,3,4,4,4,4,3,3,3,3,3,3,3,3]
# 井架按右侧开区间取原图，供 blit_rect 直接使用。
const WELL_LEFT := [1,1,1,1,1,1,0,0,0,0,0,0,0,1,3,5]
const WELL_END := [4,7,8,8,11,12,13,13,13,13,13,13,13,12,11,10]

# 关内石灯的檐尖、灯身和砌石底座。侧面的黑线属于灯，向右下伸出的旧投影属于地面。
const LAMP_LEFT := [8,8,6,4,3,2,1,0,0,0,0,0,0,0,0,0]
const LAMP_RIGHT := [9,10,11,12,13,14,14,13,13,13,14,14,14,14,14,14]
const BASE_RIGHT := [14,14,14,14,14,14,14,14,14,14,13,13,13,13,12,10]


static func lamp_row(top: bool, y: int) -> Rect2i:
	var left: int = LAMP_LEFT[y] if top else 0
	var right: int = LAMP_RIGHT[y] if top else BASE_RIGHT[y]
	return Rect2i(left, y, right - left + 1, 1)

# 殿楼按整座 96×64 画面分区，不能让 16 像素格缝截掉飞檐、雕花和侧墙。
const UPPER_L := [18,16,16,16,17,16,16,16,16,15,14,12,8,8,8,9]
const UPPER_R := [76,78,78,78,78,79,81,87,87,86,85,85,84,83,82,82]
const LOWER_L := [8,8,9,11,9,7,8,8,6,5,4,3,0,0,0,0]
const LOWER_R := [89,92,95,95,95,94,94,94,93,93,93,93,93,93,93,93]


static func piece(id: int) -> int:
	match id:
		0x24, 0xbe: return Piece.BLUE_L
		0x25, 0xc4: return Piece.BLUE
		0x26, 0xbf: return Piece.BLUE_R
		0x4f: return Piece.RED_L
		0x21: return Piece.RED
		0x22: return Piece.RED_R
		0x27, 0xc0: return Piece.FRONT_L
		0x2c, 0x2d, 0xc2: return Piece.FRONT
		0x35, 0x36, 0xc3: return Piece.DOOR
		0x2e, 0xc1: return Piece.FRONT_R
	return Piece.NONE


static func layout(ids: PackedByteArray, width: int) -> PackedByteArray:
	var pieces := PackedByteArray()
	pieces.resize(ids.size())
	for i in ids.size():
		pieces[i] = piece(ids[i])
	for i in ids.size():
		if ids[i] == 0x43:
			var lift := WorldVisualRules.well_lift(ids, i, width)
			pieces[i] = Piece.RAISED_WELL if lift else Piece.WELL
			if lift:
				pieces[i - width] = Piece.WELL_TIP
		elif ids[i] == 0x31:
			var body := WorldVisualRules.PALACE_BODY
			var start := Vector2i(i % width, i / width) + body.position
			if not Rect2i(0, 0, width, ids.size() / width).encloses(Rect2i(start, body.size)):
				continue
			for row in body.size.y:
				for col in body.size.x:
					pieces[(start.y + row) * width + start.x + col] = Piece.PALACE + row * body.size.x + col
	return pieces


static func material(part: int, x: int, y: int) -> int:
	match part:
		Piece.BLUE_L:
			if x >= BLUE_LEFT[y] and (y != 0 or x <= 7):
				return Surface.BLUE
		Piece.BLUE:
			if y > 0:
				return Surface.BLUE
		Piece.BLUE_R:
			if x <= GABLE_RIGHT[y] and (y != 0 or x >= 8):
				return Surface.BLUE if x <= BLUE_RIGHT[y] else Surface.WOOD
		Piece.RED_L:
			if x >= RED_LEFT[y] and (y != 0 or x <= 10):
				return Surface.RED
		Piece.RED:
			if y > 0:
				return Surface.RED
		Piece.RED_R:
			if x <= RED_GABLE[y] and (y != 0 or x >= 5):
				return Surface.RED if x <= RED_RIGHT[y] else Surface.WOOD
		Piece.FRONT_L:
			if x >= WALL_LEFT[y]:
				return _front(y)
		Piece.FRONT:
			return _front(y)
		Piece.FRONT_R:
			if x <= mini(13, 22 - y):
				return _front(y) if x < 7 else Surface.WOOD
		Piece.DOOR:
			return Surface.DOOR
		Piece.WELL, Piece.RAISED_WELL, Piece.WELL_TIP:
			if part != Piece.WELL:
				y += WorldVisualRules.WELL_LIFT
			if part == Piece.WELL_TIP:
				y -= 16
			if y >= 0 and y < 16 and x >= WELL_LEFT[y] and x < WELL_END[y]:
				return Surface.WELL
		_:
			if part >= Piece.PALACE:
				var offset := part - Piece.PALACE
				var width := WorldVisualRules.PALACE_BODY.size.x
				return _palace((offset % width) * 16 + x, (offset / width) * 16 + y)
	return Surface.GROUND


## 主线拼图和时空错乱的整城图共用二代城镇图集。落地旧影用同一格院土补齐。
static func trim_shadows(library: Image, town: Vector2i) -> void:
	var dirt := town + Vector2i(6, 2) * 16
	for tile in [0x1d, 0x1e, 0x0e, 0x1f, 0x24, 0x2b, 0x33]:
		var base := town + Vector2i(tile & 15, tile >> 4) * 16
		for y in 16:
			for x in 16:
				var clear := false
				match tile:
					0x1d: clear = material(Piece.FRONT_R, x, y) == Surface.GROUND
					0x1e, 0x0e: clear = true
					0x1f: clear = y >= 12 and x >= 11
					_:
						var row := 3 if tile == 0x24 else (2 if tile == 0x33 else 1)
						clear = material(Piece.PALACE + row * 6 + 5, x, y) == Surface.GROUND
				if clear:
					var pos := Vector2i(x, y)
					library.set_pixelv(base + pos, library.get_pixelv(dirt + pos))


static func _front(y: int) -> int:
	return Surface.PLASTER if y >= 3 and y <= 6 else Surface.FRAME


static func _palace(x: int, y: int) -> int:
	if y < 16:
		if x < UPPER_L[y] or x > UPPER_R[y] or (y < 3 and x > 19 and x < 74):
			return Surface.GROUND
		return Surface.EAVE if x > 76 + maxi(0, y - 8) else Surface.GOLD
	if y < 32:
		if x < 16 or x > (82 if y < 27 else [87,86,85,86,86][y - 27]):
			return Surface.GROUND
		# 二楼四根廊柱，末端两格是檐下的侧墙。
		if y >= 17 and y <= 30 and (x < 21 or x in range(32, 37) or x in range(48, 53) or x in range(73, 78)):
			return Surface.POST
		if y >= 21 and y <= 29 and ((x >= 22 and x < 32) or (x >= 38 and x < 48) or (x >= 54 and x < 72)):
			return Surface.WINDOW
		return Surface.LACQUER
	if y < 48:
		var row := y - 32
		if x < LOWER_L[row] or x > LOWER_R[row]:
			return Surface.GROUND
		if row == 0 and x >= 16 and x < 74:
			return Surface.LACQUER
		return Surface.EAVE if x > 79 + maxi(0, row - 7) else Surface.GOLD
	if x < 3 or x > mini(93, 150 - y):
		return Surface.GROUND
	if y >= 49 and (x < 8 or x in range(24, 32) or x in range(48, 56) or x in range(81, 86)):
		return Surface.POST
	if ((x >= 8 and x < 24) or (x >= 56 and x < 80)) and y >= 51:
		return Surface.WINDOW
	return Surface.LACQUER
