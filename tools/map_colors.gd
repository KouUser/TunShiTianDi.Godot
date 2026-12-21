extends RefCounted
## 接好山脊、屋檐和水岸后，按材质给原像素分色。仅用于地图烘焙，运行时不逐像素处理。
## 每个源色的三档颜色依次是受光边、固有色和背光边。角色与界面的色板独立。

enum Scene { FIELD, ROOM, CAVE, HALL, CAMP, TOWN, RUIN, VILLAGE, CELL }
enum Part { BASE, ROOF, TILE, FACADE, RAMPART, GATE, PEAK, PINES, SNOW, PLANK, LOOT, LADDER, SOIL = 13,
	ROOF_LEFT, ROOF_RIGHT, GABLE, HUT_DOOR, HUT_END, BOULDER, RED_FLOOR, HAMLET_L, HAMLET_R,
	TOWER_L, TOWER_M, TOWER_R, WALL_L, WALL_R, ART }
const Town := preload("res://tools/town_art.gd")
const Hall := preload("res://tools/palace_colors.gd")
const Room := preload("res://tools/room_colors.gd")
const OUTPUT := "res://assets/tilesets/colored/"
const SIZE := 16
const STRIDE := SIZE + 2
const INK := 0x000000
const WHITE := 0xf8f8f8
const LIME := 0x75e300
const LEAF := 0x038c00
const GOLD := 0xf7b400
const EARTH := 0xb15400
const DARK := 0x401800
const STRAW := 0xffda9a
const WALL := WorldVisualRules.TOWN_WALLS

