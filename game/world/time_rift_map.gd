class_name TimeRiftMap
extends RefCounted
## 使用一代空闲的地点号。室内以独立图页复用，回程由存档的逐层返回点决定。
const SITE_NAMES := {54: "雒城", 55: "成都", 56: "鲁城", 57: "鲁城南关", 58: "祁山关",
	59: "洛阳西关", 60: "荥阳关", 61: "室内"}
const ROOMS := 61
const FIRST_PASS := 57
# 关内两格高的石灯只参与前景和投影。通行判定始终读原始地形表。
const LAMP_TOP := 0xa3
const LAMP_BASE := 0xa4
const SITES := "res://assets/maps/rift_sites.json"
const PAGE_STRIDE := 112
const PAGE_COLUMNS := 4
static var _sites := {}
const CAVE := 74
const WORLD := 75
const CAVE_RECT := Rect2i(128, 270, 32, 75)
const WORLD_RECT := Rect2i(0, 0, 512, 345)
const RUBBLE := 0x70 # 洛阳东侧封路的巨石
const ENTRANCE := Vector2i(141, 344)
const EXIT := Vector2i(149, 273)
const YUAN_SHU := Vector2i(144, 273)
# 原有五处宝箱。物品用本作补给，宝箱位随存档保存，重挑战不刷新。
const CHESTS := [
	Vector3i(157, 291, 0x34), Vector3i(141, 303, 0x30), Vector3i(132, 306, 0x34),
	Vector3i(152, 325, 0x33), Vector3i(156, 333, 0x30),
]
# 位置按制图时的连续行表示。只有进入原来的行军系统时才转换为带填充行的 Y。
const GATES := [Vector2i.ZERO, EXIT, Vector2i(55, 161), Vector2i(173, 63), Vector2i(287, 121)]
const LUOYANG_PASS := Vector2i(274, 123) # 西南关口右半扇
const START := [Vector2i.ZERO, Vector2i(141, 343), Vector2i(54, 149), Vector2i(184, 75), LUOYANG_PASS + Vector2i.UP]
const FACING := [0, 0, 2, 0, 0]
const OLD_LUOYANG_BOUNDS := Rect2i(282, 115, 28, 10)
const ROUTES := "res://assets/maps/rift_routes.json"
const FLOOR := "."
const TRANSFER := "+"
const BLOCKED := "#"
static var _routes := {}
const NAMES := ["", "袁术山洞", "成都城外", "鲁城城外", "洛阳城外"]


static func contains(place: int) -> bool:
	return place == CAVE or place == WORLD or SITE_NAMES.has(place)


static func is_pass(place: int) -> bool:
	return place >= FIRST_PASS and place < ROOMS


static func sites() -> Dictionary:
	if _sites.is_empty():
		_sites = JSON.parse_string(FileAccess.get_file_as_string(SITES))
	return _sites


static func page_id(place: int, point: Vector2i) -> int:
	if place != ROOMS:
		return place
	return ROOMS + point.x / PAGE_STRIDE + (point.y / PAGE_STRIDE) * PAGE_COLUMNS


static func site_tile(place: int, point: Vector2i) -> String:
	return _tile(sites().get(str(page_id(place, point)), {}), point)


static func destination(stage: int, place: int, point: Vector2i) -> int:
	if place == WORLD:
		for id: int in SITE_NAMES:
			if id == ROOMS:
				continue
			var page: Dictionary = sites()[str(id)]
			if stage == int(page.stage) and point.y == int(page.gateY) and \
					point.x <= int(page.gateX) and point.x > int(page.gateX) - int(page.gateWidth):
				return id
	elif SITE_NAMES.has(place) and place != ROOMS:
		var doors: Dictionary = sites()[str(place)].doors
		return int(doors.get("%d,%d" % [point.x, point.y], -1))
	return -1


## 门外站位、进入方向、图页必须逐层吻合，避免读档越过首领或从别城的房间返回。
static func valid_position(state: GameState) -> bool:
	var stage := state.rift_stage
	var point := cell(state.x, state.y)
	if not state.campaign_cleared or not ViewportRules.is_canonical_tile_y(state.y) \
			or (stage == 4 and state.rift_gate_open) or state.returns == null:
		return false
	if not SITE_NAMES.has(state.place):
		return state.place == (CAVE if stage == 1 else WORLD) and state.returns.is_empty() \
			and can_stand(stage, point, state.rift_gate_open)
	if stage == 1 or state.returns.size() != (2 if state.place == ROOMS else 1) \
			or site_tile(state.place, point) != FLOOR:
		return false
	var child := page_id(state.place, point)
	for i in range(state.returns.size() - 1, -1, -1):
		var ret: GameState.WorldReturn = state.returns[i]
		if ret.direction < 0 or ret.direction > 3 or not ViewportRules.is_canonical_tile_y(ret.y):
			return false
		var outside := cell(ret.x, ret.y)
		var door := outside - Vector2i(WorldNavigation.DELTA_X[ret.direction], WorldNavigation.DELTA_Y[ret.direction])
		if i == 0:
			if ret.place != WORLD or route_at(stage, outside) != FLOOR or \
					(door == GATES[stage] and not state.rift_gate_open):
				return false
		elif not SITE_NAMES.has(ret.place) or ret.place == ROOMS or site_tile(ret.place, outside) != FLOOR:
			return false
		if destination(stage, ret.place, door) != child:
			return false
		child = ret.place
	return true


## 二代通行属性在换色和合并地块之前取出。每一关只保留从出发点连通的陆地及其入口。
static func route_at(stage: int, point: Vector2i) -> String:
	if _routes.is_empty():
		_routes = JSON.parse_string(FileAccess.get_file_as_string(ROUTES))
	return _tile(_routes.get(str(stage), {}), point)


static func _tile(area: Dictionary, point: Vector2i) -> String:
	if area.is_empty():
		return BLOCKED
	var offset := point - Vector2i(int(area.x), int(area.y))
	if offset.y < 0 or offset.y >= area.rows.size():
		return BLOCKED
	var row: String = area.rows[offset.y]
	return row[offset.x] if offset.x >= 0 and offset.x < row.length() else BLOCKED


static func can_stand(stage: int, point: Vector2i, gate_open: bool) -> bool:
	if stage < 1 or stage > 4:
		return false
	if point == GATES[stage]:
		return gate_open and stage == 1
	if stage == 1 and not gate_open and point.y == YUAN_SHU.y and point.x >= YUAN_SHU.x:
		return false
	return route_at(stage, point) == FLOOR


## 石堆南排向西多伸出一格，旧档可能正好停在该格。
static func behind_luoyang_rocks(point: Vector2i) -> bool:
	return point.x >= 293 or point == Vector2i(292, 121)


static func cell(x: int, y: int) -> Vector2i:
	return Vector2i(x, ViewportRules.encoded_tile_y_to_continuous_tile_y(y))


static func encoded(point: Vector2i) -> Vector2i:
	return Vector2i(point.x, ViewportRules.continuous_tile_y_to_encoded_tile_y(point.y))
