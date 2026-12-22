#     class_name Progression（重复 class_name = 全工程解析失败，
#
# 1. ROM 表逐字节：ChapterRegions（bank 0D $BE98，文件 0x37EA8，256 项）、
#    FirstMasks/SecondMasks（F4C9 例程，表 0x7F527/0x7F52D——非英文版
#    0x3F518/0x3F51E）、FormationSizes/StatVariance/TroopStartingLevels/
#    BanditStats/RebelStats/BanditWeapons/RebelWeapons/PirateDefense/
#    BanditDefense/RebelDefense/DefenseValues。int[,] → 嵌套 Array
#    （stats[chapter,k] → stats[chapter][k]，行序=chapter 0..8）。
#      1:seed)` → GDScript 先 `&0xFFFFFFFF` 归一负数再判 0；三步 xorshift
#      各步 `&0xFFFFFFFF` 回绕；`seed=(int)value` 的 int32 符号回绕 →
#      `≥0x80000000 时 -2^32` 写回；返回值 `无符号 value % maximum`
#      独立 PowerShell 仿真钉死：seed=1 → 33,1,197,79（seed=307599695）。
#    - ChapterAtWorldPosition 的 index=((ry-4)*12+(rx>>1))&255：GDScript
#    在同链多次读写场景的盒式化；调用侧 `var box=[seed]` 起步、用后可读回
#    普通 int，内部自建盒。
#    remove_at 的是本地拷贝 candidates）。
# 6. ArgumentOutOfRangeException（chapter 越界 / id-chapter 越界）与
#    ArgumentNullException(database) → push_error + 返回 []/null（工程统一
#    异常协议，original_progression.gd 先例）。
# 7. 跨层依赖：BattleLoadout.FromCharacter(database,id,enemy:true) →
#    位置实参 (database, id, 1, true)（GDScript 无命名实参）；
#    List.RemoveRange/RemoveAt → remove_at。
# 9. CreateTroop 的 BattleUnit 对象初始化器 → new + 逐字段赋值；
#    TacticIds=new int[0] → []（BattleTypes.BattleUnit 默认即空，仍显式写）。

extends RefCounted
class_name EncounterRules

# bank 0D $BE98, file 0x37EA8. Each byte stores the rank/encounter
# chapter of two adjacent world-map region columns.
const CHAPTER_REGIONS: Array = [
	0, 0, 0, 0, 0, 0, 4, 68, 68, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 68, 68, 17, 17, 0,
	0, 0, 0, 0, 0, 68, 68, 68, 65, 17, 17, 0, 0, 0, 0, 4, 68, 68, 68, 68, 17, 17, 17, 0,
	0, 0, 0, 68, 51, 50, 34, 34, 17, 17, 17, 0, 0, 0, 0, 68, 51, 50, 34, 34, 33, 17, 17, 0,
	0, 0, 0, 4, 67, 51, 50, 34, 34, 17, 17, 0, 0, 0, 0, 4, 67, 51, 56, 136, 136, 136, 136, 136,
	0, 0, 6, 102, 85, 51, 51, 136, 136, 136, 136, 136, 0, 0, 102, 102, 85, 83, 51, 136, 136, 136, 136, 136,
	0, 0, 102, 102, 85, 85, 85, 88, 136, 136, 136, 136, 0, 0, 102, 101, 85, 85, 85, 87, 120, 136, 136, 136,
	0, 0, 102, 101, 85, 85, 85, 87, 120, 119, 136, 136, 0, 0, 6, 102, 102, 85, 85, 87, 119, 119, 136, 136,
	0, 0, 102, 102, 102, 101, 85, 87, 119, 119, 136, 136, 0, 0, 102, 102, 102, 7, 119, 119, 119, 119, 0, 0,
	0, 0, 102, 102, 102, 7, 119, 119, 119, 119, 0, 0, 0, 0, 0, 0, 0, 7, 119, 119, 119, 119, 0, 0,
	0, 0, 0, 0, 0, 7, 119, 119, 119, 119, 0, 0, 0, 0, 0, 0, 0, 7, 119, 119, 119, 119, 0, 0,
	255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255
]


