extends RefCounted
class_name GameBattleSurrender

const M_BATTLE_VIEW := "res://game/battle/battle_view.gd"   # BT3C：运行期 load
const M_BATTLE := "res://game/battle/game_battle.gd"

const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags

enum SurrenderPhase { NONE, BEFORE_CANDIDATE, RECEIVE_CHOICE, CONDITION_CHOICE, MUTATING, FINAL_FIELD_WAIT }


static func show_source_aftermath_message(app, text: String, completed: Callable,
		append: bool = false, dialogue_id: int = -1) -> void:
	if app.battle == null or app.battle_controller == null:
		push_error("InvalidOperationException: A source aftermath message requires the current battle.")
		return
	var generation: int = app.surrender_generation
	clear_source_aftermath_prompt(app)
	app.source_aftermath_message = true
	app.source_aftermath_page_delay = 0
	app.source_aftermath_page_accumulator = 0.0
	app.menu = null
	app.dialogue = null
	app.mode = ScreenMode.BATTLE
	var finished := func() -> void:
		if generation != app.surrender_generation or not app.source_aftermath_message:
			return
		app.source_aftermath_message = false
		app.source_aftermath_page_delay = 0
		app.source_aftermath_page_accumulator = 0.0
		completed.call()
	var layout = null
	if dialogue_id in [0x3D, 0x3E]:
		# 两类战果统一为三行，保留原来的逐字显示和自动结束时机。
		layout = FieldTextLayout.new(text, [])
	elif dialogue_id >= 0:
		layout = app.database.reference_field_layout(dialogue_id, text)
	if layout != null:
		app.battle_controller.show_reference_message(dialogue_id, layout, -1, 0,
				DialogueWaitRulesScript.DialogueWait.AUTOMATIC, finished, false, append)
	elif append:
		app.battle_controller.append_scripted_message(text, -1, 0, finished)
	else:
		app.battle_controller.show_scripted_message(text, -1, 0, false, false, finished)
	app.battle_controller.presentation.source_aftermath_window = true


static func show_surrender_dialogue(app, dialogue_id: int, completed: Callable, append: bool = false) -> void:
	var record = app.database.dialogue(dialogue_id)
	if record == null:
		push_error("InvalidOperationException: Missing source surrender dialogue.")
		return
	var context := RomTextContext.new()
	context.actor_id = app.surrender_general
	context.target_id = app.surrender_general
	context.item_id = SurrenderRules.HORSE_ITEM
	if dialogue_id == SurrenderRules.GOLD_DIALOGUE:
		context.amount = app.surrender_quote
	show_source_aftermath_message(app, app.format_rom_text(record, context), completed, append, dialogue_id)


static func begin_battle_surrender(app) -> void:
	if app.battle == null or app.battle_controller == null \
			or app.battle.outcome != BattleTypes.BattleOutcome.VICTORY:
		push_error("InvalidOperationException: Capture begins only after normal victory rewards and levels.")
		return
	app.surrender_active = true
	app.surrender_index = 0
	app.surrender_general = -1
	app.surrender_retained_body = false
	app.surrender_delay_frames = 0
	app.surrender_delay_accumulator = 0.0
	# Native battleId<0 represents the source 75 sign bit. Fixed normal
	# victories skip capture, but still reach A545's shared fresh CF.
	if app.battle_id >= 0:
		begin_surrender_final_wait(app)
		return
	app.surrender_enemy_ids = build_surrender_identity_view(app)
	next_surrender_candidate(app)


static func build_surrender_identity_view(app) -> Array:
	var ids: Array = []
	for slot in range(SurrenderRules.CANDIDATE_SLOTS):
		ids.append(0)
	for slot in range(ids.size()):
		if slot >= app.battle.enemies.size():
			break
		ids[slot] = app.battle.enemies[slot].id
	# 8AE4 copies only the NEXT identity over the successful SevenStar
	# target, not a list removal or a HasFled filter. The natural BC
	# battle is fixed and bypasses this caller. This projection also
	# keeps the documented synthetic randomBC boundary observable.
	for recruited in app.battle.recruited_character_ids:
		if int(recruited) == 0xBC:
			for slot in range(ids.size()):
				if int(ids[slot]) == 0xBC:
					ids[slot] = int(ids[slot + 1]) if slot + 1 < ids.size() else 0
					break
	return ids


