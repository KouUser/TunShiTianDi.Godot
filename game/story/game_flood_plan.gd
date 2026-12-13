extends RefCounted
class_name GameFloodPlan

const M_DIALOGUE := "res://game/ui/game_dialogue.gd"
const M_FIELD_TALK := "res://game/ui/game_field_talk.gd"
const M_FIELD_REDRAW := "res://game/world/game_field_redraw.gd"
const M_SCRIPTED_NPC_MOTION := "res://game/world/game_scripted_npc_motion.gd"
const M_FIELD_QUAKE := "res://game/world/game_field_quake.gd"

const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const DialogueWait := DialogueWaitRulesScript.DialogueWait
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags
const YuanShangRulesScript := preload("res://game/story/yuan_shang_rules.gd")

enum FloodPhase { NONE, BODY, DEPARTING, HIDDEN_WAIT, QUAKE, AFTER_QUAKE, HELD_AB, HELD_DELAY, AFTER_MESSAGE, RETURNING, FINAL_KEY }


static func owns_original_flood(app) -> bool:
	return app.flood_owner != null and app.state == app.flood_owner \
		and app.campaign == app.flood_campaign and app.world_actors == app.flood_actors \
		and app.state.place == 0x5C \
		and app.world_actors.get_actor(0x5C, 2) == app.flood_actor


##    game_dialogue.gd PumpActions 已按此签名接线）。
static func start_original_flood_plan(app) -> void:
	cancel_flood_plan(app)
	var flood_actor = app.world_actors.get_actor(0x5C, 2)
	if app.state.place != 0x5C or flood_actor == null or not flood_actor.visible:
		push_error("InvalidOperationException: The flood plan requires the loaded scene5C actor5.")
		return
	app.flood_owner = app.state
	app.flood_campaign = app.campaign
	app.flood_actors = app.world_actors
	app.flood_actor = flood_actor
	app.flood_phase = FloodPhase.BODY
	show_original_flood_text(app, 0x238, func() -> void:
		app.flood_phase = FloodPhase.DEPARTING
		var motion = load(M_SCRIPTED_NPC_MOTION) if ResourceLoader.exists(M_SCRIPTED_NPC_MOTION) else null
		if motion == null or not motion.has_method("begin_source_npc_motion"):
			push_error("RT 跨批目标未落地: runtime/game_scripted_npc_motion.gd :: BeginSourceNpcMotion()")
			return
		motion.begin_source_npc_motion(app, app.flood_actor, 2, 0xF0, true, func() -> void:
			if not owns_original_flood(app):
				return
			app.world_actors.hide_actor(0x5C, 2)
			set_original_flood_wait(app, FloodPhase.HIDDEN_WAIT, 180)))


static func show_original_flood_text(app, id: int, completed: Callable) -> void:
	var generation: int = app.flood_generation
	app.flood_phase = FloodPhase.BODY
	var dialogue = load(M_DIALOGUE)
	dialogue.say_reference_field(app, id, dialogue.create_rom_dialogue_context(app, id), -1, func() -> void:
		if generation == app.flood_generation and owns_original_flood(app):
			completed.call(), DialogueWait.AUTOMATIC, true)


static func set_original_flood_wait(app, phase: int, frames: int) -> void:
	app.flood_phase = phase
	app.flood_frames = frames
	app.flood_accumulator = 0.0
	app.mode = ScreenMode.WAITING


