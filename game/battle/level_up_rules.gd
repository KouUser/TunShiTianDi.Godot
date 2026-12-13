extends RefCounted
class_name LevelUpRules

const NostalgicOfficerScript := preload("res://game/data/nostalgic_officer.gd")
const ProgressionScript := preload("res://game/state/progression.gd")
const SanguowaiTacticsScript := preload("res://game/data/sanguowai_tactics.gd")

const TP_GAIN: Array = [3, 4, 5, 3, 4, 5, 4, 5, 4, 5, 4, 5, 4, 5, 4, 4]


class LevelUpProjection extends RefCounted:
	var level: int = 0
	var discoveries: Array = []  # Array[[PhysicalSlot:int, SkillId:int]]
	var formation_physical_slots: Array = []
	var maximum_by_physical_slot: Array = []
	var growth_physical_slots: Array = []


static func can_advance(level: int, experience: int) -> bool:
	return level >= 1 and level < ProgressionScript.MAXIMUM_LEVEL and \
			experience >= ProgressionScript.next_level_experience(level)


## database: RomDatabase；projection 输出见 LevelUpProjection。
static func project(database: RomDatabase, state: GameState, level: int):
	if database == null or state == null:
		push_error("ArgumentNullException: database/state")
		return null
	var order: Array = []
	var maxima: Array = []
	for i in range(7):
		order.append(255)
		maxima.append(-1)
	var growth: Array = []
	var discoveries: Array = []
	for index in range(min(7, state.formation.size())):
		var member = state.member(state.formation[index])
		if member == null or member.physical_slot < 0 or member.physical_slot >= 7:
			continue
		var physical: int = member.physical_slot
		order[index] = physical
		var character = database.character(member.id)
		if character == null:
			push_error("Level-up identity lacks a source character.")
			return null
		maxima[physical] = NostalgicOfficerScript.army_cap(character, level)
		growth.append(physical)
		for skill in SanguowaiTacticsScript.learned_at(member.id, level):
			discoveries.append([physical, skill.id])
	var projection := LevelUpProjection.new()
	projection.level = level
	projection.discoveries = discoveries
	projection.formation_physical_slots = order
	projection.maximum_by_physical_slot = maxima
	projection.growth_physical_slots = growth
	return projection


## projection: LevelUpProjection。
static func apply_maximums(state: GameState, projection) -> void:
	for physical in range(7):
		var member = state.member_at_physical_slot(physical)
		if member == null or projection.maximum_by_physical_slot[physical] < 0:
			continue
		var maximum: int = projection.maximum_by_physical_slot[physical]
		var previous: int = member.maximum_soldiers
		member.maximum_soldiers = maximum
		maximum = member.maximum_soldiers
		var delta := maximum - previous
		# The level's growth also reaches the field: a living general
		# gains the same number of soldiers, clamped to the new cap.
		if delta > 0 and member.soldiers > 0:
			member.soldiers = min(maximum, member.soldiers + delta)


static func strategy_point_gain(original_random_byte: int) -> int:
	return TP_GAIN[original_random_byte & 15]
