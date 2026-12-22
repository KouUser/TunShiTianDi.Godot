extends RefCounted
class_name GameSpecialRecovery

## The battle caller owns its messages, transition and battle cleanup.
static func apply_sima_scripted_recovery(app) -> void:
	var state = app.state
	state.clear_map_formation()
	if not state.flag(CampaignContracts.CampaignFlags.story_bit(0x19)):
		for id in OfficerStatus.POLICY.sima_recruits:
			state.set_officer_status(id, OfficerStatus.RECRUITABLE)
		state.set_officer_status(OfficerStatus.Id.CAO_PI, OfficerStatus.ABSENT)
	state.returns.clear()
	var return_home := GameState.WorldReturn.new()
	return_home.place = 0
	return_home.x = 317
	return_home.y = 265
	return_home.direction = 2
	state.returns.append(return_home)
	var return_court := GameState.WorldReturn.new()
	return_court.place = 0x57
	return_court.x = 330
	return_court.y = 507
	return_court.direction = 2
	state.returns.append(return_court)
	state.set_flag(CampaignContracts.CampaignFlags.place_changed(0x27), true)
	state.set_flag(CampaignContracts.CampaignFlags.place_entered(0x27), true)
	var bit: int = 4
	while bit <= 0x80:
		state.set_flag(0x672700 | bit, false)
		bit <<= 1
	bit = 1
	while bit <= 0x80:
		state.set_flag(0x67A700 | bit, false)
		bit <<= 1
	for action in CampaignRuntime.notify_court_actions(0x57):
		state.set_flag(action.id, action.value != 0)
	state.set_flag(0x670A04, false)
	state.set_flag(CampaignContracts.CampaignFlags.story_bit(6), true)
	state.prepare_story_recovery()
	state.restore_living_party_soldiers()
	app.recalculate_strategy_capacity()
	state.place = 1
	state.x = 52
	state.y = 21
	state.direction = 2
	app.reset_world_visuals(true)
