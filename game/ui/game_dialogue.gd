extends RefCounted
class_name GameDialogue

const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignAction := Contracts.CampaignAction
const CampaignActionKind := Contracts.CampaignActionKind
const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const DialogueWait := DialogueWaitRulesScript.DialogueWait
const ProgressionScript := preload("res://game/state/progression.gd")
const NightAmbushRulesScript := preload("res://game/story/night_ambush_rules.gd")
const GameStateScript := preload("res://game/state/game_state.gd")

const M_FIELD_TALK := "res://game/ui/game_field_talk.gd"
const M_MENUS := "res://game/ui/game_menus.gd"
const M_PROGRESSION := "res://game/state/game_progression.gd"
const M_YUAN_SHANG17 := "res://game/story/game_yuan_shang17.gd"
const M_YUAN_SHANG_RULES := "res://game/story/yuan_shang_rules.gd"
const M_KONG_MING := "res://game/story/game_kong_ming.gd"
const M_ZHOU_CANG := "res://game/story/game_zhou_cang.gd"
const M_BOHAI := "res://game/story/game_bohai_bridge_pass.gd"
const M_ROSTER := "res://game/ui/game_roster.gd"
const M_RECORD_OFFICER := "res://game/ui/game_record_officer.gd"
const M_RECORDS := "res://game/ui/game_records.gd"
const M_ENDING := "res://game/ending/game_ending.gd"
const M_NIGHT_AMBUSH := "res://game/story/game_night_ambush.gd"
const M_SCRIPTED_NPC_MOTION := "res://game/world/game_scripted_npc_motion.gd"
const M_FLOOD_PLAN := "res://game/story/game_flood_plan.gd"
const M_FIELD_QUAKE := "res://game/world/game_field_quake.gd"
const M_GUAN_ZHANG := "res://game/story/game_guan_zhang_departure.gd"

enum ScreenMode { TITLE, WORLD, MENU, DIALOGUE, WAITING, BATTLE, STATISTICS, TRANSITION, ENDING, OPENING }

static var _developer_token_regex: RegEx = null

static func _developer_token() -> RegEx:
	if _developer_token_regex == null:
		_developer_token_regex = RegEx.new()
		var err := _developer_token_regex.compile("<[^>]+>")
		if err != OK:
			push_error("Failed to compile developer token pattern.")
			_developer_token_regex = null
	return _developer_token_regex


## 普通速度保留确认音后的停顿。瞬间模式在本次按键内交回控制权，
## 后续回调可能建立新对话，因此先清理旧页的光标和计时。
static func confirm_page(app, panel: DialoguePanel) -> void:
	if app.audio_player != null:
		app.audio_player.effect(DialogueWaitRulesScript.CONFIRMATION_EFFECT)
	panel.source_held_confirmation = false
	app.field_dialogue_delay_accumulator = 0.0
	app.field_dialogue_delay_frames = 0 if panel.instant_text else DialogueWaitRulesScript.CONFIRMATION_FRAMES
	if panel.instant_text:
		panel.continue_page()


static func tick_page_delay(app, panel: DialoguePanel, delta_time: float) -> bool:
	if app.field_dialogue_delay_frames <= 0:
		return false
	app.field_dialogue_delay_accumulator += clampf(delta_time, 0.0, 0.25) * 60.0
	var ticks := int(app.field_dialogue_delay_accumulator)
	app.field_dialogue_delay_accumulator -= float(ticks)
	app.field_dialogue_delay_frames = maxi(0, app.field_dialogue_delay_frames - ticks)
	if app.field_dialogue_delay_frames == 0:
		panel.continue_page()
	return true


