extends RefCounted
## 从完整地表提取透明立体件。抠图只在烘焙时进行，地面、动态水层和角色各用自己的纹理。
const Palette := preload("res://tools/map_colors.gd")
const Scene := Palette.Scene
const Town := Palette.Town
const Hall := Palette.Hall
const Caverns := Palette.CAVERNS
const TombColors := preload("res://tools/tomb_colors.gd")
const T := 16
const INK := 0x181b29
const WATER := [0x0040ff, 0x3cabff, 0x0072a4, 0x18e2e5]
const GRASS := [0x99c661, 0x779e51, 0xe5eff5, 0xafc6d6]
const LEAVES := [0x46894e, 0x32724d, 0x235744, 0xb2ce63, 0x85b743, 0x659e42]
const BLOSSOM := [0xffe5dd, 0xffc7c6, 0xf397a7, 0xf2849a, 0xdf5e80, 0xae405e]
const EARTH := [0xb97f51, 0xb2784d, 0x975e40, 0x865539, 0xd29b5e, 0x906041, 0x724536,
	0xe7bb77, 0xdeaf6a, 0xc9945b, 0xad734a, 0xa96945, 0x895437, 0xc58b53, 0xa47451]
const YARD := [0xd6a463, 0xcd955e, 0xb07b4e, 0xa56b44, 0x885138, 0x7e5036, 0x6d412f, 0x492c29]
enum Kind { NONE, TREE, LANDMARK, BUILDING, HUT, TENT, WRECK, STONE, INDOOR, CHEST, BRIDGE, COLUMN,
	STOOL, SHOP_STOOL, VILLAGE_TREE, PINE, NORTH_RAIL, SOUTH_RAIL, CAMP_EDGE, GROVE_NW, GROVE_NE, GROVE_SW, GROVE_SE,
	THRONE_BACK, BRAZIER, COUCH, COLUMN_TOP, RAMPART_EDGE, JAR, FIRE, STAND, SMALL_TABLE,
	SCREEN_LEFT, SCREEN_CENTER, SCREEN_RIGHT, LONG_LEFT, LONG_CENTER, LONG_RIGHT, TOWN_ART }
# 城镇以 TOWN_ART 加部件序号编码，陵墓用品沿用独立的高位阻挡编号，避免与青瓦重号。

# 岩洞 20/28 和土洞 47/4f 只有调色板不同。火星互不相连，盆口内部保留黑色，
# 铁架下原来的黑块、两腿之间的地纹都由当前地面接替。
const FIRE := [
	"................", "................", ".........#..#...", ".........#......",
	".........#..#...", ".....#.#.###....", ".....##.###.....", "...########.....",
	"..###########...", ".#############..", ".#############..", ".#############..",
	"..###########...", "..###########...", "..###########...", "..###########...",
]
const STAND := [
	"..###########...", "....#######.....", "......##.#......", ".....##..##.....",
	"....##....##....", "...##......##...", "..##........##..", ".##..........##.",
	".#............#.",
]

# 同一笔棕色既是帆布的背光褶皱，也是地面。沿每行的帐沿切分，避免把褶皱挖空。
# 大帐的 32 行、小帐的 16 行与哨楼的屋顶按原画尺寸取样，右端点包含在内。
const TENT_LEFT := [25,24,23,21,20,17,14,12,8,6,5,5,4,6,4,3,
	3,3,3,2,2,2,1,0,0,0,0,0,0,1,1,4]
const TENT_RIGHT := [27,29,32,34,36,39,43,47,51,52,52,53,53,54,54,55,
	56,56,57,58,58,59,60,61,60,59,58,57,56,54,51,47]
const FLY_LEFT := [10,10,9,9,9,8,8,8,7,7,7,6,6,6,5,5]
const FLY_RIGHT := [44,44,45,45,45,46,46,46,47,47,46,46,45,44,43,42]
const TOWER_LEFT := [8,7,5,4,3,2,1,0,0,0,1,1,1,1]
const TOWER_RIGHT := [9,10,11,12,13,14,14,13,13,13]


