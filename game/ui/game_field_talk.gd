extends RefCounted
class_name GameFieldTalk

const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const DialogueWait := DialogueWaitRulesScript.DialogueWait

const M_DIALOGUE := "res://game/ui/game_dialogue.gd"
const M_SHOPS := "res://game/ui/game_shops.gd"
const M_SPECIAL_BATTLES := "res://game/battle/game_special_battles.gd"
const M_TRANSITIONS := "res://game/rendering/game_transitions.gd"
const M_FIELD_REDRAW := "res://game/world/game_field_redraw.gd"

enum ScreenMode { TITLE, WORLD, MENU, DIALOGUE, WAITING, BATTLE, STATISTICS, TRANSITION, ENDING, OPENING }

enum FieldTalkPhase { NONE, BODY, BODY_KEY, FINAL_KEY, CLOSING }


class FieldTalkContinuation extends RefCounted:
	var owner = null  # GameState
	var campaign = null  # CampaignRuntime
	var actions = null  # Dictionary-as-set[CampaignAction]
	var place: int = 0
	var slot: int = 0
	var general_id: int = 0


static func is_original_field_talk_owner(app) -> bool:
	return app.field_talk_owner != null and app.state == app.field_talk_owner and \
		app.campaign == app.field_talk_campaign and app.world_actors == app.field_talk_actors and \
		app.state.place == app.field_talk_place and \
		(app.field_talk_actor == null or app.world_actors.get_actor(app.state.place, app.field_talk_actor.slot) == app.field_talk_actor)


static func begin_original_field_talk(app, npc) -> void:
	cancel_field_talk(app)
	if npc == null or app.state == null or app.battle != null:
		return
	var actor = app.world_actors.get_actor(npc.place, npc.slot)
	if actor == null:
		return
	app.field_talk_generation += 1
	app.field_talk_phase = FieldTalkPhase.BODY
	app.field_talk_owner = app.state
	app.field_talk_campaign = app.campaign
	app.field_talk_actors = app.world_actors
	app.field_talk_actor = actor
	app.field_talk_place = app.state.place
	app.field_talk_actions = {}
	app.field_talk_pending = 0
	var caller = app.menu
	if caller != null and caller.fc_layout and caller.x == 177 and caller.y == 17 and \
			caller.width == 62 and caller.height == 94 and caller.entries.size() == 5:
		app.field_talk_caller = caller
		app.field_talk_caller_retained = caller.retain_during_dialogue
		caller.retain_during_dialogue = true
		caller.retain_source_cursor()


static func remember_original_field_talk_actions(app, actions) -> void:
	if not is_original_field_talk_owner(app):
		return
	for action in actions:
		app.field_talk_actions[action] = true


static func remember_original_field_talk_body(app) -> void:
	if not is_original_field_talk_owner(app):
		return
	app.field_talk_body = app.dialogue
	app.field_talk_last_menu = app.menu
	if app.field_talk_body != null:
		app.field_talk_body.source_record_window = true


# Dedicated source routines own their own waits, windows and redraw.
# Hand them the current objects without discarding pending actions.
static func release_field_talk(app) -> void:
	if app.field_talk_caller != null:
		app.field_talk_caller.retain_during_dialogue = app.field_talk_caller_retained
	app.field_talk_phase = FieldTalkPhase.NONE
	app.field_talk_owner = null
	app.field_talk_campaign = null
	app.field_talk_actors = null
	app.field_talk_actor = null
	app.field_talk_caller = null
	app.field_talk_last_menu = null
	app.field_talk_body = null
	app.field_talk_actions = null
	app.field_talk_key_completed = Callable()
	app.field_talk_redraw_completed = Callable()
	app.field_talk_pending = 0
	app.field_talk_body_key_completed = Callable()
	app.field_talk_body_key_delay = 0
	app.field_talk_body_key_accumulator = 0.0
	app.field_talk_body_deadline = 0
	app.field_talk_body_late_completed = Callable()
	app.field_talk_transferred = null


static func capture_original_field_talk_continuation(app):
	if app.field_talk_phase == FieldTalkPhase.NONE:
		return app.field_talk_transferred
	if not is_original_field_talk_owner(app):
		return null
	if app.field_talk_phase != FieldTalkPhase.BODY:
		push_error("A source scene reload must occur between Talk actions.")
		return null
	var pending: Dictionary = {}
	for action in app.story_queue:
		if app.field_talk_actions != null and app.field_talk_actions.has(action):
			pending[action] = true
	var definition = null if app.field_talk_actor == null else app.world_actors.definition(app.field_talk_actor)
	var continuation := FieldTalkContinuation.new()
	continuation.owner = app.field_talk_owner
	continuation.campaign = app.field_talk_campaign
	continuation.actions = pending
	continuation.place = app.field_talk_place
	continuation.slot = -1 if app.field_talk_actor == null else app.field_talk_actor.slot
	continuation.general_id = -1 if definition == null else definition.general_id
	return continuation


