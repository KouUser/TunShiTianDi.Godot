#
# 结构决策：
#   ICampaignQuestItemContext → GDScript 无接口，GameState 鸭子类型满足
#   语义）→ GDScript 同为引用语义，无需 clone()。
#     TrySpokenCityFlag(id)            → [ok, cityFlag]
#     TryCitySpokenFlag(id)            → [ok, spokenFlag]
#     DeploymentTables()               → [order, statuses]（校验失败 → null）
#     StoreMember(id)                  → [ok, refusalDialogue]
#     DismissReserve(index)            → [ok, refusalDialogue]
#     TryPaySurrenderHorse()           → [ok, sourceOffset]
#   Recruit(id, maximumSoldiersOrDatabase)：第二实参为 RomDatabase 时先取
#   NostalgicOfficer.ArmyCap，为 int 时直接使用；两重载体逐行分立为
#   _RecruitWithCap / _RecruitCore。
# - NewGame(true/false) 工厂字段初值逐行照抄（全游戏初始状态）。
#   保持 ROM 初值 314/100/100（与原生新档一致）。
extends RefCounted
class_name GameState

const CampaignContractsScript := preload("res://game/story/campaign_contracts.gd")
const FormationRulesScript := preload("res://game/battle/formation_rules.gd")
const NostalgicOfficerScript := preload("res://game/data/nostalgic_officer.gd")
const OfficerLootScript := preload("res://game/data/officer_loot.gd")
const ChestMapRulesScript := preload("res://game/world/chest_map_rules.gd")
const PartyDeploymentRulesScript := preload("res://game/battle/party_deployment_rules.gd")
const ProgressionScript := preload("res://game/state/progression.gd")
const RosterRulesScript := preload("res://game/story/roster_rules.gd")
const SurrenderRulesScript := preload("res://game/battle/surrender_rules.gd")
const SanguowaiTacticsScript := preload("res://game/data/sanguowai_tactics.gd")

const ROM_SHA256 := "2d31d89989cf0fa69737d39cf83aec49efb1d0e6cd55412015180e9150c35d66"

var version: int = 2
var rom_sha256: String = ROM_SHA256
var commander_name: String = "刘备"
var play_seconds: float = 0.0
var saved_at_unix: int = 0
var has_saved_position: bool = true
var x: int = 454
var y: int = 18
var place: int = 5
var direction: int = 0
var level: int = 1
var experience: int = 0
var gold: int = 0
var food: int = 0
var chapter: int = 0
var story_phase: int = 1
var sp: int = 0
var maximum_sp: int = 10
var strategist_id: int = -1
var spent_sp: int = 0
var strategy_capacity: int = 0
var steps: int = 0
var encounter_steps: int = 0
var speed_steps: int = 0
var smoke_steps: int = 0
var random_seed: int = 19890519
var zuo_ci_route: Array[int] = []
var zuo_ci_wins := 0
var campaign_cleared := false
var rift_stage := 0
var rift_gate_open := false
var rift_clears := 0
var party = []
var formation = []  # Array[int]
var flags = []  # Array[int]
var defeated_battles = []  # Array[int]
var opened_treasures = []  # Array[int]
var map_variants = []  # Array[int]（new int[256]）
var returns = []  # Array[WorldReturn]
var field_tactic_cave_entry_warp_id: int = -1
var world_trail = []  # Array[WorldTrailPoint]

var map_formation: int = 0
var _map_formation_slots = []
var map_formation_roster = []  # Array[int]

# Optional v2-save additions. ROM new-game values are all zero; 9AEF
# first recalculates 607C/D after a battle, not when marching begins.
var food_march_counter: int = 0  # ZP8D (native saves also preserve this).
var food_march_interval: int = 0  # 607C, saved by the original ROM.
var food_march_cost: int = 0  # 607D, saved by the original ROM.
# Only 84 bits02/04/40 belong here: pixel delta, smoke, speed item.
# Existing speedSteps/smokeSteps remain the 8B/8A byte counters.
var march_effect_flags: int = 0
# Old native saves had counters but no original84 flags. Import them
# once; inactive leftover8A/8B bytes must never reactivate an effect.
var march_effects_explicit: bool = false
var detox_steps: int = 0
var smoke_from_tactic: bool = false

var reserve = []  # Array[int]
var issued_weapons: Array = []  # 已发放的名将武器编号，读档时保留玩家后续换装。
var vacant_slots = []  # Array[VacantPartySlot]
## 全队未穿戴的装备，每件保存一个完整编号，同名只在展示时合并。
var equipment_bag: Array = []:
	set(items):
		# 队员持有同一个数组的引用，整包替换时也保持引用有效。
		if not is_same(equipment_bag, items):
			equipment_bag.assign(items)
var _invalid_equipment_bag := false

# Original inventory6100..6137 is seven eight-byte officer slots.
# Codes10..16 search the remaining fixed byte slots6138..61FF.
var shared_item_slots = []  # Array[int]（new int[0xC8]）
var legacy_search_migrated: bool = false

var parent_place: int:
	get: return 0 if returns.size() == 0 else returns[returns.size() - 1].place
var global_x: int:
	get: return x
var global_y: int:
	get: return y
var party_count: int:
	get: return min(party.size(), 7)

var map_formation_id: int:
	get: return map_formation if has_valid_map_formation() else FormationRulesScript.FormationId.SCATTER
var map_formation_slots: Array:
	get: return _map_formation_slots if has_valid_map_formation() else []


func _init() -> void:
	map_variants.resize(256)
	map_variants.fill(0)
	shared_item_slots.resize(0xC8)
	shared_item_slots.fill(0)


func has_character(id: int) -> bool:
	return member(id) != null


func has_item(id: int) -> bool:
	if equipment_bag.has(id) or shared_has_item(id):
		return true
	for member in party:
		if member.holds(id):
			return true
	return false


func flag(id: int) -> bool:
	if flags.has(id):
		return true
	var spoken: Array = try_spoken_city_flag(id)
	if spoken[0]:
		return flags.has(spoken[1])
	var city: Array = try_city_spoken_flag(id)
	if city[0]:
		return flags.has(city[1])
	return false


func is_battle_won(id: int) -> bool:
	return defeated_battles.has(id)


