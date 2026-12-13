## 劝降（bank0E A443-A53A：候选扫描 / AC 累加响应 / 黄金与赤兔马支付）。
##
##   packedState 的 uint 视角 = `& 0xFFFFFFFF`；回包同 RandomRules 做
##   int32 符号回绕。byte 收口 `& 255`。
## - TryPayGold(int gold, int demand, out int remainingGold) → 返回 [ok, remainingGold]；
##   push_error；NextCandidateIndex/FindHorseOffset/CompactPhysicalInventory56 校验失败
##   分别返回 -1 / 直接 return（GDScript 无异常中止，记录差异）。
## - CompactPhysicalInventory56 原位修改传入 Array（GDScript Array 引用传递，
## - Math.Max → Mathf.Max；source6026^2*statistic 为 int 乘法（255^3 < 2^24，无溢出）。

class_name SurrenderRules
extends RefCounted

enum SurrenderDemand { REFUSES, FREE, GOLD, HORSE }

const CANDIDATE_SLOTS := 5
const PHYSICAL_SLOTS := 7
const ITEMS_PER_PHYSICAL_SLOT := 8
const PHYSICAL_INVENTORY_BYTES := 56
const FIRST_INVENTORY_ADDRESS := 0x6100
const LAST_INVENTORY_ADDRESS := 0x6137
const HORSE_ITEM := 0x2C
const RELEASED_STATE := 0x90
const MAXIMUM24_BIT_VALUE := 0xFFFFFF

const CAPTURED_DIALOGUE := 0x068
const RELEASED_DIALOGUE := 0x069
const GOLD_DIALOGUE := 0x06A
const HORSE_DIALOGUE := 0x06B
const REFUSAL_DIALOGUE := 0x06C
const JOINED_DIALOGUE := 0x06D
const DECLINED_DIALOGUE := 0x06E
const NOT_ENOUGH_GOLD_DIALOGUE := 0x06F
const NO_HORSE_DIALOGUE := 0x070
const FREE_DIALOGUE := 0x2A0

## Selected ROM bank0E A443-A53A. These helpers interpret raw bytes only; the
## caller owns source button waits, the five-slot cursor, resource writes,
## E38B/9C00 recruitment and presentation.


static func has_surrender_phase(source75: int) -> bool:
	return (source75 & 0x80) != 0


static func receive_choice(source5b: int, carry_set: bool) -> bool:
	return source5b == 0 and not carry_set


# A451/A45D do not check living status, recruitEnabled, ownership or
# duplicate IDs. The caller must preserve the actual source ID packet.
static func eligible(raw_enemy_id: int, general_state: int) -> bool:
	return raw_enemy_id >= 8 and general_state != 0x98


static func next_candidate_index(original_ids, raw_general_states, start_index: int) -> int:
	if not _require_count(original_ids, CANDIDATE_SLOTS, "originalIds"):
		return -1
	if not _require_count(raw_general_states, 256, "rawGeneralStates"):
		return -1
	if start_index < 0 or start_index > CANDIDATE_SLOTS:
		push_error("ArgumentOutOfRangeException: startIndex")
		return -1
	for slot in range(start_index, CANDIDATE_SLOTS):
		var id: int = original_ids[slot]
		if not _require_byte(id, "originalIds"):
			return -1
		var general_state: int = raw_general_states[id]
		if not _require_byte(general_state, "rawGeneralStates"):
			return -1
		if eligible(id, general_state):
			return slot
	return -1


# C990 must have returned selection0 with carry clear before A479.
# This addition is explicit, so ClassifyDemand never reads randomness.
static func advance_accumulator(ac: int, ae: int) -> int:
	return (ac + ae) & 255


# RandomRules packs AC/AD/AE/AF low-to-high. A477 updates only
# AC after ReceiveChoice succeeds; it does not invoke FA9D or a new
# random generator. The caller owns every other original RNG tick.
static func advance_response(packed_state: int) -> Array:
	var value: int = packed_state & 0xFFFFFFFF
	var ac := advance_accumulator(value & 255, (value >> 16) & 255)
	var packed: int = (value & 0xFFFFFF00) | ac
	if packed >= 0x80000000:
		packed -= 0x100000000  # unchecked((int)(uint)) 的 int32 符号回绕
	return [classify_demand(ac), packed]