## 不把原图里画死在地上的黑色排线当成立体件。帆布、门洞与粮垛沿用原画，
## 贴地的旧影由材质一致的土面补齐，再由场景的日光按轮廓投影。
static func trim_camp(image: Image, structures: Array[Dictionary], soil: Image) -> void:
	for item in structures:
		var shape: String = item["name"]
		if shape not in ["open", "closed", "watch", "supplies"]:
			continue
		var rect: Rect2i = item["rect"]
		for y in rect.size.y:
			var left := 1
			var right := 0
			if shape == "open" and y < TENT_LEFT.size():
				left = TENT_LEFT[y]
				right = TENT_RIGHT[y]
			elif shape == "watch" and y < 31:
				left = TOWER_LEFT[y] if y < TOWER_LEFT.size() else 0
				right = TOWER_RIGHT[y] if y < TOWER_RIGHT.size() else 14
			elif shape in ["closed", "supplies"] and y < FLY_LEFT.size():
				left = FLY_LEFT[y]
				right = FLY_RIGHT[y]
			for x in rect.size.x:
				var pos := rect.position + Vector2i(x, y)
				var rgb := image.get_pixelv(pos).to_rgba32() >> 8
				var cargo := shape == "supplies" and (x >= 48 or (y >= 16 and (x < 16 or x >= 32)))
				if x >= left and x <= right:
					if rgb in EARTH:
						var shade := 0x74412f if shape == "watch" else 0xb47443
						image.set_pixelv(pos, Color.hex((shade << 8) | 255))
				elif not cargo:
					image.set_pixelv(pos, soil.get_pixelv(pos % soil.get_size()))


static func trim_huts(image: Image, ids: PackedByteArray, soil: Image) -> void:
	var width := image.get_width() / T
	for i in ids.size():
		if ids[i] not in [0x35, 0x36]:
			continue
		var start := Vector2i(i % width - 2, i / width - 1) * T
		var straw := ids[i] == 0x36
		# 黑色排线和侧墙共用了一格。沿檐角、墙柱和墙脚的斜边留下侧墙。
		for y in 32:
			var left := 3
			var right := mini(61, 55 + 31 - y)
			if y < T:
				left = [6,6,5,5,5,4,4,3,3,2,2,1,1,0,0,0][y] if straw else Palette.HUT_TILE_LEFT[y]
				right = 3 * T + Palette.HUT_GABLE_RIGHT[y]
			for x in 64:
				var pos := start + Vector2i(x, y)
				if x < left or x > right or (y == 0 and x < 57):
					image.set_pixelv(pos, soil.get_pixelv(pos % soil.get_size()))
				elif (image.get_pixelv(pos).to_rgba32() >> 8) in EARTH:
					# 青瓦已按瓦面轮廓分色，侧墙与柱脚不能再补成青色。
					image.set_pixelv(pos, Color("92522f") if straw else Color("87322a"))


## 整页烘焙和回归复算走同一道工序。拼接后的原件信息保留到抠图和分色全部结束。
static func paint_page(image: Image, painter, colors: Palette, place: int, category: int,
		ids: PackedByteArray, dungeon: bool) -> void:
	var hall := category == Scene.HALL and not dungeon
	var margin := TerrainPage.wall_margin(place, category)
	if hall:
		prepare_hall(image, ids, margin)
	var art_tiles := PackedByteArray()
	if hall:
		art_tiles = painter.interiors.hall_tiles
	elif category == Scene.ROOM and place != 17:
		art_tiles = painter.interiors.room_parts
	colors.paint(image, place, category, ids, dungeon, art_tiles)
	if category == Scene.CAVE or place == 17:
		_trim_steps(image, painter, colors, ids, false, margin)
		_place_torches(image, painter, ids)
	elif dungeon:
		_trim_steps(image, painter, colors, ids, true, margin)
	if category == Scene.ROOM and place != 17:
		_place_room_props(image, painter.interiors.prop_floors, art_tiles, colors, ids, place, margin)
	if category == Scene.TOWN:
		painter.banks.finish_land(image, place, ids, image.get_width() / T)
	var village := place == PlaceMap.LOU_SANG_PLACE
	if village or (category == Scene.CAMP and place not in TerrainPage.TENT_ROOMS):
		var soil := painter.motif(0x0f if village else 6, "1819/1918").duplicate() as Image
		colors.paint(soil, -1, Scene.VILLAGE if village else category, PackedByteArray([0x69, 0x69, 0x69, 0x69]))
		if village:
			trim_huts(image, ids, soil)
		else:
			trim_camp(image, painter.outposts.structures, soil)


