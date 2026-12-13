extends RefCounted
class_name GameKongMing

const M_DIALOGUE: String = "res://game/ui/game_dialogue.gd"
const M_FIELD_TALK: String = "res://game/ui/game_field_talk.gd"
const M_TRANSITIONS: String = "res://game/rendering/game_transitions.gd"
const M_FIELD_REDRAW: String = "res://game/world/game_field_redraw.gd"
const M_MENUS: String = "res://game/ui/game_menus.gd"
const M_BATTLE_VIEW: String = "res://game/battle/battle_view.gd"

enum KongMingPhase { NONE, ENTRY_SAMPLE, WAITING, THANKS, RETURN_KEY, REDRAW }

static func try_start_original_kong_ming_entry(app, source) -> bool:
	if not ("kong_ming_phase" in app):
		return false
	if source == null or source.id != 0x1B9 or source.callbacks == null \
			or source.callbacks.size() != 1 or source.callbacks[0].address != 0xAA39:
		return false
	load(M_FIELD_TALK).release_field_talk(app)
	# OriginalB9 consists solely on the AA39 callback. It must not
	# create an empty field window or an extra confirmation wait.
	capture_original_kong_ming_caller(app)
	prepend_original_kong_ming_actions(app, app.campaign.resolve_callback(0xAA39, app.state))
	load(M_DIALOGUE).pump_actions(app)
	return true

static func retire_stale_original_kong_ming(app) -> void:
	if app.kong_ming_owner != null and not is_original_kong_ming_owner(app, app.kong_ming_generation):
		cancel_original_kong_ming(app)

static func is_original_kong_ming_ui_owner(app) -> bool:  # game_dialogue L566 站点
	if not ("kong_ming_phase" in app):
		return false
	return app.kong_ming_ui_active and is_original_kong_ming_owner(app, app.kong_ming_generation)

static func is_kong_ming_ui_visible(app) -> bool:
	if not ("kong_ming_phase" in app):
		return false
	return is_original_kong_ming_ui_owner(app) \
		and (app.mode == ScreenMode.DIALOGUE or app.mode == ScreenMode.MENU \
			or app.mode == ScreenMode.WAITING)

static func capture_original_kong_ming_caller(app) -> void:  # game_dialogue L478 站点
	if not ("kong_ming_phase" in app):
		return
	retire_stale_original_kong_ming(app)
	if is_original_kong_ming_ui_owner(app):
		return
	if app.kong_ming_owner == null:
		if not own_original_kong_ming(app):
			return
		app.kong_ming_generation += 1
	app.kong_ming_ui_active = true
	var caller = app.menu
	if caller == null or not caller.fc_layout or caller.x != 177 or caller.y != 17 \
			or caller.width != 62 or caller.height != 94 or caller.entries.size() != 5:
		return
	app.kong_ming_caller_menu = caller
	app.kong_ming_caller_selection = caller.selection
	var rows: Array = []
	rows.resize(caller.entries.size())
	for i in caller.entries.size():
		rows[i] = caller.entries[i].menu_label
	app.kong_ming_caller_rows = rows

static func is_original_kong_ming_question(app, yes: int, no: int) -> bool:
	return yes == 0x110007 and no == 0x110006

static func configure_original_kong_ming_question(app, previous) -> void:
	app.kong_ming_question_menu = app.menu
	app.kong_ming_question_active = true
	app.kong_ming_question_selection = app.menu.selection
	app.kong_ming_retained_body = previous
	app.kong_ming_window_ticks = 0
	app.kong_ming_window_accumulator = 0.0
	app.kong_ming_question_repeat_at = 0
	if previous != null:
		previous.source_record_window = true

static func retain_original_kong_ming_answer(app, generation: int) -> bool:
	if not app.kong_ming_question_active or not is_original_kong_ming_owner(app, generation):
		return false
	app.kong_ming_question_selection = app.kong_ming_question_menu.selection
	app.kong_ming_question_active = false
	return true