static func tick_original_reference_dialogue(app, delta_time: float, held: int, fresh: int) -> bool:
	var active = app.dialogue
	if app.mode != ScreenMode.DIALOGUE or active == null or not active.has_source_page_controls:
		return false
	var prompt: bool = (not active.is_typing) and app.field_dialogue_delay_frames == 0 and \
		((not active.is_last_page) or app.field_dialogue_wait == DialogueWait.HELD_AB_WITH_DELAY or active.source_final_held_confirmation)
	if prompt:
		app.field_prompt_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
		var ticks := int(app.field_prompt_accumulator)
		app.field_prompt_accumulator -= float(ticks)
		app.field_prompt_ticks += ticks
	active.source_held_confirmation = prompt
	active.source_confirmation_ticks = app.field_prompt_ticks
	active.tick(delta_time)
	if app.mode != ScreenMode.DIALOGUE or app.dialogue != active:
		return true
	if tick_page_delay(app, active, delta_time) or active.is_typing:
		return true
	if active.instant_text:
		held &= fresh
	var last: bool = active.is_last_page
	var accepts: bool = DialogueWaitRulesScript.accepts(app.field_dialogue_wait, true, held, fresh) if last else (held & 0xC0) != 0
	active.source_held_confirmation = (not last) or app.field_dialogue_wait == DialogueWait.HELD_AB_WITH_DELAY or active.source_final_held_confirmation
	active.source_confirmation_ticks = app.field_prompt_ticks
	if not accepts:
		return true
	app.field_prompt_ticks = 0
	app.field_prompt_accumulator = 0.0
	if (not last) or DialogueWaitRulesScript.delays(app.field_dialogue_wait, true):
		confirm_page(app, active)
	else:
		active.source_held_confirmation = false
		active.continue_page()
	return true


static func configure_reference_field_dialogue(app, layout) -> void:
	if app.dialogue == null or layout == null:
		return
	# 原来结尾的空页有一次确认。自动交回事件时，把确认留在最后一句上。
	if layout.terminal_wait and app.dialogue.automatic_completion:
		app.dialogue.automatic_completion = false
		app.field_dialogue_wait = DialogueWait.HELD_AB_WITH_DELAY
	app.dialogue.source_record_window = true
	app.dialogue.set_source_page_continuations(layout.continue_pages)
	app.field_prompt_ticks = 0 if app.menu == null else app.menu.source_cursor_ticks
	app.field_prompt_accumulator = 0.0


static func say_reference_field(app, id: int, context, speaker: int, completed: Callable,
	wait: int = 0, automatic: bool = false) -> void:  # wait 默认 DialogueWait.Legacy(0)
	var source = app.database.dialogue(id)
	var visible: String = format_rom_text(app, source, context)
	var layout = app.database.reference_field_layout(id, visible)
	if app.battle != null and app.battle_controller != null and layout != null:
		app.opening_oath_scene = false
		app.menu = null
		app.dialogue = null
		app.mode = ScreenMode.BATTLE
		app.battle_controller.show_reference_message(id, layout, speaker, 1, wait, completed, automatic)
		return
	say(app, visible if layout == null else layout.text, speaker, completed, false, automatic, wait)
	configure_reference_field_dialogue(app, layout)


static func run_story_actions_then(app, actions: Array, completed: Callable) -> void:
	if app.story_actions_completed.is_valid():
		push_error("A story continuation is already active.")
		return
	if not completed.is_valid():
		push_error("ArgumentNullException: completed")
		return
	var pending: Array = app.story_queue.duplicate()
	app.story_queue.clear()
	app.story_actions_completed = func() -> void:
		for action in pending:
			app.story_queue.append(action)
		completed.call()
	queue_actions(app, actions)


static func queue_actions(app, actions) -> void:
	var prepared: Array = prepare_recruitment(app, actions)
	load(M_FIELD_TALK).remember_original_field_talk_actions(app, prepared)
	for action in prepared:
		app.story_queue.append(action)
	pump_actions(app)


static func prepend_actions(app, actions: Array) -> void:
	# actions（逐站点核对：ShowSourceYesNo/UpdateWait/ShowRomDialogueUsingWait/
	# TryOriginalStoryRecruit/TryOriginalStoryItem），void 签名忠实。
	actions = prepare_recruitment(app, actions)
	load(M_FIELD_TALK).remember_original_field_talk_actions(app, actions)
	for i in range(actions.size() - 1, -1, -1):
		app.story_queue.push_front(actions[i])


