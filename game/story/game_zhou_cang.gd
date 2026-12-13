extends RefCounted
class_name GameZhouCang

const M_DIALOGUE: String = "res://game/ui/game_dialogue.gd"
const M_FIELD_TALK: String = "res://game/ui/game_field_talk.gd"
const M_TRANSITIONS: String = "res://game/rendering/game_transitions.gd"
const M_FIELD_REDRAW: String = "res://game/world/game_field_redraw.gd"
const M_MENUS: String = "res://game/ui/game_menus.gd"
const M_BATTLE_VIEW: String = "res://game/battle/battle_view.gd"

# campaign 目录非 runtime 兄弟，preload 允许（禁环规则仅 runtime↔runtime）。
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags  # 常量别名照抄 campaign_runtime.gd L47

enum ZhouCangPhase { NONE, INTRO, FRESH_AB, REDRAW, ENCOUNTER, RELOAD, WINDOW, BODY, QUESTION, REPLY, RETURN_KEY, RETURN_REDRAW }

static func is_original_zhou_cang_owner(app, generation: int) -> bool:
	return generation == app.zhou_cang_generation and app.zhou_cang_owner == app.state \
		and app.state != null and app.state.place == 0x17 \
		and app.campaign == app.zhou_cang_campaign and app.world_actors == app.zhou_cang_actors \
		and app.world_actors.get_actor(0x17, 1) == app.zhou_cang_actor

static func is_zhou_cang_ui_visible(app) -> bool:
	return app.zhou_cang_ui_active and is_original_zhou_cang_owner(app, app.zhou_cang_generation) \
		and (app.mode == ScreenMode.DIALOGUE or app.mode == ScreenMode.MENU \
			or app.mode == ScreenMode.WAITING)

static func try_show_original_zhou_cang_intro(app, source) -> bool:
	if source == null or source.id != 0x309 or source.callbacks == null \
			or source.callbacks.size() != 1 or source.callbacks[0].address != 0xA8D7:
		return false
	if app.state == null or app.state.place != 0x17:
		return false
	load(M_FIELD_TALK).release_field_talk(app)
	if app.zhou_cang_owner != null:
		cancel_original_zhou_cang(app)
	app.zhou_cang_actor = app.world_actors.get_actor(0x17, 1)
	if app.zhou_cang_actor == null:
		push_error("InvalidOperationException: Original Zhou Cang deployment is missing.")
		return false
	app.zhou_cang_owner = app.state
	app.zhou_cang_campaign = app.campaign
	app.zhou_cang_actors = app.world_actors
	app.zhou_cang_generation += 1
	var owned: Dictionary = {}
	for action in app.story_queue:
		owned[action] = true
	app.zhou_cang_owned_actions = owned
	app.zhou_cang_owned_continuation = app.story_actions_completed
	app.zhou_cang_caller = app.menu
	if app.zhou_cang_caller != null and app.zhou_cang_caller.fc_layout \
			and app.zhou_cang_caller.x == 177 and app.zhou_cang_caller.y == 17 \
			and app.zhou_cang_caller.width == 62 and app.zhou_cang_caller.height == 94 \
			and app.zhou_cang_caller.entries.size() == 5:
		var rows: Array = []
		rows.resize(5)
		for i in range(5):
			rows[i] = app.zhou_cang_caller.entries[i].menu_label
		app.zhou_cang_caller_rows = rows
		app.zhou_cang_caller_selection = app.zhou_cang_caller.selection
	else:
		app.zhou_cang_caller = null
	app.zhou_cang_ui_active = true
	app.zhou_cang_phase = ZhouCangPhase.INTRO
	show_original_zhou_cang_text(app, source, func() -> void:
		var actions = app.campaign.resolve_callback(0xA8D7, app.state)
		for action in actions:
			if action.kind != CampaignContracts.CampaignActionKind.ZHOU_CANG_PASSAGE:
				push_error("InvalidOperationException: Unexpected Zhou Cang callback.")
				return
			app.zhou_cang_owned_actions[action] = true
		for i in range(actions.size() - 1, -1, -1):
			app.story_queue.push_front(actions[i])
		load(M_DIALOGUE).pump_actions(app)
	)
	return true