const PAVING := {
	0xe7d5c4: [0xe2d7c0, 0xcabea8, 0xa59c91], 0x525252: [0x736765, 0x736765, 0x514b51],
	WHITE: [0xffebc6, 0xf3dbb4, 0xd3af87], STRAW: [0xffdc94, 0xf1bd79, 0xc78150],
	GOLD: [0xd6a463, 0xd6a463, 0xcd955e], EARTH: [0xb07b4e, 0xa56b44, 0x885138],
	DARK: [0x7e5036, 0x6d412f, 0x492c29], 0xff49df: [0xe76a7a, 0xae3549, 0x802746],
	0xffc3ff: [0xffdaa4, 0xfbbd80, 0xe88861],
}
const ROOF := {
	WHITE: [0xc4f4e4, 0x93e0d8, 0x62baca], GOLD: [0x4698b0, 0x2a7796, 0x1c5578],
	EARTH: [0x295279, 0x1c385d, 0x15223f], STRAW: [0x4698b0, 0x2a7796, 0x1c5578],
}
# 楼桑村 50/51/52 的斜檐与城中不同。
const HUT_TILE_LEFT := [6,6,6,6,5,5,4,4,4,3,3,2,2,1,0,0]
const HUT_TILE_RIGHT := [10,10,10,9,9,9,8,8,8,7,7,6,6,6,5,5]
const HUT_GABLE_RIGHT := [10,11,11,12,12,13,14,15,14,13,13,13,13,13,13,13]
const TILE := {
	WHITE: [0xffd28b, 0xffa45b, 0xf57638], GOLD: [0xef6632, 0xcd4124, 0x9f251e],
	EARTH: [0x992526, 0x741a25, 0x470f21],
}
# 同一间屋的灰泥、窗棂、横梁与门框须分别着色。井、桥和背光山墙仍用原木色。
const PLASTER := {
	WHITE: Room.IVORY, GOLD: [0x78b2b3, 0x48818a, 0x295266],
	EARTH: [0x8c3825, 0x6d2726, 0x471927],
}
const FRAME := {
	GOLD: Room.HONEY, STRAW: Room.HONEY, EARTH: Room.TIMBER, WHITE: Room.IVORY,
}
const DOOR := {
	WHITE: [0xffcc78, 0xff9751, 0xea612d], GOLD: Room.LACQUER, STRAW: Room.LACQUER,
	EARTH: Room.TIMBER,
}
const GLAZE := {
	WHITE: [0xfffdbe, 0xffef66, 0xffdc21], GOLD: [0xfff737, 0xffdc09, 0xffb206],
	EARTH: [0xffb813, 0xf18a04, 0xb95508], INK: [0x933b0d, 0x682109, 0x421612],
}
const RED_POST := {
	WHITE: [0xff8c56, 0xff5b2e, 0xff351e], GOLD: [0xff371d, 0xf91613, 0xcf0910],
	EARTH: [0xc91018, 0x9e0711, 0x670819], INK: [0x630911, 0x480611, 0x300718],
}
const VERMILION := {
	WHITE: [0xffe789, 0xffc037, 0xff9e1b], GOLD: [0xf7421c, 0xd91c16, 0xa90b15],
	EARTH: [0xad1818, 0x760c1a, 0x4c0b1d],
}
const LATTICE := {
	WHITE: [0xfff5c8, 0xffdf99, 0xeeb86a], GOLD: [0xc16c3a, 0x92372a, 0x632032],
	EARTH: [0x41666d, 0x294658, 0x18243a],
}
const EAVE := {
	WHITE: [0xfff68a, 0xffdd27, 0xffb512], GOLD: [0xffcb13, 0xea9507, 0xc0640b],
	EARTH: [0xdd7a0c, 0xac4409, 0x84270d], INK: [0x642510, 0x43171a, 0x311520],
}
const WOOD := {
	WHITE: [0xffedcb, 0xf9e5bc, 0xdcb187], GOLD: [0xea9d52, 0xd17a39, 0xb74e2a],
	EARTH: [0xa8442c, 0x87322a, 0x582425], STRAW: [0xe29c55, 0xc47740, 0x914333],
	DARK: [0x69412d, 0x54352c, 0x392327],
}
const RAMPART := {
	WHITE: [0xd4e3da, 0xbed0cb, 0x98aeaf], 0x18e2e5: [0x91abaf, 0x7f969f, 0x5e7787],
	0x0072a4: [0x4a6375, 0x42576e, 0x334157],
}
const ROCK := {
	WHITE: [0xd8e3dc, 0xb4c6c5, 0x879eac], 0x525252: [0x718399, 0x596580, 0x46506c],
	INK: [0x38425d, 0x2b334c, 0x20283f], GOLD: [0xffcc72, 0xe69945, 0xbf6234],
	EARTH: [0xb96635, 0x914527, 0x602d24],
}
const FIELD := {
	WHITE: [0xffedca, 0xf8deb5, 0xd8b987], 0x525252: [0x758398, 0x44536a, 0x2a344e],
	STRAW: [0xeecd94, 0xeecd94, 0xd7aa70], EARTH: [0xbd8755, 0x995336, 0x723633],
	GOLD: [0xe6a654, 0xd28342, 0xb85533],
}
const ROOM := {
	WHITE: [0xffefd3, 0xedcfaa, 0xc39e7d], 0xe7d5c4: [0xeac498, 0xd4a37e, 0xb8805d],
	0x525252: [0x875241, 0x71493f, 0x503331], 0xffe000: [0xd79c5c, 0xc7884d, 0xa66a40],
	GOLD: [0xc88754, 0xb47449, 0x95543c], EARTH: [0x995d41, 0x94553c, 0x784034],
	DARK: [0x653c34, 0x573532, 0x40272c], STRAW: [0xffdb8e, 0xefae58, 0xbe6836],
	0x00882c: [0x4e887b, 0x3e756e, 0x305964], 0x2eb878: [0x91b9a2, 0x6d9c84, 0x588475],
	0xff6d47: [0xf19c68, 0xcb5e42, 0x974039], 0xb0ffff: [0xffedcf, 0xe8dac2, 0xb2bfc2],
	0xff49df: [0xcf7370, 0xad4346, 0x812a35], 0x3cabff: [0x7ec0cb, 0x5396ad, 0x37608a],
}
const HALL := Hall.BASE
const BOULDER := {
	WHITE: [0xebe3cf, 0xc9c3b5, 0x9f9ca0], 0x525252: [0x908997, 0x696779, 0x4e4d63],
	INK: [0x3b384d, 0x2a293d, 0x1b192a],
}
const CAVE := {
	0xffe000: [0x9eac94, 0x798f88, 0x5f7475],
	0x102f00: [0x434b5e, 0x414a5c, 0x3b4355], 0x5b6a00: [0x73798a, 0x5b6779, 0x444959],
	0x004212: [0x355353, 0x294348, 0x1e333e], 0x00882c: [0x599070, 0x3f7165, 0x305161],
	0x038c00: [0x6d9567, 0x5e865a, 0x436556], 0xe7d5c4: [0xc4c5c4, 0x9fa5ac, 0x878b9b],
	GOLD: [0xa7a6ae, 0x868394, 0x63647c], EARTH: [0x68647b, 0x4e4d66, 0x383b54],
	DARK: [0x36354c, 0x282d42, 0x1e2036], 0xd70a68: [0xe07952, 0xb5463f, 0x83323c],
}
const CELL := {
	GOLD: [0x99a6ac, 0x7e858d, 0x555f71], EARTH: [0x727582, 0x595e71, 0x3c4156],
	DARK: [0x44495a, 0x3a3f50, 0x2b3044], 0xffe000: [0xb5cad0, 0x8eacb7, 0x718598],
	WHITE: [0xe4edf1, 0xb3d1df, 0x7e9aae], STRAW: [0xdebd86, 0xa8896f, 0x706060],
}
const CAMP := {
	WHITE: [0xffebbd, 0xf5d7a2, 0xe1ae71], GOLD: [0xd0904b, 0xb4713c, 0x985236],
	DARK: [0x6b412d, 0x593326, 0x3f2628], EARTH: [0xad734a, 0xad734a, 0xa96945],
	0x00882c: [0x367572, 0x316666, 0x294b5e], 0x2eb878: [0x689987, 0x599482, 0x497873],
	0xff49df: [0xba5f47, 0x973d36, 0x732731], 0xffc3ff: [0xeeae73, 0xda835a, 0xbd5744],
	0xd70a68: [0x802d33, 0x621f2a, 0x4b1b25], 0xf8ed88: [0xffdfa0, 0xf2c07e, 0xd28c47],
}
const VILLAGE := {
	WHITE: [0xffedcd, 0xf6e3c3, 0xdebe9e], STRAW: [0xfacd7e, 0xecad55, 0xc77834],
	EARTH: [0xb97f51, 0xb97f51, 0xb2784d], GOLD: [0xe7bb77, 0xe7bb77, 0xdeaf6a],
	DARK: [0x906041, 0x865539, 0x724536],
}
const THATCH := {
	STRAW: [0xffe492, 0xf9be46, 0xd38b25], EARTH: [0xb5681e, 0x95431d, 0x692421],
}
const ASH := 0x5b6a00
const RUIN_GROUND := [0x887567, 0x695955, 0xaa8e72]
const RUIN := {
	0x102f00: [0x5b4942, 0x493c3b, 0x382f33], GOLD: [0xc49162, 0xa77450, 0x865e48],
	INK: [0x362b2a, 0x201e26, 0x17171f], WHITE: [0xd4c09d, 0xb5a48e, 0x8e8177],
	0xe7d5c4: [0x9d9190, 0x7c7273, 0x625962], 0x525252: [0x534953, 0x443942, 0x302b35],
}
const LOOT := {
	GOLD: [0xffdf7d, 0xe2a047, 0xad5d31], EARTH: [0xbd6639, 0x8f402d, 0x602329],
	DARK: [0x60352e, 0x462730, 0x261d29], 0xffe000: [0xffec8f, 0xffc146, 0xd87a30],
	WHITE: [0xfff4d7, 0xe8dbbb, 0xb5aca6], 0x0072a4: [0x5d8799, 0x395e7c, 0x2b365c],
	0x18e2e5: [0xabe1dc, 0x72b7c1, 0x4494aa],
}