static func prepare_recruitment(app, actions) -> Array:
	var result: Array = []
	for action in actions:
		result.append(action)
	var simulated = GameStateScript.from_dict(app.state.to_dict())
	for action in result:
		if action.kind == CampaignActionKind.JOIN_PARTY and not simulated.owns_character(action.id):
			var recruit = simulated.recruit(action.id, app.database)
			if not recruit[0]:
				app.story_queue.clear()
				return [CampaignAction.new(CampaignActionKind.SHOW_DIALOGUE, 0x26)]
		elif action.kind == CampaignActionKind.REMOVE_PARTY:
			simulated.detach_story_member(action.id, action.value)
		elif action.kind == CampaignActionKind.REMOVE_FROM_FORMATION:
			simulated.formation.erase(action.id)
		elif action.kind == CampaignActionKind.REMOVE_PHYSICAL_SLOT:
			simulated.detach_physical_slot(action.id, true)
		elif action.kind == CampaignActionKind.TAKE_ITEM:
			if action.value == 1:
				simulated.remove_formation_item(action.id)
			elif action.value == 2:
				simulated.remove_physical_item_reverse(action.id)
			elif action.value == 3:
				simulated.remove_physical_item_at(action.x, action.y, action.id)
			else:
				simulated.remove_item(action.id)
		elif action.kind == CampaignActionKind.GIVE_ITEM and not simulated.give_item(action.id):
			app.story_queue.clear()
			return [CampaignAction.new(CampaignActionKind.SHOW_DIALOGUE, -1, 0, "已经拿不下了。")]
	return result


