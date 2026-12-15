extends RefCounted
## 只在烘焙时使用。按实际铺下的原件区分材质，同一阻挡格可能是柜面、圆凳或地面。
enum Piece { HOME, SHOP, SCREEN, STOOL, JAR, TEA, SHELF, DESK, BENCH, DISPLAY, GOODS,
	SHELF_L, SHELF_R, INN_DESK, BED_HEAD, BED, SHOP_STOOL, SHOP_JAR, SIGN }
const LONG_TABLE_ROOM := 13

const WHITE := 0xf8f8f8
const GOLD := 0xf7b400
const EARTH := 0xb15400
const DARK := 0x401800
const LIGHT := 0xffe000
const STRAW := 0xffda9a
const RED := 0xff6d47
const PINK := 0xff49df
const MINT := 0xb0ffff
const GREEN := 0x00882c
const JADE := 0x2eb878
const JAR_IDS := [0x15, 0x55]

# 土砖民宅用浅灰泥与暖陶地砖，店铺用青砖、靛青织毯与深色木板。
const PLASTER := [0xfff4d2, 0xeee4c9, 0xc8c1b3]
const STONE := [0xa3bac3, 0x8499aa, 0x62768c]
const MORTAR := [0x52627b, 0x3a4862, 0x2a3047]
const HOME := {
	WHITE: PLASTER, LIGHT: STONE, DARK: MORTAR,
	GOLD: [0xb97c53, 0xad704c, 0x985c43], EARTH: [0x996349, 0x905d46, 0x81503f],
}
const SHOP := {
	WHITE: [0xe0f0e8, 0xc6dadd, 0x9cb9c9], 0xe7d5c4: STONE, 0x525252: MORTAR,
	JADE: [0x468994, 0x3c7f8a, 0x356b80], GREEN: [0x32677b, 0x2e6074, 0x254d68],
	GOLD: [0x936554, 0x845449, 0x724039], EARTH: [0x704742, 0x623c3d, 0x513138],
}
const IVORY := [0xfff7cf, 0xf6e8c7, 0xd8c9b5]
const QUILT := [0xffffff, 0xf7fbff, 0xe6eef9]
const FOLD := [0xd9e1ec, 0xc5cfde, 0xa2afc2]
const BRASS := [0xffdd77, 0xf3a938, 0xb56321]
const LACQUER := [0xbc4c30, 0x922a25, 0x691926]
const TIMBER := [0x783329, 0x57232a, 0x36192a]
const HONEY := [0xf7bb65, 0xd88442, 0xaa4728]
const GLAZE := [0xc5f5da, 0x79d5c5, 0x4ca6a6]
const GLAZE_SHADE := [0x328b90, 0x246478, 0x153c5a]
const SEAT_TOP := [0xffc664, 0xe28a38, 0xb34626]
const SEAT_SIDE := [0xaa3f29, 0x782329, 0x511d29]
const COUNTER := {STRAW: HONEY, GOLD: BRASS, EARTH: TIMBER}
const WOOD := {STRAW: HONEY, GOLD: LACQUER, EARTH: TIMBER}
const SILVER := [0xf0feff, 0xc1e1f1, 0x839bc1]
const SILK := [0xff6862, 0xd82543, 0x921534]
const INDIGO := [0x5586d2, 0x315da9, 0x24356f]
const TRADE := [0x55aadc, 0x2864ac, 0x223b69]
const SIGN_FRAME := [0x985028, 0x692826, 0x3d1d28]
# 07/1f 圆凳和 08/12 货样与背景共享源色，左右边界只覆盖原件。
const SEAT_L := [1,2,1,1,1,1,1,1,1,1,1,2,4]
const SEAT_R := [0,8,9,9,9,9,9,9,8,9,9,8,6]
# 凳面到凳脚的整体外轮廓含一圈描边。民居的原件比店铺向右移一像素。
const STOOL_LEFT := [3,1,0,0,0,0,0,0,0,0,0,1,2,3,4]
const STOOL_RIGHT := [8,9,10,10,10,10,10,10,10,10,10,9,8,8,7]
const GOODS_L := [5,5,4,3,2,1,1,1,1,3,5,7,8,9]
const GOODS_R := [9,9,9,10,12,12,13,11,10,10,9,9,8,9]


## 07 是商店，08 是带商品的柜面，13 是民宅。只记录覆盖基础墙地色板的部件。
static func furniture(bank: int, tile: int) -> int:
	# 客栈、民居的床沿用同一原画，只有源调色板不同。
	if tile == 0x2a: return Piece.BED_HEAD
	if tile == 0x2b: return Piece.BED
	if bank == 0x13:
		match tile:
			0x1b, 0x1c, 0x1d: return Piece.SCREEN
			0x1e: return Piece.STOOL
			0x20: return Piece.JAR
			0x28: return Piece.TEA
			0x36, 0x37: return Piece.SHELF
		return Piece.HOME
	if bank == 0x08:
		if tile == 0x10: return Piece.DISPLAY
		if tile == 0x12: return Piece.GOODS
	match tile:
		0x16: return Piece.SHOP_JAR
		0x18, 0x19, 0x1a: return Piece.DESK
		0x1b, 0x1c, 0x1d, 0x1e: return Piece.BENCH
		0x1f: return Piece.SHOP_STOOL
		0x27: return Piece.SHELF_L
		0x29: return Piece.SHELF_R
	return Piece.SHOP