static func update_original_kong_ming_menu(app, delta_time: float) -> void:
	if not is_original_kong_ming_ui_owner(app) or not app.kong_ming_question_active \
			or app.mode != ScreenMode.MENU:
		return
	advance_original_kong_ming_window_clock(app, delta_time)

static func advance_original_kong_ming_window_clock(app, delta_time: float) -> void:
	app.kong_ming_window_accumulator += minf(maxf(delta_time, 0.0), 0.25) * 60.0
	var ticks: int = int(app.kong_ming_window_accumulator)
	app.kong_ming_window_accumulator -= float(ticks)
	app.kong_ming_window_ticks += ticks

static func update_original_kong_ming_question_input(app) -> bool:
	if not is_original_kong_ming_ui_owner(app) or not app.kong_ming_question_active \
			or app.mode != ScreenMode.MENU or app.menu != app.kong_ming_question_menu:
		return false
	var direction: int = FieldInputRules.direction(app.kong_ming_source_held & 15)
	var vertical: bool = direction == 0 or direction == 2
	if vertical and ((app.kong_ming_source_fresh & 12) != 0 \
			or app.kong_ming_window_ticks >= app.kong_ming_question_repeat_at):
		app.menu.move(-1 if direction == 0 else 1)
		app.kong_ming_question_repeat_at = app.kong_ming_window_ticks \
			+ FieldMenuRules.HELD_DIRECTION_REPEAT_FRAMES
		if app.audio_player != null:
			app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.MENU_MOVE))
	elif not vertical:
		app.kong_ming_question_repeat_at = app.kong_ming_window_ticks
	if (app.kong_ming_source_fresh & 0x80) != 0:
		if app.audio_player != null:
			app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.CONFIRM))
		app.menu.entries[app.menu.selection].selected.call()
	elif (app.kong_ming_source_fresh & 0x40) != 0:
		if app.menu.back.is_valid():
			app.menu.back.call()
	return true

static func original_kong_ming_text_layout(app, source):
	var dialogue_module = load(M_DIALOGUE)
	var context = dialogue_module.create_rom_dialogue_context(app, source.id)
	return app.database.reference_field_layout(source.id, dialogue_module.format_rom_text(app, source, context))

static func show_original_kong_ming_body(app, source) -> bool:
	if not is_original_kong_ming_ui_owner(app) or source == null \
			or (source.id != 0x1BA and source.id != 0x1BB \
				and source.id != 0x1BD and source.id != 0x1BF):
		return false
	if source.callbacks != null and source.callbacks.size() != 0:
		push_error("InvalidOperationException: Unexpected original Kong Ming body callback.")
		return false
	var generation: int = app.kong_ming_generation
	var layout = original_kong_ming_text_layout(app, source)
	load(M_DIALOGUE).say(app, layout.text, app.speaker_id, func() -> void:
		if app.kong_ming_generation != generation:
			return
		if not is_original_kong_ming_owner(app, generation):
			cancel_original_kong_ming(app)
			return
		app.kong_ming_retained_body = app.dialogue
		load(M_DIALOGUE).pump_actions(app)
	, false, true, DialogueWaitRules.DialogueWait.AUTOMATIC)
	app.dialogue.source_record_window = true
	app.dialogue.set_source_page_continuations(layout.continue_pages)
	app.kong_ming_retained_body = app.dialogue
	return true

