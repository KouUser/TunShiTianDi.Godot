extends RefCounted
class_name GameBohaiBridgePass

const M_DIALOGUE := "res://game/ui/game_dialogue.gd"
const M_FIELD_REDRAW := "res://game/world/game_field_redraw.gd"

const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags
const BohaiBridgeRulesScript := preload("res://game/story/bohai_bridge_rules.gd")
const BohaiBridgeStep := BohaiBridgeRulesScript.BohaiBridgeStep

enum BohaiBridgePhase { NONE, BODY, MOVING, FINAL_KEY, CLOSING }


static func sample_original_bohai_bridge_buttons(app, source_buttons: int) -> void:
	if app.bohai_bridge_owner != null and (not is_original_bohai_bridge_owner(app, app.bohai_bridge_generation) \
			or (app.bohai_bridge_phase != BohaiBridgePhase.CLOSING and app.bohai_bridge_body != null \
				and app.dialogue != app.bohai_bridge_body)):
		cancel_bohai_bridge_pass(app)
	sample_original_bohai_bridge_source_buttons(app, source_buttons)


static func sample_original_bohai_bridge_source_buttons(app, held: int) -> void:
	held &= 255
	var fresh: int = (held ^ app.bohai_bridge_source_previous) & held
	app.bohai_bridge_source_previous = held
	app.bohai_bridge_source_held = held
	app.bohai_bridge_pending_fresh = ((app.bohai_bridge_pending_fresh | fresh) & held \
		& DialogueWaitRulesScript.FIELD_MASK) if app.bohai_bridge_phase == BohaiBridgePhase.FINAL_KEY else 0


static func is_original_bohai_bridge_owner(app, generation: int) -> bool:
	return generation == app.bohai_bridge_generation and app.bohai_bridge_owner != null \
		and app.state == app.bohai_bridge_owner \
		and app.state.place == BohaiBridgeRulesScript.PLACE \
		and app.campaign == app.bohai_bridge_campaign \
		and app.world_actors == app.bohai_bridge_actors \
		and app.world_actors.get_actor(app.state.place, BohaiBridgeRulesScript.ACTOR_SLOT) == app.bohai_bridge_actor


static func prepare_original_bohai_bridge_talk(app, dialogue_id: int) -> bool:
	if dialogue_id != 0x16F or app.state == null \
			or app.state.place != BohaiBridgeRulesScript.PLACE \
			or app.speaker_id != 0xE6 or app.battle != null:
		return false
	if app.bohai_bridge_owner != null:
		if is_original_bohai_bridge_owner(app, app.bohai_bridge_generation):
			push_error("InvalidOperationException: Bridge Talk already owns the current scene.")
			return false
		cancel_bohai_bridge_pass(app)
	var actor = app.world_actors.get_actor(app.state.place, BohaiBridgeRulesScript.ACTOR_SLOT)
	if actor == null or not actor.visible:
		push_error("InvalidOperationException: Original bridge girl deployment is missing.")
		return false
	app.bohai_bridge_generation += 1
	app.bohai_bridge_owner = app.state
	app.bohai_bridge_campaign = app.campaign
	app.bohai_bridge_actors = app.world_actors
	app.bohai_bridge_actor = actor
	app.bohai_bridge_phase = BohaiBridgePhase.BODY
	app.bohai_bridge_accumulator = 0.0
	app.bohai_bridge_pending_fresh = 0
	app.bohai_bridge_owned_actions = {}
	app.bohai_bridge_owned_continuation = app.story_actions_completed
	var caller = app.menu
	if caller != null and caller.fc_layout and caller.x == 177 and caller.y == 17 \
			and caller.width == 62 and caller.height == 94 and caller.entries.size() == 5:
		app.bohai_bridge_caller = caller
		app.bohai_bridge_caller_retained = caller.retain_during_dialogue
		caller.retain_during_dialogue = true
		app.bohai_bridge_caller_rows = []
		for index in range(caller.entries.size()):
			app.bohai_bridge_caller_rows.append(caller.entries[index].label)
	return true


static func retain_original_bohai_bridge_body(app) -> void:
	if not is_original_bohai_bridge_owner(app, app.bohai_bridge_generation) or app.dialogue == null:
		push_error("InvalidOperationException: Bridge Talk body was not produced.")
		return
	app.bohai_bridge_body = app.dialogue
	app.bohai_bridge_body.source_record_window = true
	app.bohai_bridge_body.source_held_confirmation = false