static func pump_actions(app) -> void:
	var pump := func() -> void: pump_actions(app)
	var finish := func() -> void: finish_story_actions(app)
	app.mode = ScreenMode.WORLD
	while app.story_queue.size() > 0:
		var action = app.story_queue.pop_front()
		if not load(M_FIELD_TALK).resume_original_field_talk_action(app, action):
			continue
		var kind: int = action.kind
		if kind == CampaignActionKind.SHOW_DIALOGUE:
			if action.text != null:
				say(app, action.text, -1, pump)
			else:
				show_rom_dialogue_using_wait(app, action.id,
					action.value if action.value > 0 else night_dialogue_wait(action.id), action.dialogue_speaker_id)
			return
		elif kind == CampaignActionKind.GIVE_GOLD:
			app.state.gold = (app.state.gold + action.value) & 0xFFFFFF
			continue
		elif kind == CampaignActionKind.GIVE_FOOD:
			app.state.food = (app.state.food + action.value) & 0xFFFFFF
			continue
		elif kind == CampaignActionKind.JOIN_PARTY:
			if not join_party(app, action.id):
				app.story_queue.clear()
				say(app, "无法加入队伍。", -1, finish)
				return
			continue
		elif kind == CampaignActionKind.TRY_JOIN_PARTY:
			try_original_story_recruit(app, action)
			return
		elif kind == CampaignActionKind.TRY_GIVE_ITEM:
			try_original_story_item(app, action)
			return
		elif kind == CampaignActionKind.RETAIN_NPC_DIALOGUE:
			app.world_actors.retain_interaction(action.place, action.id, action.value)
			continue
		elif kind == CampaignActionKind.REMOVE_PARTY:
			app.state.detach_story_member(action.id, action.value)
			GameProgression.recalculate_strategy_capacity(app)
			continue
		elif kind == CampaignActionKind.REMOVE_FROM_FORMATION:
			var remove_index: int = app.state.formation.find(action.id)
			if remove_index >= 0:
				app.state.formation.remove_at(remove_index)
				app.state.clear_map_formation()
				GameProgression.recalculate_strategy_capacity(app)
			continue
		elif kind == CampaignActionKind.REMOVE_PHYSICAL_SLOT:
			app.state.detach_physical_slot(action.id, true)
			GameProgression.recalculate_strategy_capacity(app)
			continue
		elif kind == CampaignActionKind.RECOVER_LIVING_PARTY:
			var revived = app.state.member(action.id)
			if revived != null and not app.state.is_alive(revived):
				revived.soldiers = revived.maximum_soldiers
				revived.zero_soldier_alive = false
				if app.state.strategist_id == revived.id:
					app.state.strategist_id = -1
			app.state.restore_living_party_soldiers()
			load(M_PROGRESSION).recalculate_strategy_capacity(app)
			continue
		elif kind == CampaignActionKind.SET_EXPERIENCE:
			if action.value < 0 and app.state.level >= ProgressionScript.MAXIMUM_LEVEL:
				continue
			var awarded_experience: int = maxi(app.state.experience, ProgressionScript.next_level_experience(app.state.level)) if action.value < 0 else action.value
			load(M_PROGRESSION).apply_experience_total(app, awarded_experience, pump)
			return
		elif kind == CampaignActionKind.GIVE_ITEM:
			app.current_item = action.id
			if not app.state.give_item(action.id):
				app.story_queue.clear()
				say(app, "行囊已满，腾出空位再来领取吧。", -1, finish)
				return
			continue
		elif kind == CampaignActionKind.TAKE_ITEM:
			if action.value == 1:
				app.state.remove_formation_item(action.id)
			elif action.value == 2:
				app.state.remove_physical_item_reverse(action.id)
			elif action.value == 3:
				app.state.remove_physical_item_at(action.x, action.y, action.id)
			else:
				app.state.remove_item(action.id)
			continue
		elif kind == CampaignActionKind.SET_FLAG:
			app.state.set_flag(action.id, action.value != 0)
			if action.value != 0 and action.id >= 0x30000 and action.id < 0x30800:
				@warning_ignore("integer_division")
				app.world_actors.hide_actor((action.id - 0x30000) / 16, (action.id - 0x30000) % 16)
			if action.id >= 0x6570 and action.id < 0x6670:
				app.state.map_variants[action.id - 0x6570] = action.value
			continue
		elif kind == CampaignActionKind.SET_CHAPTER:
			app.state.story_phase = action.value + 1
			continue
		elif kind == CampaignActionKind.START_BATTLE:
			load(M_FIELD_TALK).transfer_original_field_talk_to_battle(app)
			load(M_YUAN_SHANG17).start_story_battle(app, action.id, action.value)
			return
		elif kind == CampaignActionKind.YUAN_SHANG_DEPARTURE:
			load(M_FIELD_TALK).release_field_talk(app)
			load(M_YUAN_SHANG17).start_yuan_shang_departure(app)
			return
		elif kind == CampaignActionKind.KONG_MING_PATIENT_WAIT:
			load(M_KONG_MING).start_original_kong_ming_wait(app, action)
			return
		elif kind == CampaignActionKind.KONG_MING_WAKE:
			load(M_KONG_MING).show_original_kong_ming_thanks(app, action.id)
			return
		elif kind == CampaignActionKind.KONG_MING_RETURN_WAIT:
			load(M_KONG_MING).start_original_kong_ming_return_wait(app)
			return
		elif kind == CampaignActionKind.ZHOU_CANG_PASSAGE:
			load(M_ZHOU_CANG).start_original_zhou_cang_passage(app)
			return
		elif kind == CampaignActionKind.OPEN_SHOP:
			load(M_MENUS).show_shop(app, action.id, action.value)
			return
		elif kind == CampaignActionKind.OPEN_ROSTER:
			load(M_ROSTER).show_roster_officer(app, pump)
			return
		elif kind == CampaignActionKind.OPEN_RECORD_OFFICER:
			load(M_RECORD_OFFICER).show_record_officer(app)
			return
		elif kind == CampaignActionKind.OPEN_BOHAI_BRIDGE_PASS:
			load(M_BOHAI).start_original_bohai_bridge_pass(app)
			return
		elif kind == CampaignActionKind.NPC_EXIT:
			load(M_SCRIPTED_NPC_MOTION).start_original_npc_exit(app, action)
			return
		elif kind == CampaignActionKind.FLOOD_PLAN:
			load(M_FLOOD_PLAN).start_original_flood_plan(app)
			return
		elif kind == CampaignActionKind.FIELD_QUAKE:
			load(M_FIELD_QUAKE).start_original_field_quake(app, action)
			return
		elif kind == CampaignActionKind.SILVER_KEY:
			load(M_FIELD_QUAKE).start_original_silver_key(app, action)
			return
		elif kind == CampaignActionKind.GUAN_ZHANG_DEPARTURE:
			load(M_GUAN_ZHANG).start_original_guan_zhang_departure(app)
			return
		elif kind == CampaignActionKind.INN:
			load(M_MENUS).show_inn(app, action.value)
			return
		elif kind == CampaignActionKind.HEAL_PARTY:
			if action.value == 2:
				app.state.prepare_story_recovery()
			elif action.value == 1:
				app.state.prepare_story_recovery()
				app.state.restore_living_party_soldiers()
			else:
				app.state.heal_party()
			GameProgression.recalculate_strategy_capacity(app)
			continue
		elif kind == CampaignActionKind.SCALE_PARTY_SOLDIERS:
			for member in app.state.party:
				@warning_ignore("integer_division")
				member.soldiers = maxi(0, member.soldiers * action.value / maxi(1, action.id))
				member.zero_soldier_alive = false
			GameProgression.recalculate_strategy_capacity(app)
			continue
		elif kind == CampaignActionKind.NIGHT_REST:
			load(M_NIGHT_AMBUSH).start_night_rest(app)
			return
		elif kind == CampaignActionKind.NIGHT_BATTLE_REDRAW:
			load(M_NIGHT_AMBUSH).start_night_battle_redraw(app)
			return
		elif kind == CampaignActionKind.NIGHT_VICTORY_POSITION:
			load(M_NIGHT_AMBUSH).position_night_victory(app)
			return
		elif kind == CampaignActionKind.NIGHT_VICTORY_STEP:
			load(M_NIGHT_AMBUSH).start_night_victory_step(app)
			return
		elif kind == CampaignActionKind.INCREMENT_CITY_BYTE:
			NightAmbushRulesScript.increment_city_byte(app.state, action.id)
			continue
		elif kind == CampaignActionKind.SET_RETURN_POINT:
			var return_point = GameStateScript.WorldReturn.new()
			return_point.x = action.x
			return_point.y = action.y
			return_point.place = action.id
			return_point.direction = action.value
			if app.state.returns.size() == 0:
				app.state.returns.append(return_point)
			else:
				app.state.returns[app.state.returns.size() - 1] = return_point
			continue
		elif kind == CampaignActionKind.SAVE:
			load(M_MENUS).show_save_slots(app, pump)
			return
		elif kind == CampaignActionKind.TELEPORT:
			# A source scene-changing callback transfers its
			# remaining actions, not a cancelled old-NPC queue.
			load(M_FIELD_TALK).release_field_talk(app)
			app.state.x = action.x
			app.state.y = action.y
			app.state.place = action.place
			app.reset_world_visuals()  # core 本体方法（stubs_RTC.md §B）
			continue
		elif kind == CampaignActionKind.WAIT_FRAMES:
			app.wait_remaining = float(action.value) / 60.0
			app.wait_interrupt = action.id
			app.wait_complete = action.complete_callback
			app.mode = ScreenMode.WAITING
			return
		elif kind == CampaignActionKind.WAIT_DIALOGUE_INPUT:
			if app.battle != null and app.battle_controller != null:
				app.battle_controller.wait_source_message(pump)
				return
			if not load(M_FIELD_TALK).wait_original_field_talk_body(app, pump,
					action.value if action.value > 0 else DialogueWait.HELD_AB_WITH_DELAY):
				push_error("The source D456 action requires its already printed field body.")
			return
		elif kind == CampaignActionKind.TIMED_DIALOGUE_INPUT:
			load(M_FIELD_TALK).start_timed_original_field_talk_input(app, action)
			return
		elif kind == CampaignActionKind.PROMPT_YES_NO:
			var yes: int = action.id
			var no: int = action.value
			show_source_yes_no(app, yes, no)
			return
		elif kind == CampaignActionKind.UNHANDLED:
			if not app.unhandled_callbacks.has(action.id):
				app.unhandled_callbacks[action.id] = true
				push_warning("Unported native campaign callback $" + ("%04X" % action.id) + ": " + str(action.text))
			continue
	finish_story_actions(app)