static func classify_demand(updated_ac: int) -> int:
	var value: int = updated_ac & 15
	if value < 3:
		return SurrenderDemand.REFUSES
	if value < 6:
		return SurrenderDemand.FREE
	if value < 12:
		return SurrenderDemand.GOLD
	return SurrenderDemand.HORSE


static func demand_dialogue(demand: int) -> int:
	if demand == SurrenderDemand.REFUSES:
		return REFUSAL_DIALOGUE
	if demand == SurrenderDemand.FREE:
		return FREE_DIALOGUE
	if demand == SurrenderDemand.GOLD:
		return GOLD_DIALOGUE
	if demand == SurrenderDemand.HORSE:
		return HORSE_DIALOGUE
	push_error("ArgumentOutOfRangeException: demand")
	return -1


# $6026 is the geographical encounter chapter, not player level $6073
# or story phase $6010. E369 reads the original raw stat bytes0/1;
# C15B multiplies as a three-byte unsigned integer. 255^3 fits24bits.
static func gold_demand(source6026: int, raw_strength: int, raw_intelligence: int) -> int:
	var statistic: int = maxi(raw_strength, raw_intelligence)
	return source6026 * source6026 * statistic


# The caller writes this result BEFORE E38B/9C00, without using party
# capacity as a precondition. A later full7+64 refusal does not refund.
# FA3E/FA10 restores the complete original balance when insufficient.
static func try_pay_gold(gold: int, demand: int) -> Array:
	if not _require24_bit(gold, "gold") or not _require24_bit(demand, "demand"):
		return [false, 0]
	var remaining_gold := gold
	if gold < demand:
		return [false, remaining_gold]
	remaining_gold = gold - demand
	return [true, remaining_gold]


# Physical layout is seven consecutive8-byte bags, including dead and
# vacant slots. Exact2C only, descending55..0. Shared6138 is excluded.
# The caller removes this item, then compacts all seven physical bags
# with D5F2 before invoking9C00. No capacity/ownership gate.
static func find_horse_offset(raw_inventory) -> int:
	if not _require_count(raw_inventory, PHYSICAL_INVENTORY_BYTES, "rawInventory"):
		return -1
	for offset in range(PHYSICAL_INVENTORY_BYTES - 1, -1, -1):
		if raw_inventory[offset] == HORSE_ITEM:
			return offset
	return -1


# D5F2: physical bag6 down to0; cursor0..6 advances once even after a
# left shift. Adjacent holes may therefore remain. This is not a
# stable filter. Raw equipment bit80 and bytes after6137 are retained.
static func compact_physical_inventory56(raw_inventory) -> void:
	if not _require_count(raw_inventory, PHYSICAL_INVENTORY_BYTES, "rawInventory"):
		return
	for physical in range(PHYSICAL_SLOTS - 1, -1, -1):
		var first: int = physical * ITEMS_PER_PHYSICAL_SLOT
		for item in range(ITEMS_PER_PHYSICAL_SLOT - 1):
			var offset: int = first + item
			if raw_inventory[offset] != 0:
				continue
			for next in range(item + 1, ITEMS_PER_PHYSICAL_SLOT):
				raw_inventory[first + next - 1] = raw_inventory[first + next]
			raw_inventory[first + ITEMS_PER_PHYSICAL_SLOT - 1] = 0


static func _require_byte(value: int, name: String) -> bool:
	if value < 0 or value > 255:
		push_error("ArgumentOutOfRangeException: " + name)
		return false
	return true


static func _require24_bit(value: int, name: String) -> bool:
	if value < 0 or value > MAXIMUM24_BIT_VALUE:
		push_error("ArgumentOutOfRangeException: " + name)
		return false
	return true


static func _require_count(values, minimum: int, name: String) -> bool:
	if values == null:
		push_error("ArgumentNullException: " + name)
		return false
	if values.size() < minimum:
		push_error("ArgumentException: Original raw table is too short. (" + name + ")")
		return false
	return true