func set_flag(id: int, enabled: bool) -> void:
	# Six-digit $63ggvv keys represent one exact general-state byte.
	# A new value replaces the previous one for that general.
	if enabled and id >= 0x630000 and id < 0x640000:
		var prefix: int = id & 0xFFFF00
		for i in range(flags.size() - 1, -1, -1):
			var existing: int = flags[i]
			if existing >= 0x630000 and existing < 0x640000 and (existing & 0xFFFF00) == prefix:
				flags.remove_at(i)
	store_flag(id, enabled)
	# Talk806E stores the one-time bit in the same two city bytes
	# used by scene callbacks. The first NPC is source actor3, so its
	# bit is6700[place].08; actor8 starts6780[place].01.
	var spoken: Array = try_spoken_city_flag(id)
	if spoken[0]:
		store_flag(spoken[1], enabled)
	else:
		var city: Array = try_city_spoken_flag(id)
		if city[0]:
			store_flag(city[1], enabled)
	# 9C95-style notification-byte writes replace the entire byte.
	# Keep the old native whole-byte key readable while synchronizing
	# its individual bit/one-time aliases, including older saves.
	if id >= 0x6780 and id < 0x6800:
		var bit: int = 1
		while bit <= 0x80:
			var bit_key: int = (id << 8) | bit
			var set: bool = enabled and bit == 1
			store_flag(bit_key, set)
			var equivalent: Array = try_city_spoken_flag(bit_key)
			if equivalent[0]:
				store_flag(equivalent[1], set)
			bit <<= 1


func store_flag(id: int, enabled: bool) -> void:
	if enabled:
		if not flags.has(id):
			flags.append(id)
	else:
		flags.erase(id)


static func try_spoken_city_flag(id: int) -> Array:
	if id < 0x40000 or id >= 0x40800:
		return [false, 0]
	var slot: int = (id - 0x40000) & 15
	if slot > 12:
		return [false, 0]
	var place_id: int = (id - 0x40000) >> 4
	var source_bit: int = slot + 3
	var address: int = 0x6700 + place_id + (0x80 if source_bit >= 8 else 0)
	return [true, (address << 8) | (1 << (source_bit & 7))]


static func try_city_spoken_flag(id: int) -> Array:
	if id < 0x670000 or id >= 0x680000:
		return [false, 0]
	var address: int = id >> 8
	var mask: int = id & 255
	if mask == 0 or (mask & (mask - 1)) != 0:
		return [false, 0]
	var bit: int = 0
	while (mask >> bit) != 1:
		bit += 1
	var slot: int = bit + (8 if address >= 0x6780 else 0) - 3
	if slot < 0 or slot > 12:
		return [false, 0]
	return [true, CampaignContractsScript.CampaignFlags.npc_spoken(address & 127, slot)]


## source: RomData.RomCharacter，可为 null（鸭子类型）。
func general_state(id: int, source) -> int:
	if has_character(id):
		return 0xC0
	var prefix: int = 0x630000 + (id << 8)
	for flag in flags:
		if flag >= prefix and flag <= prefix + 255:
			return flag & 255
	if self.flag(CampaignContractsScript.CampaignFlags.general_available(id)):
		return 0x90
	return 0x98 if source != null and source.initial_encounter != 0 else 0x80


func member(id: int):
	for member in party:
		if member.id == id:
			return member
	return null


func is_alive(member) -> bool:
	return member != null and (member.soldiers > 0 or member.zero_soldier_alive)


func active_party() -> Array:
	var tables = deployment_tables()
	if tables == null:
		return []
	var result: Array = []
	for slot in PartyDeploymentRulesScript.battle_physical_slots(tables[0], tables[1]):
		result.append(member_at_physical_slot(slot))
	return result


func map_party_ids() -> Array:
	var tables = deployment_tables()
	if tables == null:
		return []
	var slots: Array = PartyDeploymentRulesScript.map_physical_slots(tables[0], tables[1])
	var ids: Array = []
	for i in range(slots.size()):
		ids.append(member_at_physical_slot(slots[i]).id)
	return ids


func deployment_tables():
	var order: Array = []
	var statuses: Array = []
	for i in range(7):
		order.append(0xFF)
		statuses.append(0)
	for member in party:
		if member.physical_slot < 0 or member.physical_slot >= 7:
			push_error("Deployment requires a valid physical party slot.")
			return null
		statuses[member.physical_slot] = 0 if not is_alive(member) else (0xC0 if member.id == strategist_id else 0x80)
	for i in range(min(formation.size(), 7)):
		var placed = self.member(formation[i])
		order[i] = placed.physical_slot if placed != null else 0xFF
	return [order, statuses]


func remove_item(id: int) -> bool:
	if take_spare(id) or shared_remove_item(id):
		return true
	for member in party:
		if member.consume_item(id):
			return true
		if member.is_equipped(id):
			member.take_entry(OfficerInventory.WORN + FieldInventoryRules.equipment_group(id))
			return true
	return false


func take_spare(id: int) -> bool:
	# 按首次出现的顺序展示同款，卖出多件时保留首件，光标不会跳到另一种装备。
	var index := equipment_bag.rfind(id)
	if index < 0:
		return false
	equipment_bag.remove_at(index)
	return true


func give_item(id: int) -> bool:
	if id >= 0x10 and id < 0x17:
		return try_give_shared_item(id)
	if FieldInventoryRules.equipment_group(id) >= 0:
		equipment_bag.append(id)
		return true
	# 优先补入已有道具堆，同类物品不会因前排有空格而散到多人身上。
	for general_id in formation:
		var owner = member(general_id)
		if owner != null and owner.inventory.has(id):
			return owner.add_item(id)
	for general_id in formation:
		var owner = member(general_id)
		if owner != null and owner.add_item(id):
			return true
	return false


func heal_party() -> void:
	for member in party:
		member.soldiers = member.maximum_soldiers
		member.zero_soldier_alive = false
	sp = 0 if strategist_id < 0 else strategy_capacity
	spent_sp = 0


## Bank0D $9E23: restore physical slots0/1 and clear spent TP.
## Formation order and the character IDs currently occupying those slots
## do not select the revival targets. Survivor refill follows separately.
func prepare_story_recovery() -> void:
	# Replenishing a dead former strategist sets80, not C0. A stored
	# ID without its old live status cannot appoint that officer again.
	if not is_alive(self.member(strategist_id)):
		strategist_id = -1
	for slot in range(2):
		var member = member_at_physical_slot(slot)
		if member != null:
			member.soldiers = member.maximum_soldiers
			member.zero_soldier_alive = member.soldiers == 0
	spent_sp = 0


