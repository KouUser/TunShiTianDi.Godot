extends RefCounted
class_name GameGuanZhangDeparture

const M_DIALOGUE := "res://game/ui/game_dialogue.gd"
const M_FIELD_TALK := "res://game/ui/game_field_talk.gd"
const M_FIELD_REDRAW := "res://game/world/game_field_redraw.gd"
const M_TRANSITIONS := "res://game/rendering/game_transitions.gd"
const M_SCRIPTED_NPC_MOTION := "res://game/world/game_scripted_npc_motion.gd"
const M_PROGRESSION := "res://game/state/game_progression.gd"

const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const DialogueWait := DialogueWaitRulesScript.DialogueWait
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags

# （ROM 用调用方计数；非 AF0E 专属 NMI 断言）。
const GUAN_ZHANG_SOURCE_LOAD_PROJECTION_FRAMES: int = 19

enum GuanZhangPhase { NONE, BODY, RELOAD, MOVING, FINAL_KEY, CLOSING }


static func owns_original_guan_zhang_departure(app) -> bool:
	return app.guan_zhang_owner != null and app.state == app.guan_zhang_owner and app.state.place == 0x24 \
		and app.campaign == app.guan_zhang_campaign and app.world_actors == app.guan_zhang_actors \
		and app.world_actors.get_actor(0x24, 0) == app.guan_zhang_anchor


static func sample_original_guan_zhang_buttons(app) -> void:
	if not ("guan_zhang_phase" in app):
		return
	var motion_actor = app.source_npc_motion_actor
	var motion_completed = app.source_npc_motion_completed
	if app.guan_zhang_owner != null and (
		not owns_original_guan_zhang_departure(app)
		or (app.guan_zhang_phase == GuanZhangPhase.BODY or app.guan_zhang_phase == GuanZhangPhase.FINAL_KEY) \
			and app.guan_zhang_body != null and app.dialogue != app.guan_zhang_body
		or app.guan_zhang_phase == GuanZhangPhase.BODY and app.mode != ScreenMode.DIALOGUE
		or app.guan_zhang_phase == GuanZhangPhase.FINAL_KEY and app.mode != ScreenMode.WAITING
		or app.guan_zhang_phase == GuanZhangPhase.MOVING and (app.mode != ScreenMode.WAITING \
			or not app.guan_zhang_reporters.has(motion_actor) or motion_completed != app.guan_zhang_motion_completed)
		or (app.guan_zhang_phase == GuanZhangPhase.RELOAD or app.guan_zhang_phase == GuanZhangPhase.CLOSING) \
			and app.mode == ScreenMode.TRANSITION and app.visual_completed != app.guan_zhang_transition_completed):
		cancel_guan_zhang_departure(app)
		return
	app.guan_zhang_pending = (app.guan_zhang_pending | app.fresh_dialogue_buttons) \
		& app.held_dialogue_buttons & DialogueWaitRulesScript.FIELD_MASK \
		if app.guan_zhang_phase == GuanZhangPhase.FINAL_KEY else 0


##    load(M_GUAN_ZHANG).StartOriginalGuanZhangDeparture(app)）。
static func start_original_guan_zhang_departure(app) -> void:
	if not ("guan_zhang_phase" in app):
		push_error("RTG2 装配字段未接入（guanZhang*）: StartOriginalGuanZhangDeparture()")
		return
	cancel_guan_zhang_departure(app)
	if app.state == null or app.state.place != 0x24 or app.battle != null:
		push_error("InvalidOperationException: AF62 requires the loaded Guan/Zhang court scene24.")
		return
	app.guan_zhang_generation += 1
	app.guan_zhang_owner = app.state
	app.guan_zhang_campaign = app.campaign
	app.guan_zhang_actors = app.world_actors
	app.guan_zhang_anchor = app.world_actors.get_actor(0x24, 0)
	if app.guan_zhang_anchor == null:
		push_error("InvalidOperationException: AF0E court deployment is missing.")
		return
	app.guan_zhang_caller = app.field_talk_caller
	app.guan_zhang_caller_retained = false if app.field_talk_caller == null else app.field_talk_caller_retained
	app.guan_zhang_question = app.menu if (app.menu != null and app.menu != app.guan_zhang_caller) else null
	app.guan_zhang_question_retained = app.guan_zhang_question != null and app.guan_zhang_question.retain_during_dialogue
	load(M_FIELD_TALK).release_field_talk(app)
	if app.guan_zhang_caller != null:
		app.guan_zhang_caller.retain_during_dialogue = true
	if app.guan_zhang_question != null:
		app.guan_zhang_question.retain_during_dialogue = true
	show_original_guan_zhang_text(app, 0x225, DialogueWait.FRESH_AB,
		func() -> void: begin_original_guan_zhang_reload(app))


