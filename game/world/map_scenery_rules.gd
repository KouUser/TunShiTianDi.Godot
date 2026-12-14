extends RefCounted
class_name MapSceneryRules

const IndoorSceneryScript := preload("res://game/world/indoor_scenery.gd")

const COLUMNS: int = 32
const ROWS: int = 64
const REGION_WIDTH: int = 16
const REGION_HEIGHT: int = ViewportRules.REGION_HEIGHT  # 15（class cache 已注册，可用常量引用）
const SEA: int = 0x04
const WORLD_GRASS: int = 0x02
const WORLD_FOREST: int = 0x06
const WORLD_MOUNTAIN: int = 0x09
const WORLD_SNOW: int = 0x54
const SNOW_MOUNTAIN: int = 0x55
const PASS_SOIL: int = 0x04
const TENT_EXIT: int = 0x03
const TOWN_GRASS: int = 0x3A
const TOWN_WATER := 0x40
const TOWN_MOUNTAIN := 0xb5
const TOWN_CAVE := 0xc6
const TOWN_PEAKS := [TOWN_MOUNTAIN, TOWN_CAVE]
const SNOW_TOWNS := [102, 103, 105]
const TOWN_SNOW := 0xb9
# 北方三城只有墙外的雪原和小屋旁可通行的雪地使用白底。
const SNOW_GROUND := [TOWN_SNOW, 0xba]
const VILLAGE_EARTH := 0x82

# The bounds are inclusive ROM region-record IDs, not map coordinates.
# Scenes enclosed by shared blank/filler records can have unseeded
# quadrants, so a connected group is completed from the known record run.
const PLACE_RECORDS: Dictionary = {
	81: [433, 436], 82: [446, 447], 84: [454, 456],
	86: [449, 450], 87: [442, 445], 88: [451, 453],
	90: [457, 458], 92: [459, 460], 93: [461, 462],
	95: [463, 465], 96: [466, 468], 98: [472, 473],
	99: [476, 478], 100: [474, 475], 101: [469, 471],
	102: [480, 485], 103: [488, 490], 105: [486, 487],
	106: [491, 494], 109: [500, 500], 110: [496, 499],
	111: [510, 515], 112: [516, 517], 113: [503, 506],
	117: [507, 508], 123: [520, 523], 125: [526, 528],
	126: [529, 532], 127: [533, 536],
}

var _database: RomDatabase = null
var _indoors = null
var _place_regions: Array = []
var _town_water_regions: Array = []  # 元素 null | Dictionary(region→true)
var _outdoor_bounds: Array[Rect2i] = []
var _tent_interiors: Array[bool] = []
var _world_regions := PackedByteArray()
var _west_edge := PackedInt32Array()


func _init(database: RomDatabase) -> void:
	_database = database
	_outdoor_bounds.resize(128)
	for place in range(128):
		_place_regions.append(null)
		_town_water_regions.append(null)
		_tent_interiors.append(false)
	_indoors = IndoorSceneryScript.new(database)
	for warp in database.data.warps:
		_seed(warp.place, warp.destination_x, warp.destination_y)
	for npc in database.data.npcs:
		_seed(npc.place, npc.x, npc.y)
	_seed(81, 175, 430)  # Rebuilt Luoyang scripted landing.
	for pair_key in PLACE_RECORDS:
		_complete_region_group(pair_key, PLACE_RECORDS[pair_key][0], PLACE_RECORDS[pair_key][1])
	for place in range(_place_regions.size()):
		var regions = _place_regions[place]
		if regions == null:
			continue
		var category: int = _database.place(place).category
		if category == 4:
			var interior := true
			for region in regions:
				var record: int = _database.data.regions[region].record
				if not (record == 440 or record == 441 or record == 501 or record == 519):
					interior = false
					break
			_tent_interiors[place] = interior
		if category == 5:
			_town_water_regions[place] = _find_town_water_regions(place, regions)
		if category == 5 or _is_local_world_place(place):
			# 城外已有的水域也属于底图。取整张图的两端，不能拿城墙或桥头当作边界。
			var pages: Array = regions.keys()
			if category == 5:
				pages.append_array(_town_water_regions[place].keys())
			var size := Vector2i(REGION_WIDTH, REGION_HEIGHT)
			for page: int in pages:
				var rect := Rect2i(Vector2i(page % COLUMNS, page / COLUMNS) * size, size)
				var bounds := _outdoor_bounds[place]
				_outdoor_bounds[place] = bounds.merge(rect) if bounds.has_area() else rect
	_index_world_boundary()


static func supports(category: int) -> bool:
	return category >= 0 and category < 7