static func next_surrender_candidate(app) -> void:
	app.menu = null
	app.surrender_menu = null
	app.mode = ScreenMode.BATTLE
	var states: Array = []
	for id in range(256):
		states.append(app.state.general_state(id, app.database.character(id)))
	var next: int = SurrenderRules.next_candidate_index(
			app.surrender_enemy_ids, states, app.surrender_index)
	if next < 0:
		begin_surrender_final_wait(app)
		return
	app.surrender_index = next
	app.surrender_general = int(app.surrender_enemy_ids[next])
	app.surrender_quote = 0
	app.surrender_delay_frames = 0
	app.surrender_delay_accumulator = 0.0
	app.surrender_phase = SurrenderPhase.BEFORE_CANDIDATE
	begin_source_aftermath_prompt(app)


static func begin_source_aftermath_prompt(app) -> void:
	app.source_aftermath_prompt_accumulator = 0.0
	app.battle_controller.presentation.source_held_confirmation = true
	app.battle_controller.presentation.source_confirmation_ticks = 0


static func clear_source_aftermath_prompt(app) -> void:
	app.source_aftermath_prompt_accumulator = 0.0
	if app.battle_controller == null:
		return
	app.battle_controller.presentation.source_held_confirmation = false
	app.battle_controller.presentation.source_confirmation_ticks = 0


static func tick_source_aftermath_prompt(app, delta_time: float) -> void:
	app.source_aftermath_prompt_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
	var ticks: int = int(app.source_aftermath_prompt_accumulator)
	app.source_aftermath_prompt_accumulator -= float(ticks)
	app.battle_controller.presentation.source_confirmation_ticks += ticks


static func advance_surrender_candidate(app) -> void:
	app.surrender_retained_body = true
	app.surrender_index += 1
	next_surrender_candidate(app)


static func set_released_surrender_state(app) -> void:
	# A530 occurs after the displayed 069/06C, not at victory entry.
	app.state.set_flag(CampaignFlags.general_available(app.surrender_general), false)
	app.state.set_flag(0x630000 + (app.surrender_general << 8) + SurrenderRules.RELEASED_STATE, true)
	advance_surrender_candidate(app)


static func receive_surrender_candidate(app) -> void:
	var advanced: Array = SurrenderRules.advance_response(app.state.random_seed)
	app.surrender_demand = int(advanced[0])
	app.state.random_seed = int(advanced[1])
	if app.surrender_demand == SurrenderRules.SurrenderDemand.REFUSES:
		show_surrender_dialogue(app, SurrenderRules.REFUSAL_DIALOGUE,
				func() -> void: set_released_surrender_state(app))
	elif app.surrender_demand == SurrenderRules.SurrenderDemand.FREE:
		show_surrender_dialogue(app, SurrenderRules.FREE_DIALOGUE,
				func() -> void: recruit_surrender_candidate(app))
	else:
		if app.surrender_demand == SurrenderRules.SurrenderDemand.GOLD:
			var character = app.database.character(app.surrender_general)
			if character == null:
				push_error("InvalidOperationException: Capture identity has no source character.")
				return
			# Raw 6026 is the encounter chapter snapshot, not level 6073
			# or story phase 6010. Never use buffed battle stats here.
			app.surrender_quote = SurrenderRules.gold_demand(
					app.battle.chapter & 0xFF,
					character.strength & 0xFF, character.intelligence & 0xFF)
		show_surrender_dialogue(app, SurrenderRules.demand_dialogue(app.surrender_demand),
				func() -> void: show_surrender_condition_choice(app))