static func is_current_original_field_talk_continuation(app, continuation) -> bool:
	return continuation != null and app.state != null and app.state == continuation.owner and \
		app.campaign == continuation.campaign and app.state.place == continuation.place


static func discard_original_field_talk_continuation(app, continuation) -> void:
	if continuation == null:
		return
	var kept: Array = []
	for action in app.story_queue:
		if not continuation.actions.has(action):
			kept.append(action)
	app.story_queue.clear()
	app.story_queue.append_array(kept)


static func restore_original_field_talk_continuation(app, continuation) -> bool:
	if not is_current_original_field_talk_continuation(app, continuation) or app.battle != null:
		return false
	var actor = null if continuation.slot < 0 else app.world_actors.get_actor(continuation.place, continuation.slot)
	if continuation.slot >= 0 and (actor == null or app.world_actors.definition(actor) == null or
			app.world_actors.definition(actor).general_id != continuation.general_id):
		return false
	app.field_talk_generation += 1
	app.field_talk_phase = FieldTalkPhase.BODY
	app.field_talk_owner = app.state
	app.field_talk_campaign = app.campaign
	app.field_talk_actors = app.world_actors
	app.field_talk_place = continuation.place
	app.field_talk_actor = actor
	app.field_talk_actions = continuation.actions
	# Full scene reloads retire the old windows. The source caller's
	# final D43C/D442 remains owned even when no action is left.
	return true


static func suspend_original_field_talk_continuation(app) -> void:
	var continuation = capture_original_field_talk_continuation(app)
	release_field_talk(app)
	if is_current_original_field_talk_continuation(app, continuation):
		app.field_talk_transferred = continuation
	else:
		discard_original_field_talk_continuation(app, continuation)


static func transfer_original_field_talk_to_battle(app) -> void:
	suspend_original_field_talk_continuation(app)


# Explicit, synchronous internal reload. Ordinary ResetWorldVisuals
# keeps its cancellation semantics for new scenes, loads and defeat.
static func reload_original_field_talk_scene(app, initial_formation: bool = false) -> void:
	var continuation = capture_original_field_talk_continuation(app)
	release_field_talk(app)
	app.reset_world_visuals(initial_formation)  # core 本体方法（stubs_RTC.md §B）
	if continuation != null and not restore_original_field_talk_continuation(app, continuation):
		discard_original_field_talk_continuation(app, continuation)


static func cancel_special_battle_for_story_battle(app) -> void:
	# BeginBattle alone may preserve the token just handed to it.
	# Every ordinary CancelSpecialBattle call remains a real abort.
	var continuation = app.field_talk_transferred
	app.field_talk_transferred = null
	load(M_SPECIAL_BATTLES).cancel_special_battle(app)
	if is_current_original_field_talk_continuation(app, continuation):
		app.field_talk_transferred = continuation
	else:
		discard_original_field_talk_continuation(app, continuation)


static func resume_original_field_talk_action(app, action) -> bool:
	if app.field_talk_phase != FieldTalkPhase.NONE or app.battle != null or app.field_talk_transferred == null or \
			not app.field_talk_transferred.actions.has(action):
		return true
	var continuation = app.field_talk_transferred
	app.field_talk_transferred = null
	if restore_original_field_talk_continuation(app, continuation):
		return true
	discard_original_field_talk_continuation(app, continuation)
	return false


static func resume_original_field_talk_at_queue_end(app) -> void:
	if app.field_talk_phase != FieldTalkPhase.NONE or app.battle != null or app.story_queue.size() != 0 or \
			app.field_talk_transferred == null or app.field_talk_transferred.actions.size() != 0:
		return
	var continuation = app.field_talk_transferred
	app.field_talk_transferred = null
	if not restore_original_field_talk_continuation(app, continuation):
		discard_original_field_talk_continuation(app, continuation)


static func forget_field_talk_windows(app) -> void:
	load(M_SHOPS).cancel_shops(app)
	if app.field_talk_caller != null:
		app.field_talk_caller.retain_during_dialogue = app.field_talk_caller_retained
	app.field_talk_body = null
	app.field_talk_caller = null
	app.field_talk_last_menu = null