const PALETTES := [FIELD, ROOM, CAVE, HALL, CAMP, PAVING, RUIN, VILLAGE, CELL]
var cache := {}

const CAVERNS := preload("res://tools/fc2_caverns.gd")


## 拼好的整页和可独立替换的图块共用色表。取一圈邻居，避免在 16 像素格边缘画假接缝。
func paint(image: Image, place: int, category: int, ids: PackedByteArray, cell := false,
		art_tiles := PackedByteArray()) -> void:
	var scene := scene_for(place, category, cell)
	var margin := TerrainPage.wall_margin(place, category) if place >= 0 else 0
	var grid := image.get_size() / SIZE
	var parts := PackedByteArray()
	parts.resize(grid.x * grid.y)
	for i in ids.size():
		parts[i + margin * grid.x] = _part(scene, ids[i], place < 0)
		# 洛阳废宅的 0x58 与 0x98 同纹异色，只把地砖的金色花纹换成朱红。
		if place == 0x22 and ids[i] == 0x58:
			parts[i + margin * grid.x] = Part.RED_FLOOR
	if scene == Scene.VILLAGE:
		for i in ids.size():
			if ids[i] in [0x35, 0x36]:
				for dx in range(-2, 2):
					parts[i - grid.x + dx] = [Part.ROOF_LEFT, Part.ROOF, Part.ROOF, Part.ROOF_RIGHT][dx + 2] \
							if ids[i] == 0x35 else Part.TILE
					parts[i + dx] = [Part.FACADE, Part.FACADE, Part.HUT_DOOR, Part.HUT_END][dx + 2]
	if scene == Scene.TOWN and place >= 0:
		var pieces := Town.layout(ids, grid.x)
		for i in pieces.size():
			if pieces[i] != Town.Piece.NONE:
				parts[i + margin * grid.x] = Part.ART + pieces[i]
	elif scene in [Scene.HALL, Scene.ROOM] and not art_tiles.is_empty():
		# 殿堂模板不含上缘，民居家具跟随拼图坐标，已含墙顶。
		var offset := margin * grid.x if scene == Scene.HALL else 0
		for i in art_tiles.size():
			parts[i + offset] = Part.ART + art_tiles[i]
	image.convert(Image.FORMAT_RGBA8)
	var padded := Image.create_empty(image.get_width() + 2, image.get_height() + 2, false, Image.FORMAT_RGBA8)
	padded.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ONE)
	for y in grid.y:
		for x in grid.x:
			var profile := scene
			var part := int(parts[y * grid.x + x])
			if category == -1:
				profile = _bank_scene(y)
				var slot := (y * SIZE - WorldVisualRules.WORLD_SNOW_RIM) + x
				if slot >= 0 and slot < WorldVisualRules.WORLD_SNOW_TILES.size():
					profile = Scene.FIELD
					part = _part(profile, WorldVisualRules.WORLD_SNOW_TILES[slot])
					if part == Part.BASE:
						part = Part.SNOW
			var start := Vector2i(x, y) * SIZE
			if profile == Scene.TOWN and part == Part.SOIL:
				profile = Scene.VILLAGE
				part = Part.BASE
			var key := Vector2i(profile, part)
			if not cache.has(key):
				cache[key] = {}
			var pieces: Dictionary = cache[key]
			var source := padded.get_region(Rect2i(start, Vector2i(STRIDE, STRIDE)))
			# 原件的边缘不受相邻物件变色影响。民居铺面取自身平铺邻色，柜台与家具单独收边。
			if profile == Scene.ROOM and part >= Part.ART:
				_isolate(source, category, -1, part - Part.ART in [Room.Piece.HOME, Room.Piece.SHOP])
			elif place < 0 or (profile == Scene.TOWN and part >= Part.ART):
				_isolate(source, category, y * grid.x + x if place < 0 else -1)
			var pixels := source.get_data()
			if not pieces.has(pixels):
				pieces[pixels] = _tile(source, profile, part)
			image.blit_rect(pieces[pixels], Rect2i(0, 0, SIZE, SIZE), start)
	if place < 0 and scene in [Scene.ROOM, Scene.CAVE, Scene.CAMP] and ids.has(1):
		_trim_chests(image)