## Bank0E $B492: fill living officers, preserving other deaths.
func restore_living_party_soldiers() -> void:
	for member in party:
		if is_alive(member):
			member.soldiers = member.maximum_soldiers
			member.zero_soldier_alive = member.soldiers == 0


static func new_game(equip_opening_weapons: bool = false) -> GameState:
	# ROM $9587-$95F3 / initial RAM: display order $6090=02,00,01.
	var state := GameState.new()
	state.random_seed = RandomRules.fresh_seed()
	var member0 := PartyMember.new()
	member0.id = 0xA8
	member0.soldiers = 314
	member0.maximum_soldiers = 314
	member0.physical_slot = 2
	state.party.append(member0)
	var member1 := PartyMember.new()
	member1.id = 0xA9
	member1.soldiers = 100
	member1.maximum_soldiers = 100
	member1.physical_slot = 0
	state.party.append(member1)
	var member2 := PartyMember.new()
	member2.id = 0xAA
	member2.soldiers = 100
	member2.maximum_soldiers = 100
	member2.physical_slot = 1
	state.party.append(member2)
	state.formation.append_array([0xA8, 0xA9, 0xAA])
	if equip_opening_weapons:
		for member in state.party:
			member.weapon = OfficerLoot.OPENING_WEAPONS[member.id]
			member.armor = OfficerLoot.OPENING_ARMOR
			member.helmet = OfficerLoot.OPENING_HELMET
			member.shield = OfficerLoot.OPENING_SHIELD
	else:
		state.equipment_bag.append_array([0x41, 0x40, 0x41, 0x59, 0x41, 0x59])
	state.flags.append_array([0x6505, 0x6528, 0x6529, 0x6543, 0x6544, 0x6545, 0x6546, 0x6547, 0x654E])
	var return0 := WorldReturn.new()
	return0.x = 311
	return0.y = 121
	return0.place = 0
	return0.direction = 2
	state.returns.append(return0)
	var return1 := WorldReturn.new()
	return1.x = 380
	return1.y = 377
	return1.place = 0x7F
	return1.direction = 2
	state.returns.append(return1)
	state.initialize_vacant_slots()
	# 初始数值即一代三人的兵力，关张若现有成长表更高则保留。
	for member in state.party:
		var profile = NostalgicOfficerScript.get_entry(member.id)
		member.maximum_soldiers = maxi(member.maximum_soldiers, NostalgicOfficerScript.troops_at_level(profile.curve, 1))
		member.soldiers = member.maximum_soldiers
	return state


func validate() -> bool:
	if version == 1:
		migrate_legacy_roster()
	if version != 2:
		push_error("Unsupported save version: %d" % version)
		return false
	if rom_sha256 != ROM_SHA256:
		push_error("Save belongs to a different ROM version.")
		return false
	if level < 1 or level > ProgressionScript.MAXIMUM_LEVEL or experience != ProgressionScript.clamp_experience(experience):
		push_error("Save level or experience is out of range.")
		return false
	if x < 0 or x >= 512 or y < 0 or y >= 1024 or place < 0 or place >= 128:
		push_error("Save position is outside the ROM address space.")
		return false
	if rift_stage < 0 or rift_stage > 4 or rift_clears < 0:
		return false
	if rift_stage > 0:
		if not TimeRiftMap.valid_position(self):
			return false
	elif TimeRiftMap.contains(place) or rift_gate_open:
		return false
	if party == null or party.size() == 0 or formation == null or flags == null or defeated_battles == null or opened_treasures == null or returns == null:
		push_error("Save party or progress is missing.")
		return false
	if map_variants == null or map_variants.size() != 256:
		push_error("Save map flags are invalid.")
		return false
	if detox_steps < 0 or detox_steps > SanguowaiTacticsScript.DETOX_DURATION:
		push_error("Save contains an invalid poison protection counter.")
		return false
	if _invalid_equipment_bag:
		push_error("Invalid equipment bag data.")
		return false
	for item in equipment_bag:
		if item <= 0 or OfficerLoot.inventory_id(item) != item or FieldInventoryRules.equipment_group(item) < 0:
			push_error("Invalid item in equipment bag.")
			return false
	var ids := {}
	for member in party:
		if ids.has(member.id) or member.id < 1 or member.id > 0xEF or member.maximum_soldiers < 1 or \
				member.soldiers < 0 or member.soldiers > member.maximum_soldiers or not member.valid_inventory():
			push_error("Save contains an invalid party member.")
			return false
		ids[member.id] = true
	if formation.size() == 0:
		push_error("Save formation is empty.")
		return false
	for id in formation:
		if not ids.has(id):
			push_error("Formation references an absent member.")
			return false
	if not validate_roster_storage() or not validate_search_storage():
		return false
	normalize_map_formation()
	return true


## 旧版第四关从东关口出发。只迁移被巨石隔开的队伍，保留城门侧的有效站位。
func restore_rift_position() -> void:
	if rift_stage != 4 or place != TimeRiftMap.WORLD:
		return
	var point := TimeRiftMap.cell(x, y)
	if not TimeRiftMap.OLD_LUOYANG_BOUNDS.has_point(point):
		return
	if TimeRiftMap.behind_luoyang_rocks(point):
		var start := TimeRiftMap.encoded(TimeRiftMap.START[4])
		x = start.x
		y = start.y
		direction = TimeRiftMap.FACING[4]
		world_trail.clear()
		return
	for follower in world_trail:
		if TimeRiftMap.behind_luoyang_rocks(TimeRiftMap.cell(follower.x, follower.y)):
			world_trail.clear()
			break


func read_record_info(d: Dictionary) -> void:
	has_saved_position = d.has_all(["place", "x", "y"])
	encounter_steps = clampi(int(d.get("encounterSteps", 0)), 0, EncounterRules.DOUBLE_RATE_FROM)
	campaign_cleared = d.get("campaignCleared", false) == true
	rift_stage = int(d.get("riftStage", 0))
	rift_gate_open = d.get("riftGateOpen", false) == true
	rift_clears = int(d.get("riftClears", 0))
	var seconds: Variant = d.get("playSeconds")
	var stamp: Variant = d.get("savedAtUnix")
	# 没有历史时长时显示空值，真正进入游戏后从零开始计时。
	play_seconds = maxf(0.0, float(seconds)) if seconds is float or seconds is int else -1.0
	saved_at_unix = int(stamp) if stamp is float or stamp is int else 0