static func show_source_yes_no(app, yes: int, no: int) -> void:
	var previous = app.dialogue
	var kong_ming := load(M_KONG_MING)
	var kong_ming_question: bool = kong_ming.is_original_kong_ming_question(app, yes, no)
	if kong_ming_question:
		kong_ming.capture_original_kong_ming_caller(app)
	var kong_ming_question_generation: int = app.kong_ming_generation
	var answer := func(callback: int) -> void:
		if kong_ming_question and not kong_ming.retain_original_kong_ming_answer(app, kong_ming_question_generation):
			return
		if app.menu != null:
			app.menu.retain_source_cursor()
		if kong_ming_question:
			kong_ming.prepend_original_kong_ming_actions(app, app.campaign.resolve_callback(callback, app.state))
		else:
			prepend_actions(app, app.campaign.resolve_callback(callback, app.state))
		pump_actions(app)
	show_field_confirmation(app, previous, func() -> void: answer.call(yes), func() -> void: answer.call(no))
	if kong_ming_question:
		kong_ming.configure_original_kong_ming_question(app, previous)


static func show_field_confirmation(app, previous, yes: Callable, no: Callable) -> void:
	var menus = load(M_MENUS)
	var back_value = no
	menus.show_menu(app, "", [
		MenuEntry.new(menus.ui(app, "yes", "是"), yes), MenuEntry.new("否", no)
	], back_value)
	menus.configure_confirmation_menu(app)
	app.menu.retain_during_dialogue = true
	app.menu.dialogue_backdrop = previous
	app.menu.background_draw = func(target, painter) -> void:
		if app.mode == ScreenMode.MENU and previous != null:
			previous.draw(target, painter, app.clock)