## 斜梯每级宽四像素、高差两像素。原图上侧混入旧地纹，下侧带一片实心暗色。
## 井口有完整的方框，井内的黑色是纵深，不能套用斜梯轮廓。
static func _trim_steps(image: Image, painter, colors: Palette, ids: PackedByteArray,
		dungeon: bool, margin: int) -> void:
	var width := image.get_width() / T
	var earth := ids.has(0xd6)
	var floor_tile: Image
	for i in ids.size():
		if dungeon:
			if ids[i] != 0x03:
				continue
		elif ids[i] not in Caverns.STAIRS or ids[i] in Caverns.SHAFTS:
			continue
		if floor_tile == null:
			var bank := 0x11 if dungeon else (0x51 if earth else 4)
			var motif := "78" if dungeon else ("40" if earth else "18")
			floor_tile = painter.motif(bank, motif).duplicate()
			var floor_id := 0x78 if dungeon else (0xd6 if earth else 0xbe)
			colors.paint(floor_tile, -1, Scene.CELL if dungeon else Scene.CAVE, PackedByteArray([floor_id]))
		var cell := Vector2i(i % width, i / width)
		var right := not dungeon and (Caverns.stair_tile(painter, cell.x, cell.y, earth) & 1) == 1
		var pos := (cell + Vector2i(0, margin)) * T
		for x in T:
			var column := T - 1 - x if right else x
			var top := (column / 4) * 2
			var bottom := top + (8 if dungeon else 9)
			# 洞窟每级只有三列是踏面，第四列接下一级。末级外侧整列是地纹。
			if not dungeon and column % 4 == 3:
				top = bottom if column == T - 1 else top + 2
			if top > 0:
				image.blit_rect(floor_tile, Rect2i(x, 0, 1, top), pos + Vector2i(x, 0))
			image.blit_rect(floor_tile, Rect2i(x, bottom, 1, T - bottom), pos + Vector2i(x, bottom))


## 在地面完成分色后再放火盆，保证透过支架看到的是这一格原有的岩屑和地纹。
static func _place_torches(image: Image, painter, ids: PackedByteArray) -> void:
	var cells := HdLighting.torch_positions(ids, image.get_size() / T)
	if cells.is_empty():
		return
	var earth := ids.has(0xd6)
	var source: Image = painter.motif(0x51, "47/4f") if earth else painter.motif(4, "20/28")
	var colored := Palette.cave_torch(source)
	var rect := Rect2i(0, 0, T, T)
	var flame := extract(colored.get_region(rect), Kind.FIRE)
	var stand := extract(colored.get_region(Rect2i(0, T, T, T)), Kind.STAND)
	for cell in cells:
		image.blit_rect_mask(flame, flame, rect, cell * T)
		image.blit_rect_mask(stand, stand, rect, (cell + Vector2i.DOWN) * T)


## 凳脚、罐沿与地面共用黑色。桌下与屏风边角要露出摆放家具前的木板或地毯。
static func _place_room_props(image: Image, floors: Dictionary, parts: PackedByteArray,
		colors: Palette, ids: PackedByteArray, place: int, margin: int) -> void:
	var width := image.get_width() / T
	var rect := Rect2i(0, 0, T, T)
	var roles := page_roles(Scene.ROOM, ids, width, place)
	for cell: Vector2i in floors:
		var piece := parts[cell.y * width + cell.x]
		var shop := piece in [Palette.Room.Piece.SHOP_JAR, Palette.Room.Piece.SHOP_STOOL, Palette.Room.Piece.BENCH]
		var base := Palette.Room.Piece.SHOP if shop else Palette.Room.Piece.HOME
		var ground := floors[cell].duplicate() as Image
		colors.paint(ground, -1, Scene.ROOM, PackedByteArray([0]), false, PackedByteArray([base]))
		var pos := cell * T
		var role := roles[(cell.y - margin) * width + cell.x]
		var prop := extract(image.get_region(Rect2i(pos, rect.size)), role)
		image.blit_rect(ground, rect, pos)
		image.blit_rect_mask(prop, prop, rect, pos)