static func is_indoor(category: int) -> bool:
	return category >= 1 and category <= 3


## 同一张地图上可能有多个房间。只在玩家换房间时重新计算遮挡。
func visibility_region(state, category: int) -> int:
	if is_indoor(category):
		return _indoors.visibility_region(state.place, category, state.x, state.y)
	if has_separate_tents(state.place):
		return _region_at(state.x, ViewportRules.encoded_tile_y_to_continuous_tile_y(state.y))
	return 0


func has_separate_tents(place: int) -> bool:
	return place >= 0 and place < _tent_interiors.size() \
			and _tent_interiors[place] and _place_regions[place] != null \
			and (_place_regions[place] as Dictionary).size() > 1


# In a tent side or corner the outer 8x16 pixels are black padding
# within a wall tile. The other half contains the original canvas and ropes.
func tent_soil_offset(place: int, block: int) -> int:
	return (block & 1) * 8 if (place >= 0 and place < _tent_interiors.size() \
			and _tent_interiors[place] and block >= 0x18 and block <= 0x1D) else -1


func shows_npc(category: int, state, pixel_x: float, pixel_y: float) -> bool:
	# 二代徐州的左厢与大殿共用一张连通图，不再按一代楼层筛掉卧床人物。
	if category == 3 and is_instance_valid(_database.terrain):
		return true
	var separate_tents: bool = has_separate_tents(state.place)
	if not is_indoor(category) and not separate_tents:
		return true
	var x: int = floori(pixel_x / float(ViewportRules.TILE_PIXELS))
	var y: int = ViewportRules.sample_encoded_tile_y(floori(pixel_y), 0)
	if separate_tents:
		return int(x / REGION_WIDTH) == int(state.x / REGION_WIDTH) \
				and int(y / ViewportRules.ENCODED_REGION_STRIDE) == int(state.y / ViewportRules.ENCODED_REGION_STRIDE)
	return _indoors.contains(category, x, y, state.map_variants, state.x, state.y)


func try_get_block(place: int, category: int, x: int, continuous_y: int, variant_flags,
		existing_block: int, anchor_x: int = -1, anchor_encoded_y: int = -1) -> Array:
	var block: int = existing_block
	if not supports(category):
		return [false, block]
	if is_indoor(category):
		return _indoors.try_get_block(place, category, x, continuous_y, variant_flags, existing_block,
				anchor_x, anchor_encoded_y)
	var region: int = _region_at(x, continuous_y)
	if category == 0:
		var local_regions = _place_regions[place] if place >= 0 and place < _place_regions.size() else null
		if _is_local_world_place(place) and local_regions != null:
			if local_regions.has(region) and _is_visible(category, existing_block):
				return [false, block]
			var bounds := _outdoor_bounds[place]
			var pos := Vector2i(x, continuous_y) - bounds.position
			# 关口南北两条返回带在原图外一格。两侧只延伸地形，不能把相邻地图的出口也画进来。
			if pos.x >= 0 and pos.x < bounds.size.x and (pos.y == -1 or pos.y == bounds.size.y) \
					and region >= 0 and _database.data.tilesets[0].behaviors[existing_block] == 0x0F:
				return [false, block]
			return [true, _pass_exterior(place, pos, bounds.size.x)]
		if region >= 0 and _world_regions[region] and _is_visible(category, existing_block):
			return [false, block]
		block = _world_exterior(x, continuous_y, variant_flags)
		return [true, block]

	if place < 0 or place >= _place_regions.size() or _place_regions[place] == null:
		return [false, block]
	var owned: Dictionary = _place_regions[place]
	var local: bool = owned.has(region)
	if _tent_interiors[place]:
		# The ROM surrounds these tents with black return tiles, including
		# inside their own record. Paint the whole exterior in camp soil.
		var anchor: int = _region_at(anchor_x, ViewportRules.encoded_tile_y_to_continuous_tile_y(anchor_encoded_y))
		if local and (not owned.has(anchor) or anchor == region) and existing_block != TENT_EXIT \
				and _is_visible(category, existing_block):
			return [false, block]
		block = PASS_SOIL
		return [true, block]
	if local and _is_visible(category, existing_block):
		return [false, block]

	if category == 5:
		var extension := _town_exterior(place, x, continuous_y, variant_flags)
		if extension >= 0:
			return [true, extension]
	var ground: int
	if place in SNOW_TOWNS:
		ground = TOWN_SNOW
	elif place == 127:
		# 与楼桑村底图的 18、19 交错铺法对齐。第一行连续坐标为 345。
		ground = VILLAGE_EARTH + ((x + continuous_y + 1) & 1)
	elif place == 104:
		ground = 0xB8  # Snowy Changshan pass.
	elif place == 113:
		ground = 0x5D  # Scorched Luoyang.
	elif category == 4:
		ground = PASS_SOIL
	else:
		ground = TOWN_GRASS
	block = ground
	var water = _town_water_regions[place]
	if not local and water != null and water.has(region):
		block = _database.rom_block_at(x, _encoded(continuous_y), category, variant_flags)
	return [true, block]