static func finish_story_actions(app) -> void:
	app.speaker_id = -1
	app.talking_npc_local_x = null
	var completed: Callable = app.story_actions_completed
	app.story_actions_completed = Callable()
	if completed.is_valid():
		completed.call()
		return
	load(M_FIELD_TALK).resume_original_field_talk_at_queue_end(app)
	if load(M_FIELD_TALK).finish_original_field_talk(app):
		return
	app.return_to_world()  # core 本体方法（stubs_RTC.md §B）


static func update_wait(app, interrupted: bool) -> void:
	if interrupted and app.wait_interrupt != 0:
		var callback: int = app.wait_interrupt
		app.wait_interrupt = 0
		app.wait_complete = 0
		prepend_actions(app, app.campaign.resolve_callback(callback, app.state))
		pump_actions(app)
		return
	app.wait_remaining -= app.frame_elapsed  # core 本体静态属性 → app 属性（stubs_RTC.md §B）
	if app.wait_remaining <= 0:
		if app.wait_complete != 0:
			var complete: int = app.wait_complete
			app.wait_complete = 0
			prepend_actions(app, app.campaign.resolve_callback(complete, app.state))
		pump_actions(app)


static func show_rom_dialogue(app, id: int) -> void:
	show_rom_dialogue_using_wait(app, id, night_dialogue_wait(id))