func to_dict() -> Dictionary:
	return {
		"version": version,
		"romSha256": rom_sha256,
		"commanderName": commander_name,
		"playSeconds": play_seconds,
		"savedAtUnix": saved_at_unix,
		"x": x,
		"y": y,
		"place": place,
		"direction": direction,
		"level": level,
		"experience": experience,
		"gold": gold,
		"food": food,
		"chapter": chapter,
		"storyPhase": story_phase,
		"sp": sp,
		"maximumSp": maximum_sp,
		"strategistId": strategist_id,
		"spentSp": spent_sp,
		"strategyCapacity": strategy_capacity,
		"steps": steps,
		"encounterSteps": encounter_steps,
		"speedSteps": speed_steps,
		"smokeSteps": smoke_steps,
		"randomSeed": random_seed,
		"zuoCiRoute": zuo_ci_route.duplicate(),
		"zuoCiWins": zuo_ci_wins,
		"campaignCleared": campaign_cleared,
		"riftStage": rift_stage,
		"riftGateOpen": rift_gate_open,
		"riftClears": rift_clears,
		"party": _members_to_dicts(party),
		"formation": formation.duplicate() if formation != null else null,
		"flags": flags.duplicate() if flags != null else null,
		"defeatedBattles": defeated_battles.duplicate() if defeated_battles != null else null,
		"openedTreasures": opened_treasures.duplicate() if opened_treasures != null else null,
		"mapVariants": map_variants.duplicate() if map_variants != null else null,
		"returns": _returns_to_dicts(returns),
		"fieldTacticCaveEntryWarpId": field_tactic_cave_entry_warp_id,
		"worldTrail": _trail_to_dicts(world_trail),
		"mapFormation": map_formation,
		"mapFormationSlots": _map_formation_slots.duplicate() if _map_formation_slots != null else null,
		"mapFormationRoster": map_formation_roster.duplicate() if map_formation_roster != null else null,
		"foodMarchCounter": food_march_counter,
		"foodMarchInterval": food_march_interval,
		"foodMarchCost": food_march_cost,
		"marchEffectFlags": march_effect_flags,
		"marchEffectsExplicit": march_effects_explicit,
		"detoxSteps": detox_steps,
		"smokeFromTactic": smoke_from_tactic,
		"reserve": reserve.duplicate() if reserve != null else null,
		"issuedWeapons": issued_weapons.duplicate(),
		"equipmentBag": equipment_bag.duplicate(),
		"vacantSlots": _vacants_to_dicts(vacant_slots),
		"sharedItemSlots": shared_item_slots.duplicate() if shared_item_slots != null else null,
		"legacySearchMigrated": legacy_search_migrated,
	}


static func from_dict(d: Dictionary) -> GameState:
	var v := GameState.new()
	v.version = int(d.get("version", 2))
	v.rom_sha256 = String(d.get("romSha256", ROM_SHA256))
	v.commander_name = String(d.get("commanderName", "刘备"))
	v.read_record_info(d)
	v.x = int(d.get("x", 454))
	v.y = int(d.get("y", 18))
	v.place = int(d.get("place", 5))
	v.direction = int(d.get("direction", 0))
	v.level = int(d.get("level", 1))
	v.experience = int(d.get("experience", 0))
	v.gold = int(d.get("gold", 0))
	v.food = int(d.get("food", 0))
	v.chapter = int(d.get("chapter", 0))
	v.story_phase = int(d.get("storyPhase", 1))
	v.sp = int(d.get("sp", 0))
	v.maximum_sp = int(d.get("maximumSp", 10))
	v.strategist_id = int(d.get("strategistId", -1))
	v.spent_sp = int(d.get("spentSp", 0))
	v.strategy_capacity = int(d.get("strategyCapacity", 0))
	v.steps = int(d.get("steps", 0))
	v.speed_steps = int(d.get("speedSteps", 0))
	v.smoke_steps = int(d.get("smokeSteps", 0))
	v.random_seed = int(d.get("randomSeed", 19890519))
	v.zuo_ci_route.assign(_as_ints(d.get("zuoCiRoute", [])))
	v.zuo_ci_wins = clampi(int(d.get("zuoCiWins", 0)), 0, 3)
	if d.get("party", null) is Array:
		v.party = []
		for e in d["party"]:
			if e is Dictionary:
				v.party.append(PartyMember.from_dict(e))
	if d.get("formation", null) is Array:
		v.formation = _as_ints(d["formation"])
	if d.get("flags", null) is Array:
		v.flags = _as_ints(d["flags"])
	if d.get("defeatedBattles", null) is Array:
		v.defeated_battles = _as_ints(d["defeatedBattles"])
	if d.get("openedTreasures", null) is Array:
		v.opened_treasures = _as_ints(d["openedTreasures"])
	if d.get("mapVariants", null) is Array:
		v.map_variants = _as_ints(d["mapVariants"])
	if d.get("returns", null) is Array:
		v.returns = []
		for e in d["returns"]:
			if e is Dictionary:
				v.returns.append(WorldReturn.from_dict(e))
	v.field_tactic_cave_entry_warp_id = int(d.get("fieldTacticCaveEntryWarpId", -1))
	if d.get("worldTrail", null) is Array:
		v.world_trail = []
		for e in d["worldTrail"]:
			if e is Dictionary:
				v.world_trail.append(WorldTrailPoint.from_dict(e))
	v.map_formation = int(d.get("mapFormation", 0))
	if d.get("mapFormationSlots", null) is Array:
		v._map_formation_slots = _as_ints(d["mapFormationSlots"])
	if d.get("mapFormationRoster", null) is Array:
		v.map_formation_roster = _as_ints(d["mapFormationRoster"])
	v.food_march_counter = int(d.get("foodMarchCounter", 0))
	v.food_march_interval = int(d.get("foodMarchInterval", 0))
	v.food_march_cost = int(d.get("foodMarchCost", 0))
	v.march_effect_flags = int(d.get("marchEffectFlags", 0))
	v.march_effects_explicit = bool(d.get("marchEffectsExplicit", false))
	v.detox_steps = int(d.get("detoxSteps", 0))
	v.smoke_from_tactic = bool(d.get("smokeFromTactic", false))
	if d.get("reserve", null) is Array:
		v.reserve = _as_ints(d["reserve"])
	if d.get("issuedWeapons") is Array:
		v.issued_weapons = _as_ints(d["issuedWeapons"])
	if d.get("vacantSlots", null) is Array:
		v.vacant_slots = []
		for e in d["vacantSlots"]:
			if e is Dictionary:
				v.vacant_slots.append(VacantPartySlot.from_dict(e))
	if d.get("sharedItemSlots", null) is Array:
		v.shared_item_slots = _as_ints(d["sharedItemSlots"])
	v.legacy_search_migrated = bool(d.get("legacySearchMigrated", false))
	v.read_equipment_bag(d)
	v.restore_rift_position()
	v.restore_xuzhou_recruits()
	return v


