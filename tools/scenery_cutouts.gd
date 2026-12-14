extends RefCounted
## 从完整地表提取透明立体件。抠图只在烘焙时进行，地面、动态水层和角色各用自己的纹理。
const Palette := preload("res://tools/map_colors.gd")
const Scene := Palette.Scene
const Town := Palette.Town
const Hall := Palette.Hall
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
	POT, VILLAGE_TREE, PINE, NORTH_RAIL, SOUTH_RAIL, CAMP_EDGE, GROVE_NW, GROVE_NE, GROVE_SW, GROVE_SE,
	THRONE_BACK, BRAZIER, COUCH, COLUMN_TOP, RAMPART_EDGE, JAR, TOWN_ART }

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
		# 墙角外侧是土面，正门前的地面含黄土小径，不可用同色覆盖。
		for y in range(24, 34):
			for x in range(0 if y >= 32 else 64, 80):
				var pos := start + Vector2i(x, y)
				if (image.get_pixelv(pos).to_rgba32() >> 8) in [INK, 0x906041, 0x865539, 0x724536]:
					image.set_pixelv(pos, soil.get_pixelv(pos % soil.get_size()))


## 整页烘焙和回归复算走同一道工序。拼接后的原件信息保留到抠图、投影、分色全部结束。
static func paint_page(image: Image, painter, colors: Palette, place: int, category: int,
		ids: PackedByteArray, dungeon: bool) -> void:
	var hall := category == Scene.HALL and not dungeon
	var margin := TerrainPage.wall_margin(place, category)
	if hall:
		prepare_hall(image, ids, margin)
		trim_column_shadows(image, ids, margin)
		_cast_hall_shadows(image, ids, margin, painter.motif(painter.interiors.HALL, "36"), painter.interiors.hall_tiles)
	var art_tiles := PackedByteArray()
	if hall:
		art_tiles = painter.interiors.hall_tiles
	elif category == Scene.ROOM and place != 17:
		art_tiles = painter.interiors.room_parts
	colors.paint(image, place, category, ids, dungeon, art_tiles)
	if category == Scene.ROOM and place != 17:
		_place_jars(image, painter.interiors.jar_floors, art_tiles, colors)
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


## 罐口和木板缝共用黑色。分开上色再按前景轮廓合成，保留罐底的地纹与墙脚阴影。
static func _place_jars(image: Image, floors: Dictionary, parts: PackedByteArray, colors: Palette) -> void:
	var width := image.get_width() / T
	var rect := Rect2i(0, 0, T, T)
	for cell: Vector2i in floors:
		var piece := parts[cell.y * width + cell.x]
		var base := Palette.Room.Piece.SHOP if piece == Palette.Room.Piece.SHOP_JAR else Palette.Room.Piece.HOME
		var ground := floors[cell].duplicate() as Image
		colors.paint(ground, -1, Scene.ROOM, PackedByteArray([0]), false, PackedByteArray([base]))
		var pos := cell * T
		var jar := extract(image.get_region(Rect2i(pos, rect.size)), Kind.JAR)
		image.blit_rect(ground, rect, pos)
		image.blit_rect_mask(jar, jar, rect, pos)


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
				# 整根柱都用柱脚下的青砖，靠墙一侧仍有墙影。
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
		if roles[i] in [Kind.COLUMN, Kind.COLUMN_TOP]:
			# 柱下的地砖上半格仍带有原版投影，取下半格的同相位纹理。
			var half := Vector2i(0, T / 2)
			var sample := Rect2i(floor_pos + half, Vector2i(T, T / 2))
			image.blit_rect(image, sample, pos)
			image.blit_rect(image, sample, pos + half)
		else:
			image.blit_rect(image, Rect2i(floor_pos, rect.size), pos)
		image.blend_rect(prop, rect, pos)