## 独立图块不能读到图集里的其他物件。补景用地表会平铺，按自身首尾取邻色。
static func _isolate(source: Image, category: int, id: int, wrap := false) -> void:
	var repeat := wrap or (category == Scene.TOWN and id in [0x3a, 0x82, 0x83, 0xb9, 0xba]) \
			or (category == Scene.FIELD and id in [0x02, 0x54]) \
			or (category == Scene.CAMP and id == MapSceneryRules.PASS_SOIL)
	for i in STRIDE:
		source.set_pixel(i, 0, source.get_pixel(i, SIZE) if repeat else Color.TRANSPARENT)
		source.set_pixel(i, SIZE + 1, source.get_pixel(i, 1) if repeat else Color.TRANSPARENT)
		source.set_pixel(0, i, source.get_pixel(SIZE, i) if repeat else Color.TRANSPARENT)
		source.set_pixel(SIZE + 1, i, source.get_pixel(1, i) if repeat else Color.TRANSPARENT)


static func scene_for(place: int, category: int, cell: bool) -> int:
	if place == 127:
		return Scene.VILLAGE
	if place == 17:
		return Scene.CAVE
	if cell:
		return Scene.CELL
	return category


static func _bank_scene(row: int) -> int:
	match row * 16:
		WorldVisualRules.CAVE_RIM, WorldVisualRules.EARTH_RIM, \
				WorldVisualRules.CAVE_WALL_RIM, WorldVisualRules.EARTH_WALL_RIM:
			return Scene.CAVE
		WorldVisualRules.VILLAGE_BRIDGE_N, WorldVisualRules.VILLAGE_BRIDGE_S:
			return Scene.VILLAGE
		WorldVisualRules.RUINS_RIM:
			return Scene.RUIN
		WorldVisualRules.WORLD_RIM, WorldVisualRules.WORLD_SNOW_RIM:
			return Scene.FIELD
	return Scene.TOWN