static func update_original_kong_ming_dialogue(app, delta_time: float) -> bool:
	if not is_original_kong_ming_ui_owner(app) or app.mode != ScreenMode.DIALOGUE \
			or app.dialogue == null:
		return false
	var panel = app.dialogue
	var prompt: bool = not panel.is_typing and not panel.is_last_page \
		and app.field_dialogue_delay_frames == 0
	if prompt:
		advance_original_kong_ming_window_clock(app, delta_time)
	panel.source_held_confirmation = prompt
	panel.source_confirmation_ticks = app.kong_ming_window_ticks
	panel.tick(delta_time)
	if app.mode != ScreenMode.DIALOGUE or panel != app.dialogue:
		return true
	if app.field_dialogue_delay_frames > 0:
		app.field_dialogue_delay_accumulator += minf(maxf(delta_time, 0.0), 0.25) * 60.0
		var ticks: int = int(app.field_dialogue_delay_accumulator)
		app.field_dialogue_delay_accumulator -= float(ticks)
		app.field_dialogue_delay_frames -= ticks
		if app.field_dialogue_delay_frames <= 0:
			panel.continue_page()
		return true
	if panel.is_typing or panel.is_last_page:
		return true
	panel.source_held_confirmation = true
	panel.source_confirmation_ticks = app.kong_ming_window_ticks
	if (app.kong_ming_source_held & 0xC0) != 0:
		if app.audio_player != null:
			app.audio_player.effect(DialogueWaitRules.CONFIRMATION_EFFECT)
		app.field_dialogue_delay_frames = DialogueWaitRules.CONFIRMATION_FRAMES
		app.field_dialogue_delay_accumulator = 0.0
		panel.source_held_confirmation = false
		app.kong_ming_window_ticks = 0
		app.kong_ming_window_accumulator = 0.0
	return true

static func original_kong_ming_body(app):
	return app.dialogue if app.mode == ScreenMode.DIALOGUE and app.dialogue != null \
		else app.kong_ming_retained_body

static func apply_kong_ming_window_bounds(app) -> void:
	if not is_kong_ming_ui_visible(app):
		return
	var body = original_kong_ming_body(app)
	app.world_view.actor_window_bounds = null if body == null else body.actor_window_bounds
	app.world_view.additional_actor_window_bounds = \
		null if app.kong_ming_caller_menu == null else app.kong_ming_caller_menu.actor_window_bounds
	app.world_view.third_actor_window_bounds = \
		null if app.kong_ming_question_menu == null else app.kong_ming_question_menu.actor_window_bounds

static func draw_original_kong_ming_ui(app, target) -> void:
	var body = original_kong_ming_body(app)
	if body != null:
		body.draw(target, app.art, app.clock)
	if app.kong_ming_caller_menu != null:
		var view = load(M_BATTLE_VIEW)
		if view.has_method("draw_surrender_menu"):
			view.draw_surrender_menu(target, app.art, app.kong_ming_caller_rows, 177, 17, 62, app.kong_ming_caller_selection)
		else:
			push_error("TODO-port stub: BattleView.DrawSurrenderMenu 缺失（stubs_RTG1.md §3）。")
	if app.kong_ming_question_menu != null:
		var selected: int = app.kong_ming_question_menu.selection if app.kong_ming_question_active \
			else app.kong_ming_question_selection
		if app.kong_ming_question_active and (app.kong_ming_window_ticks & 16) != 0:
			selected = -1
		load(M_MENUS).draw_reference_confirmation(app, target, app.kong_ming_question_menu, selected)

static func clear_original_kong_ming_ui(app) -> void:
	app.kong_ming_ui_active = false
	app.kong_ming_question_active = false
	app.kong_ming_caller_menu = null
	app.kong_ming_question_menu = null
	app.kong_ming_caller_rows = null
	app.kong_ming_retained_body = null
	app.kong_ming_window_ticks = 0
	app.kong_ming_window_accumulator = 0.0

static func start_original_kong_ming_return_wait(app) -> void:
	if app.kong_ming_owner == null:
		if not own_original_kong_ming(app):
			return
		app.kong_ming_generation += 1
	if not is_original_kong_ming_owner(app, app.kong_ming_generation):
		push_error("InvalidOperationException: Kong Ming return owner changed.")
		return
	app.kong_ming_ui_active = true
	app.kong_ming_retained_body = app.dialogue if app.dialogue != null else app.kong_ming_retained_body
	if app.kong_ming_retained_body != null:
		app.kong_ming_retained_body.source_held_confirmation = false
	app.kong_ming_phase = KongMingPhase.RETURN_KEY
	app.kong_ming_tick_accumulator = 0.0
	app.kong_ming_pending_fresh = 0
	app.mode = ScreenMode.WAITING