static func update_original_flood_plan(app, delta_time: float) -> bool:
	if app.flood_phase == FloodPhase.NONE:
		return false
	if not owns_original_flood(app):
		cancel_flood_plan(app)
		return false
	if app.flood_phase == FloodPhase.DEPARTING or app.flood_phase == FloodPhase.RETURNING:
		return false
	if app.flood_phase == FloodPhase.FINAL_KEY:
		if (app.fresh_dialogue_buttons & DialogueWaitRulesScript.FIELD_MASK) != 0:
			var generation: int = app.flood_generation
			app.flood_transition_completed = func() -> void:
				if generation != app.flood_generation or not owns_original_flood(app):
					return
				release_original_flood_plan(app)
				load(M_DIALOGUE).pump_actions(app)
			load(M_FIELD_REDRAW).redraw_source_field(app, app.flood_transition_completed)
		return true
	if app.flood_phase == FloodPhase.HELD_AB:
		if (app.held_dialogue_buttons & 0xC0) != 0:
			app.audio_player.effect(DialogueWaitRulesScript.CONFIRMATION_EFFECT)
			if app.dialogue != null:
				app.dialogue.source_held_confirmation = false
			set_original_flood_wait(app, FloodPhase.HELD_DELAY, 10)
		elif app.dialogue != null:
			app.field_prompt_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
			var ticks: int = int(app.field_prompt_accumulator)
			app.field_prompt_accumulator -= float(ticks)
			app.field_prompt_ticks += ticks
			app.dialogue.source_held_confirmation = true
			app.dialogue.source_confirmation_ticks = app.field_prompt_ticks
		return true
	if app.flood_phase != FloodPhase.HIDDEN_WAIT and app.flood_phase != FloodPhase.AFTER_QUAKE \
			and app.flood_phase != FloodPhase.HELD_DELAY and app.flood_phase != FloodPhase.AFTER_MESSAGE:
		return false
	app.flood_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
	while app.flood_accumulator >= 1:
		app.flood_accumulator -= 1.0
		_tick_source_npc_idle_gait(app, null)
		app.flood_frames -= 1
		if app.flood_frames > 0:
			continue
		if app.flood_phase == FloodPhase.HIDDEN_WAIT:
			show_original_flood_text(app, 0x239, func() -> void: start_original_flood_quake(app))
		elif app.flood_phase == FloodPhase.AFTER_QUAKE:
			app.flood_phase = FloodPhase.HELD_AB
			app.field_prompt_ticks = 0
			app.field_prompt_accumulator = 0.0
		elif app.flood_phase == FloodPhase.HELD_DELAY:
			show_original_flood_text(app, 0x23A, func() -> void: set_original_flood_wait(app, FloodPhase.AFTER_MESSAGE, 60))
		else:
			begin_original_flood_return(app)
		return true
	return true


static func _tick_source_npc_idle_gait(app, moving_actor) -> void:
	var motion = load(M_SCRIPTED_NPC_MOTION) if ResourceLoader.exists(M_SCRIPTED_NPC_MOTION) else null
	if motion != null and motion.has_method("tick_source_npc_idle_gait"):
		motion.tick_source_npc_idle_gait(app, moving_actor)


static func start_original_flood_quake(app) -> void:
	app.flood_phase = FloodPhase.QUAKE
	var generation: int = app.flood_generation
	app.flood_transition_completed = func() -> void:
		if generation != app.flood_generation or not owns_original_flood(app):
			return
		set_original_flood_wait(app, FloodPhase.AFTER_QUAKE, 60)
	var quake = load(M_FIELD_QUAKE) if ResourceLoader.exists(M_FIELD_QUAKE) else null
	if quake == null or not quake.has_method("begin_original_field_earthquake"):
		push_error("RT 跨批目标未落地: runtime/game_field_quake.gd :: BeginOriginalFieldEarthquake()")
		return
	quake.begin_original_field_earthquake(app,
		func() -> bool: return generation == app.flood_generation and owns_original_flood(app),
		app.flood_transition_completed)


static func begin_original_flood_return(app) -> void:
	app.flood_phase = FloodPhase.RETURNING
	var generation: int = app.flood_generation
	app.flood_transition_completed = func() -> void:
		if generation != app.flood_generation or not owns_original_flood(app):
			return
		app.flood_actor.flags = 0xC8
		app.flood_actor.visible = true
		app.flood_actor.visibility_override = 1
		var player_direction: int = YuanShangRulesScript.to_nes_direction(app.state.direction)
		var target: int = 0x70 if player_direction == 2 else (0x90 if player_direction == 3 else 0x80)
		var motion = load(M_SCRIPTED_NPC_MOTION) if ResourceLoader.exists(M_SCRIPTED_NPC_MOTION) else null
		if motion == null or not motion.has_method("begin_source_npc_motion"):
			push_error("RT 跨批目标未落地: runtime/game_scripted_npc_motion.gd :: BeginSourceNpcMotion()")
			return
		motion.begin_source_npc_motion(app, app.flood_actor, 3, target, false, func() -> void:
			if generation != app.flood_generation or not owns_original_flood(app):
				return
			app.flood_actor.direction = WorldTransitionRules.from_nes_direction(player_direction ^ 1)
			show_original_flood_text(app, 0x23B, func() -> void: complete_original_flood_plan(app)))
	load(M_FIELD_REDRAW).redraw_source_field_prepared(app, app.flood_transition_completed, func(stages: Array) -> void:
		var enter: Callable = stages[0].enter
		stages[0].enter = func() -> void:
			if generation != app.flood_generation or not owns_original_flood(app):
				return
			load(M_FIELD_TALK).forget_field_talk_windows(app)
			if enter.is_valid():
				enter.call())


