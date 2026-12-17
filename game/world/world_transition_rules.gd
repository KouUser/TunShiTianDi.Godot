extends RefCounted
class_name WorldTransitionRules

const CampaignContractsScript := preload("res://game/story/campaign_contracts.gd")
const SiegeRulesScript := preload("res://game/story/siege_rules.gd")
const WorldNavigationScript := preload("res://game/world/world_navigation.gd")

const GUARD_MOVED_FLAG: int = 0xA709
const SI_SHUI_PASS := 0x20
const SI_SHUI_CAMP := 0x78
const CAMP_NORTH_Y := 48
const CAMP_SOUTH_Y := 62

# FC bank 0E $8DE3 lists the cities in menu order. $8DF0 stores
# their outdoor landing squares separately from their entrance warps.
const TRAVEL_CHARM_CITIES: Array = [
	[0x7E, 295, 124], [0x70, 209, 162], [0x6F, 170, 138], [0x6A, 146, 140],
	[0x66, 268, 93], [0x65, 225, 264], [0x5F, 105, 226], [0x5D, 113, 204],
	[0x5C, 181, 332], [0x58, 271, 302], [0x57, 317, 266], [0x54, 305, 220],
]


static func travel_to_city(state, x: int, y: int) -> void:
	if TimeRiftMap.contains(state.place):
		return
	state.returns.clear()
	state.field_tactic_cave_entry_warp_id = -1
	state.set_flag(GUARD_MOVED_FLAG, false)
	state.place = 0
	state.direction = from_nes_direction(1)
	state.x = x
	state.y = y


static func try_apply(state, db, behavior: int) -> bool:
	if state == null or db == null:
		push_error("ArgumentNullException: state/db")
		return false
	if TimeRiftMap.contains(state.place):
		return false
	if behavior == 0x0E:
		var entry = entry_for_step(state, db, state.x, state.y)
		if entry == null:
			return false
		state.field_tactic_cave_entry_warp_id = -1
		state.set_flag(GUARD_MOVED_FLAG, false)
		var ret = GameState.WorldReturn.new()
		ret.x = state.x
		ret.y = state.y
		ret.place = state.place
		ret.direction = state.direction
		state.returns.append(ret)
		state.x = entry.destination_x
		state.y = entry.destination_y
		state.place = entry.place
		state.direction = from_nes_direction((entry.raw[0] >> 6) & 3)
		# 两处入口的原记录只有南侧落点。进门前的行走方向保存在返回栈中。
		if ret.direction == 2:
			if ret.place == 0 and entry.place == SI_SHUI_PASS:
				state.y = 384
				state.direction = 2
			elif ret.place == SI_SHUI_PASS and entry.place == SI_SHUI_CAMP:
				state.y = CAMP_NORTH_Y
				state.direction = 2
		# $BCF0-$BD24 substitutes rebuilt Luoyang after the ending flag.
		if entry.place == 0x21 and (state.campaign_cleared or (
				state.map_variants != null and state.map_variants.size() > 2 and state.map_variants[2] != 0)):
			state.x = 175
			state.y = 430
			state.place = 0x51
			state.direction = from_nes_direction(0)
		state.set_flag(CampaignContractsScript.CampaignFlags.place_entered(state.place), true)
		return true
	if behavior != 0x0F:
		return false
	var stairs = find_stair(db, state.x, state.y, state.place)
	if stairs != null:
		var dest_place = db.place(stairs.place)
		var destination_is_cave: bool = dest_place != null and dest_place.category == 2
		if state.place == 0 and destination_is_cave:
			state.field_tactic_cave_entry_warp_id = stairs.id
		else:
			var cur_place = db.place(state.place)
			var current_is_cave: bool = cur_place != null and cur_place.category == 2
			if (not destination_is_cave) or (not current_is_cave):
				state.field_tactic_cave_entry_warp_id = -1
		apply_stair(state, stairs)
		return true
	return pop_parent(state)


## Find the original exit paired to this playthrough's cave entrance.
static func find_cave_retreat(state, db):
	if CaoCaoTomb.contains(state.place):
		return CaoCaoTomb.surface_exit()
	if TimeRiftMap.contains(state.place) or state.field_tactic_cave_entry_warp_id < 229:
		return null
	var cur_place = db.place(state.place)
	if not (cur_place != null and cur_place.category == 2):
		return null
	var entry = null
	for row in db.data.warps:
		if row.id == state.field_tactic_cave_entry_warp_id:
			entry = row
			break
	if entry == null:
		return null
	var entry_place = db.place(entry.place)
	if not (entry_place != null and entry_place.category == 2):
		return null
	if not WorldNavigationScript.is_inside_map(entry.source_x, entry.source_y):
		return null
	if db.behavior_at(entry.source_x, entry.source_y, 0, state.map_variants) >= 0x10:
		return null
	# Several routes share one cave place. Match the recorded surface
	# entrance and the adjacent inverse stairs, then use the exit landing.
	for row in db.data.warps:
		if row.id >= 229 and row.place == 0 \
				and row.destination_x == entry.source_x and row.destination_y == entry.source_y \
				and absi(row.source_x - entry.destination_x) + absi(row.source_y - entry.destination_y) <= 2:
			return row
	return null


