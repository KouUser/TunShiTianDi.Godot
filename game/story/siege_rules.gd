extends RefCounted
class_name SiegeRules

const CampaignContractsScript := preload("res://game/story/campaign_contracts.gd")
const ViewportRulesScript := preload("res://game/world/viewport_rules.gd")

enum BattleTriggerKind { COORDINATE_APPROACH = 0, SCRIPT_AT_ZERO_COORDINATE = 1 }


static func ownership_flag(battle_id: int) -> int:
	return 0x6500 + battle_id


static func is_owned(context, battle_id: int) -> bool:
	return context.flag(ownership_flag(battle_id))


static func can_trigger_battle(context, battle_id: int) -> bool:
	return battle_id >= 0 and battle_id < 0x50 and not is_owned(context, battle_id)


static func find_triggered_battle(state, database, destination_x: int, destination_y: int) -> int:
	if state == null or database == null:
		push_error("ArgumentNullException: state/database")
		return -1
	# The actual ROM compares every entry, including its zero-coordinate
	# script records. Usually (0,0) is unreachable; retaining the scan is
	# more faithful than inventing exclusions based on hasPosition.
	for id in range(0x4F, -1, -1):
		if not can_trigger_battle(state, id):
			continue
		var battle = find_record(database, id)
		if battle != null and battle.x == destination_x and battle.y == destination_y:
			return id
	return -1


static func find_triggered_battle_dir(state, database, direction: int) -> int:
	match direction & 3:
		0:
			return find_triggered_battle(state, database, state.x, ViewportRulesScript.offset_tile_y(state.y, -1))
		1:
			return find_triggered_battle(state, database, state.x + 1, state.y)
		2:
			return find_triggered_battle(state, database, state.x, ViewportRulesScript.offset_tile_y(state.y, 1))
		_:
			return find_triggered_battle(state, database, state.x - 1, state.y)


static func classify(battle) -> int:
	return BattleTriggerKind.SCRIPT_AT_ZERO_COORDINATE if battle.x == 0 and battle.y == 0 else BattleTriggerKind.COORDINATE_APPROACH


static func victory_ownership_actions(battle_id: int, context) -> Array:
	var result: Array = []
	if battle_id < 0 or battle_id >= 0x50:
		return result
	result.append(CampaignContractsScript.CampaignAction.new(CampaignContractsScript.CampaignActionKind.SET_FLAG, ownership_flag(battle_id), 1))
	# bank0D $A37F writes BOTH city flags after the final brothers battle.
	if battle_id == 3 or battle_id == 5:
		result.append(CampaignContractsScript.CampaignAction.new(CampaignContractsScript.CampaignActionKind.SET_FLAG, ownership_flag(3), 1))
		result.append(CampaignContractsScript.CampaignAction.new(CampaignContractsScript.CampaignActionKind.SET_FLAG, ownership_flag(5), 1))
	if battle_id <= 2:
		var all: bool = true
		for id in 3:
			if id != battle_id and not is_owned(context, id):
				all = false
		if all:
			result.append(CampaignContractsScript.CampaignAction.new(CampaignContractsScript.CampaignActionKind.SET_FLAG, ownership_flag(5), 0))
	# bank0E $A398 reopens Chenliu's second army before forcing the fight.
	if battle_id == 0x46:
		result.append(CampaignContractsScript.CampaignAction.new(CampaignContractsScript.CampaignActionKind.SET_FLAG, ownership_flag(0x47), 0))
		result.append(CampaignContractsScript.CampaignAction.new(CampaignContractsScript.CampaignActionKind.START_BATTLE, 0x47))
	if battle_id == 0x4D:
		result.append(CampaignContractsScript.CampaignAction.new(CampaignContractsScript.CampaignActionKind.START_BATTLE, 0x36))
	return result


static func find_record(database, id: int):
	if id < database.data.battles.size() and database.data.battles[id].id == id:
		return database.data.battles[id]
	for battle in database.data.battles:
		if battle.id == id:
			return battle
	return null