static func show_rom_dialogue_using_wait(app, id: int, wait: int, dialogue_speaker_id: int = -1) -> void:
	# Fixed48's release line returns through B05D/D442, independently
	# of the automatic first-enemy-round passage result.
	if id == 0x15F:
		wait = DialogueWait.FRESH_FIELD_BUTTON
	#071's inline9E65 opens the source record-officer menu as its
	#last glyph completes.073/077 own the eventual finalD442 wait.
	if id == 0x071:
		wait = DialogueWait.AUTOMATIC
	var source = app.database.dialogue(id)
	if source == null:
		push_warning("Missing dialogue ID " + ("%03X" % id))
		pump_actions(app)
		return
	wait = load(M_YUAN_SHANG_RULES).dialogue_wait(source, wait)
	var kong_ming := load(M_KONG_MING)
	if load(M_ZHOU_CANG).try_show_original_zhou_cang_intro(app, source):
		return
	if kong_ming.try_start_original_kong_ming_entry(app, source):
		return
	if kong_ming.show_original_kong_ming_body(app, source):
		return
	if kong_ming.is_original_kong_ming_ui_owner(app):
		wait = DialogueWait.AUTOMATIC
	var bohai = load(M_BOHAI)
	var bohai_talk: bool = bohai.prepare_original_bohai_bridge_talk(app, id)
	if bohai_talk:
		load(M_FIELD_TALK).release_field_talk(app)
	var bohai_generation: int = app.bohai_bridge_generation
	if bohai_talk:
		wait = DialogueWait.AUTOMATIC
	# Only the actual8095 Talk caller owns this automatic return.
	# Scripted/battle messages retain their explicit wait contracts.
	if load(M_FIELD_TALK).is_original_field_talk_owner(app) and wait != DialogueWait.HELD_AB_WITH_DELAY and wait != DialogueWait.FRESH_AB:
		wait = DialogueWait.AUTOMATIC
	var reference_ending: bool = id == 0x2F6 and app.database.has_reference_ending_tail
	var context = create_rom_dialogue_context(app, id)
	if dialogue_speaker_id >= 0:
		context.speaker_id = dialogue_speaker_id
	var visible: String = format_rom_text(app, source, context)
	var layout = app.database.reference_field_layout(id, visible)
	visible = load(M_RECORDS).apply_original_record_paragraph_indent(app, id, visible) if layout == null else layout.text
	if id == 0x071:
		load(M_RECORD_OFFICER).capture_record_officer_caller(app)
	var completed := func() -> void:
		if bohai_talk and not bohai.is_original_bohai_bridge_owner(app, bohai_generation):
			return
		if reference_ending:
			load(M_ENDING).begin_original_ending(app)
			return
		var next: Array = []
		if source.callbacks != null:
			for callback in source.callbacks:
				next.append_array(app.campaign.resolve_callback(callback.address, app.state))
		next.append_array(app.campaign.dialogue_finished(id, app.state))
		if bohai_talk:
			bohai.remember_original_bohai_bridge_actions(app, next)
		prepend_actions(app, next)
		pump_actions(app)
	# A callback-only D124 record invokes its F9 immediately; it has
	# no blank message page that needs another confirmation.
	if visible.length() == 0:
		completed.call()
		return
	if app.battle != null and app.battle_controller != null and layout != null:
		app.opening_oath_scene = false
		app.menu = null
		app.dialogue = null
		app.mode = ScreenMode.BATTLE
		app.battle_controller.show_reference_message(id, layout, context.speaker_id, 1, wait, completed, reference_ending)
		return
	say(app, visible, context.speaker_id, completed, id == 0x080, reference_ending, wait)
	configure_reference_field_dialogue(app, layout)
	if bohai_talk:
		bohai.retain_original_bohai_bridge_body(app)
	if id == 0x071 and app.dialogue != null:
		app.dialogue.source_record_window = true
	if kong_ming.is_original_kong_ming_ui_owner(app) and app.dialogue != null:
		app.dialogue.source_record_window = true


static func night_dialogue_wait(id: int) -> int:
	if id == 0x19F or id == 0x1A1:
		return DialogueWait.AUTOMATIC
	if id == 0x1A0 or id == 0x1A2:
		return DialogueWait.FRESH_AB
	return DialogueWait.LEGACY


static func create_rom_dialogue_context(app, dialogue_id: int):
	var pair = app.campaign.try_court_dialogue_name_index(dialogue_id, app.state)
	var name = app.database.name_table_value(pair[1]) if pair[0] else null
	var actor_id: int = app.state.formation[0] if app.state.formation.size() > 0 else -1
	var first_living_id: int = actor_id
	# D636 scans formation order for the first party status with bit 7 set.
	for member_id in app.state.formation:
		if not app.state.is_alive(app.state.member(member_id)):
			continue
		first_living_id = member_id
		break
	var context := RomTextContext.new()
	context.actor_id = actor_id
	context.secondary_id = first_living_id
	context.target_id = app.speaker_id
	context.speaker_id = app.speaker_id
	context.item_id = app.current_item
	context.talking_npc_local_x = app.talking_npc_local_x
	context.name_table_value = name
	return context