## 先由各槽抵扣旧版穿戴副本并收起不合类型的武器，再合并实物，不能按编号去重。
func read_equipment_bag(data: Dictionary) -> void:
	var saved = data.get("equipmentBag", [])
	if saved is Array:
		for value in saved:
			if (value is int or value is float) and value == int(value):
				equipment_bag.append(int(value))
			else:
				_invalid_equipment_bag = true
	else:
		_invalid_equipment_bag = true
	for member in party:
		member.join_equipment_bag(equipment_bag)
	for storage in vacant_slots:
		storage.join_equipment_bag(equipment_bag)
		if not data.has("equipmentBag") and storage.valid_inventory():
			storage.unequip_all()


static func _as_ints(raw) -> Array:
	var result: Array = []
	if raw is Array:
		for e in raw:
			result.append(int(e))
	return result


static func _members_to_dicts(members) -> Array:
	var result: Array = []
	if members != null:
		for member in members:
			result.append(member.to_dict())
	return result


static func _returns_to_dicts(list) -> Array:
	var result: Array = []
	if list != null:
		for e in list:
			result.append(e.to_dict())
	return result


static func _trail_to_dicts(list) -> Array:
	var result: Array = []
	if list != null:
		for e in list:
			result.append(e.to_dict())
	return result


static func _vacants_to_dicts(list) -> Array:
	var result: Array = []
	if list != null:
		for e in list:
			result.append(e.to_dict())
	return result


func set_map_formation(id: int) -> bool:
	if id == FormationRulesScript.FormationId.SCATTER:
		clear_map_formation()
		return true
	if not FormationRulesScript.can_carry(id) or not SanguowaiTacticsScript.knows_formation(strategist_id, level, id):
		return false
	var slots: Array = []
	for member in active_party():
		slots.append(member.id)
	if slots.size() != PartyDeploymentRulesScript.BATTLE_SLOTS:
		return false
	store_map_formation(id, slots)
	return true


func keep_battle_formation(id: int, allies) -> void:
	if id == FormationRulesScript.FormationId.SCATTER or not FormationRulesScript.can_carry(id) or \
			allies.size() != PartyDeploymentRulesScript.BATTLE_SLOTS:
		clear_map_formation()
		return
	var slots: Array = []
	for index in range(PartyDeploymentRulesScript.BATTLE_SLOTS):
		slots.append(allies[index].id)
	store_map_formation(id, slots)
	normalize_map_formation()


func store_map_formation(id: int, slots: Array) -> void:
	map_formation = id
	_map_formation_slots = slots
	map_formation_roster = formation.duplicate()


func clear_map_formation() -> void:
	map_formation = FormationRulesScript.FormationId.SCATTER
	_map_formation_slots = []
	map_formation_roster = []


func normalize_map_formation() -> void:
	if not has_valid_map_formation():
		clear_map_formation()


func has_valid_map_formation() -> bool:
	if map_formation == FormationRulesScript.FormationId.SCATTER or not FormationRulesScript.is_known(map_formation) or \
			not FormationRulesScript.can_carry(map_formation) or not is_alive(member(strategist_id)) or \
			not SanguowaiTacticsScript.knows_formation(strategist_id, level, map_formation) or \
			map_formation_roster == null or map_formation_roster.size() != formation.size() or \
			_map_formation_slots == null or _map_formation_slots.size() != PartyDeploymentRulesScript.BATTLE_SLOTS:
		return false

	for index in range(formation.size()):
		if formation[index] != map_formation_roster[index]:
			return false

	var living: int = 0
	for index in range(_map_formation_slots.size()):
		var id: int = _map_formation_slots[index]
		var member = self.member(id)
		if member == null or not formation.has(id) or _map_formation_slots.find(id) != index:
			return false
		if is_alive(member):
			living += 1
	return FormationRulesScript.can_maintain(map_formation, living)




# Bank0D9E39 visits6090 order and each eight-byte bag forwards.
# A71E independently visits6100..6137 backwards, including vacancies.
func has_formation_item(item: int) -> bool:
	return find_formation_item(item, false)


func remove_formation_item(item: int) -> bool:
	return find_formation_item(item, true)


func find_formation_item(item: int, remove: bool) -> bool:
	if equipment_bag.has(item):
		return not remove or take_spare(item)
	for id in formation:
		var owner = member(id)
		if owner == null:
			continue
		var index: int = owner.find_raw_entry(item)
		if index >= 0:
			return not remove or owner.take_entry(index) != 0
	return false


func has_physical_item(item: int) -> bool:
	return find_physical_item_reverse(item, false)


func remove_physical_item_reverse(item: int) -> bool:
	return find_physical_item_reverse(item, true)


func physical_inventory(physical: int) -> OfficerInventory:
	var owner = member_at_physical_slot(physical)
	return owner if owner != null else vacant_bag_at(physical)


func remove_physical_item_at(physical: int, index: int, expected_raw: int) -> bool:
	var owner := physical_inventory(physical)
	if owner == null or index >= OfficerInventory.SPARES or expected_raw == 0 or owner.entry_raw(index) != expected_raw:
		return false
	return owner.take_entry(index) != 0