## 先给物件的透明部分垫回原有地纹，再做分色，避免黑底在相邻地毯上烘出矩形亮边。
static func prepare_hall(image: Image, ids: PackedByteArray, margin: int) -> void:
	var width := image.get_width() / T
	var roles := page_roles(Scene.HALL, ids, width)
	var rect := Rect2i(0, 0, T, T)
	for i in roles.size():
		var pos := Vector2i(i % width, i / width + margin) * T
		var offset: Vector2i
		match roles[i]:
			Kind.COLUMN, Kind.COLUMN_TOP:
				# 整根柱都用柱脚下的青砖。
				offset = Vector2i.DOWN * (2 if ids[i] == 0x0b else 1)
			Kind.THRONE_BACK:
				offset = Vector2i.LEFT
			Kind.BRAZIER:
				offset = Vector2i.UP
			Kind.COUCH:
				offset = Vector2i.DOWN
			_:
				continue
		var prop := extract(image.get_region(Rect2i(pos, rect.size)), roles[i])
		var floor_pos := pos + offset * T
		image.blit_rect(image, Rect2i(floor_pos, rect.size), pos)
		image.blend_rect(prop, rect, pos)


## 判断依据为地块用途。屋门的黑色、山体的深色岩缝和树荫都属于物件本身。
static func kind(scene: int, id: int) -> int:
	if WorldVisualRules.is_chest(scene, id):
		return Kind.CHEST
	match scene:
		Scene.FIELD:
			if id in [0x06, 0x39, 0x53]:
				return Kind.PINE
			if id in [0x02, 0x03, 0x04, 0x54] or id in WorldVisualRules.WORLD_BANKS:
				return Kind.NONE
			return Kind.LANDMARK
		Scene.VILLAGE, Scene.TOWN:
			if scene == Scene.TOWN and Town.piece(id) != Town.Piece.NONE:
				return Kind.TOWN_ART + Town.piece(id)
			if scene == Scene.TOWN and id in WorldVisualRules.TOWN_EXTERIOR:
				return Kind.RAMPART_EDGE
			if id in [0x2f, 0x37]:
				return Kind.VILLAGE_TREE if scene == Scene.VILLAGE else Kind.TREE
			if id in [0x7d, 0x9d, 0xb0, 0xb1, 0xb2]:
				return Kind.BRIDGE
			if id in [0x3a, 0x40, 0x82, 0x83, 0xab, 0xb9, 0xba]:
				return Kind.NONE
			return Kind.NONE if scene == Scene.VILLAGE else Kind.BUILDING
		Scene.CAMP:
			if id == 0x51:
				return Kind.VILLAGE_TREE
			if id in [0x08, 0x10, 0x91, 0x92]:
				return Kind.CAMP_EDGE
			return Kind.NONE if id in [0, 4, 0x90] else Kind.TENT
		Scene.RUIN:
			return Kind.WRECK
		Scene.CAVE:
			return Kind.STONE if id in HdTerrain.CAVE_STONE else Kind.NONE
		Scene.HALL:
			if id == 0x0b:
				return Kind.COLUMN_TOP
			if id in [0x24, 0x13, 0x2c]:
				return Kind.COLUMN
	return Kind.NONE if id == 0 else Kind.INDOOR