static func pay_surrender_condition(app) -> void:
	if app.surrender_demand == SurrenderRules.SurrenderDemand.GOLD:
		var paid: Array = SurrenderRules.try_pay_gold(app.state.gold, app.surrender_quote)
		if not bool(paid[0]):
			show_surrender_dialogue(app, SurrenderRules.NOT_ENOUGH_GOLD_DIALOGUE,
					func() -> void: advance_surrender_candidate(app))
			return
		app.state.gold = int(paid[1])   # Source 22 remains the post-reward display snapshot.
	elif app.surrender_demand == SurrenderRules.SurrenderDemand.HORSE:
		var horse: Array = app.state.try_pay_surrender_horse()
		if not bool(horse[0]):
			show_surrender_dialogue(app, SurrenderRules.NO_HORSE_DIALOGUE,
					func() -> void: advance_surrender_candidate(app))
			return
	else:
		push_error("InvalidOperationException: No source conditional payment is pending.")
		return
	# No CanAcceptRecruit preflight and no refund on the later 9C00
	# full 7+64 branch. Resources have already been committed here.
	recruit_surrender_candidate(app)


static func recruit_surrender_candidate(app) -> void:
	var character = app.database.character(app.surrender_general)
	if character == null or character.npc_template:
		push_error("InvalidOperationException: Original capture identity cannot use the native roster.")
		return
	var recruited: Array = app.state.recruit(app.surrender_general, app.database)
	if recruited[0] and not recruited[1]:
		GameProgression.recalculate_strategy_capacity(app)
	# E38B/9C00 while 73=1 preserves world-party caches. Do not reuse
	# JoinParty: its field-oriented consumer resets partyTrail.
	# No condition popup is opened on the free branch: D10D2A0 and
	# D10D006D append within the same source window. Closing 02 on a
	# paid branch clears its text, so paid 006D starts at the top.
	show_surrender_dialogue(app, SurrenderRules.JOINED_DIALOGUE if bool(recruited[0]) else 0x026,
			func() -> void: advance_surrender_candidate(app),
			app.surrender_demand == SurrenderRules.SurrenderDemand.FREE)


static func show_surrender_receive_choice(app) -> void:
	app.surrender_phase = SurrenderPhase.RECEIVE_CHOICE
	show_surrender_menu(app, 0x21,
			func() -> void: receive_surrender_candidate(app),
			func() -> void: show_surrender_dialogue(app, SurrenderRules.RELEASED_DIALOGUE,
					func() -> void: set_released_surrender_state(app)))


static func show_surrender_condition_choice(app) -> void:
	app.surrender_phase = SurrenderPhase.CONDITION_CHOICE
	# C99F selects 02 when 7A=0. SourceUi gold/horse captures confirm
	# normal victory keeps 7A=0 through these callers; do not infer 25
	# from an enemy-facing dialogue. Template 25 remains available.
	show_surrender_menu(app, 0x02,
			func() -> void: pay_surrender_condition(app),
			func() -> void: show_surrender_dialogue(app, SurrenderRules.DECLINED_DIALOGUE,
					func() -> void: advance_surrender_candidate(app)))