func find_physical_item_reverse(item: int, remove: bool) -> bool:
	if equipment_bag.has(item):
		return not remove or take_spare(item)
	for physical in range(6, -1, -1):
		var owner := physical_inventory(physical)
		if owner == null:
			continue
		var indices := owner.item_indices() + owner.worn_indices()
		indices.reverse()
		for index in indices:
			if owner.entry_raw(index) == item:
				if remove:
					owner.take_entry(index)
				return true
	return false


func vacant_bag_at(physical: int):
	if vacant_slots == null:
		return null
	for slot in vacant_slots:
		if slot.physical_slot == physical:
			return slot
	return null


func is_in_reserve(id: int) -> bool:
	return reserve != null and reserve.has(id)


func owns_character(id: int) -> bool:
	return has_character(id) or is_in_reserve(id)


func can_accept_recruit(id: int) -> bool:
	return owns_character(id) or party.size() < 7 or reserve.size() < RosterRulesScript.RESERVE_CAPACITY


func member_at_physical_slot(slot: int):
	for member in party:
		if member.physical_slot == slot:
			return member
	return null


func initialize_vacant_slots() -> void:
	for member in party:
		member.join_equipment_bag(equipment_bag)
	vacant_slots = []
	for slot in range(7):
		if member_at_physical_slot(slot) == null:
			var vacant := VacantPartySlot.new()
			vacant.join_equipment_bag(equipment_bag)
			vacant.physical_slot = slot
			vacant_slots.append(vacant)


func restore_xuzhou_recruits() -> void:
	# 旧档只补让位后仍停留在黄巾复战准备状态的两人，保留入队、寄存及其他状态。
	if not flag(CampaignContractsScript.CampaignFlags.TAO_QIAN_SUCCESSION):
		return
	for id in [0x10, 0xBA]:
		var base: int = 0x630000 + (id << 8)
		if flag(base + 0x80) and not owns_character(id):
			set_flag(base + 0x90, true)


func migrate_legacy_roster() -> void:
	if party == null or party.size() > 7:
		push_error("Invalid legacy party.")
		return
	var used := {}
	for member in party:
		var preferred: int = RosterRulesScript.initial_physical_slot(member.id)
		member.physical_slot = preferred
		if preferred >= 0:
			if used.has(preferred):
				push_error("Duplicate legacy hero.")
				return
			used[preferred] = true
	for member in party:
		if member.physical_slot < 0:
			for slot in range(7):
				if not used.has(slot):
					used[slot] = true
					member.physical_slot = slot
					break
	reserve = []
	initialize_vacant_slots()
	version = 2


func recruit(id: int, maximum_soldiers_or_database) -> Array:
	if maximum_soldiers_or_database is RomDatabase:
		var character = maximum_soldiers_or_database.character(id)
		var maximum: int = 1 if character == null else NostalgicOfficerScript.army_cap(character, level)
		return _recruit_core(id, maximum)
	return _recruit_core(id, int(maximum_soldiers_or_database))


func _recruit_core(id: int, maximum_soldiers: int) -> Array:
	var to_reserve: bool = false
	if owns_character(id):
		return [true, to_reserve]
	var ids: Array = []
	var order: Array = []
	for i in range(7):
		ids.append(0)
	for member in party:
		ids[member.physical_slot] = member.id
	for i in range(7):
		order.append(0xFF)
	for i in range(formation.size()):
		order[i] = self.member(formation[i]).physical_slot
	# ——定长表是 FirstEmptyReserveIndex 的 RequireCount(≥64) 前置，短表会把 Recruit
	var reserves: Array = []
	for i in RosterRulesScript.RESERVE_CAPACITY:
		reserves.append(0)
	for i in range(reserve.size()):
		reserves[i] = reserve[i]
	var destination = RosterRulesScript.recruit_destination(ids, order, reserves)
	if destination == null:
		push_error("RosterRules.RecruitDestination unavailable (stub returned null).")
		return [false, to_reserve]
	if destination.kind == RosterRulesScript.RosterDestinationKind.FULL:
		return [false, to_reserve]
	if destination.kind == RosterRulesScript.RosterDestinationKind.RESERVE:
		reserve.append(id)
		set_flag(0x630000 + (id << 8) + 0xC0, true)
		to_reserve = true
		return [true, to_reserve]
	return [occupy_slot(id, destination.physical_slot, max(1, maximum_soldiers), max(1, maximum_soldiers)), to_reserve]


## 首次入队及旧档补发共用。换下的武器进备用装备，不占道具格。
func equip_signature_weapon(member: PartyMember, keep_equipped: bool = false) -> void:
	var weapon := OfficerLoot.recruit_weapon(member.id)
	if weapon == 0 or issued_weapons.has(weapon) or not member.can_equip(weapon):
		return
	issued_weapons.append(weapon)
	if member.weapon == weapon or party.any(func(other): return other.is_equipped(weapon)):
		return
	# 旧档已穿戴的同系武器继续生效，首次补发的名器放备用栏。
	if keep_equipped and member.weapon != 0:
		if not equipment_bag.has(weapon):
			equipment_bag.append(weapon)
		return
	take_spare(weapon)
	if member.weapon != 0:
		equipment_bag.append(member.weapon)
	member.weapon = weapon


func occupy_slot(id: int, slot: int, maximum: int, soldiers: int) -> bool:
	var storage = null
	for candidate in vacant_slots:
		if candidate.physical_slot == slot:
			storage = candidate
			break
	if storage == null:
		return false
	var member := PartyMember.new()
	member.id = id
	member.physical_slot = slot
	member.maximum_soldiers = maximum
	member.soldiers = soldiers
	member.join_equipment_bag(equipment_bag)
	member.copy_from(storage)
	member.stash_incompatible_weapon()
	# 楼桑村的宋氏兄弟入伍时各带一件基础兵器，不覆盖原队列位置留下的装备。
	if id in [0x0A, 0x0B] and member.weapon == 0 and not flag(0x630000 + (id << 8) + 0xC0):
		member.weapon = 0x108 # 宋仁、宋勇的小人均使用短剑动作。
	equip_signature_weapon(member)
	storage.leave_equipment_bag()
	vacant_slots.erase(storage)
	party.append(member)
	formation.append(id)
	clear_map_formation()
	set_flag(0x630000 + (id << 8) + 0xC0, true)
	return true