static func _part(scene: int, id: int, overlay := false) -> int:
	if WorldVisualRules.is_chest(scene, id):
		return Part.LOOT if overlay else Part.SOIL
	if id == 1 and scene == Scene.HALL:
		return Part.LOOT
	match scene:
		Scene.FIELD:
			if id in WorldVisualRules.WORLD_PEAKS or id == TimeRiftMap.RUBBLE:
				return Part.PEAK
			match id:
				0x0c, 0x56: return Part.TOWER_L
				0x0d: return Part.TOWER_M
				0x11, 0x58: return Part.TOWER_R
				0x0e, 0x57: return Part.WALL_L
				0x0f, 0x5c: return Part.GATE
				0x10: return Part.WALL_R
			if id in [0x2c, 0x2d]:
				return Part.HAMLET_L if id == 0x2c else Part.HAMLET_R
			if id in [0x06, 0x39, 0x53]:
				return Part.PINES
			if id == 0x54:
				return Part.SNOW
			if id in [0x0a, 0x0b, 0x5a]:
				return Part.PLANK
		Scene.CAMP:
			if id == 0x60 and not overlay:
				return Part.PLANK
		Scene.TOWN:
			if id in WALL:
				return Part.RAMPART
			var piece := Town.piece(id)
			if piece != Town.Piece.NONE:
				return Part.ART + piece
			if id in [0x82, 0x83]:
				return Part.SOIL
		Scene.VILLAGE:
			if id == 0x7d:
				return Part.PLANK
		Scene.CAVE:
			if overlay and id in [0xdb, 0xb8]:
				return Part.BOULDER
			if id in CAVERNS.STAIRS:
				return Part.LADDER
			if id in HdTerrain.CAVE_FLOOR:
				return Part.SOIL
		Scene.CELL, Scene.HALL, Scene.ROOM:
			if scene == Scene.ROOM and id in [0x50, 0x51, 0x52, 0x53]:
				return Part.ART + Room.Piece.SIGN
			if id == 0x03:
				return Part.LADDER
	return Part.BASE


static func _hut_part(part: int, x: int, y: int) -> int:
	if part == Part.ROOF_RIGHT:
		if x > HUT_GABLE_RIGHT[y] or (y == 0 and x < 9):
			return Part.BASE
		if x > HUT_TILE_RIGHT[y]:
			return Part.GABLE
	elif y == 0 or (part == Part.ROOF_LEFT and x < HUT_TILE_LEFT[y]):
		return Part.BASE
	return Part.ROOF


const MATERIALS := {
	Town.Surface.GROUND: PAVING, Town.Surface.BLUE: ROOF, Town.Surface.RED: TILE,
	Town.Surface.WOOD: WOOD, Town.Surface.GOLD: GLAZE, Town.Surface.LACQUER: VERMILION,
	Town.Surface.WINDOW: LATTICE, Town.Surface.EAVE: EAVE, Town.Surface.WELL: WOOD,
	Town.Surface.POST: RED_POST,
	Town.Surface.PLASTER: PLASTER, Town.Surface.FRAME: FRAME, Town.Surface.DOOR: DOOR,
}


static func _tile(source: Image, scene: int, part: int) -> Image:
	var result := source.get_region(Rect2i(1, 1, SIZE, SIZE))
	var pixels := PackedInt32Array()
	pixels.resize(STRIDE * STRIDE)
	var has_ink := false
	var white_brick := false
	var blue_brick := false
	for y in STRIDE:
		for x in STRIDE:
			var color := source.get_pixel(x, y)
			pixels[y * STRIDE + x] = (color.to_rgba32() >> 8) if color.a > 0 else -1
			if scene == Scene.TOWN and x > 0 and y > 0 and x <= SIZE and y <= SIZE:
				match pixels[y * STRIDE + x]:
					INK: has_ink = true
					WHITE: white_brick = true
					0x18e2e5: blue_brick = true
	# 城墙会跨格，但只用当前格判断砖面。邻格的白石会把桥下明水误判为灰砖。
	if scene == Scene.TOWN and not has_ink and white_brick and blue_brick:
		part = Part.RAMPART
	var blue_roof := part in [Part.ROOF_LEFT, Part.ROOF, Part.ROOF_RIGHT]
	for y in SIZE:
		for x in SIZE:
			var i := (y + 1) * STRIDE + x + 1
			var c := pixels[i]
			if c < 0:
				continue
			# 石阵的草底只用一档绿。保留石缝和底沿的黑色，露出洞内原有地面。
			if part == Part.BOULDER and c == LEAF:
				result.set_pixel(x, y, Color.TRANSPARENT)
				continue
			var n := pixels[i - STRIDE]
			var s := pixels[i + STRIDE]
			var w := pixels[i - 1]
			var e := pixels[i + 1]
			var material := _hut_part(part, x, y) if blue_roof else part
			var rgb := _shade(scene, material, c, n if n >= 0 else c, w if w >= 0 else c,
					s if s >= 0 else c, e if e >= 0 else c, x, y)
			if rgb != c:
				result.set_pixel(x, y, Color.hex((rgb << 8) | result.get_pixel(x, y).a8))
	return result


static func pixel_tone(c: int, n: int, w: int, s: int, e: int) -> int:
	var lit := (n != c and s == c) or (w != c and e == c and n == c)
	var shade := (s != c and n == c) or (e != c and w == c and s == c)
	return 0 if lit else (2 if shade else 1)