static func show_original_zhou_cang_text(app, source, completed: Callable) -> void:
	var generation: int = app.zhou_cang_generation
	var dialogue_module = load(M_DIALOGUE)
	var context = dialogue_module.create_rom_dialogue_context(app, source.id)
	var layout = app.database.reference_field_layout(source.id, dialogue_module.format_rom_text(app, source, context))
	dialogue_module.say(app, layout.text, app.speaker_id, func() -> void:
		if generation != app.zhou_cang_generation:
			return
		if not is_original_zhou_cang_owner(app, generation):
			cancel_original_zhou_cang(app)
			return
		app.zhou_cang_body = app.dialogue
		completed.call()
	, false, true, DialogueWaitRules.DialogueWait.AUTOMATIC)
	app.dialogue.source_record_window = true
	app.dialogue.set_source_page_continuations(layout.continue_pages)
	app.zhou_cang_body = app.dialogue

static func start_original_zhou_cang_passage(app) -> void:
	if not is_original_zhou_cang_owner(app, app.zhou_cang_generation) \
			or app.zhou_cang_phase != ZhouCangPhase.INTRO:
		push_error("InvalidOperationException: Zhou Cang passage must return from original309.")
		return
	app.zhou_cang_phase = ZhouCangPhase.FRESH_AB
	app.zhou_cang_accumulator = 0.0
	app.zhou_cang_pending = 0
	app.zhou_cang_wait_polls = 0
	app.mode = ScreenMode.WAITING

static func sample_original_zhou_cang_buttons(app, source_buttons: int) -> void:
	# This runs before Main's Transition early return as well, so a
	# redeployed actor/state cannot receive one stale fade callback.
	if app.zhou_cang_owner != null \
			and not is_original_zhou_cang_owner(app, app.zhou_cang_generation):
		cancel_original_zhou_cang(app)
	sample_original_zhou_cang_source_buttons(app, source_buttons)

static func sample_original_zhou_cang_source_buttons(app, held: int) -> void:
	held &= 255
	app.zhou_cang_fresh = (held ^ app.zhou_cang_previous) & held
	app.zhou_cang_held = held
	app.zhou_cang_previous = held
	var mask: int = 0xCF if app.zhou_cang_phase == ZhouCangPhase.RETURN_KEY else 0xC0
	var waiting: bool = app.zhou_cang_phase == ZhouCangPhase.FRESH_AB \
		or app.zhou_cang_phase == ZhouCangPhase.RETURN_KEY
	app.zhou_cang_pending = (app.zhou_cang_pending | app.zhou_cang_fresh) & held & mask if waiting else 0

static func tick_original_zhou_cang_clock(app, delta_time: float) -> void:
	app.zhou_cang_clock_accumulator += minf(maxf(delta_time, 0.0), 0.25) * 60.0
	var ticks: int = int(app.zhou_cang_clock_accumulator)
	app.zhou_cang_clock_accumulator -= float(ticks)
	app.zhou_cang_clock_ticks += ticks

static func update_original_zhou_cang(app, delta_time: float) -> bool:
	if app.zhou_cang_owner == null:
		return false
	if not is_original_zhou_cang_owner(app, app.zhou_cang_generation):
		cancel_original_zhou_cang(app)
		return false
	if app.mode == ScreenMode.MENU and app.zhou_cang_phase == ZhouCangPhase.QUESTION \
			and app.menu != app.zhou_cang_question \
			or app.mode == ScreenMode.DIALOGUE and app.dialogue != app.zhou_cang_body:
		cancel_original_zhou_cang(app)
		return false
	tick_original_zhou_cang_clock(app, delta_time)
	if app.zhou_cang_phase == ZhouCangPhase.QUESTION and app.mode == ScreenMode.MENU:
		update_original_zhou_cang_question(app)
		return true
	if app.mode == ScreenMode.DIALOGUE and app.dialogue != null:
		update_original_zhou_cang_dialogue(app, delta_time)
		return true
	if app.mode != ScreenMode.WAITING \
			or (app.zhou_cang_phase != ZhouCangPhase.FRESH_AB \
				and app.zhou_cang_phase != ZhouCangPhase.RETURN_KEY):
		return false
	app.zhou_cang_accumulator += minf(maxf(delta_time, 0.0), 0.25) * 60.0
	while app.zhou_cang_accumulator >= 1.0:
		app.zhou_cang_accumulator -= 1.0
		app.zhou_cang_wait_polls += 1
		app.world_actors.tick_scripted(1.0 / 60.0, app.state, app.campaign)
		var fresh: int = app.zhou_cang_pending
		app.zhou_cang_pending = 0
		if app.zhou_cang_phase == ZhouCangPhase.FRESH_AB and (fresh & 0xC0) != 0:
			start_original_zhou_cang_redraw(app)
			break
		if app.zhou_cang_phase == ZhouCangPhase.RETURN_KEY and (fresh & 0xCF) != 0:
			start_original_zhou_cang_return_redraw(app)
			break
	return true