func detach_physical_slot(slot: int, unequip: bool) -> bool:
	var member = member_at_physical_slot(slot)
	if member == null:
		return false
	var storage := VacantPartySlot.new()
	storage.physical_slot = slot
	storage.join_equipment_bag(equipment_bag)
	storage.copy_from(member)
	# 剧情离队时收起随身名器，归队装回。编成所已提前卸下全套，保留在共享背包。
	if storage.weapon != 0 and storage.weapon == OfficerLoot.recruit_weapon(member.id):
		issued_weapons.erase(storage.weapon)
		storage.weapon = 0
	storage.march_soldiers = member.soldiers
	if unequip:
		storage.unequip_all()
	member.inventory.clear()
	member.item_counts.clear()
	member.leave_equipment_bag()
	vacant_slots.append(storage)
	party.erase(member)
	formation.erase(member.id)
	clear_map_formation()
	if strategist_id == member.id:
		strategist_id = -1
		strategy_capacity = 0
		sp = 0
	return true


func detach_story_member(id: int, inventory: int = 0) -> bool:
	if is_in_reserve(id):
		reserve.erase(id)
		return true
	var member = self.member(id)
	return member != null and detach_physical_slot(member.physical_slot, inventory != CampaignContractsScript.CampaignDepartureInventory.PRESERVE)


func store_member(id: int) -> Array:
	var member = self.member(id)
	var alive: int = 0
	for candidate in party:
		if is_alive(candidate):
			alive += 1
	var refusal_dialogue: int = RosterRulesScript.store_refusal_dialogue(id, alive, reserve.size() >= RosterRulesScript.RESERVE_CAPACITY)
	if member == null or refusal_dialogue >= 0:
		return [false, refusal_dialogue]
	var status: int = RosterRulesScript.stored_general_state(0x80 if is_alive(member) else 0)
	# 编成所只接收武将，连本人名器也入大背包，保留已发放记录防止重新生成。
	member.unequip_all()
	reserve.append(id)
	set_flag(0x630000 + (id << 8) + status, true)
	return [detach_physical_slot(member.physical_slot, false), refusal_dialogue]


func withdraw_member(reserve_index: int, maximum_soldiers: int, database: RomDatabase) -> bool:
	if reserve_index < 0 or reserve_index >= reserve.size() or party.size() >= 7:
		return false
	var id: int = reserve[reserve_index]
	var state: int = general_state(id, null)
	var slot: int = -1
	for i in range(7):
		if member_at_physical_slot(i) == null:
			slot = i
			break
	if slot < 0 or not occupy_slot(id, slot, maximum_soldiers, RosterRulesScript.withdrawn_soldiers(state, maximum_soldiers)):
		return false
	reserve.remove_at(reserve_index)
	member(id).equip_best(database)
	return true


func dismiss_reserve(index: int) -> Array:
	var refusal_dialogue: int = -1
	if index < 0 or index >= reserve.size():
		return [false, refusal_dialogue]
	var id: int = reserve[index]
	refusal_dialogue = RosterRulesScript.dismiss_refusal_dialogue(id)
	if refusal_dialogue >= 0:
		return [false, refusal_dialogue]
	reserve.remove_at(index)
	set_flag(0x630000 + (id << 8) + 0x90, true)
	return [true, refusal_dialogue]


func validate_roster_storage() -> bool:
	if party.size() > 7 or reserve == null or reserve.size() > RosterRulesScript.RESERVE_CAPACITY or vacant_slots == null:
		push_error("Invalid roster capacity.")
		return false
	var slots := {}
	var all_ids := {}
	for member in party:
		if member.physical_slot < 0 or member.physical_slot >= 7 or slots.has(member.physical_slot) or all_ids.has(member.id):
			push_error("Invalid physical party slot.")
			return false
		slots[member.physical_slot] = true
		all_ids[member.id] = true
	for slot in vacant_slots:
		if slot.physical_slot < 0 or slot.physical_slot >= 7 or slots.has(slot.physical_slot) or not slot.valid_inventory():
			push_error("Invalid vacant-slot inventory.")
			return false
		slots[slot.physical_slot] = true
	if slots.size() != 7:
		push_error("A physical slot is missing.")
		return false
	for id in reserve:
		if id <= 0 or id >= 0xD9 or all_ids.has(id):
			push_error("Invalid reserve identity.")
			return false
		all_ids[id] = true
	if formation.size() != party.size() or _distinct_count(formation) != formation.size():
		push_error("Formation must contain each deployed member exactly once.")
		return false
	return true


static func _distinct_count(values: Array) -> int:
	var seen := {}
	for value in values:
		seen[value] = true
	return seen.size()


# Original inventory6100..6137 is seven eight-byte officer slots.
# Codes10..16 search the remaining fixed byte slots6138..61FF.
func validate_search_storage() -> bool:
	if shared_item_slots == null:
		shared_item_slots = []
		shared_item_slots.resize(0xC8)
		shared_item_slots.fill(0)
	if shared_item_slots.size() != 0xC8:
		push_error("Expected200 shared inventory bytes6138..61FF.")
		return false
	for item in shared_item_slots:
		if item != 0 and (item < 0x10 or item >= 0x17):
			push_error("Invalid item in shared inventory storage.")
			return false
	return true


func shared_has_item(id: int) -> bool:
	return validate_search_storage() and id != 0 and shared_item_slots.has(id)


func shared_remove_item(id: int) -> bool:
	if id == 0 or not validate_search_storage():
		return false
	var slot: int = shared_item_slots.find(id)
	if slot < 0:
		return false
	shared_item_slots[slot] = 0
	return true


func try_give_shared_item(id: int) -> bool:
	if id < 0x10 or id >= 0x17 or not validate_search_storage():
		return false
	var slot: int = shared_item_slots.find(0)
	if slot >= 0:
		shared_item_slots[slot] = id
		return true
	#The byte index wrapsFF->00. Preserve that source ordering even
	#for a synthetic full shared area; don't impose eight-item capacity.
	for physical_slot in range(7):
		var owner := physical_inventory(physical_slot)
		if owner != null and owner.add_item(id):
			return true
	#The source would loop forever if all256 bytes were occupied.
	return false


func try_give_search_character_item(id: int) -> bool:
	if id < 0x17 or id >= 0x80:
		return false
	return give_item(id)