static func show_original_guan_zhang_text(app, id: int, wait: int, completed: Callable, append: bool = false) -> void:
	var generation: int = app.guan_zhang_generation
	app.guan_zhang_phase = GuanZhangPhase.BODY
	var dialogue_mod = load(M_DIALOGUE)
	var source = app.database.dialogue(id)
	var visible: String = dialogue_mod.format_rom_text(app, source, dialogue_mod.create_rom_dialogue_context(app, id))
	var layout = app.database.reference_field_layout(id, visible)
	var text: String = layout.text if layout != null else visible
	var prefix: String = ""
	if append and app.guan_zhang_body != null:
		var rows = app.guan_zhang_body.current.split("\n")
		var first: int = maxi(0, rows.size() - 3)
		prefix = "\n".join(rows.slice(first)) + "\n"
		text = prefix + text
	var finish := func() -> void:
		if generation == app.guan_zhang_generation and owns_original_guan_zhang_departure(app):
			completed.call()
	dialogue_mod.say(app, text, -1, finish, false, wait == DialogueWait.AUTOMATIC, wait)
	dialogue_mod.configure_reference_field_dialogue(app, layout)
	app.guan_zhang_body = app.dialogue
	app.guan_zhang_body.source_record_window = true
	if prefix.length() != 0:
		app.guan_zhang_body.reveal_source_prefix(prefix.length())


static func begin_original_guan_zhang_reload(app) -> void:
	var generation: int = app.guan_zhang_generation
	app.guan_zhang_phase = GuanZhangPhase.RELOAD
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	var transitions = load(M_TRANSITIONS)
	var stages: Array = []
	load(M_FIELD_REDRAW).add_source_field_redraw_stages(app, stages)
	guard_original_guan_zhang_row(app, stages, 0, generation)
	transitions.add_screen_fade(app, stages, true, true, 5)
	var blackout = transitions.VisualStage.new()
	blackout.frames = 255
	blackout.black = true
	stages.append(blackout)
	var load_stage = transitions.VisualStage.new()
	load_stage.frames = GUAN_ZHANG_SOURCE_LOAD_PROJECTION_FRAMES
	load_stage.black = true
	load_stage.enter = func() -> void:
		if not owns_original_guan_zhang_transition(app, generation, stages):
			return
		apply_original_guan_zhang_state(app)
		transitions.capture_transition_destination(app, ScreenMode.WORLD)
	stages.append(load_stage)
	transitions.add_screen_fade(app, stages, false, true, 5)
	app.guan_zhang_transition_completed = func() -> void:
		if generation != app.guan_zhang_generation or not owns_original_guan_zhang_departure(app):
			return
		start_original_guan_zhang_reporter(app, 1, 0x70, 0x5E, 3, 0x226, DialogueWait.FRESH_AB,
			func() -> void: begin_original_guan_zhang_second_reporter(app))
	transitions.begin_visual_transition(app, stages, app.guan_zhang_transition_completed)


static func owns_original_guan_zhang_transition(app, generation: int, stages) -> bool:
	return generation == app.guan_zhang_generation and owns_original_guan_zhang_departure(app) \
		and app.visual_stages == stages and app.visual_completed == app.guan_zhang_transition_completed


static func guard_original_guan_zhang_row(app, stages, index: int, generation: int) -> void:
	var enter: Callable = stages[index].enter
	stages[index].enter = func() -> void:
		if not owns_original_guan_zhang_transition(app, generation, stages):
			return
		clear_original_guan_zhang_windows(app)
		if enter.is_valid():
			enter.call()