static func chapter_at_world_position(global_x: int, global_y: int) -> int:
	var rx: int = global_x >> 4
	var ry: int = global_y >> 4
	var index: int = ((ry - 4) * 12 + (rx >> 1)) & 255
	return (CHAPTER_REGIONS[index] >> (4 if (rx & 1) == 0 else 0)) & 15


static func resolve_battle_chapter(previous_chapter: int, global_x: int, global_y: int, place: int) -> int:
	return chapter_at_world_position(global_x, global_y) if place == 0 else previous_chapter


# This ROM moved the English F4BA routine to F4C9. Tables are at
# file 0x7F527 / 0x7F52D, not the English guide's 0x3F518/0x3F51E.
const FIRST_MASKS: Array = [255, 255, 3, 3, 3, 3]
const SECOND_MASKS: Array = [255, 255, 7, 3, 1, 3]
const PROTECTED_STEPS := 5
const NORMAL_RATE_FROM := 11
const DOUBLE_RATE_FROM := 33
const FORMATION_SIZES: Array = [5, 4, 3, 2, 5, 4, 3, 2, 5, 4, 3, 5, 4, 3, 5, 4]
const STAT_VARIANCE: Array = [0, 25, 38, 51, 0, 25, 38, 0, 25, 0, 25, 0, 0, 0, 0, 0]
# 吞一杂兵按所在章节从四档取兵数，同一掷值还决定野战杂兵的历练。
# 原版 ROM 文件 0x7E3C4，每章四个小端 16 位数。
const TROOP_COUNTS := [
	[0, 0, 0, 0], [100, 100, 120, 140], [120, 120, 150, 180],
	[200, 220, 230, 250], [230, 250, 270, 300], [300, 320, 350, 380],
	[700, 850, 900, 1000], [1000, 1100, 1200, 1300], [1500, 1650, 1800, 1900],
]
const TROOP_STARTING_LEVELS: Array = [0, 1, 8, 14, 20, 26, 32, 39, 46]
const VETERAN_ODDS := [0, 0, 4, 3, 5, 2, 4, 4, 4]
const BANDIT_STATS: Array = [
	[0, 0, 0], [32, 23, 4], [36, 26, 12], [42, 30, 20], [48, 34, 28],
	[55, 39, 40], [63, 45, 56], [73, 52, 72], [84, 60, 88]
]
const REBEL_STATS: Array = [
	[0, 0, 0], [42, 30, 8], [48, 35, 24], [56, 40, 40], [64, 46, 56],
	[73, 52, 80], [84, 60, 112], [97, 69, 144], [111, 80, 176]
]
const BANDIT_WEAPONS: Array = [0, 3, 4, 4, 5, 5, 6, 7, 8]
const REBEL_WEAPONS: Array = [0, 2, 3, 3, 4, 4, 5, 5, 6]
const PIRATE_DEFENSE: Array = [0, 0, 0, 1, 2, 3, 4, 5, 6]
const BANDIT_DEFENSE: Array = [0, 0, 0, 1, 1, 2, 3, 4, 5]
const REBEL_DEFENSE: Array = [0, 0, 1, 2, 3, 4, 5, 6, 7]


static func _eligible(behavior: int, depth: int, category: int) -> bool:
	return behavior >= 2 and behavior < FIRST_MASKS.size() and not (depth == 1 and category == 0)


## 只在可遇敌的格子上推进计数。剧情伏击沿用一代的基础概率。
static func roll_step(state: GameState, behavior: int, category: int, story_ambush := false) -> bool:
	if not _eligible(behavior, state.returns.size(), category):
		return false
	var step := NORMAL_RATE_FROM
	if not story_ambush:
		state.encounter_steps = mini(state.encounter_steps + 1, DOUBLE_RATE_FROM)
		step = state.encounter_steps
		if step <= PROTECTED_STEPS:
			return false
	var seed_box := [state.random_seed]
	var hit := should_encounter_seed(behavior, seed_box, state.returns.size(), category, false, step)
	state.random_seed = seed_box[0]
	return hit