static func update_original_zhou_cang_dialogue(app, delta_time: float) -> void:
	var panel = app.dialogue
	panel.source_held_confirmation = not panel.is_typing and not panel.is_last_page \
		and app.field_dialogue_delay_frames == 0
	panel.source_confirmation_ticks = app.zhou_cang_clock_ticks
	panel.tick(delta_time)
	if app.mode != ScreenMode.DIALOGUE or panel != app.dialogue:
		return
	if app.field_dialogue_delay_frames > 0:
		app.field_dialogue_delay_accumulator += minf(maxf(delta_time, 0.0), 0.25) * 60.0
		var ticks: int = int(app.field_dialogue_delay_accumulator)
		app.field_dialogue_delay_accumulator -= float(ticks)
		app.field_dialogue_delay_frames -= ticks
		if app.field_dialogue_delay_frames <= 0:
			panel.continue_page()
		return
	if panel.is_typing or panel.is_last_page:
		return
	panel.source_held_confirmation = true
	panel.source_confirmation_ticks = app.zhou_cang_clock_ticks
	if (app.zhou_cang_held & 0xC0) != 0:
		if app.audio_player != null:
			app.audio_player.effect(DialogueWaitRules.CONFIRMATION_EFFECT)
		app.field_dialogue_delay_frames = DialogueWaitRules.CONFIRMATION_FRAMES
		app.field_dialogue_delay_accumulator = 0.0
		panel.source_held_confirmation = false
		app.zhou_cang_clock_ticks = 0
		app.zhou_cang_clock_accumulator = 0.0

static func original_zhou_cang_redraw_stages(app, returning: bool) -> Array:
	var transitions = load(M_TRANSITIONS)
	var stages: Array = []
	if returning:
		var pre = transitions.VisualStage.new()
		pre.frames = 1
		stages.append(pre)
	load(M_FIELD_REDRAW).add_source_field_redraw_stages(app, stages)
	# EA5B adds its extra C09F only when7FFD is nonzero. The initial
	# A8DA context has it; this cave's ordinary Talk close does not.
	# Keep row0's capture and drop only row15's extra second wait.
	if returning:
		stages[stages.size() - 1].frames = 1
	var row0 = stages[1 if returning else 0]
	var enter: Callable = row0.enter
	row0.enter = func() -> void:
		app.zhou_cang_ui_active = false
		app.zhou_cang_caller = null
		app.zhou_cang_question = null
		app.zhou_cang_body = null
		if enter.is_valid():
			enter.call()
	if returning:
		var post = transitions.VisualStage.new()
		post.frames = 1
		post.after = true
		stages.append(post)
	return stages

static func original_zhou_cang_encounter_stages(app) -> Array:
	var transitions = load(M_TRANSITIONS)
	var stages: Array = []
	for frame in TransitionRules.ENCOUNTER_FRAMES:
		var stage = transitions.VisualStage.new()
		stage.encounter_frame = frame
		stage.source_chr_wipe = true
		stages.append(stage)
	return stages

static func advance_original_zhou_cang_gait(app) -> void:
	app.party_trail.advance_visible_gait(app.state)
	for actor in app.world_actors.actors:
		if actor.visible and (actor.flags & 0x80) != 0 and (actor.flags & 4) == 0:
			actor.animation_counter += 1
			if (actor.animation_counter & 0x7F) >= 32:
				actor.animation_counter = (actor.animation_counter ^ 0x80) & 0x80