##    GameState 真身方法 DetachPhysicalSlot/OccupySlot 面，不直改数组）。
static func apply_original_guan_zhang_state(app) -> void:
	app.state.x = 488
	app.state.y = 295
	app.state.direction = 0
	for slot in range(2):
		if app.state.detach_physical_slot(slot, true):
			continue
		var storage = null
		for value in app.state.vacant_slots:
			if value.physical_slot == slot:
				storage = value
				break
		if storage == null:
			continue
		storage.unequip_all()
	app.state.set_flag(CampaignFlags.story_bit(0x12), true)
	write_original_guan_zhang_city(app, 0x65)
	# 序列化归属 API 记非零：DEC00->FF、DEC01->00 保留该剧情门源值。
	for battle_id in [0x28, 0x29]:
		app.state.set_flag(SiegeRules.ownership_flag(battle_id),
			not SiegeRules.is_owned(app.state, battle_id))
	# 满编时孔明可能在编成所。利用关张刚腾出的空位归队，不调走其他武将。
	if app.state.is_in_reserve(0xD5):
		var maximum := maxi(1, NostalgicOfficer.army_cap(app.database.character(0xD5), app.state.level))
		app.state.withdraw_member(app.state.reserve.find(0xD5), maximum, app.database)
	var kong_ming = app.state.member(0xD5)
	if kong_ming != null and not app.state.is_alive(kong_ming):
		kong_ming.soldiers = kong_ming.maximum_soldiers
		kong_ming.zero_soldier_alive = kong_ming.soldiers == 0
		if app.state.strategist_id == 0xD5:
			app.state.strategist_id = -1
	app.state.restore_living_party_soldiers()
	load(M_PROGRESSION).recalculate_strategy_capacity(app)
	app.moving = false
	app.movement = 0
	app.walk_frame_accumulator = 0
	app.visual_x = app.state.x * 16
	app.visual_y = ViewportRules.tile_y_to_pixel_y(app.state.y)
	# 正当 AF0E 重装载保留本 owner；ResetWorldVisuals 会取消外部脚本，故刻意不用。
	app.party_trail.reset(app.state, true)
	app.world_actors.enter_scene(app.state, app.campaign)
	app.guan_zhang_anchor = app.world_actors.get_actor(0x24, 0)
	app.guan_zhang_reporters.clear()
	app.guan_zhang_reporter_before.clear()
	for slot in range(1, 4):
		var actor = app.world_actors.get_actor(0x24, slot)
		if actor == null:
			push_error("InvalidOperationException: AF0E reporter deployment is missing.")
			return
		app.guan_zhang_reporters.append(actor)
		app.guan_zhang_reporter_before.append(actor.script_snapshot())


static func begin_original_guan_zhang_second_reporter(app) -> void:
	redraw_original_guan_zhang_body(app, func() -> void:
		start_original_guan_zhang_reporter(app, 2, 0x90, 0x5E, 2, 0x227, DialogueWait.HELD_AB_WITH_DELAY,
			func() -> void: show_original_guan_zhang_text(app, 0x228, DialogueWait.FRESH_AB,
				func() -> void: begin_original_guan_zhang_third_reporter(app), true)))


static func begin_original_guan_zhang_third_reporter(app) -> void:
	redraw_original_guan_zhang_body(app, func() -> void:
		start_original_guan_zhang_reporter(app, 3, 0x70, 0x6E, 3, 0x229, DialogueWait.HELD_AB_WITH_DELAY,
			func() -> void: show_original_guan_zhang_text(app, 0x34A, DialogueWait.AUTOMATIC,
				func() -> void: complete_original_guan_zhang_reports(app), true)))


static func redraw_original_guan_zhang_body(app, completed: Callable) -> void:
	var generation: int = app.guan_zhang_generation
	app.guan_zhang_phase = GuanZhangPhase.RELOAD
	app.guan_zhang_transition_completed = func() -> void:
		if generation == app.guan_zhang_generation and owns_original_guan_zhang_departure(app):
			completed.call()
	load(M_FIELD_REDRAW).redraw_source_field_prepared(app, app.guan_zhang_transition_completed,
		func(stages) -> void: guard_original_guan_zhang_row(app, stages, 0, generation))