## 第一关原本检查低两位。多检查一位使概率减半，少检查一位使概率翻倍。
## 第二关保留一代地形差异，最高为丘陵的 1/2 × 1/2。
static func should_encounter(terrain_behavior: int, random_first: int, random_second: int,
		map_depth: int = 0, map_type: int = 0, smoke: bool = false, step := NORMAL_RATE_FROM) -> bool:
	if smoke or step <= PROTECTED_STEPS or not _eligible(terrain_behavior, map_depth, map_type):
		return false
	var mask: int = FIRST_MASKS[terrain_behavior]
	if step < NORMAL_RATE_FROM:
		mask = (mask << 1) | 1
	elif step >= DOUBLE_RATE_FROM:
		mask >>= 1
	return (random_first & mask) == 0 and (random_second & SECOND_MASKS[terrain_behavior]) == 0


static func should_encounter_seed(terrain_behavior: int, seed_box: Array,
		map_depth: int = 0, map_type: int = 0, smoke: bool = false, step := NORMAL_RATE_FROM) -> bool:
	return should_encounter(terrain_behavior, next(seed_box, 256), next(seed_box, 256),
			map_depth, map_type, smoke, step)


## ROM $B447: only enabled bit 0x10 and current chapter enter the descending
## candidate list. A supplied flag reader uses original $6300 values; null
## uses the original new-game encounter bit table.
static func candidate_ids(database: RomDatabase, chapter: int, general_state = null, excluded_ids = null) -> Array:
	if database == null:
		push_error("ArgumentNullException: database")
		return []
	var result: Array = []
	for id in range(0xE0, 0, -1):
		var c = database.character(id)
		if c == null or c.npc_template or c.chapter != chapter or \
				(excluded_ids != null and excluded_ids.has(id)):
			continue
		var state: int = OfficerStatus.initial(c) if general_state == null else general_state.call(id)
		if OfficerStatus.can_encounter(state):
			result.append(id)
	return result


## Original $B320 formation structure: terrain chooses the troop type; up to
## five entries; officers can only precede troops; after chapter six only
## rebel forces accompany generals. The seed replaces only the original
## frame-dependent random-byte stream.
static func build_party(database: RomDatabase, chapter: int, terrain_behavior: int, seed_box: Array,
		general_state = null, excluded_ids = null, neighbor_behaviors = null, force_officer := false) -> Array:
	if chapter < 1 or chapter > 8:
		push_error("ArgumentOutOfRangeException: chapter")
		return []
	var troop: int = 1 if terrain_behavior == 0x10 else \
		(2 if terrain_behavior == 4 or terrain_behavior == 0x14 else 3 + next(seed_box, 2))
	if neighbor_behaviors != null:
		for behavior in neighbor_behaviors:
			if behavior == 0x10:
				troop = 1
				break
			if behavior == 4 or behavior == 0x14:
				troop = 2
				break
	var mask: int = 3
	if chapter >= 6:
		troop = 4
		mask = 1
	var count: int = FORMATION_SIZES[next(seed_box, 16)]
	var candidates: Array = candidate_ids(database, chapter, general_state, excluded_ids)
	if force_officer:
		# 无可用武将时略过这次遭遇，避免重复招将或提前拉出剧情守军。
		if candidates.is_empty():
			return []
		mask = 0  # 只保证首位，随后恢复原有的副将抽选。
	var units: Array = []
	var started_troops: bool = false
	for slot in range(count):
		if not started_troops and (next(seed_box, 256) & mask) == 0 and not candidates.is_empty():
			var roll: int = next(seed_box, 256)
			var candidate_index: int = ((256 if roll == 0 else roll) - 1) % candidates.size()
			var id: int = candidates[candidate_index]
			candidates.remove_at(candidate_index)
			units.append(BattleLoadout.field_officer(database, id, slot == 0))
			mask = 3
		else:
			started_troops = true
			units.append(create_troop(database, 4 if units.size() > 0 and units[0].id >= 8 else troop, chapter, seed_box))
	# 黄巾杂兵只补基础防具。荆南有机会早攻长沙，精锐比长路线的吴魏更常见。
	if chapter == 1:
		for soldier in units:
			if soldier.id <= 4:
				soldier.armor = 0x59
				soldier.shield = 0x132
				BattleLoadout.apply_equipment(database, soldier)
	elif next(seed_box, VETERAN_ODDS[chapter]) == 0:
		for soldier in units:
			if soldier.id <= 4:
				BattleLoadout.equip_veteran(database, soldier, chapter, next(seed_box, 5))
				break
	return units