## 大地图的村庄小图由两格拼成。按完整 32×16 的坐标分开茅顶、青瓦、灰泥和门框。
static func _hamlet(c: int, x: int, y: int) -> int:
	const TILES := [0xa0e3ea, 0x4e9ebe, 0x2c6b94, 0x1c385d, 0x14203d]
	if c == LIME:
		return 0x99c661
	if (y < 4 and x < 10) or (y == 4 and x < 3):
		return 0x779e51
	if y >= 4 and y <= 9 and x < 11:
		if c == STRAW:
			return THATCH[STRAW][0]
		if c == EARTH:
			return 0xd88826 if x < 7 else 0xa75321
		return Room.TIMBER[2] if y != 9 else Room.LACQUER[1]
	if y <= 8:
		if c == STRAW:
			return TILES[0 if y < 5 else 1]
		if c == EARTH:
			return TILES[2 if y < 7 else 3]
		return TILES[4]
	if y == 9 or (y == 10 and x < 11) or y == 15:
		return Room.LACQUER[0] if c == EARTH else Room.TIMBER[2]
	if x >= 24:
		if c == EARTH:
			return Room.LACQUER[0] if y <= 10 else Room.LACQUER[1]
		return Room.TIMBER[1 if y < 13 else 2]
	if c == STRAW:
		return Room.IVORY[0 if x < 10 else 1]
	if c == EARTH:
		return Room.HONEY[0] if x in [4, 6] else Room.LACQUER[0]
	return 0x17182a if x >= 19 and x <= 21 else Room.TIMBER[1]


# 大地图城池为三列两行。草地和雪地共用楼身，窗孔的绿色来自原图草底色。
static func _world_city(part: int, c: int, x: int, y: int) -> int:
	if part in [Part.TOWER_L, Part.TOWER_M, Part.TOWER_R]:
		var column := x + (part - Part.TOWER_L) * SIZE
		if y == 12 and column >= 19 and column <= 26 and c == LIME:
			return 0xf4dcab
		if y < 9:
			if c == WHITE:
				return 0xb9ada0 if y < 2 else 0x998980
			if c == INK:
				return 0x382a31 if y < 7 else 0x261e29
			return 0x68534b if y < 5 else 0x50403e
		if y < 15:
			if c == WHITE:
				return 0xe3d4bc
			if c == INK:
				return 0x382330 if y in [9, 14] or column >= 33 else 0x693827
			return 0x995731 if column < 33 else 0x503633
	# 浅灰石墙沿右侧转暗，门券与两边的砖面连续。
	var side := part == Part.WALL_R and x >= 9
	if c == WHITE:
		return 0x99959c if side else 0xe3ded9
	if c == INK:
		if part == Part.GATE and x >= 4 and x <= 10 and y >= 6:
			return 0x1e1823
		return 0x504853 if side else 0x736e79
	return 0x736b70 if side else 0xa29c9c


