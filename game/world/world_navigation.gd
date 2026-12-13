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


func can_enter(state: GameState, x: int, y: int, walk_through_walls: bool = false) -> bool:
	if not is_inside_map(x, y):
		return false
	if npc_at(state.place, x, y) != null:
		return false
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