## 殿柱的旧影以 8×8 为单位铺在地板上。沿用相邻半格同相位的地纹，
## 只替换落在地板的部分，保留横梁和墙根的暗部。
static func trim_column_shadows(image: Image, ids: PackedByteArray, margin: int) -> void:
	var width := image.get_width() / T
	var half := Vector2i.ONE * (T / 2)
	for i in range(width, ids.size() - width):
		if ids[i] != 0x24 or ids[i - width] != 0x0b or ids[i + width] != 0x7b:
			continue
		var foot := Vector2i(i % width, i / width + margin) * T
		# 柱下两块从地板下半格取，墙边本身也会带有墙影。
		var below := foot + Vector2i(0, T)
		image.blit_rect(image, Rect2i(below + Vector2i(0, half.y), Vector2i(T, half.y)), below)
		if i % width == width - 1:
			continue
		var right := foot + Vector2i(T, half.y)
		if ids[i + 1] == 0x7b:
			# 靠西墙的后排柱右侧多出两块暗纹，上方的半格仍属于横梁。
			var high := i % width > 0 and ids[i - 1] == 0x25 and ids[i - width + 1] == 0x7b
			var pos := right - Vector2i(0, T) if high else right
			var extent := Vector2i(half.x, half.y + T) if high else half
			image.blit_rect(image, Rect2i(pos + Vector2i(half.x, 0), extent), pos)
		if ids[i + width + 1] == 0x7b:
			image.blit_rect(image, Rect2i(below + Vector2i(T, half.y), half), below + Vector2i(T, 0))


## 和墙根一样向右下落影。先拼好整件家具，再沿不透明轮廓投影，保留物件前景。
static func _cast_hall_shadows(image: Image, ids: PackedByteArray, margin: int, wall: Image, tiles: PackedByteArray) -> void:
	var width := image.get_width() / T
	var roles := page_roles(Scene.HALL, ids, width)
	for i in roles.size():
		var column := roles[i] == Kind.COLUMN_TOP
		var span := Vector2i.ONE
		if column:
			span.y = 2
		elif roles[i] == Kind.COUCH:
			# 70 是枕端，71 是榻尾。只从枕端投一次，避免左半张床的影子压到右半张。
			if tiles[i] != 0x70:
				continue
			span.x = 2
		elif roles[i] != Kind.BRAZIER:
			continue
		var pos := Vector2i(i % width, i / width + margin) * T
		var distance := 8 if column else 4
		var body := Image.create_empty(span.x * T, span.y * T, false, Image.FORMAT_RGBA8)
		for row in span.y:
			for col in span.x:
				var offset := Vector2i(col, row) * T
				var tile := image.get_region(Rect2i(pos + offset, Vector2i(T, T)))
				var piece := extract(tile, roles[i + row * width + col])
				body.blit_rect(piece, Rect2i(0, 0, T, T), offset)
		var shade := Image.create_empty(body.get_width() + distance, body.get_height() + distance, false, Image.FORMAT_RGBA8)
		for step in range(1, distance + 1):
			shade.blend_rect(body, Rect2i(Vector2i.ZERO, body.get_size()), Vector2i(step, step))
		for y in shade.get_height():
			for x in shade.get_width():
				if shade.get_pixel(x, y).a8 == 0 or (x < body.get_width() and y < body.get_height() and body.get_pixel(x, y).a8):
					continue
				# 上殿两鼎紧靠台阶，最前方的横木与锦毯用同一源色。
				var tile := tiles[i + (y / T) * width + x / T]
				if tile in [0x38, 0x39, 0x3a, 0x3b, 0x3c]:
					continue
				var p := pos + Vector2i(x, y)
				var src := image.get_pixelv(p).to_rgba32() >> 8
				if src in [Hall.GROUND, Hall.PATTERN]:
					# 36 号墙根的阴面，与整殿地纹按 8 像素同相位重复。
					image.set_pixelv(p, wall.get_pixel(x % 8, y % 8))
				elif not column and tile == 0x30 and src == Palette.STRAW:
					# 御座右边的鼎紧邻金色台板，这里没有织锦纹。
					image.set_pixelv(p, Color.hex((Hall.DAIS_SHADOW << 8) | 255))
				elif not column and src in [Hall.RED, Palette.GOLD]:
					# 御道压暗一档，暗部仍能看见织锦纹。
					image.set_pixelv(p, Color.BLACK if src == Hall.RED else Color.hex((Hall.RED << 8) | 255))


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
		Scene.ROOM:
			if id in [0x6c, 0x6d]:
				return Kind.POT
	return Kind.NONE if id == 0 else Kind.INDOOR