static func _shade(scene: int, part: int, c: int, n: int, w: int, s: int, e: int, x: int, y: int) -> int:
	if scene == Scene.FIELD and (part == Part.GATE or (part >= Part.TOWER_L and part <= Part.WALL_R)):
		# 图块外沿的地表点与屋瓦共用灰色。按轮廓分开，避免雪地上出现棕色碎点。
		if c == 0x525252:
			const LEFT := [15,15,14,8,8,8,9,10,10,11,13,13,11,10,9,8]
			const RIGHT := [2,8,8,8,8,7,7,7,7,7,11,11,12,12,12,13]
			if (part == Part.TOWER_L and x < LEFT[y]) or (part == Part.TOWER_R and x >= RIGHT[y]) \
					or (part == Part.WALL_L and x < 6 - y / 5) \
					or (part == Part.WALL_R and x >= 13 and y < 3):
				return 0xafc6d6 if 0xffffff in [n, w, s, e] else 0x779e51
		if c in [WHITE, INK, 0x525252] or (part == Part.TOWER_M and c == LIME):
			return _world_city(part, c, x, y)
	if part == Part.HAMLET_L or part == Part.HAMLET_R:
		return _hamlet(c, x + (16 if part == Part.HAMLET_R else 0), y)
	var tone := pixel_tone(c, n, w, s, e)
	var table: Dictionary = PALETTES[scene]
	if part == Part.BOULDER:
		return BOULDER[c][tone]
	if part == Part.RED_FLOOR and c == GOLD:
		return [0xff5840, 0xec291c, 0xb51016][tone]
	if part >= Part.ART:
		if scene == Scene.HALL:
			return Hall.shade(part - Part.ART, c, tone, x, y)
		if scene == Scene.ROOM:
			return Room.shade(part - Part.ART, c, tone, x, y)
		var mat := Town.material(part - Part.ART, x, y)
		table = MATERIALS[mat]
		if table.has(c):
			return table[c][tone]
	# 屋瓦和山墙共用原色，按轮廓选色，邻色只决定亮暗。
	if part == Part.ROOF or part == Part.GABLE:
		if c == INK:
			return 0x181b29
		table = ROOF if part == Part.ROOF else WOOD
		return table[c][tone] if table.has(c) else c
	if scene in [Scene.FIELD, Scene.VILLAGE, Scene.TOWN, Scene.CAMP]:
		if c == LIME or c == LEAF:
			# 细草点和树梢共用绿色。只有相连的暗色、轮廓和高光参与树叶分色。
			if part == Part.SNOW or (c == LIME and part != Part.PINES and 0xffffff in [n, w, s, e]):
				return 0xafc6d6
			var dark := int(n == LEAF) + int(s == LEAF) + int(w == LEAF) + int(e == LEAF)
			var edge := INK in [n, w, s, e]
			if c == LEAF:
				if not edge and dark == 0 and part != Part.PINES:
					return 0x779e51
				return [0x46894e, 0x32724d, 0x235744][tone]
			if dark >= 2 or edge or part == Part.PINES:
				return [0xb2ce63, 0x85b743, 0x659e42][tone]
			return 0x99c661
		if c == 0xffffff:
			return 0xe5eff5
		if scene == Scene.VILLAGE and c in [0xff49df, 0xffc3ff]:
			if c == 0xffc3ff:
				return [0xffe5dd, 0xffc7c6, 0xf397a7][tone]
			return [0xf2849a, 0xdf5e80, 0xae405e][tone]
	if scene in [Scene.FIELD, Scene.CAMP]:
		if part == Part.PEAK:
			table = ROCK
		elif part == Part.PLANK:
			table = WOOD
	if scene == Scene.TOWN:
		if part == Part.RAMPART:
			table = RAMPART

	if scene == Scene.RUIN:
		# 4F 图页的灰土、炭末和焦梁共用一组颜色。孤立的小点属于地面，不参与立体投影。
		if c == ASH:
			return RUIN_GROUND[0]
		var ash := int(n == ASH) + int(s == ASH) + int(w == ASH) + int(e == ASH)
		if ash >= 3 and c in [INK, 0x102f00, GOLD]:
			return RUIN_GROUND[2 if c == GOLD else 1]
	if scene in [Scene.CAMP, Scene.VILLAGE]:
		# 降低重复地面碎点的对比，只保留相连的深色笔画。
		var soil := int(n == EARTH) + int(s == EARTH) + int(w == EARTH) + int(e == EARTH)
		if c in [INK, DARK] and soil >= 3:
			return 0x975e40 if scene == Scene.VILLAGE else 0x895437
		if c == GOLD and soil >= 2:
			return 0xd29b5e if scene == Scene.VILLAGE else 0xc58b53
		if c == EARTH and n == GOLD and s == GOLD and (w == GOLD or e == GOLD):
			return 0xc9945b if scene == Scene.VILLAGE else 0xa47451
		if scene == Scene.VILLAGE:
			if part == Part.PLANK or (part == Part.HUT_END and x >= 7):
				table = WOOD
			elif part == Part.HUT_DOOR:
				table = DOOR
			elif part in [Part.FACADE, Part.HUT_END]:
				table = PLASTER if y >= 4 and y <= 7 else FRAME
			if part == Part.TILE and (c != EARTH or STRAW in [n, s, e, w]):
				table = THATCH
	if scene == Scene.CAVE and part == Part.SOIL:
		if c == DARK:
			return 0x504556
		if c == INK and n in [0x102f00, DARK] and s == n:
			return 0x30364a
	if part in [Part.LOOT, Part.LADDER] and LOOT.has(c):
		table = LOOT
	if c == INK and not table.has(INK):
		# 室内画布外侧和门洞仍用纯黑。
		if scene in [Scene.ROOM, Scene.HALL, Scene.CELL, Scene.CAVE]:
			return INK
		return 0x181b29
	return table[c][tone] if table.has(c) else c


## 两帧共用箱身。按箱盖外缘裁切，保留与黑底连通的锁扣、横缝和箱内暗部。
static func _trim_chests(image: Image) -> void:
	for id in [1, 2]:
		var left: int = id * SIZE
		for y in SIZE:
			var inset := 1
			if y == 15 or (id == 1 and y < 2):
				inset = 8
			elif (id == 1 and y == 2) or (id == 2 and y in [0, 5, 6]):
				inset = 2
			image.fill_rect(Rect2i(left, y, inset, 1), Color.TRANSPARENT)
			image.fill_rect(Rect2i(left + SIZE - inset, y, inset, 1), Color.TRANSPARENT)
	# 掀开的顶边只有两颗包角钉。
	image.fill_rect(Rect2i(2 * SIZE + 3, 0, 10, 1), Color.TRANSPARENT)