##    源 sprite Y+1，移动独占双字节）。
static func start_original_guan_zhang_reporter(app, slot: int, screen_x: int, target: int,
	final_nes_direction: int, text: int, wait: int, completed: Callable) -> void:
	var generation: int = app.guan_zhang_generation
	var actor = app.world_actors.get_actor(0x24, slot)
	if actor == null:
		push_error("InvalidOperationException: The AF0E reporting actor was replaced.")
		return
	actor.flags = 0x88
	actor.visible = true
	actor.visibility_override = 1
	actor.screen_position_override = true
	actor.screen_x = screen_x
	actor.screen_y = 0xFF
	actor.screen_tracks_camera = false
	actor.screen_camera_x = app.visual_x
	actor.screen_camera_y = app.visual_y
	actor.scripted = false
	actor.scripted_pixel_offset_x = 0
	app.guan_zhang_phase = GuanZhangPhase.MOVING
	app.guan_zhang_motion_completed = func() -> void:
		if generation != app.guan_zhang_generation or not owns_original_guan_zhang_departure(app):
			return
		actor.direction = WorldTransitionRules.from_nes_direction(final_nes_direction)
		if final_nes_direction == 2:
			actor.flags |= 0x40  # B04D-B052.
		show_original_guan_zhang_text(app, text, wait, completed)
	load(M_SCRIPTED_NPC_MOTION).begin_source_npc_motion(app, actor, 0, target, false, app.guan_zhang_motion_completed)


static func complete_original_guan_zhang_reports(app) -> void:
	write_original_guan_zhang_city(app, 0x5D)
	app.guan_zhang_phase = GuanZhangPhase.FINAL_KEY
	app.guan_zhang_pending = 0
	app.mode = ScreenMode.WAITING
	var generation: int = app.guan_zhang_generation
	app.guan_zhang_key_completed = func() -> void:
		if generation != app.guan_zhang_generation or not owns_original_guan_zhang_departure(app):
			return
		app.guan_zhang_phase = GuanZhangPhase.CLOSING
		var transitions = load(M_TRANSITIONS)
		var stages: Array = []
		var head = transitions.VisualStage.new()
		head.frames = 1
		stages.append(head)
		load(M_FIELD_REDRAW).add_source_field_redraw_stages(app, stages)
		var tail = transitions.VisualStage.new()
		tail.frames = 1
		tail.after = true
		stages.append(tail)
		guard_original_guan_zhang_row(app, stages, 1, generation)
		app.guan_zhang_transition_completed = func() -> void:
			if generation != app.guan_zhang_generation or not owns_original_guan_zhang_departure(app):
				return
			release_original_guan_zhang_departure(app)
			load(M_DIALOGUE).pump_actions(app)
		app.transition_music_held = true
		app.transition_music = app.audio_player.current_music
		transitions.begin_visual_transition(app, stages, app.guan_zhang_transition_completed)
	app.field_key_wait_completed = app.guan_zhang_key_completed


static func write_original_guan_zhang_city_for(owner, place: int) -> void:
	owner.set_flag(CampaignFlags.place_changed(place), true)
	owner.set_flag(CampaignFlags.place_entered(place), true)
	var bit: int = 4
	while bit <= 0x80:
		owner.set_flag(((0x6700 + place) << 8) | bit, false)
		bit = bit << 1
	owner.set_flag(0x6780 + place, false)


static func write_original_guan_zhang_city(app, place: int) -> void:
	write_original_guan_zhang_city_for(app.state, place)


static func update_original_guan_zhang_departure(app, delta_time: float) -> bool:
	if not ("guan_zhang_phase" in app):
		return false
	if app.guan_zhang_phase == GuanZhangPhase.NONE:
		return false
	if not owns_original_guan_zhang_departure(app):
		cancel_guan_zhang_departure(app)
		return false
	if app.guan_zhang_phase != GuanZhangPhase.FINAL_KEY:
		return false
	if app.field_key_wait_completed != app.guan_zhang_key_completed:
		cancel_guan_zhang_departure(app)
		return false
	if (app.guan_zhang_pending & app.held_dialogue_buttons & DialogueWaitRulesScript.FIELD_MASK) != 0:
		app.guan_zhang_pending = 0
		app.field_key_wait_completed = Callable()
		app.guan_zhang_key_completed.call()
	return true


static func is_guan_zhang_ui_visible(app) -> bool:
	if not ("guan_zhang_phase" in app):
		return false
	return owns_original_guan_zhang_departure(app) and app.dialogue != null \
		and (app.mode == ScreenMode.DIALOGUE or app.mode == ScreenMode.WAITING)


static func draw_original_guan_zhang_ui(app, target) -> void:
	if not ("guan_zhang_phase" in app):
		return
	if app.guan_zhang_caller != null:
		app.guan_zhang_caller.draw(target, app.art)
	if app.dialogue != null:
		target.draw_layer = "Dialogue"
		app.dialogue.draw(target, app.art, app.clock)
	if app.guan_zhang_question != null and app.guan_zhang_question.retain_during_dialogue:
		target.draw_layer = "Menu"
		app.guan_zhang_question.draw(target, app.art)


