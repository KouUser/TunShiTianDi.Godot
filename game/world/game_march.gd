extends RefCounted
class_name GameMarch

const FieldResourceRulesScript := preload("res://game/world/field_resource_rules.gd")


class MarchAttritionResult extends RefCounted:
	var total_damage: int = 0
	# E55A visits physical slots6 down to0. Keep this order for dialogue024.
	var died_character_ids: Array = []  # Array[int]
	var party_defeated: bool = false


class MarchPhaseResult extends RefCounted:
	var food = null  # FieldResourceRules.FoodTick
	var attrition = null  # MarchAttritionResult
	var speed_expired: bool = false
	var pixels_per_frame: int = 0


## Native state adapter; the application owns movement phases,
## dialogue scheduling, palette flashes, and defeat transitions.
static func recalculate_food_budget(state: GameState) -> void:
	# 和普攻使用相同的折算人数，扩军不会让原有一包粮只够走几十步。
	var scale := NostalgicOfficer.party_scale(state.level)
	var soldiers: Array = []
	for i in range(7):
		soldiers.append(0)
	for slot in state.vacant_slots:
		soldiers[slot.physical_slot] = roundi(slot.march_soldiers / scale)
	for member in state.party:
		soldiers[member.physical_slot] = roundi(member.soldiers / scale)
	var result = FieldResourceRulesScript.calculate_budget(soldiers)
	if result == null:
		return
	state.food_march_interval = result.interval
	state.food_march_cost = result.cost
	# 9AEF does not reset ZP8D.


static func flags(state: GameState) -> int:
	if state.march_effects_explicit:
		return state.march_effect_flags
	var flags: int = state.march_effect_flags & 0x46
	# v1/v2 native saves stored only the two counters. Their positive
	# values identify effects only on the first compatibility import.
	if state.speed_steps > 0:
		flags |= 0x42
	if state.smoke_steps > 0:
		flags |= 4
	state.march_effect_flags = flags
	state.march_effects_explicit = true
	return flags


static func store(state: GameState, result) -> void:
	state.march_effect_flags = result.flags & 0x46
	state.march_effects_explicit = true
	state.speed_steps = result.speed_counter
	state.smoke_steps = result.smoke_counter


## A0F3 clears84, leaving the now-inactive8A/8B bytes intact.
static func clear_effects(state: GameState) -> void:
	state.march_effect_flags = 0
	state.march_effects_explicit = true
	state.smoke_from_tactic = false


static func begin_direction_input(state: GameState) -> void:
	state.march_effect_flags = FieldResourceRulesScript.begin_direction_input(flags(state)) & 0x46


static func pixels_per_frame(state: GameState) -> int:
	return 2 if (flags(state) & 2) != 0 else 1


static func effective_encounter_behavior(state: GameState, terrain_behavior: int) -> int:
	return FieldResourceRulesScript.effective_encounter_behavior(flags(state), terrain_behavior)


static func activate_item(state: GameState, item: int) -> void:
	store(state, FieldResourceRulesScript.activate_item(flags(state), state.speed_steps, state.smoke_steps, item))
	if item == FieldResourceRulesScript.SMOKE_ITEM:
		state.smoke_from_tactic = false


static func before_actor_collision(state: GameState, target_behavior: int):
	return apply_attrition(state) if target_behavior == 7 else null


static func tick_food_at_fourteen_pixels(state: GameState, source_map_category: int):
	var result = FieldResourceRulesScript.tick_food(source_map_category, state.food_march_counter,
			state.food_march_interval, state.food_march_cost, state.food)
	state.food_march_counter = result.counter
	state.food = result.food
	return result


static func tick_effects_at_fourteen_pixels(state: GameState):
	var result = FieldResourceRulesScript.tick_effects_at_fourteen_pixels(
			flags(state), state.speed_steps, state.smoke_steps)
	store(state, result)
	return result


# Non-visual convenience only. The presentation must split these calls
# to flash first, then apply/announce each slot, then tick effects.
static func at_fourteen_pixels(state: GameState, source_map_category: int) -> MarchPhaseResult:
	var result := MarchPhaseResult.new()
	result.food = tick_food_at_fourteen_pixels(state, source_map_category)
	if result.food.starvation:
		result.attrition = apply_attrition(state)
	if result.attrition != null and result.attrition.party_defeated:
		result.pixels_per_frame = pixels_per_frame(state)
		return result
	var effects = tick_effects_at_fourteen_pixels(state)
	result.speed_expired = effects.speed_expired
	result.pixels_per_frame = effects.pixels_per_frame
	return result


static func finish_walking_step(state: GameState) -> bool:
	var result = FieldResourceRulesScript.finish_walking_step(
			flags(state), state.speed_steps, state.smoke_steps)
	store(state, result)
	return result.smoke_expired


static func apply_attrition(state: GameState) -> MarchAttritionResult:
	var result := MarchAttritionResult.new()
	for slot in range(6, -1, -1):
		var damage = apply_attrition_to_physical_slot(state, slot)
		result.total_damage += damage.damage
		if damage.died:
			result.died_character_ids.append(damage.character_id)
	result.party_defeated = is_party_defeated(state)
	return result


static func is_party_defeated(state: GameState) -> bool:
	for member in state.party:
		if state.is_alive(member):
			return false
	return true


static func apply_attrition_to_physical_slot(state: GameState, slot: int):
	if slot < 0 or slot > 6:
		push_error("ArgumentOutOfRangeException: slot")
		return null
	var member = state.member_at_physical_slot(slot)
	if member == null:
		var absent = FieldResourceRulesScript.FieldDamage.new()
		absent.character_id = -1
		absent.physical_slot = slot
		return absent
	var status: int = 0
	if state.is_alive(member):
		status = 0xC0 if member.id == state.strategist_id else 0x80
	var damage = FieldResourceRulesScript.attrition(member.soldiers, status)
	damage.character_id = member.id
	damage.physical_slot = slot
	member.soldiers = damage.soldiers
	member.zero_soldier_alive = (damage.status & 0x80) != 0 and damage.soldiers == 0
	if damage.died and state.strategist_id == member.id:
		state.strategist_id = -1
		state.strategy_capacity = 0
		state.sp = 0
	if damage.died:
		state.normalize_map_formation()
	return damage