static func capture_original_zhou_cang_gait_frame(app) -> void:
	advance_original_zhou_cang_gait(app)
	load(M_TRANSITIONS).capture_transition_destination(app, ScreenMode.WORLD)

static func original_zhou_cang_reload_stages(app) -> Array:
	var transitions = load(M_TRANSITIONS)
	var stages: Array = []
	var black = transitions.VisualStage.new()
	black.frames = 21
	black.black = true
	stages.append(black)
	# C51A's twelve C0E2 frames and final C0D5 each run C89C once.
	# Capture each actual gait, retaining all actor coordinates/flags.
	transitions.add_screen_fade(app, stages, false, true, 3, func() -> void:
		capture_original_zhou_cang_gait_frame(app)
	, true)
	var last = transitions.VisualStage.new()
	last.frames = 1
	last.after = true
	last.enter = func() -> void: capture_original_zhou_cang_gait_frame(app)
	stages.append(last)
	return stages

static func original_zhou_cang_window_stages(app) -> Array:
	var transitions = load(M_TRANSITIONS)
	var stages: Array = []
	for row in range(1, 6):
		var stage = transitions.VisualStage.new()
		stage.frames = 1
		stage.source_field_window_rows = row
		stages.append(stage)
	stages[0].enter = func() -> void: capture_original_zhou_cang_window_backdrop(app)
	return stages

static func capture_original_zhou_cang_window_backdrop(app) -> void:
	# Suppress covered actors before the first band of the dialogue panel appears.
	var transitions = load(M_TRANSITIONS)
	var background = transitions.capture_field_background(app, ScreenMode.WORLD)
	var actors = transitions.capture_field_actors(app,
		DialoguePanel.field_frame(background.width), null, background.width)
	background = transitions.compose_actors(background, actors)
	app.visual_before = background
	app.visual_after = background

static func begin_original_zhou_cang_transition(app, stages: Array, phase: int, completed: Callable, background: bool = false) -> void:
	var generation: int = app.zhou_cang_generation
	app.zhou_cang_phase = phase
	app.zhou_cang_stages = stages
	for stage in stages:
		var enter: Callable = stage.enter
		if enter.is_valid():
			stage.enter = func() -> void:
				if generation == app.zhou_cang_generation \
						and app.zhou_cang_stages == stages \
						and is_original_zhou_cang_owner(app, generation):
					enter.call()
	app.transition_music_held = true
	app.transition_music = -1 if app.audio_player == null else app.audio_player.current_music
	load(M_TRANSITIONS).begin_visual_transition(app, stages, func() -> void:
		if generation != app.zhou_cang_generation:
			return
		if not is_original_zhou_cang_owner(app, generation):
			cancel_original_zhou_cang(app)
			return
		app.zhou_cang_stages = null
		app.mode = ScreenMode.WORLD
		completed.call()
	, background)

static func start_original_zhou_cang_redraw(app) -> void:
	begin_original_zhou_cang_transition(app, original_zhou_cang_redraw_stages(app, false),
		ZhouCangPhase.REDRAW, Callable(GameZhouCang, "start_original_zhou_cang_encounter").bind(app))

static func start_original_zhou_cang_encounter(app) -> void:
	if app.audio_player != null:
		app.audio_player.effect(TransitionRules.ENCOUNTER_SOUND_ID)
	begin_original_zhou_cang_transition(app, original_zhou_cang_encounter_stages(app),
		ZhouCangPhase.ENCOUNTER, Callable(GameZhouCang, "start_original_zhou_cang_reload").bind(app), true)

static func start_original_zhou_cang_reload(app) -> void:
	begin_original_zhou_cang_transition(app, original_zhou_cang_reload_stages(app),
		ZhouCangPhase.RELOAD, Callable(GameZhouCang, "start_original_zhou_cang_window").bind(app))

static func start_original_zhou_cang_window(app) -> void:
	begin_original_zhou_cang_transition(app, original_zhou_cang_window_stages(app),
		ZhouCangPhase.WINDOW, Callable(GameZhouCang, "show_original_zhou_cang_body").bind(app))