## 美术与碰撞并不总是同一格。楼桑的茅屋往左跨一格，桥的两条栏杆各跨半格。
static func page_roles(scene: int, ids: PackedByteArray, width: int, place := -1) -> PackedByteArray:
	var roles := PackedByteArray()
	roles.resize(ids.size())
	var shop := scene == Scene.ROOM and (ids.has(0x22) or ids.has(0x50) or ids.has(0x51) or ids.has(0x52) or ids.has(0x53))
	for i in ids.size():
		roles[i] = kind(scene, ids[i])
		if scene == Scene.ROOM:
			if ids[i] in Palette.Room.JAR_IDS:
				roles[i] = Kind.JAR
			elif ids[i] in [0x6c, 0x6d, 0x9e]:
				roles[i] = Kind.SHOP_STOOL if shop else Kind.STOOL
			elif ids[i] in [0x09, 0x0a, 0x0b]:
				roles[i] = Kind.SMALL_TABLE
				# 成组茶桌上方的屏风落在三格普通地毯上。
				var mid := i - 2 * width
				if not shop and mid > 0 and ids[mid] == 0x5a and ids[i - width] == 0x57:
					roles[mid - 1] = Kind.SCREEN_LEFT
					roles[mid] = Kind.SCREEN_CENTER
					roles[mid + 1] = Kind.SCREEN_RIGHT
			elif ids[i] == 0x5a:
				roles[i] = Kind.NONE
			elif place == Palette.Room.LONG_TABLE_ROOM and ids[i] in [0x06, 0x22, 0x07]:
				roles[i] = {0x06: Kind.LONG_LEFT, 0x22: Kind.LONG_CENTER, 0x07: Kind.LONG_RIGHT}[ids[i]]
			elif ids[i] == 0x57:
				# 成组茶桌上下各有一张圆凳，占用的是通行地砖。
				var beside_tea := (i >= width and ids[i - width] == 0x0a) or (i + width < ids.size() and ids[i + width] == 0x0a)
				roles[i] = Kind.STOOL if not shop and beside_tea else Kind.NONE
		if roles[i] == Kind.CHEST:
			# 静态图页只含地面。两种箱体轮廓由 add_overlays 从透明图集写入。
			roles[i] = Kind.NONE
	if CaoCaoTomb.contains(place):
		for i in ids.size():
			if TombColors.PARTS.has(ids[i]):
				roles[i] = ids[i]
			elif ids[i] == CaoCaoTomb.FLOOR_INLAY:
				roles[i] = Kind.NONE
	elif scene == Scene.CAVE:
		for cell in HdLighting.torch_positions(ids, Vector2i(width, ids.size() / width)):
			var i := cell.y * width + cell.x
			roles[i] = Kind.FIRE
			roles[i + width] = Kind.STAND
	if scene == Scene.HALL:
		for i in range(width, ids.size() - width):
			# 仅抠椅背上方，椅座整格保留。火盆和殿墙同号，按上下两格区分。
			if ids[i] == 0x2c and ids[i + width] == 0x7b:
				roles[i] = Kind.THRONE_BACK
			elif ids[i] == 0x25 and ids[i - width] == 0x7b and ids[i + width] == 0x7b:
				roles[i] = Kind.BRAZIER
			elif ids[i] == 0x13:
				roles[i] = Kind.COUCH
	if scene == Scene.CAMP and not ids.has(0x17):
		for i in ids.size():
			if ids[i] == 0x90:
				roles[i] = Kind.CAMP_EDGE
	if scene == Scene.TOWN:
		var pieces := Town.layout(ids, width)
		for i in pieces.size():
			if pieces[i] == Town.Piece.PALACE + WorldVisualRules.PALACE_BODY.size.x:
				roles[i] = Kind.TREE
			elif pieces[i] != Town.Piece.NONE:
				roles[i] = Kind.TOWN_ART + pieces[i]
	if scene == Scene.VILLAGE:
		for i in ids.size():
			if WorldVisualRules.land_bank_at(PlaceMap.LOU_SANG_PLACE, ids, i, width):
				roles[i] = Kind.NONE
			if ids[i] in [0x35, 0x36]:
				for j in [i - width, i]:
					for dx in range(-2, 2):
						roles[j + dx] = Kind.HUT
				if ids[i] == 0x35:
					roles[i - width + 2] = Kind.VILLAGE_TREE
			if ids[i] == 0x7d:
				roles[i - width] = Kind.NORTH_RAIL
				roles[i] = Kind.INDOOR
				roles[i + width] = Kind.SOUTH_RAIL
	if scene in [Scene.VILLAGE, Scene.TOWN]:
		for i in WorldVisualRules.grove_origins(ids, width):
			roles[i] = Kind.GROVE_NW
			roles[i + 1] = Kind.GROVE_NE
			roles[i + width] = Kind.GROVE_SW
			roles[i + width + 1] = Kind.GROVE_SE
	return roles