static func build_party_excluded(database: RomDatabase, chapter: int, excluded_ids, seed: int) -> Array:
	var seed_box: Array = [seed]
	return build_party(database, chapter, 2, seed_box, null, excluded_ids)


static func create_troop(database: RomDatabase, id: int, chapter: int, seed_box: Array, garrison_level: int = 0):
	if id < 1 or id > 4 or chapter < 1 or chapter > 8:
		push_error("ArgumentOutOfRangeException: id/chapter")
		return null
	var source = database.character(id)
	var stats = REBEL_STATS if id == 4 else BANDIT_STATS
	var strength: int = BattleRules.multiply_q8(stats[chapter][0], 256 + STAT_VARIANCE[next(seed_box, 16)]) & 255
	var intelligence: int = BattleRules.multiply_q8(stats[chapter][1], 256 + STAT_VARIANCE[next(seed_box, 16)]) & 255
	var weapon: int = (REBEL_WEAPONS if id == 4 else BANDIT_WEAPONS)[chapter]
	var defense_index: int = (REBEL_DEFENSE if id == 4 else (BANDIT_DEFENSE if id == 3 else PIRATE_DEFENSE))[chapter]
	var roll := next(seed_box, 4)
	var level: int = garrison_level if garrison_level > 0 else TROOP_STARTING_LEVELS[chapter] + roll
	var soldiers: int = TROOP_COUNTS[chapter][roll]
	if garrison_level == 0:
		soldiers += BattleLoadout.reinforcements(level, soldiers, true)
	var unit = BattleTypes.BattleUnit.new()
	unit.id = id
	unit.level = level
	unit.name = "兵士" if source == null else source.name
	unit.strength = strength
	unit.intelligence = intelligence
	unit.agility = stats[chapter][2]
	BattleLoadout.equip_enemy(database, unit, weapon, defense_index)
	unit.soldiers = soldiers
	unit.max_soldiers = soldiers
	unit.tactic_ids = []
	return unit


static func special_ambush(chapter: int, general_state = null) -> int:
	if general_state == null:
		return -1
	if chapter == 5 and general_state.call(OfficerStatus.Id.PANG_TONG) == OfficerStatus.ENCOUNTER_ONLY:
		return 0x4B
	if chapter == 6 and (general_state.call(0xB7) & 0x80) != 0:
		return 0x4F
	return -1


# 返回 value % maximum（value 为符号回绕前的 uint32），并把 int32 符号回绕后的
# ShouldEncounterSeed 之外勿依赖（无稳定契约）。
static func next(seed_box: Array, maximum: int) -> int:
	var value: int = seed_box[0] & 0xFFFFFFFF  # (uint)(seed==0?1:seed) 的负数归一
	if value == 0:
		value = 1
	value = (value ^ (value << 13)) & 0xFFFFFFFF
	value = value ^ (value >> 17)
	value = (value ^ (value << 5)) & 0xFFFFFFFF
	seed_box[0] = value - 0x100000000 if value >= 0x80000000 else value  # seed=(int)value
	return value % maximum