static func sample_original_field_talk_buttons(app) -> void:
	if app.field_talk_owner != null and not is_original_field_talk_owner(app):
		cancel_field_talk(app)
		return
	var waiting: bool = app.field_talk_phase == FieldTalkPhase.FINAL_KEY or \
		(app.field_talk_phase == FieldTalkPhase.BODY_KEY and app.field_talk_body_wait != DialogueWait.HELD_AB_WITH_DELAY)
	var mask: int = 0xC0 if (app.field_talk_phase == FieldTalkPhase.BODY_KEY and app.field_talk_body_wait == DialogueWait.FRESH_AB) else 0xCF
	app.field_talk_pending = ((app.field_talk_pending | app.fresh_dialogue_buttons) & app.held_dialogue_buttons & mask) if waiting else 0


static func is_field_talk_ui_visible(app) -> bool:
	return is_original_field_talk_owner(app) and (app.mode == ScreenMode.DIALOGUE or app.mode == ScreenMode.MENU or app.mode == ScreenMode.WAITING)


static func apply_field_talk_window_bounds(app) -> void:
	if not is_field_talk_ui_visible(app):
		return
	var body = app.dialogue if app.dialogue != null else app.field_talk_body
	app.world_view.actor_window_bounds = null if body == null else body.actor_window_bounds
	app.world_view.additional_actor_window_bounds = null if app.field_talk_caller == null else app.field_talk_caller.actor_window_bounds
	app.world_view.third_actor_window_bounds = app.menu.actor_window_bounds if \
		(app.menu != null and app.menu != app.field_talk_caller and app.menu.fc_layout) else null


static func draw_original_field_talk_ui(app, target) -> void:
	if app.field_talk_caller != null:
		app.field_talk_caller.draw(target, app.art)
	var body = app.dialogue if app.dialogue != null else app.field_talk_body
	var popup: bool = app.menu != null and app.menu != app.field_talk_caller and \
		(app.mode == ScreenMode.MENU or app.menu.retain_during_dialogue)
	# In the source shop, C990 draws over the printed body and the
	# following D10D draws over its retained inventory window.
	# `==` 同为 null==null → true，quirk 原样保留。
	var body_on_top: bool = app.mode != ScreenMode.MENU and \
		(load(M_SHOPS).is_shop_ui_visible(app) or app.menu == app.field_overview_menu)
	if popup and body_on_top:
		target.draw_layer = "Menu"
		app.menu.draw(target, app.art)
	# 买卖界面在商品说明下方显示店主提示，避免再绘制一次通用对白。
	var trading: bool = popup and app.mode == ScreenMode.MENU and app.shop_session != null \
			and app.shop_session.purchase != null
	if body != null and not trading:
		target.draw_layer = "Dialogue"
		body.draw(target, app.art, app.clock)
	if popup and not body_on_top:
		target.draw_layer = "Menu"
		app.menu.draw(target, app.art)


static func finish_original_field_talk(app) -> bool:
	if not is_original_field_talk_owner(app):
		return false
	if app.field_talk_phase != FieldTalkPhase.BODY:
		return true
	app.field_talk_body = app.dialogue if app.dialogue != null else app.field_talk_body
	app.field_talk_last_menu = app.menu
	if app.field_talk_body != null:
		app.field_talk_body.source_held_confirmation = false
	app.field_talk_phase = FieldTalkPhase.FINAL_KEY
	app.field_talk_pending = 0
	app.field_talk_body_key_accumulator = 0.0
	var generation: int = app.field_talk_generation
	app.field_talk_key_completed = func() -> void:
		if generation == app.field_talk_generation and is_original_field_talk_owner(app):
			close_original_field_talk(app, generation)
	app.field_key_wait_completed = app.field_talk_key_completed
	app.mode = ScreenMode.WAITING
	return true