static func _belongs(role: int, rgb: int) -> bool:
	if role == Kind.PINE:
		return rgb in LEAVES or rgb == INK or rgb in [0xe6a654, 0xd28342, 0xb85533]
	if role == Kind.TREE:
		return rgb in LEAVES or rgb in BLOSSOM or rgb == INK
	if role == Kind.VILLAGE_TREE:
		return rgb in LEAVES or rgb in BLOSSOM or rgb == INK or rgb in [0x99c661, 0x779e51]
	if role in [Kind.INDOOR, Kind.STONE]:
		return true
	if role == Kind.COUCH:
		return rgb not in [Palette.INK, 0xbc1900] and rgb not in Palette.HALL[0xbc1900]
	if rgb in WATER or rgb in GRASS or rgb in LEAVES or rgb in BLOSSOM:
		return false
	match role:
		Kind.HUT, Kind.TENT:
			return rgb not in EARTH
		Kind.BUILDING:
			return rgb not in YARD
		Kind.WRECK:
			return rgb not in Palette.RUIN_GROUND
		Kind.BRIDGE:
			return rgb not in EARTH and rgb not in YARD
	return true


static func extract(source: Image, role: int) -> Image:
	var out := Image.create_empty(T, T, false, Image.FORMAT_RGBA8)
	if role == Kind.NONE:
		return out
	if TombColors.PARTS.has(role):
		for y in T:
			for x in T:
				if TombColors.body(role, x, y):
					out.set_pixel(x, y, source.get_pixel(x, y))
		return out
	if role == Kind.SMALL_TABLE:
		# 07/1e 与 13/28 共用一副桌腿，保留腿内侧的一像素勾边。
		out.blit_rect(source, Rect2i(0, 0, T, T), Vector2i.ZERO)
		out.fill_rect(Rect2i(5, 13, 5, 1), Color.TRANSPARENT)
		out.fill_rect(Rect2i(4, 14, 7, 2), Color.TRANSPARENT)
		return out
	if role in [Kind.LONG_LEFT, Kind.LONG_CENTER, Kind.LONG_RIGHT]:
		out.blit_rect(source, Rect2i(0, 0, T, 13), Vector2i.ZERO)
		if role != Kind.LONG_CENTER:
			var foot := Rect2i(1 if role == Kind.LONG_LEFT else 9, 13, 6, 3)
			out.blit_rect(source, foot, foot.position)
		return out
	if role in [Kind.SCREEN_LEFT, Kind.SCREEN_CENTER, Kind.SCREEN_RIGHT]:
		# 三折屏风上沿两边斜收，下面只留下两扇侧翼的脚。
		const TRIM := [7, 4, 2]
		const FEET := [8, 6, 3]
		for y in T:
			var side := role != Kind.SCREEN_CENTER
			var start: int = TRIM[y] if side and y < 3 else 0
			var end: int = T if y < 13 else (FEET[y - 13] if side else 0)
			if end > start:
				var row := Rect2i(T - end if role == Kind.SCREEN_RIGHT else start, y, end - start, 1)
				out.blit_rect(source, row, row.position)
		return out
	if role in [Kind.STOOL, Kind.SHOP_STOOL]:
		# 右下两格与地毯共色。按凳子自身的逐行边界取色，不能把背景色当成透明色。
		const Room := Palette.Room
		var shift := 1 if role == Kind.STOOL else 0
		for y in Room.STOOL_LEFT.size():
			var left: int = Room.STOOL_LEFT[y]
			var right: int = Room.STOOL_RIGHT[y]
			for x in range(left, right + 1):
				var c := Color.BLACK
				if y < Room.SEAT_L.size() and x >= Room.SEAT_L[y] and x <= Room.SEAT_R[y]:
					c = source.get_pixel(x + shift, y)
				out.set_pixel(x + shift, y, c)
		return out
	if role == Kind.JAR:
		# 07/16 和 13/20 的同一条外轮廓，包含黑色罐口、底沿，不带四角的地面。
		const LEFT := [4,2,2,2,3,1,1,0,0,0,0,0,1,1,3,4]
		const RIGHT := [10,11,12,12,11,13,14,14,14,14,14,13,13,12,11,10]
		for y in T:
			var row := Rect2i(LEFT[y], y, RIGHT[y] - LEFT[y] + 1, 1)
			out.blit_rect(source, row, row.position)
		return out
	if role == Kind.RAMPART_EDGE:
		# 外侧的草地和雪地上只升起真实砖面，不抬高城外地纹、河面和进城石路。
		for y in T:
			for x in T:
				var c := source.get_pixel(x, y)
				var rgb := c.to_rgba32() >> 8
				if rgb in Palette.RAMPART[Palette.WHITE] or rgb in Palette.RAMPART[0x18e2e5] \
						or rgb in Palette.RAMPART[0x0072a4]:
					out.set_pixel(x, y, c)
		return out
	if role >= Kind.TOWN_ART:
		var piece := role - Kind.TOWN_ART
		for y in T:
			for x in T:
				if Town.material(piece, x, y) != Town.Surface.GROUND:
					out.set_pixel(x, y, source.get_pixel(x, y))
		return out
	if role in [Kind.COLUMN, Kind.COLUMN_TOP]:
		for y in T:
			var left: int = Hall.COLUMN_INSET[y if role == Kind.COLUMN_TOP else y + T]
			if left < T / 2:
				var row := Rect2i(left, y, T - left * 2, 1)
				out.blit_rect(source, row, row.position)
		return out
	if role in [Kind.FIRE, Kind.STAND, Kind.BRAZIER]:
		# 58 号铜鼎。两耳间露出织锦，鼎口、腹部刻线和三足间隙与地毯共用黑色。
		const DING := [
			"................", ".#...######...#.", ".##############.", ".##############.",
			".##############.", ".##############.", "..#############.", ".#############..",
			".##############.", ".##############.", "..############..", ".##############.",
			".#.##########.#.", ".##....###...##.", ".......##.......", ".......##.......",
		]
		var rows := FIRE if role == Kind.FIRE else (STAND if role == Kind.STAND else DING)
		for y in rows.size():
			for x in T:
				if rows[y][x] == "#":
					out.set_pixel(x, y, source.get_pixel(x, y))
		return out
	if role == Kind.THRONE_BACK:
		# 二代 0x46 的冠顶两角及靠背外侧各有一小段灰蓝色。原有黑线和镂空全保留。
		out.blit_rect(source, Rect2i(0, 0, T, T), Vector2i.ZERO)
		for side in [0, 1]:
			out.fill_rect(Rect2i(side * (T - 2), 0, 2, 1), Color.TRANSPARENT)
			out.fill_rect(Rect2i(side * (T - 1), 10, 1, 4), Color.TRANSPARENT)
		return out
	if role == Kind.TREE:
		# 城内的石灯与树共用阻挡格。真正的树按铺图轮廓切，花瓣和树干不能只认绿色。
		if source.get_pixel(5, 0).to_rgba32() >> 8 in Palette.PAVING[Palette.WHITE] \
				and source.get_pixel(5, 9).to_rgba32() >> 8 in Palette.PAVING[Palette.WHITE]:
			const LEFT := [5,3,0,1,1,2,2,3,3,3,4,4,2,2,2,2]
			const RIGHT := [8,9,11,11,10,10,10,10,10,9,8,10,10,10,9,8]
			for y in T:
				var row := Rect2i(LEFT[y], y, RIGHT[y] - LEFT[y] + 1, 1)
				out.blit_rect(source, row, row.position)
			return out
		for x in range(4, 12):
			var rgb := source.get_pixel(x, 6).to_rgba32() >> 8
			if rgb in LEAVES or rgb in Palette.PAVING[0xff49df] or rgb in Palette.PAVING[0xffc3ff]:
				role = Kind.VILLAGE_TREE
				break
	if role == Kind.VILLAGE_TREE:
		return preload("res://tools/fc2_terrain.gd").tree_silhouette(source)
	if role >= Kind.GROVE_NW and role <= Kind.GROVE_SE:
		var q := Kind.GROVE_SE - role
		var inner := Vector2i(q & 1, q >> 1) * 8
		out = preload("res://tools/fc2_terrain.gd").tree_silhouette(source)
		out.blit_rect(source, Rect2i(inner, Vector2i(8, 8)), inner)
		return out
	if role in [Kind.NORTH_RAIL, Kind.SOUTH_RAIL]:
		var top := T / 2 if role == Kind.NORTH_RAIL else 0
		out.blit_rect(source, Rect2i(0, top, T, T / 2), Vector2i(0, top))
		return out
	if role == Kind.CAMP_EDGE:
		# 小帐会跨半格，邻格可能是粮袋、树木或空地。只让主体延伸出去。
		var cloth := 0
		var leaves := 0
		for i in T * T:
			var rgb := source.get_pixel(i % T, i / T).to_rgba32() >> 8
			if rgb in [0xffebbd, 0xf5d7a2, 0xe1ae71, 0xb47443, 0x74412f]:
				cloth += 1
			if rgb in LEAVES:
				leaves += 1
		if leaves > 32 and cloth == 0:
			role = Kind.VILLAGE_TREE
		elif cloth > 0:
			role = Kind.TENT
		else:
			return out
	if role in [Kind.INDOOR, Kind.STONE, Kind.CHEST]:
		out.blit_rect(source, Rect2i(0, 0, T, T), Vector2i.ZERO)
		return out
	var solid := PackedByteArray()
	solid.resize(T * T)
	for i in solid.size():
		var pixel := source.get_pixel(i % T, i / T)
		if pixel.a > 0 and _belongs(role, pixel.to_rgba32() >> 8):
			solid[i] = 1
	# 卧榻左侧枕边的暗线通向格外，保留这块原图。
	if role == Kind.COUCH:
		for y in 12:
			for x in 9:
				solid[y * T + x] = 1
	if role in [Kind.BUILDING, Kind.TENT, Kind.WRECK, Kind.TREE, Kind.COUCH]:
		_fill_inside(solid)
	if role in [Kind.TENT, Kind.BUILDING, Kind.HUT, Kind.LANDMARK, Kind.WRECK, Kind.VILLAGE_TREE]:
		_remove_specks(solid, 5 if role in [Kind.TENT, Kind.HUT] else 3)
	for i in solid.size():
		if not solid[i]:
			continue
		var x := i % T
		var y := i / T
		out.set_pixel(x, y, source.get_pixel(x, y))
	return out


