## 三档 journey-N.json 存档读写（原子替换 + 写后回读校验）。
##
##   "user://Records"；Path.Combine → _Combine（"/" 分隔；res:///user:// 虚拟根
##   FromJson<GameState>，因此 GameState 的字段级 JSON 编解码（本文件
##   写出 = JSON.stringify(dict, "    ")：4 空格缩进、"key": value；
##   写入用 FileAccess.store_string = UTF-8 无 BOM，逐字节对齐 new UTF8Encoding(false)。
##   UTF-8（两边互读都是合法 JSON）。
## - JsonUtility 语义照搬：缺 key 保留字段初始化值（mapVariants=256×0、
##   sharedItemSlots=0xC8×0 因此显式补默认）；null 数组 → []；bool 用
##   is bool / is String 判定（JSON true/false 或 "true"/"True"），其余数字 → !=0。
##   Godot 的 JSON.parse_string 把**所有数字解析成 float**（实测 4.7），整型字段
##   （对静态已知类型取 void 返回值甚至是解析错误），所以 _ValidateGate 两种签名都吃：
##   不变式（version / romSha256 / level / 坐标 / party / formation / mapVariants）
##   自行判定。不变式检查始终再跑一遍，作为对上游 Validate 的交叉校验。
## - File.Replace(temp, path, backup, true) → _Replace：备份已存在先删；有备份名
##   目标文件创建时间/ACL，Godot 只有 rename，两条 rename 之间有极短空窗且创建时间
##   取新值；读侧永远只会看到完整文件这一点保持一致。

class_name SaveStore
extends RefCounted


var _directory: String


func _init(directory: String) -> void:
	_directory = directory


## 源: public string PathFor(int slot)。
func path_for(slot: int) -> String:
	return _combine(_directory, "journey-" + str(clampi(slot, 1, RecordRules.UI_SLOT_COUNT)) + ".json")


## 源: public bool Exists(int slot)。
func exists(slot: int) -> bool:
	return FileAccess.file_exists(path_for(slot))


## 源: public void Save(GameState state, int slot)。
func save(state, slot: int) -> bool:
	if state == null:
		push_warning("Save called with a null state.")
		return false
	if not _validate_gate(state):
		return false
	if not _create_directory(_directory):
		return false
	var path := path_for(slot)
	var temporary := path + ".writing"
	var data := _to_dict(state)
	data["savedAtUnix"] = int(Time.get_unix_time_from_system())
	if not _write_all_text(temporary, JSON.stringify(data, "    ")):
		return false
	# Verify the serialized round-trip before atomically replacing a valid save.
	var reloaded = _deserialize(FileAccess.get_file_as_string(temporary))
	if reloaded == null:
		push_warning("Save load failed: Empty save.")
		return false
	if not _validate_gate(reloaded):
		return false
	if FileAccess.file_exists(path):
		return _replace(temporary, path, path + ".backup")
	return _move(temporary, path)


## 源: public bool TryLoad(int slot, out GameState state, out string error)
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
	if not _validate_gate(state):
		push_warning("Save load failed: Validate() rejected the record.")
		return [false, null, "记录无法读取，原文件已保留。"]
	return [true, state, ""]



## JsonUtility.FromJson<GameState>(File.ReadAllText(path))：非法 JSON → null。
static func _deserialize(text: String):
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return null
	return _from_dict(parsed)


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
		"speedSteps": int(state.speed_steps),
		"smokeSteps": int(state.smoke_steps),
		"randomSeed": int(state.random_seed),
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
		"marchEffectsExplicit": _flag(state.march_effects_explicit),
		"detoxSteps": int(state.detox_steps),
		"smokeFromTactic": _flag(state.smoke_from_tactic),
		"reserve": _ints(state.reserve),
		"issuedWeapons": _ints(state.issued_weapons),
		"equipmentBag": _ints(state.equipment_bag),
		"vacantSlots": vacant,
		"sharedItemSlots": _ints(state.shared_item_slots),
		"legacySearchMigrated": _flag(state.legacy_search_migrated),
	}