static func try_retreat_cave(state, db) -> bool:
	var exit = find_cave_retreat(state, db)
	if exit == null:
		return false
	state.field_tactic_cave_entry_warp_id = -1
	apply_stair(state, exit)
	return true


static func apply_stair(state, stairs) -> void:
	state.set_flag(GUARD_MOVED_FLAG, false)
	state.set_flag(CampaignContractsScript.CampaignFlags.place_exited(state.place), true)
	state.x = stairs.destination_x
	state.y = stairs.destination_y
	state.place = stairs.place
	state.direction = from_nes_direction((stairs.raw[4] >> 5) & 3)


static func find_ordinary_entry(db, x: int, y: int):
	# 240 original pointers alias 230 distinct records numbered 0..229.
	for warp in db.data.warps:
		if warp.id <= 229 and warp.source_y == y and (warp.source_x == x or warp.source_x + 1 == x):
			return warp
	return null


## 目标格已确认是入口。离开双格门后仍站在门上，横跨同一扇门不算再次进入。
static func entry_for_step(state: GameState, db: RomDatabase, x: int, y: int) -> RomData.RomWarp:
	var entry = find_ordinary_entry(db, x, y)
	var dx: int = WorldNavigationScript.DELTA_X[state.direction & 3]
	if entry == null or dx == 0 or find_ordinary_entry(db, x - dx, y) != entry:
		return entry
	# 单格门旁的普通地面也能匹配 source_x + 1，必须核对起步格的实际地形。
	var place = db.place(state.place)
	var category: int = place.category if place != null else 0
	if db.behavior_at(x - dx, y, category, state.map_variants, state.place) == 0x0E:
		return null
	return entry


# 新殿堂使用原来的事件编号。左厢楼梯对应原来的东侧入口，偏殿和开锁条件不变。
static func find_stair(db, x: int, y: int, place: int = -1):
	if CaoCaoTomb.contains(place):
		return CaoCaoTomb.stair(place, x, y)
	if place in [9, 35] and is_instance_valid(db.terrain):
		if place == 9 and x == 8 and y == 388:
			x = 32
			y = 391
		elif place == 35 and x == 136 and y == 708:
			x = 160
			y = 711
	# 176 stair pointers include aliases, record 229 shared with the
	# entry table and an all-zero sentinel at index 391 (not exported).
	for warp in db.data.warps:
		if warp.id >= 229 and warp.source_x == x and warp.source_y == y:
			return warp
	return null


static func pop_parent(state) -> bool:
	if state.returns == null or state.returns.size() == 0:
		return false
	state.field_tactic_cave_entry_warp_id = -1
	state.set_flag(GUARD_MOVED_FLAG, false)
	var departed_place: int = state.place
	var exit_y: int = state.y
	state.set_flag(CampaignContractsScript.CampaignFlags.place_exited(departed_place), true)
	var previous = state.returns[state.returns.size() - 1]
	state.returns.pop_back()
	state.x = previous.x
	state.y = previous.y
	state.place = previous.place
	state.direction = from_nes_direction(1)
	if departed_place == SI_SHUI_CAMP and previous.place == SI_SHUI_PASS:
		state.direction = 0 if exit_y < CAMP_NORTH_Y else 2
		return true
	if departed_place == SI_SHUI_PASS and previous.place == 0:
		# 未过关只能退回原来一侧，防止借传送越过华雄。通关后可双向穿行。
		if state.story_phase < 2 or not SiegeRulesScript.is_owned(state, 6):
			state.direction = 0 if previous.direction == 2 else 2
			state.y = WorldNavigationScript.neighbor_y(state.y, state.direction)
		else:
			state.direction = 0 if exit_y < 384 else 2
		return true

	# $BE63-$BEE2 adjusts the exit landing for specific story gates.
	# Story phase ($6010) is separate from geographic encounter chapter ($6026).
	# These are direct INC/DEC $60 instructions, not D7B1 walking
	# offsets. Keep their original scripted arithmetic: all eight
	# corresponding real entry-parent rows lie away from the seam.
	var phase: int = state.story_phase
	if departed_place == 0x69 and not state.flag(CampaignContractsScript.CampaignFlags.story_bit(8)):
		state.y += 1
	elif phase < 3 and (departed_place == 0x6F or (departed_place == 0x21 and not SiegeRulesScript.is_owned(state, 0x0A))):
		state.y += 1
	elif departed_place == 0x28 and not SiegeRulesScript.is_owned(state, 0x16):
		state.y += 1
	elif departed_place == 0x64 and not SiegeRulesScript.is_owned(state, 0x1B):
		state.y -= 1
	elif departed_place == 0x33 and not state.flag(CampaignContractsScript.CampaignFlags.place_changed(0x33)):
		state.x += 1
	elif departed_place == 0x5F and not state.flag(CampaignContractsScript.CampaignFlags.story_bit(0x15)):
		state.y -= 1
	return true


static func from_nes_direction(direction: int) -> int:
	match direction & 3:
		0:
			return 0
		1:
			return 2
		2:
			return 3
		_:
			return 1