## 土地上的碎点常为两三个相接的深色像素。只清除与主体不连通的小块。
static func _remove_specks(solid: PackedByteArray, limit: int) -> void:
	if not solid.has(0):
		return
	var group: Array[int] = []
	for i in solid.size():
		if solid[i] != 1:
			continue
		group.clear()
		group.append(i)
		solid[i] = 2
		var head := 0
		while head < group.size():
			var x := group[head] % T
			var y := group[head] / T
			head += 1
			for row in range(maxi(0, y - 1), mini(T, y + 2)):
				for col in range(maxi(0, x - 1), mini(T, x + 2)):
					var at := row * T + col
					if solid[at] == 1:
						group.append(at)
						solid[at] = 2
		if group.size() <= limit:
			for spot in group:
				solid[spot] = 0


static func _fill_inside(solid: PackedByteArray) -> void:
	var pending: Array[int] = []
	for n in T:
		pending.append_array([n, (T - 1) * T + n, n * T, n * T + T - 1])
	while not pending.is_empty():
		var i: int = pending.pop_back()
		if solid[i]:
			continue
		solid[i] = 2
		if i % T > 0: pending.append(i - 1)
		if i % T < T - 1: pending.append(i + 1)
		if i >= T: pending.append(i - T)
		if i < T * (T - 1): pending.append(i + T)
	for i in solid.size():
		solid[i] = 0 if solid[i] == 2 else 1