## JsonUtility.FromJson<GameState>：只覆盖 JSON 里出现的 key，缺失者保留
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
	if d.has("party"):
		state.party = []
		for e in _arr(d, "party"):
			if e is Dictionary:
				var member = GameState.PartyMember.from_dict(e)
				member.zero_soldier_alive = _flag(e.get("zeroSoldierAlive", false))
				state.party.append(member)
	if d.has("formation"):
		state.formation = _ints(_arr(d, "formation"))
	if d.has("flags"):
		state.flags = _ints(_arr(d, "flags"))
	if d.has("defeatedBattles"):
		state.defeated_battles = _ints(_arr(d, "defeatedBattles"))
	if d.has("openedTreasures"):
		state.opened_treasures = _ints(_arr(d, "openedTreasures"))
	if d.has("mapVariants"):
		state.map_variants = _ints(_arr(d, "mapVariants"))
	elif state.map_variants.size() != 256:
		state.map_variants = _zeros(256)
	if d.has("returns"):
		state.returns = []
		for e in _arr(d, "returns"):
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
		for e in _arr(d, "worldTrail"):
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
		state._map_formation_slots = _ints(_arr(d, "mapFormationSlots"))
	if d.has("mapFormationRoster"):
		state.map_formation_roster = _ints(_arr(d, "mapFormationRoster"))
	if d.has("foodMarchCounter"):
		state.food_march_counter = int(d["foodMarchCounter"])
	if d.has("foodMarchInterval"):
		state.food_march_interval = int(d["foodMarchInterval"])
	if d.has("foodMarchCost"):
		state.food_march_cost = int(d["foodMarchCost"])
	if d.has("marchEffectFlags"):
		state.march_effect_flags = int(d["marchEffectFlags"])
	if d.has("marchEffectsExplicit"):
		state.march_effects_explicit = _flag(d["marchEffectsExplicit"])
	if d.has("detoxSteps"):
		state.detox_steps = int(d["detoxSteps"])
	if d.has("smokeFromTactic"):
		state.smoke_from_tactic = _flag(d["smokeFromTactic"])
	if d.has("reserve"):
		state.reserve = _ints(_arr(d, "reserve"))
	if d.has("issuedWeapons"):
		state.issued_weapons = _ints(_arr(d, "issuedWeapons"))
	if d.has("vacantSlots"):
		state.vacant_slots = []
		for e in _arr(d, "vacantSlots"):
			if e is Dictionary:
				state.vacant_slots.append(GameState.VacantPartySlot.from_dict(e))
	if d.has("sharedItemSlots"):
		state.shared_item_slots = _ints(_arr(d, "sharedItemSlots"))
	elif state.shared_item_slots.size() != 0xC8:
		state.shared_item_slots = _zeros(0xC8)
	if d.has("legacySearchMigrated"):
		state.legacy_search_migrated = _flag(d["legacySearchMigrated"])
	state.read_equipment_bag(d)
	return state


## Validate() 现在返回 bool（true=通过）时直接采用；仍兼容 void 版并用
static func _validate_gate(state) -> bool:
	if state == null:
		return false
	var verdict: Variant = state.validate()
	if verdict != null and not bool(verdict):
		return false
	if int(state.version) != 2:
		push_warning("Save version unsupported: " + str(state.version))
		return false
	if String(state.rom_sha256) != String(GameState.new_game().rom_sha256):
		push_warning("Save belongs to a different ROM version.")
		return false
	if int(state.level) < 1:
		push_warning("Save level is out of range.")
		return false
	if int(state.x) < 0 or int(state.x) >= 512 or int(state.y) < 0 or int(state.y) >= 1024 \
			or int(state.place) < 0 or int(state.place) >= 128:
		push_warning("Save position is outside the ROM address space.")
		return false
	if state.party == null or state.party.size() == 0:
		push_warning("Save party is missing.")
		return false
	if state.formation == null or state.formation.size() == 0:
		push_warning("Save formation is empty.")
		return false
	if state.map_variants == null or state.map_variants.size() != 256:
		push_warning("Save map flags are invalid.")
		return false
	return true


static func _arr(d: Dictionary, key: String) -> Array:
	var raw: Variant = d.get(key, [])
	return raw if raw is Array else []


## 手工编辑/损坏的 JSON 才会出现 null），因此 null → 0 而不是报错。
static func _ints(values) -> Array:
	var result: Array = []
	if values == null:
		return result
	for value in values:
		result.append(int(value) if value != null else 0)
	return result


static func _zeros(count: int) -> Array:
	var result: Array = []
	for i in range(count):
		result.append(0)
	return result


static func _flag(value) -> bool:
	if value is bool:
		return value
	if value is String:
		return value.to_lower() == "true" or value.to_lower() == "yes"
	if value == null:
		return false
	return int(value) != 0



static func _combine(a: String, b: String) -> String:
	if a.is_empty():
		return b
	return a + b if a.ends_with("/") else a + "/" + b


static func _create_directory(path: String) -> bool:
	if path.is_empty():
		return false
	return DirAccess.make_dir_recursive_absolute(path) == OK


static func _write_all_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not write " + path + ": " + error_string(FileAccess.get_open_error()))
		return false
	file.store_string(text) # UTF-8 无 BOM == new UTF8Encoding(false)
	var failed := file.get_error() != OK
	file = null
	return not failed


static func _move(source: String, destination: String) -> bool:
	return DirAccess.rename_absolute(source, destination) == OK


static func _remove(path: String) -> bool:
	return DirAccess.remove_absolute(path) == OK


static func _replace(temporary: String, path: String, backup: String) -> bool:
	if not FileAccess.file_exists(path):
		return _move(temporary, path)
	if not backup.is_empty() and FileAccess.file_exists(backup) and not _remove(backup):
		return false
	if backup.is_empty():
		if not _remove(path):
			return false
	elif not _move(path, backup):
		return false
	return _move(temporary, path)
