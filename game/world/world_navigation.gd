#
# Dictionary<int,List<...>> → GDScript Dictionary（key int，value Array）；
# IReadOnlyList<T> 返回 → Array；Array.Empty<T>() → []。
extends RefCounted
class_name WorldNavigation

const ChestMapRulesScript := preload("res://game/world/chest_map_rules.gd")
const ViewportRulesScript := preload("res://game/world/viewport_rules.gd")

var database = null  # RomDatabase；_init 注入
var warps := {}  # Dictionary[int, Array[RomWarp]]
var npcs := {}  # Dictionary[int, Array[RomNpc]]
var is_visible: Callable = Callable()  # Func<RomNpc,bool>
var lookup_npc: Callable = Callable()  # Func<int,int,int,RomNpc>
const DELTA_X: Array = [0, 1, 0, -1]
const DELTA_Y: Array = [-1, 0, 1, 0]


static func neighbor_y(encoded_y: int, direction: int) -> int:
	return ViewportRulesScript.offset_tile_y(encoded_y, DELTA_Y[direction & 3])


static func is_inside_map(x: int, encoded_y: int) -> bool:
	return x >= 0 and x < 512 and encoded_y >= 0 and encoded_y < 1024 and ViewportRulesScript.is_canonical_tile_y(encoded_y)


func _init(database_) -> void:
	database = database_
	for warp in database.data.warps:
		var key: int = warp.source_y * 512 + warp.source_x
		if not warps.has(key):
			warps[key] = []
		warps[key].append(warp)
	for npc in database.data.npcs:
		if not npcs.has(npc.place):
			npcs[npc.place] = []
		npcs[npc.place].append(npc)


func get_npcs(place: int) -> Array:
	return npcs[place] if npcs.has(place) else []


func npc_at(place: int, x: int, y: int):
	if lookup_npc.is_valid():
		return lookup_npc.call(place, x, y)
	for npc in get_npcs(place):
		if npc.x == x and npc.y == y and (not is_visible.is_valid() or is_visible.call(npc)):
			return npc
	return null


func warp_at(x: int, y: int):
	var values = warps.get(y * 512 + x, null)
	return values[0] if values != null and values.size() != 0 else null


func category(place: int) -> int:
	var data = database.place(place)
	return 0 if data == null else data.category


## 旧存档和原始村民部署可能就在新岸壁上。沿相连陆地退到最近的空地，不跨河、门或桥。
static func inland(db: RomDatabase, state: GameState, origin: Vector2i, occupied: Callable) -> Vector2i:
	var queue := [origin]
	var seen := {origin: true}
	var index := 0
	while index < queue.size():
		var pos: Vector2i = queue[index]
		index += 1
		for dir: int in [3, 0, 1, 2]:
			var cell := Vector2i(pos.x + DELTA_X[dir], neighbor_y(pos.y, dir))
			if seen.has(cell) or not is_inside_map(cell.x, cell.y):
				continue
			seen[cell] = true
			var block := db.block_at(cell.x, cell.y, 5, state.map_variants, state.place)
			if block in WorldVisualRules.TOWN_CHANNEL or db.data.tilesets[2].behaviors[block] >= 6:
				continue
			queue.append(cell)
			if db.on_land_bank(state.place, cell.x, cell.y, state.map_variants, block) or occupied.call(cell):
				continue
			if state.place == PlaceMap.LOU_SANG_PLACE and (db.block_at(cell.x - 1, cell.y, 5, state.map_variants, state.place) == 0x7d \
					or db.block_at(cell.x + 1, cell.y, 5, state.map_variants, state.place) == 0x7d):
				continue
			return cell
	return origin


func restore_bank_position(state: GameState, trail: PartyTrail) -> void:
	if state.place != PlaceMap.LOU_SANG_PLACE and state.place not in WorldVisualRules.ISLAND_TOWNS:
		return
	if database.on_land_bank(state.place, state.x, state.y, state.map_variants):
		var taken := func(cell: Vector2i) -> bool:
			for npc in get_npcs(state.place):
				if npc.x == cell.x and npc.y == cell.y:
					return true
			return false
		var dest := inland(database, state, Vector2i(state.x, state.y), taken)
		state.x = dest.x
		state.y = dest.y
		trail.reset(state)
		return
	for point in state.world_trail:
		var x := int(point.x) + int(point.visual_offset_x / 16)
		var y := ViewportRulesScript.offset_tile_y(point.y, int(point.visual_offset_y / 16))
		if database.on_land_bank(state.place, x, y, state.map_variants):
			trail.reset(state)
			return


func can_enter(state: GameState, x: int, y: int, walk_through_walls: bool = false) -> bool:
	if not is_inside_map(x, y):
		return false
	if npc_at(state.place, x, y) != null:
		return false
	if TimeRiftMap.SITE_NAMES.has(state.place):
		return state.campaign_cleared and state.rift_stage > 1 and \
				TimeRiftMap.site_tile(state.place, TimeRiftMap.cell(x, y)) == TimeRiftMap.FLOOR
	if TimeRiftMap.contains(state.place):
		return state.campaign_cleared and TimeRiftMap.can_stand(
			state.rift_stage, TimeRiftMap.cell(x, y), state.rift_gate_open)
	var behavior: int = database.behavior_at(x, y, category(state.place), state.map_variants, state.place,
			ChestMapRulesScript.opened_mask(state, state.place))
	# 边界外一格也可能是正常出口。保留门、楼梯和回城触发，穿墙只放宽地形限制。
	if not walk_through_walls:
		return behavior < 0x10
	if behavior == 0x0e or (behavior == 0x0f and not state.returns.is_empty()):
		return true
	if is_instance_valid(database.terrain):
		var layout: PlaceTerrain = database.terrain.layout_for(state.place)
		if layout != null:
			var cell := Vector2i(x, ViewportRulesScript.encoded_tile_y_to_continuous_tile_y(y))
			return layout.painted_block(cell) > 0
	# 旧地图模式没有整图，排除黑色空白格。
	return database.block_at(x, y, category(state.place), state.map_variants, state.place) > 0