##    GameApplication 转发调用）。
static func apply_guan_zhang_window_bounds(app) -> void:
	if not is_guan_zhang_ui_visible(app):
		return
	app.world_view.actor_window_bounds = app.dialogue.actor_window_bounds
	app.world_view.additional_actor_window_bounds = \
		null if app.guan_zhang_caller == null else app.guan_zhang_caller.actor_window_bounds
	app.world_view.third_actor_window_bounds = \
		null if app.guan_zhang_question == null else app.guan_zhang_question.actor_window_bounds


static func clear_original_guan_zhang_windows(app) -> void:
	if app.guan_zhang_caller != null:
		app.guan_zhang_caller.retain_during_dialogue = app.guan_zhang_caller_retained
	if app.guan_zhang_question != null:
		app.guan_zhang_question.retain_during_dialogue = app.guan_zhang_question_retained
	app.guan_zhang_caller = null
	app.guan_zhang_question = null
	app.guan_zhang_body = null


static func release_original_guan_zhang_departure(app) -> void:
	clear_original_guan_zhang_windows(app)
	app.guan_zhang_phase = GuanZhangPhase.NONE
	app.guan_zhang_owner = null
	app.guan_zhang_campaign = null
	app.guan_zhang_actors = null
	app.guan_zhang_anchor = null
	app.guan_zhang_transition_completed = null
	app.guan_zhang_key_completed = null
	app.guan_zhang_motion_completed = null
	app.guan_zhang_pending = 0
	app.guan_zhang_reporters.clear()
	app.guan_zhang_reporter_before.clear()


static func cancel_guan_zhang_departure(app) -> void:
	if not ("guan_zhang_phase" in app):
		return
	if app.guan_zhang_phase == GuanZhangPhase.NONE:
		return
	var current: bool = owns_original_guan_zhang_departure(app)
	var own_body: bool = app.guan_zhang_body != null and app.dialogue == app.guan_zhang_body
	var own_menu: bool = app.guan_zhang_caller != null and app.menu == app.guan_zhang_caller \
		or app.guan_zhang_question != null and app.menu == app.guan_zhang_question
	var own_key: bool = app.guan_zhang_key_completed != null \
		and app.field_key_wait_completed == app.guan_zhang_key_completed
	var own_transition: bool = app.guan_zhang_transition_completed != null \
		and app.visual_completed == app.guan_zhang_transition_completed
	var motion_actor = app.source_npc_motion_actor
	var motion_completed = app.source_npc_motion_completed
	var own_motion: bool = app.guan_zhang_motion_completed != null \
		and motion_completed == app.guan_zhang_motion_completed \
		and motion_actor != null and app.guan_zhang_reporters.has(motion_actor)
	if own_motion:
		load(M_SCRIPTED_NPC_MOTION).cancel_source_npc_motion(app)
	if current:
		for index in range(app.guan_zhang_reporters.size()):
			var actor = app.guan_zhang_reporters[index]
			var before = app.guan_zhang_reporter_before[index]
			if app.world_actors.get_actor(actor.place, actor.slot) != actor:
				continue
			actor.x = before.x
			actor.y = before.y
			actor.previous_x = before.previous_x
			actor.previous_y = before.previous_y
			actor.flags = before.flags
			actor.direction = before.direction
			actor.animation_counter = before.animation_counter
			actor.visible = before.visible
			actor.visibility_override = before.visibility_override
			actor.screen_position_override = before.screen_position_override
			actor.screen_x = before.screen_x
			actor.screen_y = before.screen_y
			actor.screen_tracks_camera = before.screen_tracks_camera
			actor.screen_camera_x = before.screen_camera_x
			actor.screen_camera_y = before.screen_camera_y
			actor.scripted = before.scripted
			actor.scripted_pixel_offset_x = before.scripted_pixel_offset_x
	if own_body:
		app.dialogue = null
	if own_menu:
		app.menu = null
	if own_key:
		app.field_key_wait_completed = Callable()
	if own_transition:
		app.visual_stages = null
		app.visual_completed = null
		app.transition_music_held = false
	if (own_body or own_menu or own_key) and (app.mode == ScreenMode.DIALOGUE or app.mode == ScreenMode.WAITING) \
		or own_transition and app.mode == ScreenMode.TRANSITION:
		app.mode = ScreenMode.WORLD
	app.guan_zhang_generation += 1
	release_original_guan_zhang_departure(app)
