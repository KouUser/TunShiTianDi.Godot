extends RefCounted
## 从完整地表提取透明立体件。抠图只在烘焙时进行，地面、动态水层和角色各用自己的纹理。
const Palette := preload("res://tools/map_colors.gd")
const Scene := Palette.Scene
const T := 16
const INK := 0x181b29
const WATER := [0x0040ff, 0x3cabff, 0x0072a4, 0x18e2e5]
const GRASS := [0x99c661, 0x779e51, 0xe5eff5, 0xafc6d6]
const LEAVES := [0x46894e, 0x32724d, 0x235744, 0xb2ce63, 0x85b743, 0x659e42]
const BLOSSOM := [0xffe5dd, 0xffc7c6, 0xf397a7, 0xf2849a, 0xdf5e80, 0xae405e]
const EARTH := [0xb97f51, 0xb2784d, 0x975e40, 0x865539, 0xd29b5e, 0x906041, 0x724536,
	0xe7bb77, 0xdeaf6a, 0xc9945b, 0xad734a, 0xa96945, 0x895437, 0xc58b53, 0xa47451]
const YARD := [0xd6a463, 0xcd955e, 0xb07b4e, 0xa56b44, 0x885138, 0x7e5036, 0x6d412f, 0x492c29]
const STONE_FLOOR := [0x434b5e, 0x414a5c, 0x3b4355, 0x30364a, 0x504556]
enum Kind { NONE, TREE, LANDMARK, BUILDING, HUT, TENT, WRECK, STONE, INDOOR, CHEST, BRIDGE, COLUMN,
	POT, VILLAGE_TREE, PINE, NORTH_RAIL, SOUTH_RAIL, CAMP_EDGE }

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
				left = [6,6,5,5,5,4,4,3,3,2,2,1,1,0,0,0][y] if straw else [6,6,6,6,5,5,4,4,4,3,3,2,2,1,0,0][y]
				right = [58,59,59,60,60,61,62,63,62,61,61,61,61,61,61,61][y]
			for x in 64:
				var pos := start + Vector2i(x, y)
				if x < left or x > right or (y == 0 and x < 57):
					image.set_pixelv(pos, soil.get_pixelv(pos % soil.get_size()))
				elif (image.get_pixelv(pos).to_rgba32() >> 8) in EARTH:
					image.set_pixelv(pos, Color("92522f") if straw else Color("2b425b"))
		# 墙角外侧是土面，正门前的地面含黄土小径，不可用同色覆盖。
		for y in range(24, 34):
			for x in range(0 if y >= 32 else 64, 80):
				var pos := start + Vector2i(x, y)
				if (image.get_pixelv(pos).to_rgba32() >> 8) in [INK, 0x906041, 0x865539, 0x724536]:
					image.set_pixelv(pos, soil.get_pixelv(pos % soil.get_size()))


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


## 判断依据为地块用途。屋门的黑色、山体的深色岩缝和树荫都属于物件本身。
static func kind(scene: int, id: int) -> int:
	match scene:
		Scene.FIELD:
			if id in [0x06, 0x39, 0x53]:
				return Kind.PINE
			if id in [0x02, 0x03, 0x04, 0x54] or id in WorldVisualRules.WORLD_BANKS:
				return Kind.NONE
			return Kind.LANDMARK
		Scene.VILLAGE, Scene.TOWN:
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
			if id == 1:
				return Kind.CHEST
			return Kind.NONE if id in [0, 4, 0x90] else Kind.TENT
		Scene.RUIN:
			return Kind.WRECK
		Scene.CAVE:
			if id in [1, 2]:
				return Kind.CHEST
			return Kind.STONE if id in HdTerrain.CAVE_STONE else Kind.NONE
		Scene.HALL:
			if id in [0x0b, 0x24, 0x13, 0x2c]:
				return Kind.COLUMN
		Scene.ROOM:
			if id in [0x6c, 0x6d]:
				return Kind.POT
	if id in [0x01, 0x02]:
		return Kind.CHEST
	return Kind.NONE if id == 0 else Kind.INDOOR


## 美术与碰撞并不总是同一格。楼桑的茅屋往左跨一格，桥的两条栏杆各跨半格。
static func page_roles(scene: int, ids: PackedByteArray, width: int) -> PackedByteArray:
	var roles := PackedByteArray()
	roles.resize(ids.size())
	for i in ids.size():
		roles[i] = kind(scene, ids[i])
	if scene == Scene.CAMP and not ids.has(0x17):
		for i in ids.size():
			if ids[i] == 0x90:
				roles[i] = Kind.CAMP_EDGE
	if scene == Scene.TOWN:
		for i in ids.size():
			if ids[i] == 0x31 and i >= 2 * width and i % width >= 2:
				# 宫殿左侧的树冠与院墙共用一格。
				roles[i - 2 * width - 2] = Kind.TREE
	if scene == Scene.VILLAGE:
		for i in ids.size():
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
	return roles


static func _belongs(role: int, rgb: int) -> bool:
	if role == Kind.PINE:
		return rgb in LEAVES or rgb == INK or rgb in [0xe6a654, 0xd28342, 0xb85533]
	if role == Kind.TREE:
		return rgb in LEAVES or rgb in BLOSSOM or rgb == INK
	if role == Kind.VILLAGE_TREE:
		return rgb in LEAVES or rgb in BLOSSOM or rgb == INK or rgb in [0x99c661, 0x779e51]
	if role == Kind.POT:
		return rgb in [0xf19c68, 0xcb5e42, 0x974039, 0xffedcf, 0xe8dac2, 0xb2bfc2]
	if role in [Kind.INDOOR, Kind.STONE]:
		return true
	if role == Kind.COLUMN:
		return rgb not in [0, 0x377a75, 0x306d6d, 0x255560, 0x679887, 0x558c7c, 0x477d74]
	if role == Kind.CHEST:
		return rgb not in STONE_FLOOR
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
	if role == Kind.VILLAGE_TREE:
		return preload("res://tools/fc2_terrain.gd").tree_silhouette(source)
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
	if role in [Kind.INDOOR, Kind.STONE]:
		out.blit_rect(source, Rect2i(0, 0, T, T), Vector2i.ZERO)
		return out
	var solid := PackedByteArray()
	solid.resize(T * T)
	for i in solid.size():
		var pixel := source.get_pixel(i % T, i / T)
		if pixel.a > 0 and _belongs(role, pixel.to_rgba32() >> 8):
			solid[i] = 1
	# 只清理不连通的外侧散点，给门洞、瓦片内色和树冠留出完整的轮廓。
	if role in [Kind.BUILDING, Kind.COLUMN, Kind.POT, Kind.TENT, Kind.WRECK, Kind.TREE]:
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
				var tile := extract(source.get_region(Rect2i(cell * T, Vector2i(T, T))), role)
				var uv := HdField.overlay_coords(layer, cell)
				atlas.blit_rect(tile, Rect2i(0, 0, T, T), uv * T)
	return true