static func remember_original_bohai_bridge_actions(app, actions) -> void:
	if app.bohai_bridge_owned_actions == null:
		push_error("Bridge Talk actions recorded without PrepareOriginalBohaiBridgeTalk.")
		return
	for action in actions:
		app.bohai_bridge_owned_actions[action] = true


static func is_bohai_bridge_ui_visible(app) -> bool:
	return is_original_bohai_bridge_owner(app, app.bohai_bridge_generation) \
		and (app.mode == ScreenMode.DIALOGUE or app.mode == ScreenMode.WAITING)


static func apply_bohai_bridge_window_bounds(app) -> void:
	if not is_bohai_bridge_ui_visible(app):
		return
	app.world_view.actor_window_bounds = null if app.bohai_bridge_body == null else app.bohai_bridge_body.actor_window_bounds
	app.world_view.additional_actor_window_bounds = null if app.bohai_bridge_caller == null else app.bohai_bridge_caller.actor_window_bounds
	app.world_view.third_actor_window_bounds = null


static func draw_original_bohai_bridge_ui(app, target) -> void:
	if app.bohai_bridge_caller != null:
		var view = load("res://game/battle/battle_view.gd")
		if view.has_method("draw_surrender_menu"):
			view.callv("draw_surrender_menu", [target, app.art, app.bohai_bridge_caller_rows,
				app.bohai_bridge_caller.x, app.bohai_bridge_caller.y,
				app.bohai_bridge_caller.width,
				app.bohai_bridge_caller.selection if app.bohai_bridge_caller.show_cursor else -1])
		else:
			push_error("BattleView.DrawSurrenderMenu 成员缺口（属主：presentation 视图批，stubs_RTF2.md 登记）")
	target.draw_layer = "Dialogue"
	if app.bohai_bridge_body != null:
		app.bohai_bridge_body.draw(target, app.art, app.clock)


static func start_original_bohai_bridge_pass(app) -> void:
	if not is_original_bohai_bridge_owner(app, app.bohai_bridge_generation) \
			or app.bohai_bridge_phase != BohaiBridgePhase.BODY \
			or app.bohai_bridge_body == null \
			or app.state.world_trail == null or app.state.world_trail.size() != 3 \
			or app.bohai_bridge_actor.moving:
		push_error("InvalidOperationException: A83F requires the normally completed16F bridge Talk body.")
		return
	var delta: int = BohaiBridgeRulesScript.horizontal_delta(app.bohai_bridge_actor.x & 15,
		app.state.world_trail[0].x & 15, app.state.world_trail[2].x & 15)
	if delta == 0:
		app.state.set_flag(CampaignFlags.story_bit(8), true)
		start_original_bohai_bridge_final_key(app)
		return
	app.bohai_bridge_step = BohaiBridgeStep.new(app.bohai_bridge_actor, delta)
	app.bohai_bridge_accumulator = 0.0
	app.bohai_bridge_phase = BohaiBridgePhase.MOVING
	app.mode = ScreenMode.WAITING


static func start_original_bohai_bridge_final_key(app) -> void:
	app.bohai_bridge_phase = BohaiBridgePhase.FINAL_KEY
	app.bohai_bridge_accumulator = 0.0
	app.bohai_bridge_pending_fresh = 0
	var generation: int = app.bohai_bridge_generation
	app.bohai_bridge_key_completed = func() -> void:
		if is_original_bohai_bridge_owner(app, generation):
			close_original_bohai_bridge_talk(app, generation)
	# Unlike StartSourceFieldKeyWait, do not clear the source caller/body.
	app.field_key_wait_completed = app.bohai_bridge_key_completed
	app.mode = ScreenMode.WAITING


static func update_original_bohai_bridge_pass(app, delta_time: float) -> bool:
	if app.bohai_bridge_phase == BohaiBridgePhase.NONE:
		return false
	if not is_original_bohai_bridge_owner(app, app.bohai_bridge_generation):
		cancel_bohai_bridge_pass(app)
		return false
	if app.bohai_bridge_phase != BohaiBridgePhase.MOVING and app.bohai_bridge_phase != BohaiBridgePhase.FINAL_KEY:
		return false
	app.bohai_bridge_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
	while app.bohai_bridge_accumulator >= 1:
		app.bohai_bridge_accumulator -= 1.0
		if app.bohai_bridge_phase == BohaiBridgePhase.MOVING:
			app.bohai_bridge_step.tick()
			if not app.bohai_bridge_step.complete:
				continue
			app.state.set_flag(CampaignFlags.story_bit(8), true)
			start_original_bohai_bridge_final_key(app)
			return true
		if (app.bohai_bridge_pending_fresh & app.bohai_bridge_source_held \
				& DialogueWaitRulesScript.FIELD_MASK) != 0:
			app.bohai_bridge_pending_fresh = 0
			if app.field_key_wait_completed == app.bohai_bridge_key_completed:
				app.field_key_wait_completed = Callable()
			app.bohai_bridge_key_completed.call()
			return true
	return true