## 剧情替换格使用当前图集，不能让开箱前的箱盖或关门前的草地继续投影。
static func add_overlays(atlas: Image) -> bool:
	for layer in range(WorldScene.RIDGE_MAP_SOURCE + 1):
		if layer == WorldScene.LOUSANG_MAP_SOURCE:
			continue
		var ridge := layer == WorldScene.RIDGE_MAP_SOURCE
		var path := Palette.OUTPUT + ("world_ridges.png" if ridge else "maps_%d.png" % layer)
		var source := Image.new()
		if source.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
			push_error("Missing map overlay " + path)
			return false
		source.convert(Image.FORMAT_RGBA8)
		for y in source.get_height() / T:
			for x in source.get_width() / T:
				var cell := Vector2i(x, y)
				var role := Kind.LANDMARK if ridge else kind(layer, y * 16 + x)
				if ridge and y == WorldVisualRules.WOODS_ROW:
					role = Kind.PINE
				elif ridge and y == WorldVisualRules.VILLAGE_BANK_ROW:
					role = Kind.NONE
				var tile := extract(source.get_region(Rect2i(cell * T, Vector2i(T, T))), role)
				var uv := HdField.overlay_coords(layer, cell)
				atlas.blit_rect(tile, Rect2i(0, 0, T, T), uv * T)
	return true