static func shade(piece: int, c: int, tone: int, x: int, y: int) -> int:
	if c == 0:
		return c
	var table := SHOP if piece in [Piece.SHOP, Piece.SHOP_JAR, Piece.SHOP_STOOL] else HOME
	match piece:
		Piece.SCREEN:
			if c == WHITE: return BRASS[tone] if y < 5 else IVORY[tone]
			return GLAZE[tone] if c == JADE else GLAZE_SHADE[tone]
		Piece.STOOL:
			# 右下三个散点是凳子周围的地纹，不能抬成坐面。
			if c == MINT: return SEAT_TOP[tone]
			if c == RED: return SEAT_SIDE[tone] if y <= 12 else HOME[GOLD][tone]
		Piece.SHOP_STOOL:
			if c == WHITE: return BRASS[tone]
			if y < SEAT_L.size() and x >= SEAT_L[y] and x <= SEAT_R[y]:
				return LACQUER[tone] if c == JADE else TIMBER[tone]
		Piece.JAR, Piece.SHOP_JAR:
			# 两套陶罐轮廓相同。底色只参与计算明暗，合成时由实际地面替换。
			if c != EARTH:
				var lit := c == WHITE or c == STRAW
				if y <= 5 and x >= 2 and x <= 10:
					return IVORY[tone] if lit else GLAZE_SHADE[tone]
				return GLAZE[tone] if lit else GLAZE_SHADE[tone]
		Piece.TEA:
			# 13/28 左上角的瓶颈、瓶腹和桌面共用黄白两色。投在右下方的影子仍属木面。
			if y == 0 and x in [2, 3, 4]:
				return GLAZE_SHADE[2] if x == 3 else IVORY[0]
			if (y in [1, 2] and x >= 2 and x <= 4) or (y in [3, 4, 5] and x >= 1 and x <= 5):
				if c == DARK: return GLAZE_SHADE[2]
				if c == WHITE: return SILVER[0]
				return GLAZE[1] if x == 4 or y == 5 else GLAZE[0]
			if c == WHITE: return HONEY[tone]
			if c == LIGHT: return BRASS[tone] if y == 10 else LACQUER[tone]
			return TIMBER[tone]
		Piece.SHELF:
			if c == MINT: return HONEY[tone] if y < 5 else BRASS[tone]
			if c == RED: return LACQUER[tone]
			if y > 4: return TIMBER[tone]
		Piece.SHELF_L, Piece.SHELF_R:
			if y < 4: return HONEY[tone] if y < 3 else BRASS[tone]
			var inside := x > 3 if piece == Piece.SHELF_L else x < 11
			if inside and y not in [8, 14]:
				return IVORY[tone] if c == GOLD else GLAZE_SHADE[tone]
			return HONEY[tone] if c == GOLD else LACQUER[tone]
		Piece.DESK, Piece.DISPLAY, Piece.GOODS:
			# 陈列品与柜台共用源色。中间一格只取商品本身，金边与左右柜角相接。
			if piece == Piece.DISPLAY:
				if c == WHITE: return SILVER[tone]
				if y == 7 and (x < 9 or x >= 14): return BRASS[tone]
				if c == EARTH and ((y in [1, 2, 5, 6] and x >= 10 and x <= 12) or y == 3):
					return INDIGO[tone]
			elif piece == Piece.GOODS:
				if c == WHITE: return IVORY[tone]
				if y < GOODS_L.size() and x >= GOODS_L[y] and x <= GOODS_R[y]:
					return SILK[tone] if c in [STRAW, GOLD] else LACQUER[tone]
				if y == 7: return BRASS[tone]
				if y == 8: return HONEY[tone]
			table = COUNTER
		Piece.BENCH:
			table = WOOD
		Piece.INN_DESK:
			if c == WHITE: return BRASS[tone]
			return SILK[tone] if c == PINK else TIMBER[tone]
		Piece.BED_HEAD, Piece.BED:
			var pillow := piece == Piece.BED_HEAD and x < 9
			if y >= 14 or (pillow and y >= 12): return TIMBER[tone]
			if pillow: return IVORY[tone] if c == WHITE else HONEY[tone]
			if c == WHITE: return QUILT[tone]
			return FOLD[tone] if c in [PINK, JADE] else TIMBER[tone]
		Piece.SIGN:
			match c:
				0x525252: return SIGN_FRAME[tone]
				0xbc1900: return LACQUER[tone]
				0x3cabff: return TRADE[tone]
				JADE: return GLAZE_SHADE[tone]
				0xf7b400: return BRASS[tone]
				0xf8ed88, WHITE, 0xffffff: return IVORY[tone]
	return table[c][tone] if table.has(c) else c
