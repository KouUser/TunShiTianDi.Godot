## 读写三份 journey-N.json。先写临时文件并回读校验，再备份旧文件、替换正式文件。
## 兼容旧存档时保留缺失字段的默认值，把 JSON 中的数值还原为对应的整数类型。
class_name SaveStore
extends RefCounted


var _directory: String


func _init(directory: String) -> void:
	_directory = directory


func path_for(slot: int) -> String:
	return _directory.path_join("journey-" + str(clampi(slot, 1, RecordRules.UI_SLOT_COUNT)) + ".json")


func exists(slot: int) -> bool:
	return FileAccess.file_exists(path_for(slot))


func save(state, slot: int) -> bool:
	if state == null:
		push_warning("Save called with a null state.")
		return false
	if not state.validate():
		return false
	if not SaveFiles.ensure_directory(_directory):
		return false
	var path := path_for(slot)
	var temporary := path + ".writing"
	var data := _to_dict(state)
	data["savedAtUnix"] = int(Time.get_unix_time_from_system())
	if not SaveFiles.write_bytes(temporary, JSON.stringify(data, "    ").to_utf8_buffer()):
		return false
	# 临时文件需要能还原成合法进度，校验失败时保留旧档。
	var reloaded = _deserialize(FileAccess.get_file_as_string(temporary))
	if reloaded == null:
		push_warning("Save load failed: Empty save.")
		return false
	if not reloaded.validate():
		return false
	return SaveFiles.replace(temporary, path, path + ".backup")


func try_load(slot: int) -> Array:
	var path := path_for(slot)
	if not FileAccess.file_exists(path):
		return [false, null, "没有找到记录。"]
	var text := FileAccess.get_file_as_string(path)
	var state = _deserialize(text)
	if state == null:
		# Preserve the original file for recovery; never replace corrupt input with a fresh game.
		push_warning("Save load failed: Empty save.")
		return [false, null, "记录无法读取，原文件已保留。"]
	if not state.validate():
		push_warning("Save load failed: Validate() rejected the record.")
		return [false, null, "记录无法读取，原文件已保留。"]
	return [true, state, ""]


static func _deserialize(text: String):
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary) or not _valid_fields(parsed):
		return null
	return _from_dict(parsed)


## 先检查整份记录。子对象解码中途出错时，GDScript 仍可能把只读了一部分的背包交给调用方。
static func _valid_fields(data: Dictionary) -> bool:
	if not data.get("romSha256", "") is String or not data.get("commanderName", "") is String:
		return false
	for key in ["version", "x", "y", "place", "direction", "level", "experience", "gold", "food",
			"chapter", "storyPhase", "sp", "maximumSp", "strategistId", "spentSp", "strategyCapacity",
			"steps", "encounterSteps", "speedSteps", "smokeSteps", "randomSeed", "zuoCiWins",
			"riftStage", "riftClears", "fieldTacticCaveEntryWarpId", "mapFormation", "foodMarchCounter",
			"foodMarchInterval", "foodMarchCost", "marchEffectFlags", "detoxSteps"]:
		if data.has(key) and not JsonFields.is_integer(data[key]):
			return false
	for key in ["formation", "flags", "defeatedBattles", "openedTreasures", "mapVariants",
			"mapFormationSlots", "mapFormationRoster", "reserve", "issuedWeapons", "sharedItemSlots",
			"zuoCiRoute"]:
		if data.has(key) and not _integer_array(data[key]):
			return false
	for key in ["party", "vacantSlots", "returns", "worldTrail"]:
		var entries: Variant = data.get(key, [])
		if not entries is Array:
			return false
		for entry in entries:
			if not entry is Dictionary:
				return false
			if key == "party" or key == "vacantSlots":
				if not _valid_member_fields(entry):
					return false
			else:
				for field in ["x", "y", "place", "direction", "visualOffsetX", "visualOffsetY"]:
					if entry.has(field) and not JsonFields.is_integer(entry[field]):
						return false
	return true


static func _valid_member_fields(entry: Dictionary) -> bool:
	for key in ["id", "physicalSlot", "soldiers", "maximumSoldiers", "equippedMaximumSoldiers", "marchSoldiers"]:
		if entry.has(key) and not JsonFields.is_integer(entry[key]):
			return false
	for key in OfficerInventory.SLOTS:
		if entry.has(key) and not JsonFields.is_integer(entry[key]):
			return false
	if entry.get("inventory") != null and not _integer_array(entry["inventory"]):
		return false
	if entry.has("equipmentBag") and not _integer_array(entry["equipmentBag"]):
		return false
	var counts: Variant = entry.get("itemCounts", {})
	if not counts is Dictionary:
		return false
	for item in counts:
		if not JsonFields.is_integer(item) or not JsonFields.is_integer(counts[item]):
			return false
	return true


static func _integer_array(values: Variant) -> bool:
	if not values is Array:
		return false
	for value in values:
		if value != null and not JsonFields.is_integer(value):
			return false
	return true


