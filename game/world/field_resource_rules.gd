extends RefCounted
class_name FieldResourceRules


class FoodBudget extends RefCounted:
	var interval: int = 0
	var cost: int = 0
	var physical_soldier_total: int = 0

	func clone() -> FoodBudget:
		var c := FoodBudget.new()
		c.interval = interval
		c.cost = cost
		c.physical_soldier_total = physical_soldier_total
		return c


class FoodTick extends RefCounted:
	var counter: int = 0
	var food: int = 0
	var deducted: int = 0
	var charged: bool = false
	var starvation: bool = false

	func clone() -> FoodTick:
		var c := FoodTick.new()
		c.counter = counter
		c.food = food
		c.deducted = deducted
		c.charged = charged
		c.starvation = starvation
		return c


class FieldDamage extends RefCounted:
	var soldiers: int = 0
	var status: int = 0
	var damage: int = 0
	# Filled by the native adapter; raw arithmetic has no character ID.
	var character_id: int = 0
	var physical_slot: int = 0
	var died: bool = false

	func clone() -> FieldDamage:
		var c := FieldDamage.new()
		c.soldiers = soldiers
		c.status = status
		c.damage = damage
		c.character_id = character_id
		c.physical_slot = physical_slot
		c.died = died
		return c


class MarchEffectTick extends RefCounted:
	var flags: int = 0
	var speed_counter: int = 0
	var smoke_counter: int = 0
	var speed_expired: bool = false
	var smoke_expired: bool = false

	var pixels_per_frame: int:
		get: return 2 if (flags & 2) != 0 else 1

	func clone() -> MarchEffectTick:
		var c := MarchEffectTick.new()
		c.flags = flags
		c.speed_counter = speed_counter
		c.smoke_counter = smoke_counter
		c.speed_expired = speed_expired
		c.smoke_expired = smoke_expired
		return c


## Integer translations of 0E:9AEF, fixed F1F7/F225/F272 and
## E55A. Inputs are original bytes/24-bit values, not wall-clock time.
const SPEED_ITEM: int = 0x2A
const SMOKE_ITEM: int = 0x2B
const EFFECT_DURATION: int = 0x40
const EFFECT_EXPIRED_DIALOGUE: int = 0x29
const OFFICER_DIED_DIALOGUE: int = 0x24
const PARTY_DEFEATED_DIALOGUE: int = 0x25
const PHASE_FOURTEEN_PIXELS: int = 14


static func consumes_food(category: int) -> bool:
	return category == 0 or category == 2


static func calculate_budget(physical_soldiers: Array):
	if physical_soldiers == null or physical_soldiers.size() != 7:
		push_error("ArgumentException: 9AEF requires all seven physical soldier slots. (physicalSoldiers)")
		return null
	var total: int = 0
	for i in range(7):
		total = (total + (physical_soldiers[i] & 0xFFFFFF)) & 0xFFFFFF
	var quotient: int = int(total / 1000)
	var budget := FoodBudget.new()
	budget.physical_soldier_total = total
	budget.interval = 1 if quotient != 0 else (255 if total == 0 else min(255, int(1000 / total)))
	budget.cost = quotient & 255 if quotient != 0 else 1
	return budget


static func tick_food(category: int, counter: int, interval: int, cost: int, food: int) -> FoodTick:
	var result := FoodTick.new()
	result.counter = counter & 255
	result.food = food & 0xFFFFFF
	if not consumes_food(category):
		return result
	result.counter = (result.counter + 1) & 255
	if result.counter < (interval & 255):
		return result
	result.counter = 0
	result.charged = true
	cost &= 255
	result.deducted = min(cost, result.food)
	result.starvation = result.food < cost  # equality keeps the carry set.
	result.food -= result.deducted
	return result


static func attrition(soldiers: int, status: int) -> FieldDamage:
	soldiers &= 0xFFFFFF
	status &= 255
	var result := FieldDamage.new()
	result.soldiers = soldiers
	result.status = status
	result.character_id = -1
	result.physical_slot = -1
	if (status & 0x80) == 0:
		return result
	var requested: int = max(1, int((soldiers & 65535) / 100))
	result.damage = min(requested, soldiers)
	result.soldiers -= result.damage
	if soldiers < requested:
		result.status = 0
		result.died = true
	return result


static func begin_direction_input(flags: int) -> int:
	return (flags | 2) & 255


static func effective_encounter_behavior(flags: int, terrain_behavior: int) -> int:
	return 0 if (flags & 4) != 0 and terrain_behavior < 6 else terrain_behavior


static func activate_item(flags: int, speed_counter: int, smoke_counter: int, item: int) -> MarchEffectTick:
	var result := MarchEffectTick.new()
	result.flags = flags & 255
	result.speed_counter = speed_counter & 255
	result.smoke_counter = smoke_counter & 255
	if item == SPEED_ITEM:
		result.flags |= 0x42
		result.speed_counter = EFFECT_DURATION
	elif item == SMOKE_ITEM:
		result.flags |= 4
		result.smoke_counter = EFFECT_DURATION
	else:
		push_error("ArgumentOutOfRangeException: item")
	return result


# F225 runs at 6B==0E, before the final pixels and before entrances.
static func tick_effects_at_fourteen_pixels(flags: int, speed_counter: int, smoke_counter: int) -> MarchEffectTick:
	var result := MarchEffectTick.new()
	result.flags = flags & 255
	result.speed_counter = speed_counter & 255
	result.smoke_counter = smoke_counter & 255
	if (result.flags & 0x40) != 0:
		result.flags |= 2
		result.speed_counter = (result.speed_counter - 1) & 255
		if result.speed_counter == 0:
			result.flags &= 0xBD
			result.speed_expired = true
	if (result.flags & 4) != 0 and result.smoke_counter != 0:
		result.smoke_counter -= 1
	return result


# F272 runs at wrapped 6B==00, after the encounter test at F14A.
static func finish_walking_step(flags: int, speed_counter: int, smoke_counter: int) -> MarchEffectTick:
	var result := MarchEffectTick.new()
	result.flags = flags & 255
	result.speed_counter = speed_counter & 255
	result.smoke_counter = smoke_counter & 255
	if (result.flags & 4) != 0 and result.smoke_counter == 0:
		result.flags &= 0xFB
		result.smoke_expired = true
	return result