static func show_original_zhou_cang_body(app) -> void:
	app.zhou_cang_ui_active = true
	app.zhou_cang_phase = ZhouCangPhase.BODY
	show_original_zhou_cang_text(app, app.database.dialogue(0x30A),
		Callable(GameZhouCang, "show_original_zhou_cang_question").bind(app))

static func show_original_zhou_cang_question(app) -> void:
	var generation: int = app.zhou_cang_generation
	app.zhou_cang_phase = ZhouCangPhase.QUESTION
	app.zhou_cang_clock_ticks = 0
	app.zhou_cang_clock_accumulator = 0.0
	app.zhou_cang_repeat_at = 0
	var menus = load(M_MENUS)
	app.menu = MenuPanel.new("", [
		MenuEntry.new(menus.ui(app, "yes", "是"),
			Callable(GameZhouCang, "answer_original_zhou_cang").bind(app, generation, true)),
		MenuEntry.new("否",
			Callable(GameZhouCang, "answer_original_zhou_cang").bind(app, generation, false)),
	], Callable(GameZhouCang, "answer_original_zhou_cang").bind(app, generation, false))
	app.mode = ScreenMode.MENU
	menus.configure_confirmation_menu(app)
	app.zhou_cang_question = app.menu
	app.menu.retain_during_dialogue = true
	app.menu.dialogue_backdrop = app.zhou_cang_body

static func update_original_zhou_cang_question(app) -> void:
	if app.menu != app.zhou_cang_question:
		return
	var direction: int = FieldInputRules.direction(app.zhou_cang_held & 15)
	var vertical: bool = direction == 0 or direction == 2
	if vertical and ((app.zhou_cang_fresh & 12) != 0 \
			or app.zhou_cang_clock_ticks >= app.zhou_cang_repeat_at):
		app.menu.move(-1 if direction == 0 else 1)
		app.zhou_cang_repeat_at = app.zhou_cang_clock_ticks + FieldMenuRules.HELD_DIRECTION_REPEAT_FRAMES
		if app.audio_player != null:
			app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.MENU_MOVE))
	elif not vertical:
		app.zhou_cang_repeat_at = app.zhou_cang_clock_ticks
	if (app.zhou_cang_fresh & 0x80) != 0:
		if app.audio_player != null:
			app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.CONFIRM))
		app.menu.entries[app.menu.selection].selected.call()
	elif (app.zhou_cang_fresh & 0x40) != 0:
		if app.menu.back.is_valid():
			app.menu.back.call()

static func answer_original_zhou_cang(app, generation: int, accepted: bool) -> void:
	if app.zhou_cang_phase != ZhouCangPhase.QUESTION \
			or not is_original_zhou_cang_owner(app, generation) \
			or app.menu != app.zhou_cang_question:
		return
	app.zhou_cang_question_selection = app.menu.selection
	app.menu.show_cursor = false
	var reply: int = 0x08F
	if accepted:
		var recruit: Array = app.state.recruit(0x99, app.database)
		if recruit[0]:
			app.state.set_flag(CampaignFlags.npc_consumed(0x17, 1), true)
			app.zhou_cang_actor.visible = false
			app.zhou_cang_actor.flags = 0
			reply = 0x08E
		else:
			reply = 0x026
	app.zhou_cang_phase = ZhouCangPhase.REPLY
	show_original_zhou_cang_text(app, app.database.dialogue(reply), func() -> void:
		#9D00 sets5B=1 only after008F has finished printing.
		if not accepted:
			app.zhou_cang_question_selection = 1
		start_original_zhou_cang_return_wait(app)
	)

static func start_original_zhou_cang_return_wait(app) -> void:
	app.zhou_cang_phase = ZhouCangPhase.RETURN_KEY
	app.zhou_cang_accumulator = 0.0
	app.zhou_cang_pending = 0
	app.mode = ScreenMode.WAITING
	app.zhou_cang_body.source_held_confirmation = false

