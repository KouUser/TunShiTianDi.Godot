extends RefCounted
class_name GameLuBuDeparture

const M_BATTLE := "res://game/battle/game_battle.gd"
const M_PROGRESSION := "res://game/state/game_progression.gd"

const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const DialogueWait := DialogueWaitRulesScript.DialogueWait
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags


static func try_start_original_lu_bu_departure(app, completed: Callable) -> bool:
	if not ("lu_bu_departure_generation" in app):
		return false
	var battle_id: int = app.battle_id if ("battle_id" in app) else -1
	if battle_id != 0x48 or not app.state.owns_character(0xBC):
		return false
	if app.battle == null or app.battle_controller == null \
		or not ResourceLoader.exists(M_BATTLE) or not load(M_BATTLE).has_method("show_reference_battle_text"):
		push_error("RT 跨批目标未落地: runtime/game_battle.gd :: ShowReferenceBattleText/BuildAllies 或 battle 上下文缺失。")
		return false
	cancel_lu_bu_departure(app)
	var generation: int = app.lu_bu_departure_generation
	app.lu_bu_departure_owner = app.state
	app.lu_bu_departure_battle = app.battle
	app.lu_bu_departure_controller = app.battle_controller
	app.lu_bu_departure_completed = completed
	app.state.set_flag(0x63C080, true)
	app.state.set_flag(CampaignFlags.general_available(0xC0), false)
	app.battle_controller.presentation.retained_portrait_id = 0xBC
	app.battle_controller.presentation.retained_portrait_side = 1
	var context := RomTextContext.new()
	context.actor_id = 0xBC
	context.target_id = 0xBC
	context.speaker_id = 0xBC
	var finish := func() -> void:
		if generation != app.lu_bu_departure_generation or not owns_original_lu_bu_departure(app):
			return
		# AF55 清 609C/60A8，9DFF 仅移 6090。物理背包/装备留在新空槽。
		app.state.set_flag(0x63BCC0, true)
		var member = app.state.member(0xBC)
		if member != null:
			app.state.detach_physical_slot(member.physical_slot, false)
		elif app.state.reserve != null:
			app.state.reserve.erase(0xBC)
		load(M_PROGRESSION).recalculate_strategy_capacity(app)
		var battle_module = load(M_BATTLE)
		app.battle.replace_allies_before_opening(battle_module.build_allies(app))
		app.battle.allied_strategy_capacity = app.state.strategy_capacity
		app.battle.allied_sp = app.state.sp
		app.battle.allied_strategist_id = app.state.strategist_id
		if app.state.strategist_id < 0:
			app.battle.allied_tactic_ids = []  # Array.Empty<int>()
		app.battle_controller.refresh_source_army()
		app.lu_bu_departure_final_wait = true
		app.mode = ScreenMode.BATTLE
	load(M_BATTLE).show_reference_battle_text(app, 0x2F8, context, 0xBC, 1,
		DialogueWait.AUTOMATIC, finish)
	return true


static func owns_original_lu_bu_departure(app) -> bool:
	var battle_id: int = app.battle_id if ("battle_id" in app) else -1
	return app.state == app.lu_bu_departure_owner and app.battle == app.lu_bu_departure_battle \
		and app.battle_controller == app.lu_bu_departure_controller and battle_id == 0x48


static func update_original_lu_bu_departure(app) -> bool:
	if not ("lu_bu_departure_generation" in app):
		return false
	if not app.lu_bu_departure_final_wait:
		return false
	if not owns_original_lu_bu_departure(app):
		cancel_lu_bu_departure(app)
		return false
	if (app.fresh_dialogue_buttons & DialogueWaitRulesScript.FIELD_MASK) != 0:
		var completed = app.lu_bu_departure_completed
		cancel_lu_bu_departure(app)
		if completed != null:
			completed.call()
	return true


static func cancel_lu_bu_departure(app) -> void:
	if not ("lu_bu_departure_generation" in app):
		return
	app.lu_bu_departure_generation += 1
	app.lu_bu_departure_final_wait = false
	app.lu_bu_departure_owner = null
	app.lu_bu_departure_battle = null
	app.lu_bu_departure_controller = null
	app.lu_bu_departure_completed = null