static func original_kong_ming_redraw_stages(app) -> Array:
	var transitions = load(M_TRANSITIONS)
	var stages: Array = []
	var first = transitions.VisualStage.new()
	first.frames = 1
	stages.append(first)
	load(M_FIELD_REDRAW).add_source_field_redraw_stages(app, stages)
	var last = transitions.VisualStage.new()
	last.frames = 1
	last.after = true
	stages.append(last)
	return stages

static func start_original_kong_ming_redraw(app) -> void:
	var generation: int = app.kong_ming_generation
	app.kong_ming_phase = KongMingPhase.REDRAW
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	load(M_TRANSITIONS).begin_visual_transition(app, original_kong_ming_redraw_stages(app), func() -> void:
		if app.kong_ming_phase != KongMingPhase.REDRAW \
				or not is_original_kong_ming_owner(app, generation):
			return
		app.kong_ming_phase = KongMingPhase.NONE
		clear_original_kong_ming_ui(app)
		clear_original_kong_ming_owner(app)
		load(M_DIALOGUE).pump_actions(app)
	)

static func sample_original_kong_ming_source_buttons(app, held: int) -> void:
	held &= 255
	app.kong_ming_source_fresh = (held ^ app.kong_ming_source_previous) & held
	app.kong_ming_source_held = held
	app.kong_ming_source_previous = held
	var waiting: bool = app.kong_ming_phase == KongMingPhase.ENTRY_SAMPLE \
		or app.kong_ming_phase == KongMingPhase.WAITING \
		or app.kong_ming_phase == KongMingPhase.RETURN_KEY
	# A press released before the next source poll is not replayed.
	var mask: int = 0xCF if app.kong_ming_phase == KongMingPhase.RETURN_KEY else 0xC0
	app.kong_ming_pending_fresh = (app.kong_ming_pending_fresh | app.kong_ming_source_fresh) \
		& app.kong_ming_source_held & mask if waiting else 0

static func own_original_kong_ming(app) -> bool:
	if app.state == null or app.state.place != 0x19:
		push_error("InvalidOperationException: Kong Ming event requires the cottage.")
		return false
	var sleeping = app.world_actors.get_actor(0x19, 1)
	var standing = app.world_actors.get_actor(0x19, 3)
	if sleeping == null or standing == null:
		push_error("InvalidOperationException: Kong Ming deployment is missing.")
		return false
	app.kong_ming_owner = app.state
	app.kong_ming_campaign = app.campaign
	app.kong_ming_actors = app.world_actors
	app.kong_ming_sleeping = sleeping
	app.kong_ming_standing = standing
	var owned: Dictionary = {}
	for action in app.story_queue:
		owned[action] = true
	app.kong_ming_owned_actions = owned
	app.kong_ming_owned_continuation = app.story_actions_completed
	return true

static func is_original_kong_ming_owner(app, generation: int) -> bool:
	return app.kong_ming_generation == generation and app.kong_ming_owner == app.state \
		and app.kong_ming_campaign == app.campaign \
		and app.kong_ming_actors == app.world_actors \
		and app.state != null and app.state.place == 0x19 \
		and app.world_actors.get_actor(0x19, 1) == app.kong_ming_sleeping \
		and app.world_actors.get_actor(0x19, 3) == app.kong_ming_standing

static func start_original_kong_ming_wait(app, action) -> void:
	retire_stale_original_kong_ming(app)
	if app.kong_ming_phase != KongMingPhase.NONE:
		push_error("InvalidOperationException: Kong Ming event already owns the scene.")
		return
	if action.value != 400 or action.id == 0 or action.complete_callback == 0:
		push_error("InvalidOperationException: Unexpected original patient wait.")
		return
	if app.kong_ming_owner == null:
		if not own_original_kong_ming(app):
			return
		app.kong_ming_generation += 1
	app.kong_ming_interrupt = action.id
	app.kong_ming_complete = action.complete_callback
	app.kong_ming_wait_ticks = 0
	app.kong_ming_input_polls = 0
	app.kong_ming_outer_polls = 0
	app.kong_ming_tick_accumulator = 0.0
	app.kong_ming_pending_fresh = 0
	# AA5A performs a separate C09F poll before the400 C0D5 waits.
	# The menu-confirm edge is not replayed as that new poll.
	app.kong_ming_phase = KongMingPhase.ENTRY_SAMPLE
	app.kong_ming_ui_active = true
	app.mode = ScreenMode.WAITING
	app.kong_ming_retained_body = app.dialogue if app.dialogue != null else app.kong_ming_retained_body