## 补景、开箱、剧情变化和动画岸线由独立 TileMapLayer 叠加。源图仍供下次烘焙使用。
func overlays() -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var files := {WorldVisualRules.RIDGE_ATLAS: Scene.FIELD, WorldVisualRules.SHORE_ATLAS: -1}
	for category in 7:
		files[RomArt.MAP_ROOT + "maps_%d.png" % category] = category
	for path: String in files:
		var image := Image.new()
		if image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
			push_error("Cannot read " + path)
			return false
		if path == WorldVisualRules.RIDGE_ATLAS:
			image = outdoor_atlas(image)
		else:
			var ids := PackedByteArray()
			if path != WorldVisualRules.SHORE_ATLAS:
				var grid := image.get_size() / SIZE
				for i in grid.x * grid.y:
					ids.append(i)
			paint(image, -1, files[path], ids)
		if image.save_png(OUTPUT + path.get_file()) != OK:
			return false
	return true


# 图外的山和树与整图使用同一套原画、调色和邻接方法。只在烘焙时组合，运行时查表。
func outdoor_atlas(raw: Image) -> Image:
	var painter := preload("res://tools/fc2_map_sections.gd").new()
	var atlas := Image.create_empty(16 * SIZE, (WorldVisualRules.VILLAGE_BANK_ROW + 1) * SIZE,
			false, Image.FORMAT_RGBA8)
	var field := raw.duplicate() as Image
	var ids := PackedByteArray()
	ids.resize(64)
	ids.fill(MapSceneryRules.WORLD_MOUNTAIN)
	paint(field, -1, Scene.FIELD, ids)
	atlas.blit_rect(field, Rect2i(Vector2i.ZERO, field.get_size()), Vector2i.ZERO)

	# 汝南、晋都沿用城内石色，广宗的坡脚用城外雪地，不能露出大地图的白底。
	var city := raw.get_region(Rect2i(0, 0, 16 * SIZE, 2 * SIZE))
	city.blit_rect(raw, Rect2i(0, 2 * SIZE, 16 * SIZE, SIZE), Vector2i(0, SIZE))
	ids.resize(32)
	ids.fill(MapSceneryRules.TOWN_MOUNTAIN)
	paint(city, -1, Scene.TOWN, ids)
	atlas.blit_rect(city, Rect2i(Vector2i.ZERO, city.get_size()), Vector2i(0, WorldVisualRules.CITY_RIDGE_ROW * SIZE))
	var towns := Image.load_from_file(ProjectSettings.globalize_path(RomArt.MAP_ROOT + "maps_5.png"))
	var snow := towns.get_region(Rect2i(9 * SIZE, 11 * SIZE, SIZE, SIZE))
	paint(snow, -1, Scene.TOWN, PackedByteArray([MapSceneryRules.TOWN_SNOW]))
	var grass := PaletteDisplay.color(0x29)
	for x in atlas.get_width():
		for y in SIZE:
			var pixel := snow.get_pixel(x % SIZE, y) if raw.get_pixel(x, y) == grass else field.get_pixel(x, y)
			atlas.set_pixel(x, WorldVisualRules.CITY_SNOW_ROW * SIZE + y, pixel)

	# 各取 3×3 林地正中的一格，树梢、林腹和树脚均交由原有的松林拼接器处理。
	painter.size = Vector2i(3, 3)
	painter.canvas = Image.create_empty(3 * SIZE, 3 * SIZE, false, Image.FORMAT_RGBA8)
	painter.owned.resize(9)
	painter.ids.resize(9)
	var woods := Image.create_empty(16 * SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for links in 16:
		for i in 9:
			var dx := i % 3 - 1
			var dy := i / 3 - 1
			var forest := (dx == 0 or links & (1 if dx < 0 else 2)) and (dy == 0 or links & (4 if dy < 0 else 8))
			painter.ids[i] = MapSceneryRules.WORLD_FOREST if forest else 0
		painter.Terrain.pine_forest(painter, painter.WOODS)
		woods.blit_rect(painter.canvas, Rect2i(SIZE, SIZE, SIZE, SIZE), Vector2i(links * SIZE, 0))
	ids.resize(16)
	ids.fill(MapSceneryRules.WORLD_FOREST)
	paint(woods, -1, Scene.FIELD, ids)
	atlas.blit_rect(woods, Rect2i(Vector2i.ZERO, woods.get_size()), Vector2i(0, WorldVisualRules.WOODS_ROW * SIZE))
	for side: int in [4, 8]:
		var bank: Image = painter.motif(0x28, WorldVisualRules.VILLAGE_BANKS[side]).duplicate()
		paint(bank, -1, Scene.VILLAGE, PackedByteArray([0x3a]))
		painter.banks.trim_ledge(bank, Vector2i.ZERO, side, Color("181b29"))
		atlas.blit_rect(bank, Rect2i(0, 0, SIZE, SIZE), Vector2i(side, WorldVisualRules.VILLAGE_BANK_ROW) * SIZE)
	return atlas