# 起伏只取决于离原图的格数。缩放、滚动和转场快照使用同一条轮廓，左右不镜像。
static func _slope(distance: int, phase: float) -> int:
	var t := float(distance)
	return roundi(1.5 * sin(t * 0.34 + phase) + 1.4 * sin(t * 0.64 - phase))


static func _pass_exterior(place: int, pos: Vector2i, width: int) -> int:
	var right := pos.x >= width
	var distance := pos.x - width + 1 if right else -pos.x
	var ground := WORLD_SNOW if place == 40 else WORLD_GRASS
	if distance <= 0:
		return ground
	var top := _slope(distance - 1, 1.7 if right else 0.0)
	var bottom := _slope(distance - 1, 1.0 if right else -2.0)
	match place:
		32: # 汜水关的两翼在第 1 至 12 行与原山体相连。
			var taper := mini(2, distance / 4)
			if pos.y >= 1 + taper - top and pos.y <= 12 - taper + bottom:
				return WORLD_MOUNTAIN
		40: # 广宗城前的雪山道贯穿整页，向两头逐渐张开。
			var taper := mini(3, (distance - 1) / 2)
			if pos.y >= taper - top and pos.y <= 14 - taper + bottom:
				return SNOW_MOUNTAIN
		33: # 洛阳林道的两侧林带高度不同，北面单独留出城楼前的空地。
			if pos.y >= mini(11, (10 if right else 8) - top) and pos.y <= 14 + bottom:
				return WORLD_FOREST
	return ground


# 广宗外墙呈阶梯形。西门留出进城的山道，南门外保留雪原。
func guangzong_hills(tile: Vector2i) -> bool:
	var pos := tile - _outdoor_bounds[103].position
	var west := clampi(pos.y - 12, 0, 17) - 5 + _slope(pos.y, 0.4)
	var east := 21 + clampi(pos.y + 2, 0, 16) + _slope(pos.y, 2.2)
	if pos.x <= west:
		return absi(pos.y - 5 - _slope(pos.x, 1.0) / 2) >= 3
	return pos.x >= east


func _town_exterior(place: int, x: int, y: int, flags) -> int:
	var bounds := _outdoor_bounds[place]
	# 长沙南流的河道从底图最后一行延续到屏外。
	if place == 101 and y >= bounds.end.y and x >= 438 and x <= 440:
		return TOWN_WATER
	if x >= bounds.position.x and x < bounds.end.x:
		return -1
	# 汝南和晋都的西山伸出城墙。只接山脊，不复制密道口。
	if place in [84, 88] and x < bounds.position.x:
		var distance := bounds.position.x - x
		var row := y - bounds.position.y
		if row >= (15 if place == 84 else 17) - _slope(distance, 0.0) \
				and row <= (29 if place == 84 else 28) + _slope(distance, 2.1):
			return TOWN_MOUNTAIN
	# 水面按原河宽延伸。边缘记录可能与别的城共用，只读本城拥有的水格。
	if y >= bounds.position.y and y < bounds.end.y:
		var edge := clampi(x, bounds.position.x, bounds.end.x - 1)
		var region := _region_at(edge, y)
		if (_place_regions[place].has(region) or _town_water_regions[place].has(region)) \
				and _database.rom_block_at(edge, _encoded(y), 5, flags) == TOWN_WATER:
			return TOWN_WATER
	return -1


func _find_town_water_regions(place: int, owned: Dictionary) -> Dictionary:
	var water: Dictionary = {}
	for region in owned:
		var cx: int = region % COLUMNS
		var cy: int = int(region / COLUMNS)
		for y in range(maxi(0, cy - 1), mini(ROWS - 1, cy + 1) + 1):
			for x in range(maxi(0, cx - 1), mini(COLUMNS - 1, cx + 1) + 1):
				var neighbor: int = y * COLUMNS + x
				var record: int = _database.data.regions[neighbor].record
				# Blank water, Bohai's snow bank, and Wancheng's grassy bank.
				if record == 479 or (place == 105 and record == 438) or (place == 110 and record == 495):
					water[neighbor] = true
	return water