static func update_original_kong_ming_wait(app, delta_time: float) -> bool:
	if app.kong_ming_phase != KongMingPhase.ENTRY_SAMPLE and app.kong_ming_phase != KongMingPhase.WAITING \
			and app.kong_ming_phase != KongMingPhase.RETURN_KEY:
		return false
	if not is_original_kong_ming_owner(app, app.kong_ming_generation):
		cancel_original_kong_ming(app)
		if app.mode == ScreenMode.WAITING:
			app.return_to_world()
		return true
	app.kong_ming_tick_accumulator += minf(maxf(delta_time, 0.0), 0.25) * 60.0
	while app.kong_ming_tick_accumulator >= 1.0:
		app.kong_ming_tick_accumulator -= 1.0
		app.world_actors.tick_scripted(1.0 / 60.0, app.state, app.campaign)
		if app.kong_ming_phase == KongMingPhase.RETURN_KEY:
			app.kong_ming_outer_polls += 1
		else:
			app.kong_ming_input_polls += 1
		var fresh: int = app.kong_ming_pending_fresh
		app.kong_ming_pending_fresh = 0
		if app.kong_ming_phase == KongMingPhase.RETURN_KEY:
			if (fresh & 0xCF) != 0:
				start_original_kong_ming_redraw(app)
				return true
			continue
		if app.kong_ming_phase == KongMingPhase.ENTRY_SAMPLE:
			if (fresh & 0xC0) != 0:
				finish_original_kong_ming_wait(app, false)
				return true
			app.kong_ming_phase = KongMingPhase.WAITING
			continue
		app.kong_ming_wait_ticks += 1
		# AA70/AA73 finish directly after the400th wait: no final
		# AA65 F5 check. Poll400's new A/B cannot retroactively abort.
		if app.kong_ming_wait_ticks >= 400:
			finish_original_kong_ming_wait(app, true)
			return true
		if (fresh & 0xC0) != 0:
			finish_original_kong_ming_wait(app, false)
			return true
	return true

static func prepend_original_kong_ming_actions(app, actions) -> void:
	# These source branches contain no recruitment/inventory action.
	# Keep their exact order without changing global queue preflight.
	for action in actions:
		if action.kind != CampaignContracts.CampaignActionKind.SHOW_DIALOGUE \
				and action.kind != CampaignContracts.CampaignActionKind.SET_FLAG \
				and action.kind != CampaignContracts.CampaignActionKind.KONG_MING_WAKE \
				and action.kind != CampaignContracts.CampaignActionKind.KONG_MING_RETURN_WAIT \
				and action.kind != CampaignContracts.CampaignActionKind.PROMPT_YES_NO \
				and action.kind != CampaignContracts.CampaignActionKind.KONG_MING_PATIENT_WAIT \
				and action.kind != CampaignContracts.CampaignActionKind.INCREMENT_CITY_BYTE:
			push_error("InvalidOperationException: Unexpected Kong Ming continuation command.")
	for i in range(actions.size() - 1, -1, -1):
		app.story_queue.push_front(actions[i])
		if app.kong_ming_owned_actions != null:
			app.kong_ming_owned_actions[actions[i]] = true

static func finish_original_kong_ming_wait(app, success: bool) -> void:
	var callback: int = app.kong_ming_complete if success else app.kong_ming_interrupt
	app.kong_ming_interrupt = 0
	app.kong_ming_complete = 0
	app.kong_ming_pending_fresh = 0
	app.kong_ming_tick_accumulator = 0.0
	app.kong_ming_phase = KongMingPhase.NONE
	prepend_original_kong_ming_actions(app, app.campaign.resolve_callback(callback, app.state))
	load(M_DIALOGUE).pump_actions(app)