static func close_original_bohai_bridge_talk(app, generation: int) -> void:
	app.bohai_bridge_phase = BohaiBridgePhase.CLOSING
	# Capture the actual old panels before rows0.enter clears them and
	# captures a World destination. No frozen UI is used in normal play.
	app.bohai_bridge_redraw_completed = func() -> void:
		if not is_original_bohai_bridge_owner(app, generation):
			return
		clear_original_bohai_bridge_owner(app)
		load(M_DIALOGUE).pump_actions(app)
	if GameFieldRedraw.close_instant_dialogue(app, app.bohai_bridge_redraw_completed):
		return
	load(M_FIELD_REDRAW).redraw_source_field_prepared(app, app.bohai_bridge_redraw_completed, func(stages: Array) -> void:
		var enter: Callable = stages[0].enter
		stages[0].enter = func() -> void:
			if app.bohai_bridge_phase == BohaiBridgePhase.CLOSING \
					and is_original_bohai_bridge_owner(app, generation) \
					and app.visual_stages == stages \
					and app.visual_completed == app.bohai_bridge_redraw_completed \
					and enter.is_valid():
				enter.call())


static func clear_original_bohai_bridge_owner(app) -> void:
	if app.bohai_bridge_caller != null:
		app.bohai_bridge_caller.retain_during_dialogue = app.bohai_bridge_caller_retained
	app.bohai_bridge_phase = BohaiBridgePhase.NONE
	app.bohai_bridge_owner = null
	app.bohai_bridge_campaign = null
	app.bohai_bridge_actors = null
	app.bohai_bridge_actor = null
	app.bohai_bridge_step = null
	app.bohai_bridge_body = null
	app.bohai_bridge_caller = null
	app.bohai_bridge_caller_rows = null
	app.bohai_bridge_owned_actions = null
	app.bohai_bridge_owned_continuation = Callable()
	app.bohai_bridge_key_completed = Callable()
	app.bohai_bridge_redraw_completed = Callable()
	app.bohai_bridge_accumulator = 0.0
	app.bohai_bridge_pending_fresh = 0


static func cancel_bohai_bridge_pass(app) -> void:
	if app.bohai_bridge_phase == BohaiBridgePhase.NONE:
		return
	var current: bool = is_original_bohai_bridge_owner(app, app.bohai_bridge_generation)
	if current and app.bohai_bridge_step != null:
		app.bohai_bridge_step.cancel()
	var own_body: bool = app.bohai_bridge_body != null and app.dialogue == app.bohai_bridge_body
	var own_caller: bool = app.bohai_bridge_caller != null and app.menu == app.bohai_bridge_caller
	var own_key: bool = app.bohai_bridge_key_completed.is_valid() \
			and app.field_key_wait_completed == app.bohai_bridge_key_completed
	var own_redraw: bool = app.bohai_bridge_redraw_completed.is_valid() \
			and app.visual_completed == app.bohai_bridge_redraw_completed
	if own_body:
		app.dialogue = null
	if own_caller:
		app.menu = null
	if own_key:
		app.field_key_wait_completed = Callable()
	if own_redraw:
		app.visual_stages = null
		app.visual_completed = Callable()
		app.transition_music_held = false
	if app.bohai_bridge_owned_actions != null:
		var kept: Array = []
		for action in app.story_queue:
			if not app.bohai_bridge_owned_actions.has(action):
				kept.append(action)
		if kept.size() != app.story_queue.size():
			app.story_queue.clear()
			app.story_queue.append_array(kept)
	if app.bohai_bridge_owned_continuation.is_valid() \
			and app.story_actions_completed == app.bohai_bridge_owned_continuation:
		app.story_actions_completed = Callable()
	if ((own_body or own_caller or own_key) and (app.mode == ScreenMode.DIALOGUE or app.mode == ScreenMode.WAITING)) \
			or (own_redraw and app.mode == ScreenMode.TRANSITION):
		app.mode = ScreenMode.WORLD
	app.bohai_bridge_generation += 1
	clear_original_bohai_bridge_owner(app)