static func update_original_field_talk(app, delta_time: float) -> bool:
	if app.field_talk_phase == FieldTalkPhase.BODY_KEY:
		if not is_original_field_talk_owner(app):
			cancel_field_talk(app)
			return false
		if app.field_talk_body_wait != DialogueWait.HELD_AB_WITH_DELAY:
			app.field_talk_body_key_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
			if app.field_talk_body_key_accumulator < 1:
				return true
			app.field_talk_body_key_accumulator -= float(floori(app.field_talk_body_key_accumulator))
			if DialogueWaitRulesScript.accepts(app.field_talk_body_wait, true, app.held_dialogue_buttons, app.field_talk_pending):
				app.field_talk_pending = 0
				_finish_body_key(app)
			return true
		if app.field_talk_body_key_delay > 0:
			app.field_talk_body_key_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
			var ticks := int(app.field_talk_body_key_accumulator)
			app.field_talk_body_key_accumulator -= float(ticks)
			app.field_talk_body_key_delay -= ticks
			if app.field_talk_body_key_delay <= 0:
				_finish_body_key(app)
			return true
		app.field_talk_body_key_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
		var polls := int(app.field_talk_body_key_accumulator)
		app.field_talk_body_key_accumulator -= float(polls)
		for poll in range(polls):
			# ADEB tests held once at entry, then decrements X after
			# each C0D5. At zero it enters ordinary D456; it does not
			# continue automatically or classify the last NMI early.
			if app.field_talk_body_deadline > 0:
				app.field_talk_body_deadline -= 1
				if app.field_talk_body_deadline == 0:
					app.field_talk_body_key_completed = app.field_talk_body_late_completed
			var buttons: int = app.fresh_dialogue_buttons if GameplaySettings.instant_dialogue() else app.held_dialogue_buttons
			if (buttons & DialogueWaitRulesScript.AB_MASK) != 0:
				accept_original_field_talk_body(app)
				return true
			app.field_prompt_ticks += 1
			if app.field_talk_body != null:
				app.field_talk_body.source_held_confirmation = true
				app.field_talk_body.source_confirmation_ticks = app.field_prompt_ticks
		return true
	if app.field_talk_phase != FieldTalkPhase.FINAL_KEY:
		return false
	if not is_original_field_talk_owner(app):
		cancel_field_talk(app)
		return false
	if app.field_key_wait_completed != app.field_talk_key_completed:
		cancel_field_talk(app)
		return false
	app.field_talk_body_key_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
	if app.field_talk_body_key_accumulator < 1:
		return true
	app.field_talk_body_key_accumulator -= float(floori(app.field_talk_body_key_accumulator))
	if (app.field_talk_pending & app.held_dialogue_buttons & DialogueWaitRulesScript.FIELD_MASK) != 0:
		app.field_talk_pending = 0
		app.field_key_wait_completed = Callable()
		app.field_talk_key_completed.call()
	return true


static func wait_original_field_talk_body(app, completed: Callable, wait: int = 3) -> bool:  # wait 默认 HeldABWithDelay(3)
	if not is_original_field_talk_owner(app):
		# A source script may issue D456 without an ordinary NPC
		# caller (for example after a scripted event's D10D). Borrow
		# only this printed field body; do not invent an outer Talk.
		if app.state == null or app.battle != null or app.dialogue == null:
			return false
		var printed = app.dialogue
		var retained = app.menu
		cancel_field_talk(app)
		app.dialogue = printed
		app.menu = retained
		app.field_talk_generation += 1
		app.field_talk_owner = app.state
		app.field_talk_campaign = app.campaign
		app.field_talk_actors = app.world_actors
		app.field_talk_actor = null
		app.field_talk_place = app.state.place
		app.field_talk_actions = {}
		var continuation: Callable = completed
		completed = func() -> void:
			release_field_talk(app)
			if continuation.is_valid():
				continuation.call()
	app.field_talk_body = app.dialogue if app.dialogue != null else app.field_talk_body
	app.field_talk_last_menu = app.menu
	var generation: int = app.field_talk_generation
	var continuation_after_wait: Callable = completed
	app.field_talk_body_key_completed = func() -> void:
		if generation == app.field_talk_generation and is_original_field_talk_owner(app) and continuation_after_wait.is_valid():
			continuation_after_wait.call()
	app.field_talk_body_key_delay = 0
	app.field_talk_body_key_accumulator = 0.0
	app.field_talk_body_wait = wait
	app.field_talk_pending = 0
	app.field_talk_phase = FieldTalkPhase.BODY_KEY
	app.mode = ScreenMode.WAITING
	app.field_talk_body_deadline = 0
	app.field_talk_body_late_completed = Callable()
	if app.field_talk_body != null:
		app.field_talk_body.source_held_confirmation = wait == DialogueWait.HELD_AB_WITH_DELAY
	return true


static func _finish_body_key(app) -> void:
	var next: Callable = app.field_talk_body_key_completed
	app.field_talk_body_key_completed = Callable()
	app.field_talk_phase = FieldTalkPhase.BODY
	app.mode = ScreenMode.DIALOGUE
	if next.is_valid():
		next.call()