static func _to_dict(state) -> Dictionary:
	var members: Array = []
	for member in state.party:
		members.append(member.to_dict())
	var world_returns: Array = []
	for entry in state.returns:
		world_returns.append({"x": entry.x, "y": entry.y, "place": entry.place,
			"direction": entry.direction})
	var trail: Array = []
	for point in state.world_trail:
		trail.append({"x": point.x, "y": point.y, "direction": point.direction,
			"visualOffsetX": point.visual_offset_x, "visualOffsetY": point.visual_offset_y})
	var vacant: Array = []
	for slot in state.vacant_slots:
		vacant.append(slot.to_dict())
	return {
		"version": int(state.version),
		"romSha256": String(state.rom_sha256),
		"commanderName": String(state.commander_name),
		"playSeconds": state.play_seconds,
		"savedAtUnix": state.saved_at_unix,
		"x": int(state.x),
		"y": int(state.y),
		"place": int(state.place),
		"direction": int(state.direction),
		"level": int(state.level),
		"experience": int(state.experience),
		"gold": int(state.gold),
		"food": int(state.food),
		"chapter": int(state.chapter),
		"storyPhase": int(state.story_phase),
		"sp": int(state.sp),
		"maximumSp": int(state.maximum_sp),
		"strategistId": int(state.strategist_id),
		"spentSp": int(state.spent_sp),
		"strategyCapacity": int(state.strategy_capacity),
		"steps": int(state.steps),
		"encounterSteps": int(state.encounter_steps),
		"speedSteps": int(state.speed_steps),
		"smokeSteps": int(state.smoke_steps),
		"randomSeed": int(state.random_seed),
		"zuoCiRoute": _ints(state.zuo_ci_route),
		"zuoCiWins": int(state.zuo_ci_wins),
		"campaignCleared": state.campaign_cleared,
		"riftStage": state.rift_stage,
		"riftGateOpen": state.rift_gate_open,
		"riftClears": state.rift_clears,
		"party": members,
		"formation": _ints(state.formation),
		"flags": _ints(state.flags),
		"defeatedBattles": _ints(state.defeated_battles),
		"openedTreasures": _ints(state.opened_treasures),
		"mapVariants": _ints(state.map_variants),
		"returns": world_returns,
		"fieldTacticCaveEntryWarpId": int(state.field_tactic_cave_entry_warp_id),
		"worldTrail": trail,
		"mapFormation": int(state.map_formation),
		"mapFormationSlots": _ints(state._map_formation_slots),
		"mapFormationRoster": _ints(state.map_formation_roster),
		"foodMarchCounter": int(state.food_march_counter),
		"foodMarchInterval": int(state.food_march_interval),
		"foodMarchCost": int(state.food_march_cost),
		"marchEffectFlags": int(state.march_effect_flags),
		"marchEffectsExplicit": JsonFields.saved_flag(state.march_effects_explicit),
		"detoxSteps": int(state.detox_steps),
		"smokeFromTactic": JsonFields.saved_flag(state.smoke_from_tactic),
		"reserve": _ints(state.reserve),
		"issuedWeapons": _ints(state.issued_weapons),
		"equipmentBag": _ints(state.equipment_bag),
		"vacantSlots": vacant,
		"sharedItemSlots": _ints(state.shared_item_slots),
		"legacySearchMigrated": JsonFields.saved_flag(state.legacy_search_migrated),
	}