## BattleView.DrawBattleConfirmation 顶替通用帧）。
static func show_surrender_menu(app, menu_id: int, accepted: Callable, rejected: Callable) -> void:
	var record = app.database.reference_menu(menu_id)
	if record == null or record.header == null or record.header.size() != 3:
		push_error("InvalidOperationException: Missing selected-ROM surrender menu metadata.")
		return
	var rows: Array = []
	for line in record.text.replace("\r", "").split("\n"):
		if String(line).length() != 0:
			rows.append(line)
	if rows.size() != 2:
		push_error("InvalidOperationException: Unexpected source surrender menu rows.")
		return
	if menu_id == 0x02:
		rows[0] = "是"
		rows[1] = "否"
	var generation: int = app.surrender_generation
	var expected: int = app.surrender_phase
	var choose := func(next: Callable) -> void:
		if generation != app.surrender_generation or not app.surrender_active \
				or app.surrender_phase != expected:
			return
		app.surrender_phase = SurrenderPhase.MUTATING
		if menu_id == 0x21 and app.menu != null:
			app.battle_controller.presentation.capture_menu_selection = app.menu.selection
		app.menu = null
		app.surrender_menu = null
		app.mode = ScreenMode.BATTLE
		next.call()
	app.menu = MenuPanel.new("", [
		MenuEntry.new(String(rows[0]), choose.bind(accepted)),
		MenuEntry.new(String(rows[1]), choose.bind(rejected))
	], choose.bind(rejected))
	app.mode = ScreenMode.MENU
	# Header is relative to the original screen 128/112 anchor. Width
	# is 8px tiles minus the two border pixels; text rows are 16px.
	var x: int = ((128 + int(record.header[1]) * 16) & 255) + 1
	var y: int = ((112 + int(record.header[0]) * 16) & 255) + 1
	app.configure_menu(x, y, int(record.header[2]) * 8 - 2, rows.size())
	if menu_id == 0x21:
		app.battle_controller.presentation.retain_capture_menu = true
		app.battle_controller.presentation.capture_menu_selection = app.menu.selection
		app.menu.selection_changed = func(value) -> void:
			app.battle_controller.presentation.capture_menu_selection = value
	# Replace only this source menu's generic frame/text/cursor.
	# Keep ShowCursor true for the existing input/sound consumer.
	app.menu.content_draw = func(target, _rom_art, source_menu: MenuPanel) -> void:
		# The retained capture selector is drawn by the battle view,
		# including while it has focus.
		if menu_id == 0x02:
			var battle_view = load(M_BATTLE_VIEW)
			if battle_view != null:
				battle_view.draw_battle_confirmation(target, source_menu.visible_selection,
						app.battle_controller.presentation.post_victory_summary)
	app.surrender_menu = app.menu


static func refresh_surrender_summary(app) -> void:
	var view = app.battle_controller.presentation
	view.post_victory_summary = true
	view.suppress_enemy_column = true
	view.summary_level = app.state.level
	view.summary_gold = app.state.gold
	view.summary_experience = app.state.experience
	view.summary_food = app.state.food


static func begin_surrender_final_wait(app) -> void:
	app.menu = null
	app.surrender_menu = null
	app.mode = ScreenMode.BATTLE
	app.surrender_phase = SurrenderPhase.FINAL_FIELD_WAIT


static func tick_surrender_delay(delta_time: float, box: Array) -> bool:
	var accumulator: float = float(box[1])
	accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
	var ticks: int = int(accumulator)
	accumulator -= float(ticks)
	var remaining: int = maxi(0, int(box[0]) - ticks)
	box[0] = remaining
	box[1] = accumulator
	return remaining == 0