static func accept_original_field_talk_body(app) -> void:
	if app.audio_player != null:
		app.audio_player.effect(DialogueWaitRulesScript.CONFIRMATION_EFFECT)
	app.field_talk_body_key_delay = 0 if GameplaySettings.instant_dialogue() else DialogueWaitRulesScript.CONFIRMATION_FRAMES
	app.field_talk_body_key_accumulator = 0.0
	app.field_prompt_ticks = 0
	app.field_prompt_accumulator = 0.0
	if app.field_talk_body != null:
		app.field_talk_body.source_held_confirmation = false
	if app.field_talk_body_key_delay == 0:
		_finish_body_key(app)


static func start_timed_original_field_talk_input(app, action) -> void:
	var early := func() -> void:
		load(M_DIALOGUE).prepend_actions(app, app.campaign.resolve_callback(action.id, app.state))
		load(M_DIALOGUE).pump_actions(app)
	var late := func() -> void:
		load(M_DIALOGUE).prepend_actions(app, app.campaign.resolve_callback(action.complete_callback, app.state))
		load(M_DIALOGUE).pump_actions(app)
	if not wait_original_field_talk_body(app, early):
		push_error("Timed D456 requires its printed field body.")
		return
	var generation: int = app.field_talk_generation
	app.field_talk_body_deadline = action.value
	app.field_talk_body_late_completed = func() -> void:
		if generation == app.field_talk_generation and is_original_field_talk_owner(app):
			late.call()
	if not GameplaySettings.instant_dialogue() and (app.held_dialogue_buttons & 0xC0) != 0:
		accept_original_field_talk_body(app)


static func close_original_field_talk(app, generation: int) -> void:
	app.field_talk_phase = FieldTalkPhase.CLOSING
	app.field_talk_redraw_completed = func() -> void:
		if generation != app.field_talk_generation or not is_original_field_talk_owner(app):
			return
		release_field_talk(app)
		load(M_DIALOGUE).pump_actions(app)
	if GameFieldRedraw.close_instant_dialogue(app, app.field_talk_redraw_completed):
		return
	# Common8098/D43C/F1CD: retain the actual windows until row0.
	# CDDF's extra font-bank acknowledgement depends on caller/cache
	# history. Use the existing31-row native projection here; this
	# does not assert every ordinary source context takes33 NMIs.
	var transitions = load(M_TRANSITIONS)
	var stages: Array = []
	var first_stage = transitions.VisualStage.new()
	first_stage.frames = 1
	stages.append(first_stage)
	load(M_FIELD_REDRAW).add_source_field_redraw_stages(app, stages)
	var tail_stage = transitions.VisualStage.new()
	tail_stage.frames = 1
	tail_stage.after = true
	stages.append(tail_stage)
	var enter: Callable = stages[1].enter
	stages[1].enter = func() -> void:
		if generation == app.field_talk_generation and is_original_field_talk_owner(app) and \
				app.visual_stages == stages and app.visual_completed == app.field_talk_redraw_completed and enter.is_valid():
			enter.call()
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	transitions.begin_visual_transition(app, stages, app.field_talk_redraw_completed)


static func cancel_field_talk(app) -> void:
	load(M_SHOPS).cancel_shops(app)
	var transferred = app.field_talk_transferred
	app.field_talk_transferred = null
	discard_original_field_talk_continuation(app, transferred)
	if app.field_talk_phase == FieldTalkPhase.NONE:
		app.field_talk_generation += 1
		release_field_talk(app)
		return
	var body: bool = app.field_talk_body != null and app.dialogue == app.field_talk_body
	var caller: bool = (app.field_talk_caller != null and app.menu == app.field_talk_caller) or \
		(app.field_talk_last_menu != null and app.menu == app.field_talk_last_menu)
	var key: bool = app.field_talk_key_completed.is_valid() and app.field_key_wait_completed == app.field_talk_key_completed
	var redraw: bool = app.field_talk_redraw_completed.is_valid() and app.visual_completed == app.field_talk_redraw_completed
	if body:
		app.dialogue = null
	if caller:
		app.menu = null
	if key:
		app.field_key_wait_completed = Callable()
	if redraw:
		app.visual_stages = null
		app.visual_completed = Callable()
		app.transition_music_held = false
	if app.field_talk_actions != null:
		var kept: Array = []
		for action in app.story_queue:
			if not app.field_talk_actions.has(action):
				kept.append(action)
		app.story_queue.clear()
		app.story_queue.append_array(kept)
	if ((body or caller or key) and (app.mode == ScreenMode.DIALOGUE or app.mode == ScreenMode.WAITING)) or \
			(redraw and app.mode == ScreenMode.TRANSITION):
		app.mode = ScreenMode.WORLD
	app.field_talk_generation += 1
	release_field_talk(app)
