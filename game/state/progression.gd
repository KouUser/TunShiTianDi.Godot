## 累计经验、战斗奖励与计策点成长。主线和通关后的等级共用一条经验曲线。
extends RefCounted
class_name Progression

const MAIN_STORY_LIMIT := 50
const MAXIMUM_LEVEL: int = 99
const MAXIMUM_EXPERIENCE: int = 0xFFFFFF
const THRESHOLD_COUNT: int = 50
const ADDITIONAL_EXPERIENCE_PER_LEVEL: int = 4000

# 以一代累计经验表为基础，平滑 22～24 级和 45～47 级的单级开销。保留满级及通关后的门槛。
const EXPERIENCE_THRESHOLDS: Array = [20, 50, 95, 162, 263, 404, 602, 897, 1267, 1811,
	2518, 3438, 4634, 6189, 8210, 10636, 13547, 17040, 21232, 26263, 31500, 37350,
	43900, 51300, 60045, 68956, 78759, 89542, 101403, 114451, 128803, 144591, 161957,
	181060, 202073, 225188, 250614, 278583, 309349, 343191, 380417, 421365, 466408,
	515956, 569800, 627686, 687775, 750868, 817116, 999999]

# 按章记录一支常规敌军的总兵力和对应经验。强敌给更多经验，超大兵团的收益逐渐递减。
const FIELD_REWARDS := [
	Vector2i.ZERO, Vector2i(450, 9), Vector2i(600, 34), Vector2i(950, 119),
	Vector2i(1200, 340), Vector2i(1500, 980), Vector2i(4200, 1550),
	Vector2i(8500, 1650), Vector2i(14000, 1750),
]
const SIEGE_REWARDS := [
	Vector2i.ZERO, Vector2i(800, 34), Vector2i(1150, 166), Vector2i(1700, 874),
	Vector2i(3900, 2600), Vector2i(4200, 6000), Vector2i(9400, 9500),
	Vector2i(20000, 10000), Vector2i(55000, 13600),
]


static func battle_experience(chapter: int, siege: bool, soldiers: int, enemy_level: int, party_level: int) -> int:
	if soldiers <= 0:
		return 0
	var rewards := SIEGE_REWARDS if siege else FIELD_REWARDS
	var reference: Vector2i = rewards[clampi(chapter, 1, 8)]
	var base := 2 * soldiers * reference.y / (soldiers + reference.x)
	var lead := clampi(mini(party_level, MAIN_STORY_LIMIT) - enemy_level, 0, 8)
	return maxi(1, base * 100 / (100 + 35 * lead * lead))


static func level_limit(cleared: bool) -> int:
	return MAXIMUM_LEVEL if cleared else MAIN_STORY_LIMIT


## 老版本未通关也能超过 50 级。把超出的历练折回累计经验，保留高于门槛的零头。
static func restore_level(state: GameState) -> void:
	if not state.campaign_cleared and state.level > MAIN_STORY_LIMIT:
		state.experience = maxi(state.experience, next_level_experience(state.level - 1))
		state.level = MAIN_STORY_LIMIT


static func clamp_experience(experience: int) -> int:
	return maxi(0, mini(MAXIMUM_EXPERIENCE, experience))


static func level_for_experience(experience: int) -> int:
	var level := 1
	while level < MAXIMUM_LEVEL and experience >= next_level_experience(level):
		level += 1
	return level


static func next_level_experience(level: int) -> int:
	var current: int = maxi(1, mini(MAXIMUM_LEVEL - 1, level))
	if current <= THRESHOLD_COUNT:
		return EXPERIENCE_THRESHOLDS[current - 1]

	# The data following the 50→51 threshold is not a usable curve.
	# Grow each subsequent level's cost linearly from the last ROM gap.
	var added: int = current - THRESHOLD_COUNT
	var last_threshold: int = EXPERIENCE_THRESHOLDS[THRESHOLD_COUNT - 1]
	var last_cost: int = last_threshold - EXPERIENCE_THRESHOLDS[THRESHOLD_COUNT - 2]
	return last_threshold + added * last_cost + ADDITIONAL_EXPERIENCE_PER_LEVEL * (added * (added + 1) / 2)


static func remaining_experience(level: int, experience: int, cleared := false) -> int:
	return 0 if level >= level_limit(cleared) else maxi(0, next_level_experience(level) - clamp_experience(experience))


## $B60E-$B66F: TP grows only when this level teaches a qualifying member a
## tactic. Input is an original random byte; the native game's deterministic
## RNG can supply the same range.
static func strategy_point_gain(database: RomDatabase, party_ids, level: int, random_byte: int) -> int:
	if database == null or party_ids == null:
		push_error("ArgumentNullException: database/partyIds")
		return 0
	for id in party_ids:
		for skill in SanguowaiTactics.learned_at(id, level):
			return LevelUpRules.strategy_point_gain(random_byte)
	return 0