## 美术与碰撞并不总是同一格。楼桑的茅屋往左跨一格，桥的两条栏杆各跨半格。
static func page_roles(scene: int, ids: PackedByteArray, width: int) -> PackedByteArray:
	var roles := PackedByteArray()
	roles.resize(ids.size())
	for i in ids.size():
		roles[i] = kind(scene, ids[i])
		if scene == Scene.ROOM and ids[i] in Palette.Room.JAR_IDS:
			roles[i] = Kind.JAR
		if roles[i] == Kind.CHEST:
			# 静态图页只含地面。两种箱体轮廓由 add_overlays 从透明图集写入。
			roles[i] = Kind.NONE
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
	if role == Kind.POT:
		return rgb in Palette.Room.SEAT_TOP or rgb in Palette.Room.SEAT_SIDE \
				or rgb in Palette.ROOM[0xff6d47] or rgb in Palette.ROOM[0xb0ffff]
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
	if role == Kind.JAR:
		# 07/16 和 13/20 的同一条外轮廓，包含黑色罐口、底沿，不带四角的地面。
		const LEFT := [4,2,2,2,3,1,1,0,0,0,0,0,1,1,3,4]
		const RIGHT := [10,11,12,12,11,13,14,14,14,15,15,15,14,14,13,11]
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
	if role == Kind.BRAZIER:
		# 58 号铜鼎。两耳间露出织锦，鼎口、腹部刻线和三足间隙与地毯共用黑色。
		const DING := [
			"................", ".#...######...#.", ".##############.", ".##############.",
			".##############.", ".##############.", "..#############.", ".#############..",
			".##############.", ".##############.", "..############..", ".##############.",
			".#.##########.#.", ".##....###...##.", ".......##.......", ".......##.......",
		]
		for y in T:
			for x in T:
				if DING[y][x] == "#":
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
	if role in [Kind.BUILDING, Kind.POT, Kind.TENT, Kind.WRECK, Kind.TREE, Kind.COUCH]:
		_fill_inside(solid)
	if role in [Kind.TENT, Kind.BUILDING, Kind.HUT, Kind.LANDMARK, Kind.WRECK, Kind.VILLAGE_TREE]:
		_remove_specks(solid, 5 if role in [Kind.TENT, Kind.HUT] else 3)
	elif role == Kind.POT:
		# 相邻格里可能露出下一只罐子的两三个红点，不能给它们单独投影。
		_remove_specks(solid, 8)
	for i in solid.size():
		if not solid[i]:
			continue
		var x := i % T
		var y := i / T
		out.set_pixel(x, y, source.get_pixel(x, y))
	if role == Kind.POT:
		# 罐口和罐底共用地毯里的黑色，按器身左右边沿补一圈原描边。
		for y in T:
			for x in T:
				if source.get_pixel(x, y) == Color.BLACK and _touches(solid, x, y):
					out.set_pixel(x, y, source.get_pixel(x, y))
	return out


static func _touches(solid: PackedByteArray, x: int, y: int) -> bool:
	for j in range(maxi(0, y - 1), mini(T, y + 2)):
		for i in range(maxi(0, x - 1), mini(T, x + 2)):
			if (i != x or j != y) and solid[j * T + i]:
				return true
	return false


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