## 缺失的可选字段沿用旧档默认值。
static func _from_dict(d: Dictionary):
	var state = GameState.new()
	state.read_record_info(d)
	if d.has("version"):
		state.version = int(d["version"])
	if d.has("romSha256"):
		state.rom_sha256 = String(d["romSha256"])
	if d.has("commanderName"):
		state.commander_name = String(d["commanderName"])
	if d.has("x"):
		state.x = int(d["x"])
	if d.has("y"):
		state.y = int(d["y"])
	if d.has("place"):
		state.place = int(d["place"])
	if d.has("direction"):
		state.direction = int(d["direction"])
	if d.has("level"):
		state.level = int(d["level"])
	if d.has("experience"):
		state.experience = int(d["experience"])
	if d.has("gold"):
		state.gold = int(d["gold"])
	if d.has("food"):
		state.food = int(d["food"])
	if d.has("chapter"):
		state.chapter = int(d["chapter"])
	if d.has("storyPhase"):
		state.story_phase = int(d["storyPhase"])
	if d.has("sp"):
		state.sp = int(d["sp"])
	if d.has("maximumSp"):
		state.maximum_sp = int(d["maximumSp"])
	if d.has("strategistId"):
		state.strategist_id = int(d["strategistId"])
	if d.has("spentSp"):
		state.spent_sp = int(d["spentSp"])
	if d.has("strategyCapacity"):
		state.strategy_capacity = int(d["strategyCapacity"])
	if d.has("steps"):
		state.steps = int(d["steps"])
	if d.has("speedSteps"):
		state.speed_steps = int(d["speedSteps"])
	if d.has("smokeSteps"):
		state.smoke_steps = int(d["smokeSteps"])
	if d.has("randomSeed"):
		state.random_seed = int(d["randomSeed"])
	if d.has("zuoCiRoute"):
		state.zuo_ci_route.assign(_ints(JsonFields.array(d, "zuoCiRoute")))
	state.zuo_ci_wins = clampi(int(d.get("zuoCiWins", 0)), 0, 3)
	if d.has("party"):
		state.party = []
		for e in JsonFields.array(d, "party"):
			if e is Dictionary:
				var member = GameState.PartyMember.from_dict(e)
				member.zero_soldier_alive = JsonFields.saved_flag(e.get("zeroSoldierAlive", false))
				state.party.append(member)
	if d.has("formation"):
		state.formation = _ints(JsonFields.array(d, "formation"))
	if d.has("flags"):
		state.flags = _ints(JsonFields.array(d, "flags"))
	if d.has("defeatedBattles"):
		state.defeated_battles = _ints(JsonFields.array(d, "defeatedBattles"))
	if d.has("openedTreasures"):
		state.opened_treasures = _ints(JsonFields.array(d, "openedTreasures"))
	if d.has("mapVariants"):
		state.map_variants = _ints(JsonFields.array(d, "mapVariants"))
	elif state.map_variants.size() != 256:
		state.map_variants = _zeros(256)
	if d.has("returns"):
		state.returns = []
		for e in JsonFields.array(d, "returns"):
			if e is Dictionary:
				var world_return = GameState.WorldReturn.new()
				world_return.x = int(e.get("x", 0))
				world_return.y = int(e.get("y", 0))
				world_return.place = int(e.get("place", 0))
				world_return.direction = int(e.get("direction", 0))
				state.returns.append(world_return)
	if d.has("fieldTacticCaveEntryWarpId"):
		state.field_tactic_cave_entry_warp_id = int(d["fieldTacticCaveEntryWarpId"])
	if d.has("worldTrail"):
		state.world_trail = []
		for e in JsonFields.array(d, "worldTrail"):
			if e is Dictionary:
				var point = GameState.WorldTrailPoint.new()
				point.x = int(e.get("x", 0))
				point.y = int(e.get("y", 0))
				point.direction = int(e.get("direction", 0))
				point.visual_offset_x = int(e.get("visualOffsetX", 0))
				point.visual_offset_y = int(e.get("visualOffsetY", 0))
				state.world_trail.append(point)
	if d.has("mapFormation"):
		state.map_formation = int(d["mapFormation"])
	if d.has("mapFormationSlots"):
		state._map_formation_slots = _ints(JsonFields.array(d, "mapFormationSlots"))
	if d.has("mapFormationRoster"):
		state.map_formation_roster = _ints(JsonFields.array(d, "mapFormationRoster"))
	if d.has("foodMarchCounter"):
		state.food_march_counter = int(d["foodMarchCounter"])
	if d.has("foodMarchInterval"):
		state.food_march_interval = int(d["foodMarchInterval"])
	if d.has("foodMarchCost"):
		state.food_march_cost = int(d["foodMarchCost"])
	if d.has("marchEffectFlags"):
		state.march_effect_flags = int(d["marchEffectFlags"])
	if d.has("marchEffectsExplicit"):
		state.march_effects_explicit = JsonFields.saved_flag(d["marchEffectsExplicit"])
	if d.has("detoxSteps"):
		state.detox_steps = int(d["detoxSteps"])
	if d.has("smokeFromTactic"):
		state.smoke_from_tactic = JsonFields.saved_flag(d["smokeFromTactic"])
	if d.has("reserve"):
		state.reserve = _ints(JsonFields.array(d, "reserve"))
	if d.has("issuedWeapons"):
		state.issued_weapons = _ints(JsonFields.array(d, "issuedWeapons"))
	if d.has("vacantSlots"):
		state.vacant_slots = []
		for e in JsonFields.array(d, "vacantSlots"):
			if e is Dictionary:
				state.vacant_slots.append(GameState.VacantPartySlot.from_dict(e))
	if d.has("sharedItemSlots"):
		state.shared_item_slots = _ints(JsonFields.array(d, "sharedItemSlots"))
	elif state.shared_item_slots.size() != 0xC8:
		state.shared_item_slots = _zeros(0xC8)
	if d.has("legacySearchMigrated"):
		state.legacy_search_migrated = JsonFields.saved_flag(d["legacySearchMigrated"])
	state.read_equipment_bag(d)
	state.restore_rift_position()
	state.restore_xuzhou_recruits()
	return state


## 兼容旧档中用 null 填充的数组项。
static func _ints(values) -> Array:
	var result: Array = []
	if values == null:
		return result
	for value in values:
		result.append(int(value) if value != null else 0)
	return result


static func _zeros(count: int) -> Array:
	var result: Array = []
	result.resize(count)
	result.fill(0)
	return result