static func complete_original_flood_plan(app) -> void:
	var variant: int = (app.state.map_variants[3] + 1) & 255
	app.state.map_variants[3] = variant
	app.state.set_flag(CampaignFlags.map_variant(3), variant != 0)
	app.state.set_flag(CampaignFlags.place_changed(0x5C), true)
	app.state.set_flag(CampaignFlags.place_entered(0x5C), true)
	var bit: int = 4
	while bit <= 0x80:
		app.state.set_flag((0x675C << 8) | bit, false)
		bit <<= 1
	app.state.set_flag(0x67DC, false)
	if load(M_FIELD_TALK).is_original_field_talk_owner(app):
		release_original_flood_plan(app)
		load(M_DIALOGUE).pump_actions(app)
	else:
		app.flood_phase = FloodPhase.FINAL_KEY
		app.mode = ScreenMode.WAITING


static func is_flood_ui_visible(app) -> bool:
	return owns_original_flood(app) and (app.mode == ScreenMode.DIALOGUE \
		or app.mode == ScreenMode.WAITING and app.dialogue != null)


static func draw_original_flood_ui(app, target) -> void:
	if load(M_FIELD_TALK).is_original_field_talk_owner(app):
		load(M_FIELD_TALK).draw_original_field_talk_ui(app, target)
		return
	if app.menu != null and app.menu.retain_during_dialogue:
		app.menu.draw(target, app.art)
	if app.dialogue != null:
		target.draw_layer = "Dialogue"
		app.dialogue.draw(target, app.art, app.clock)


static func apply_flood_window_bounds(app) -> void:
	var keeps_windows: bool = false
	var motion = load(M_SCRIPTED_NPC_MOTION) if ResourceLoader.exists(M_SCRIPTED_NPC_MOTION) else null
	if motion != null and motion.has_method("source_npc_motion_keeps_windows"):
		keeps_windows = bool(motion.source_npc_motion_keeps_windows(app))
	if not is_flood_ui_visible(app) and not keeps_windows:
		return
	app.world_view.actor_window_bounds = null if app.dialogue == null else app.dialogue.actor_window_bounds
	app.world_view.additional_actor_window_bounds = null if app.field_talk_caller == null else app.field_talk_caller.actor_window_bounds
	app.world_view.third_actor_window_bounds = (app.menu.actor_window_bounds if app.menu.fc_layout else null) \
		if (app.menu != null and app.menu != app.field_talk_caller) else null


static func release_original_flood_plan(app) -> void:
	app.flood_phase = FloodPhase.NONE
	app.flood_owner = null
	app.flood_campaign = null
	app.flood_actors = null
	app.flood_actor = null
	app.flood_transition_completed = Callable()
	app.flood_accumulator = 0.0
	app.flood_frames = 0


static func cancel_flood_plan(app) -> void:
	var source_motion = app.source_npc_motion_actor if ("source_npc_motion_actor" in app) else null
	var own_motion: bool = app.flood_actor != null and source_motion == app.flood_actor
	var own_transition: bool = app.flood_transition_completed.is_valid() \
			and app.visual_completed == app.flood_transition_completed
	if own_motion:
		var motion = load(M_SCRIPTED_NPC_MOTION) if ResourceLoader.exists(M_SCRIPTED_NPC_MOTION) else null
		if motion != null and motion.has_method("cancel_source_npc_motion"):
			motion.cancel_source_npc_motion(app)
	if own_transition:
		app.visual_stages = null
		app.visual_completed = Callable()
		app.transition_music_held = false
		if app.mode == ScreenMode.TRANSITION:
			app.mode = ScreenMode.WORLD
	app.flood_generation += 1
	release_original_flood_plan(app)