static func update_battle_surrender(app, delta_time: float) -> bool:
	if not app.source_aftermath_message and not app.surrender_active:
		return false
	if app.battle == null or app.battle_controller == null:
		cancel_battle_surrender(app)
		return false
	var instant := GameplaySettings.instant_dialogue()
	var buttons: int = app.fresh_dialogue_buttons if instant else app.held_dialogue_buttons
	var advance := (buttons & DialogueWaitRulesScript.AB_MASK) != 0
	if app.source_aftermath_message:
		if app.battle_controller.uses_reference_message:
			app.battle_controller.tick_with_source_buttons(delta_time, -1, instant and advance, false, false,
					app.fresh_dialogue_buttons, app.held_dialogue_buttons)
			return true
		if app.source_aftermath_page_delay > 0:
			var page_box: Array = [app.source_aftermath_page_delay, app.source_aftermath_page_accumulator]
			var page_done: bool = tick_surrender_delay(delta_time, page_box)
			app.source_aftermath_page_delay = int(page_box[0])
			app.source_aftermath_page_accumulator = float(page_box[1])
			if page_done:
				app.battle_controller.continue_message()
			return true
		# 战报保留自动阅读时间，瞬间模式允许主动确认当前页。
		if instant and advance:
			if app.battle_controller.has_more_message_pages:
				clear_source_aftermath_prompt(app)
				app.audio_player.effect(DialogueWaitRulesScript.CONFIRMATION_EFFECT)
			app.battle_controller.continue_message()
			return true
		app.battle_controller.tick_with_source_buttons(delta_time, -1, false, false, false, 0)
		var presentation = app.battle_controller.presentation
		if app.source_aftermath_message and app.battle_controller.has_more_message_pages \
				and presentation.message != "" \
				and presentation.revealed_characters >= presentation.message.length():
			if not presentation.source_held_confirmation:
				begin_source_aftermath_prompt(app)
			else:
				tick_source_aftermath_prompt(app, delta_time)
			if advance:
				clear_source_aftermath_prompt(app)
				app.audio_player.effect(DialogueWaitRulesScript.CONFIRMATION_EFFECT)
				app.source_aftermath_page_delay = DialogueWaitRulesScript.CONFIRMATION_FRAMES
				app.source_aftermath_page_accumulator = 0.0
		return true
	if app.surrender_phase == SurrenderPhase.BEFORE_CANDIDATE:
		if app.surrender_delay_frames == 0:
			tick_source_aftermath_prompt(app, delta_time)
		if app.surrender_delay_frames > 0:
			var delay_box: Array = [app.surrender_delay_frames, app.surrender_delay_accumulator]
			var delay_done: bool = tick_surrender_delay(delta_time, delay_box)
			app.surrender_delay_frames = int(delay_box[0])
			app.surrender_delay_accumulator = float(delay_box[1])
			if not delay_done:
				return true
		elif advance:
			clear_source_aftermath_prompt(app)
			app.audio_player.effect(DialogueWaitRulesScript.CONFIRMATION_EFFECT)
			if not instant:
				app.surrender_delay_frames = DialogueWaitRulesScript.CONFIRMATION_FRAMES
				app.surrender_delay_accumulator = 0.0
				return true
		else:
			return true
		app.surrender_phase = SurrenderPhase.MUTATING
		show_surrender_dialogue(app, SurrenderRules.CAPTURED_DIALOGUE,
				func() -> void: show_surrender_receive_choice(app), app.surrender_retained_body)
		return true
	if app.surrender_phase == SurrenderPhase.FINAL_FIELD_WAIT:
		if (app.fresh_dialogue_buttons & DialogueWaitRulesScript.FIELD_MASK) != 0:
			cancel_battle_surrender(app)
			load(M_BATTLE).finish_battle_presentation(app)
		return true
	# The existing Menu update owns actual arrows/confirm/cancel, with
	# battleMenuActive retaining the completed source message below it.
	return app.surrender_phase != SurrenderPhase.RECEIVE_CHOICE \
			and app.surrender_phase != SurrenderPhase.CONDITION_CHOICE


static func cancel_battle_surrender(app) -> void:
	clear_source_aftermath_prompt(app)
	app.surrender_generation += 1
	if app.surrender_menu != null and app.menu == app.surrender_menu:
		app.menu = null
	if app.battle_controller != null and (app.surrender_active or app.source_aftermath_message):
		app.battle_controller.presentation.post_victory_summary = false
		app.battle_controller.presentation.suppress_enemy_column = false
		app.battle_controller.presentation.retain_capture_menu = false
		app.battle_controller.presentation.source_aftermath_window = false
	app.surrender_menu = null
	app.surrender_active = false
	app.source_aftermath_message = false
	app.surrender_retained_body = false
	app.surrender_phase = SurrenderPhase.NONE
	app.surrender_enemy_ids = null
	app.surrender_index = 0
	app.surrender_general = -1
	app.surrender_quote = 0
	app.surrender_delay_frames = 0
	app.source_aftermath_page_delay = 0
	app.surrender_delay_accumulator = 0.0
	app.source_aftermath_page_accumulator = 0.0