static func show_original_kong_ming_thanks(app, dialogue_id: int) -> void:
	if dialogue_id != 0x1BE:
		push_error("InvalidOperationException: Unexpected Kong Ming wake text.")
		return
	retire_stale_original_kong_ming(app)
	if app.kong_ming_phase != KongMingPhase.NONE:
		push_error("InvalidOperationException: Kong Ming wake already active.")
		return
	if app.kong_ming_owner == null:
		if not own_original_kong_ming(app):
			return
		app.kong_ming_generation += 1
	var generation: int = app.kong_ming_generation
	if not is_original_kong_ming_owner(app, generation):
		push_error("InvalidOperationException: Kong Ming wake owner changed.")
		return
	app.world_actors.begin_kong_ming_wake(app.state)
	app.kong_ming_phase = KongMingPhase.THANKS
	app.kong_ming_ui_active = true
	var source = app.database.dialogue(dialogue_id)
	if source == null or (source.callbacks != null and source.callbacks.size() != 0):
		push_error("InvalidOperationException: Unexpected original Kong Ming text callback.")
		return
	# Actor replacement precedes even the first glyph of1BE. Its
	# promise/court commands remain in the queue until this text ends.
	var layout = original_kong_ming_text_layout(app, source)
	load(M_DIALOGUE).say(app, layout.text, app.speaker_id, func() -> void:
		if app.kong_ming_generation != generation or app.kong_ming_phase != KongMingPhase.THANKS:
			return
		if not is_original_kong_ming_owner(app, generation):
			cancel_original_kong_ming(app)
			return
		app.world_actors.commit_kong_ming_wake(app.state)
		# AA97 commits promise/court immediately after the last page.
		# The separately queued return action owns the outer D442.
		app.kong_ming_retained_body = app.dialogue
		app.kong_ming_phase = KongMingPhase.NONE
		load(M_DIALOGUE).pump_actions(app)
	, false, true, DialogueWaitRules.DialogueWait.AUTOMATIC)
	app.dialogue.source_record_window = true
	app.dialogue.set_source_page_continuations(layout.continue_pages)
	app.kong_ming_retained_body = app.dialogue

static func clear_original_kong_ming_owner(app) -> void:
	app.kong_ming_owner = null
	app.kong_ming_campaign = null
	app.kong_ming_actors = null
	app.kong_ming_sleeping = null
	app.kong_ming_standing = null
	app.kong_ming_owned_actions = null
	app.kong_ming_owned_continuation = Callable()

static func cancel_original_kong_ming(app) -> void:
	if app.kong_ming_phase == KongMingPhase.NONE and app.kong_ming_owner == null \
			and not app.kong_ming_ui_active:
		return
	if app.kong_ming_actors != null:
		app.kong_ming_actors.cancel_kong_ming_wake(app.kong_ming_owner)
	# Remove only this scene's actual action instances. A stale
	# callback must not clear a new owner's unrelated continuation.
	if app.kong_ming_owned_actions != null:
		var kept: Array = []
		for action in app.story_queue:
			if not app.kong_ming_owned_actions.has(action):
				kept.append(action)
		app.story_queue.clear()
		app.story_queue.append_array(kept)
	if app.story_actions_completed == app.kong_ming_owned_continuation:
		app.story_actions_completed = Callable()
	app.kong_ming_generation += 1
	app.kong_ming_phase = KongMingPhase.NONE
	app.kong_ming_interrupt = 0
	app.kong_ming_complete = 0
	app.kong_ming_wait_ticks = 0
	app.kong_ming_input_polls = 0
	app.kong_ming_outer_polls = 0
	app.kong_ming_tick_accumulator = 0.0
	app.kong_ming_pending_fresh = 0
	clear_original_kong_ming_owner(app)
	clear_original_kong_ming_ui(app)