static func start_original_zhou_cang_return_redraw(app) -> void:
	# 先例 game_field_redraw：闭包先取局部 Callable，避免多行 lambda 收尾缩进歧义。
	var completed := func() -> void:
		clear_original_zhou_cang_owner(app)
		app.return_to_world()
		load(M_DIALOGUE).pump_actions(app)
	begin_original_zhou_cang_transition(app, original_zhou_cang_redraw_stages(app, true),
		ZhouCangPhase.RETURN_REDRAW, completed)

static func apply_zhou_cang_window_bounds(app) -> void:
	if not is_zhou_cang_ui_visible(app):
		return
	app.world_view.actor_window_bounds = \
		null if app.zhou_cang_body == null else app.zhou_cang_body.actor_window_bounds
	app.world_view.additional_actor_window_bounds = \
		app.zhou_cang_caller.actor_window_bounds if app.zhou_cang_caller != null \
		else app.zhou_cang_question.actor_window_bounds if app.zhou_cang_question != null else null
	app.world_view.third_actor_window_bounds = null

static func draw_original_zhou_cang_ui(app, target) -> void:
	if app.zhou_cang_body != null:
		app.zhou_cang_body.draw(target, app.art, app.clock)
	if app.zhou_cang_caller != null:
		var view = load(M_BATTLE_VIEW)
		if view.has_method("draw_surrender_menu"):
			view.draw_surrender_menu(target, app.art, app.zhou_cang_caller_rows, 177, 17, 62, app.zhou_cang_caller_selection)
		else:
			push_error("TODO-port stub: BattleView.DrawSurrenderMenu 缺失（stubs_RTG1.md §3）。")
	if app.zhou_cang_question != null:
		var selection: int = app.zhou_cang_question.selection \
			if app.zhou_cang_phase == ZhouCangPhase.QUESTION else app.zhou_cang_question_selection
		if app.zhou_cang_phase == ZhouCangPhase.QUESTION and (app.zhou_cang_clock_ticks & 16) != 0:
			selection = -1
		load(M_MENUS).draw_reference_confirmation(app, target, app.zhou_cang_question, selection)

static func clear_original_zhou_cang_owner(app) -> void:
	app.zhou_cang_phase = ZhouCangPhase.NONE
	app.zhou_cang_owner = null
	app.zhou_cang_campaign = null
	app.zhou_cang_actors = null
	app.zhou_cang_actor = null
	app.zhou_cang_ui_active = false
	app.zhou_cang_caller = null
	app.zhou_cang_question = null
	app.zhou_cang_caller_rows = null
	app.zhou_cang_body = null
	app.zhou_cang_owned_actions = null
	app.zhou_cang_owned_continuation = Callable()
	app.zhou_cang_stages = null

static func cancel_original_zhou_cang(app) -> void:
	if app.zhou_cang_owner == null:
		return
	if app.zhou_cang_owned_actions != null:
		var kept: Array = []
		for action in app.story_queue:
			if not app.zhou_cang_owned_actions.has(action):
				kept.append(action)
		app.story_queue.clear()
		app.story_queue.append_array(kept)
	if app.story_actions_completed == app.zhou_cang_owned_continuation:
		app.story_actions_completed = Callable()
	var own_menu: bool = app.menu == app.zhou_cang_question or app.menu == app.zhou_cang_caller
	var own_body: bool = app.dialogue == app.zhou_cang_body
	var own_transition: bool = app.zhou_cang_stages != null and app.visual_stages == app.zhou_cang_stages
	if own_menu:
		app.menu = null
	if own_body:
		app.dialogue = null
	if own_transition:
		app.visual_stages = null
		app.visual_completed = Callable()
		app.transition_music_held = false
	if own_transition and app.mode == ScreenMode.TRANSITION \
			or app.state == app.zhou_cang_owner \
			and ((app.mode == ScreenMode.DIALOGUE and own_body) \
				or (app.mode == ScreenMode.MENU and own_menu) \
				or (app.mode == ScreenMode.WAITING and (own_body or own_menu))):
		app.mode = ScreenMode.WORLD
	app.zhou_cang_generation += 1
	app.zhou_cang_pending = 0
	app.zhou_cang_accumulator = 0.0
	clear_original_zhou_cang_owner(app)