## database: RomDatabase，可为 null（鸭子类型）。
func migrate_legacy_search_progress(database) -> void:
	if legacy_search_migrated or not validate_search_storage():
		return
	if opened_treasures != null and database != null:
		for key in opened_treasures:
			var kind: int = int(key / 256)
			var slot: int = key & 255
			if kind == 1 and slot < 64:
				var hidden = ChestMapRulesScript.data().hidden_slots[slot]
				#The repeatable keyhole was never a collected item.
				if ChestMapRulesScript.classify_payload(hidden.item_id, true) != ChestMapRulesScript.SearchPayloadKind.HIDDEN_EVENT:
					set_flag(ChestMapRulesScript.hidden_flag_key(slot), true)
			elif kind == 0:
				for legacy in database.data.treasures:
					if legacy.kind != 0 or legacy.slot != slot:
						continue
					for place_index in range(128):
						var mask: int = ChestMapRulesScript.legacy_opened_mask_for_source_cached(place_index, legacy.offset)
						for local_slot in range(8):
							if (mask & (0x80 >> local_slot)) != 0:
								set_flag(ChestMapRulesScript.flag_key(place_index, local_slot), true)
					break
	legacy_search_migrated = true


func try_pay_surrender_horse() -> Array:
	# 仍按物理槽逆序支付，包括暂时离队的武将，只消费一匹。
	for physical in range(SurrenderRulesScript.PHYSICAL_SLOTS - 1, -1, -1):
		var owner := physical_inventory(physical)
		if owner == null:
			continue
		var index := owner.inventory.rfind(SurrenderRulesScript.HORSE_ITEM)
		if index >= 0:
			owner.remove_inventory_at(index)
			return [true, physical * SurrenderRulesScript.ITEMS_PER_PHYSICAL_SLOT + index]
	return [false, -1]


class WorldReturn extends RefCounted:
	var x: int = 0
	var y: int = 0
	var place: int = 0
	var direction: int = 0

	func to_dict() -> Dictionary:
		return {"x": x, "y": y, "place": place, "direction": direction}

	static func from_dict(d: Dictionary) -> WorldReturn:
		var v := WorldReturn.new()
		v.x = int(d.get("x", 0))
		v.y = int(d.get("y", 0))
		v.place = int(d.get("place", 0))
		v.direction = int(d.get("direction", 0))
		return v


class WorldTrailPoint extends RefCounted:
	var x: int = 0
	var y: int = 0
	var direction: int = 0
	var visual_offset_x: int = 0
	var visual_offset_y: int = 0

	func to_dict() -> Dictionary:
		return {"x": x, "y": y, "direction": direction,
			"visualOffsetX": visual_offset_x, "visualOffsetY": visual_offset_y}

	static func from_dict(d: Dictionary) -> WorldTrailPoint:
		var v := WorldTrailPoint.new()
		v.x = int(d.get("x", 0))
		v.y = int(d.get("y", 0))
		v.direction = int(d.get("direction", 0))
		v.visual_offset_x = int(d.get("visualOffsetX", 0))
		v.visual_offset_y = int(d.get("visualOffsetY", 0))
		return v


class PartyMember extends OfficerInventory:
	const LEGACY_TALLY_CAP := 65535

	var physical_slot: int = -1
	var soldiers: int = 0
	# E55A keeps status bit80 after an exact subtraction to zero. The
	# following field-damage underflow clears it and announces the death.
	var zero_soldier_alive: bool = false
	var base_soldiers: int = 0
	var maximum_soldiers: int:
		get:
			return BattleLoadout.troop_limit(base_soldiers, accessory)
		set(value):
			base_soldiers = value

	func _accessory_changed(old: int) -> void:
		_rescale_soldiers(BattleLoadout.troop_limit(base_soldiers, old))

	func _rescale_soldiers(before: int) -> void:
		if soldiers <= 0 or before <= 0 or before == maximum_soldiers:
			return
		soldiers = clampi(roundi(float(soldiers) * maximum_soldiers / before), 1, maximum_soldiers)

	# 先完成旧背包中穿戴副本的抵扣，再收起不合类型的武器，不改变道具和防具。
	func stash_incompatible_weapon() -> void:
		if weapon != 0 and FieldInventoryRules.equipment_group(weapon) == 0 and not can_equip(weapon):
			toggle_equipment(WORN)

	func to_dict() -> Dictionary:
		var data := bag_data()
		data.merge({"id": id, "physicalSlot": physical_slot, "soldiers": soldiers,
			"zeroSoldierAlive": zero_soldier_alive, "maximumSoldiers": base_soldiers})
		if accessory == OfficerLoot.TIGER_TALLY:
			data["equippedMaximumSoldiers"] = maximum_soldiers
		return data

	static func from_dict(d: Dictionary) -> PartyMember:
		var v := PartyMember.new()
		v.id = int(d.get("id", 0))
		v.physical_slot = int(d.get("physicalSlot", -1))
		v.read_bag(d)
		v.soldiers = int(d.get("soldiers", 0))
		v.zero_soldier_alive = bool(d.get("zeroSoldierAlive", false))
		v.maximum_soldiers = int(d.get("maximumSoldiers", 0))
		# 旧档只记基础上限，虎符持有者的实兵按当时的 65535 上限保存。
		if v.accessory == OfficerLoot.TIGER_TALLY:
			var saved_cap := int(d.get("equippedMaximumSoldiers", mini(LEGACY_TALLY_CAP, v.maximum_soldiers)))
			v._rescale_soldiers(saved_cap)
		v.stash_incompatible_weapon()
		return v


class VacantPartySlot extends OfficerInventory:
	var physical_slot: int = 0
	# Store/leave clears 609C/60A8, but not the three 60D0 bytes. 9AEF
	# includes those physical-slot remnants in its next food calculation.
	var march_soldiers: int = 0

	func to_dict() -> Dictionary:
		var data := bag_data()
		data.merge({"physicalSlot": physical_slot, "marchSoldiers": march_soldiers})
		return data

	static func from_dict(d: Dictionary) -> VacantPartySlot:
		var v := VacantPartySlot.new()
		v.physical_slot = int(d.get("physicalSlot", 0))
		v.march_soldiers = int(d.get("marchSoldiers", 0))
		v.read_bag(d)
		return v