# Outdoor 31 is an open doorway and 03 is a stair or exit. Both use
# solid black art for the opening inside the surrounding architecture.
static func _is_visible(category: int, block: int) -> bool:
	if category == 0:
		return block > 0 and block < 0x68
	if block <= 0 or block >= 0xC7 or block == 0xA3 or block == 0xC5:
		return false
	return category != 6 or not (block == 0x7D or block == 0x7E or block == 0x80 or block == 0x9D)


func _seed(place: int, x: int, encoded_y: int) -> void:
	var place_obj = _database.place(place) if place >= 0 and place < 128 else null
	var is_cat4_plus: bool = place_obj != null and place_obj.category >= 4
	if place < 0 or place >= _place_regions.size() \
			or (not is_cat4_plus and not _is_local_world_place(place)) \
			or encoded_y < 0 or encoded_y >= ROWS * ViewportRules.ENCODED_REGION_STRIDE:
		return
	var region: int = _region_at(x, ViewportRules.encoded_tile_y_to_continuous_tile_y(encoded_y))
	if region < 0:
		return
	if _place_regions[place] == null:
		_place_regions[place] = {}
	_place_regions[place][region] = true


static func _is_local_world_place(place: int) -> bool:
	return place == 32 or place == 33 or place == 40


func _complete_region_group(place: int, first: int, last: int) -> void:
	var owned = _place_regions[place]
	if owned == null:
		return
	var queue: Array = owned.keys()
	var head := 0
	while head < queue.size():
		var popped = queue[head]
		head += 1
		for region in _neighbors(popped):
			var record: int = _database.data.regions[region].record
			if record >= first and record <= last and not owned.has(region):
				owned[region] = true
				queue.append(region)


func _index_world_boundary() -> void:
	_world_regions.resize(COLUMNS * ROWS)
	_west_edge.resize(ROWS)
	_west_edge.fill(COLUMNS * REGION_WIDTH)
	for region in range(COLUMNS * ROWS):
		var row: int = int(region / COLUMNS)
		var record: int = _database.data.regions[region].record
		# 记录 0 兼作外部填充，只有四面与主地图相连的 (18,17) 是真正的江岸。
		# 539 是洞窟，23 行以南为独立关卡和结局场景，不能当成野外地形。
		var world: bool = row >= 3 and row <= 22 \
				and (record >= 1 and record <= 268 or record in [538, 540, 541, 542, 545, 546, 548]
						or (record == 0 and region == 17 * COLUMNS + 18))
		if world:
			_world_regions[region] = 1
			_west_edge[row] = mini(_west_edge[row], region % COLUMNS * REGION_WIDTH)


func _world_exterior(x: int, y: int, flags) -> int:
	# 西北雪山一直延伸到最北排东端的海岬。区角的长城和半格水岸不能向外重复。
	if y < 6 * REGION_HEIGHT:
		var cape := 17 * REGION_WIDTH + clampi((y - 3 * REGION_HEIGHT) / 2, 0, 6)
		return SNOW_MOUNTAIN if x < cape else SEA
	# 西南两段山墙之间的空区由山脊接合，沿最南端向西收坡，独立关卡不出现在野外。
	if y >= 21 * REGION_HEIGHT:
		var foothill := 11 * REGION_WIDTH - maxi(0, y - 23 * REGION_HEIGHT) * 3
		return WORLD_MOUNTAIN if x < foothill else SEA
	# 逐行读取西界，转角处不能拿上一行的南沿当成海面。
	var left := _west_edge[y / REGION_HEIGHT]
	if x < left and left < COLUMNS * REGION_WIDTH:
		var edge: int = _database.rom_block_at(left, _encoded(y), 0, flags)
		if edge in [SEA, 0x2a, 0x2b, WORLD_MOUNTAIN, SNOW_MOUNTAIN]:
			return edge
	return SEA


static func _region_at(x: int, y: int) -> int:
	return int(y / REGION_HEIGHT) * COLUMNS + int(x / REGION_WIDTH) \
			if (x >= 0 and x < COLUMNS * REGION_WIDTH and y >= 0 and y < ROWS * REGION_HEIGHT) else -1


static func _encoded(continuous_y: int) -> int:
	return ViewportRules.continuous_tile_y_to_encoded_tile_y(continuous_y)


static func _neighbors(region: int) -> Array:
	var out: Array = []
	if region % COLUMNS > 0:
		out.append(region - 1)
	if region % COLUMNS < COLUMNS - 1:
		out.append(region + 1)
	if region >= COLUMNS:
		out.append(region - COLUMNS)
	if region < (ROWS - 1) * COLUMNS:
		out.append(region + COLUMNS)
	return out