static func say(app, text, speaker: int, completed: Callable, opening_narration: bool = false,
	automatic_completion: bool = false, wait: int = 0) -> void:  # wait 默认 Legacy(0)
	app.opening_oath_scene = opening_narration
	if app.battle != null and app.battle_controller != null:
		app.menu = null
		app.dialogue = null
		app.mode = ScreenMode.BATTLE
		if wait == DialogueWait.FRESH_FIELD_BUTTON:
			app.battle_controller.show_field_wait_message(text, speaker, completed)
		else:
			app.battle_controller.show_message(text, speaker, completed)
		return
	var field_talk := load(M_FIELD_TALK)
	if field_talk.is_original_field_talk_owner(app) and wait != DialogueWait.HELD_AB_WITH_DELAY and wait != DialogueWait.FRESH_AB:
		wait = DialogueWait.AUTOMATIC
		automatic_completion = true
	if field_talk.is_original_field_talk_owner(app):
		var generation: int = app.field_talk_generation
		var continuation: Callable = completed
		completed = func() -> void:
			if generation == app.field_talk_generation and field_talk.is_original_field_talk_owner(app) and continuation.is_valid():
				continuation.call()
	app.field_dialogue_wait = wait
	app.field_dialogue_delay_frames = 0
	app.field_dialogue_delay_accumulator = 0.0
	var name = null
	if speaker >= 0:
		var character = app.database.character(speaker)
		name = null if character == null else character.name
	if name != null and name.begins_with("通用 NPC"):
		name = null
	var portrait: bool = not opening_narration and speaker >= 0 and app.art.character_portrait(speaker) != null
	app.dialogue = DialoguePanel.new(text, speaker, completed, app.text_formatter, portrait,
		func() -> void: app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.TEXT_GLYPH)),
		automatic_completion or wait == DialogueWait.AUTOMATIC, app.text_speed_raw)
	if GameplaySettings.instant_dialogue():
		app.dialogue.show_instantly()
	app.dialogue.speaker_name = name
	app.mode = ScreenMode.DIALOGUE
	field_talk.remember_original_field_talk_body(app)


static func try_original_story_recruit(app, action) -> void:
	var recruit = app.state.recruit(action.id, app.database)
	var joined: bool = recruit[0]
	var follow := func() -> void:
		var callback: int = action.complete_callback if joined else action.value
		if callback != 0:
			prepend_actions(app, app.campaign.resolve_callback(callback, app.state))
		pump_actions(app)
	if joined:
		if not recruit[1]:
			GameProgression.recalculate_strategy_capacity(app)
		if action.place >= 0 and action.x >= 0:
			app.world_actors.hide_actor(action.place, action.x)
		follow.call()
	else:
		say_reference_field(app, 0x026, RomTextContext.new(), app.speaker_id, follow, DialogueWait.AUTOMATIC, true)


static func try_original_story_item(app, action) -> void:
	app.current_item = action.id
	var given: bool = app.state.give_item(action.id)
	var follow := func() -> void:
		var callback: int = action.complete_callback if given else action.value
		if callback != 0:
			prepend_actions(app, app.campaign.resolve_callback(callback, app.state))
		pump_actions(app)
	if given:
		follow.call()
		return
	var show_full := func() -> void:
		say_reference_field(app, 0x008, create_rom_dialogue_context(app, 0x008), app.speaker_id, follow, DialogueWait.AUTOMATIC, true)
	if not load(M_FIELD_TALK).wait_original_field_talk_body(app, show_full):
		say_reference_field(app, 0x008, create_rom_dialogue_context(app, 0x008), app.speaker_id, follow, DialogueWait.FRESH_FIELD_BUTTON)


static func format_rom_text(app, source, context) -> String:
	if source == null:
		return "……"
	var visible: String = app.text_formatter.format(source, app.state, context)
	for diagnostic in app.text_formatter.diagnostics:
		push_warning(diagnostic.to_text())
	# Missing register context is visible as an unknown glyph, never a
	# fabricated zero value or a developer control token in the game UI.
	var regex := _developer_token()
	return regex.sub(visible, "？", true) if regex != null else visible


static func join_party(app, id: int) -> bool:
	if app.state.owns_character(id):
		return true
	var character = app.database.character(id)
	if character == null or character.npc_template:
		return false
	var recruit = app.state.recruit(id, app.database)
	if recruit[0] and not recruit[1]:
		GameProgression.recalculate_strategy_capacity(app)
		app.party_trail.reset(app.state)
	return recruit[0]
