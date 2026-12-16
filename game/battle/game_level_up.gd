extends RefCounted
class_name GameLevelUp

const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const DialogueWait := DialogueWaitRulesScript.DialogueWait


static func run_level_ups(app, completed: Callable) -> void:
	if app.level_up_sequence != null:
		push_error("InvalidOperationException: A source level-up continuation is already active.")
		return
	if not completed.is_valid():
		push_error("ArgumentNullException: completed")
		return
	app.level_up_owner_state = app.state
	app.level_up_owner_battle = app.battle
	app.level_up_completed = completed
	app.level_up_messages = 0
	app.level_up_sequence = LevelUpSequence.new(app.database, app.state)
	app.level_up_generation += 1
	advance_original_level_up(app)


static func owns_original_level_up(app) -> bool:
	return app.level_up_sequence != null and app.state == app.level_up_owner_state \
		and app.battle == app.level_up_owner_battle


static func set_original_level_up_prompt(app, active: bool, ticks: int = 0) -> void:
	if app.battle_controller != null:
		app.battle_controller.presentation.source_held_confirmation = active
		app.battle_controller.presentation.source_confirmation_ticks = ticks
	if app.dialogue != null:
		app.dialogue.source_held_confirmation = active
		app.dialogue.source_confirmation_ticks = ticks


static func _message_text(app, step) -> String:
	var context := RomTextContext.new()
	context.actor_id = step.actor_id
	context.secondary_id = step.actor_id
	context.target_id = step.actor_id
	context.tactic_id = step.tactic_id
	context.amount = step.amount
	var text := GameDialogue.format_rom_text(app, app.database.dialogue(step.dialogue_id), context)
	if step.dialogue_id == 0x02C:
		text += GameDialogue.format_rom_text(app, app.database.dialogue(0x02D), context)
	return text


## 按原顺序执行同一级的成长和习得，只把段与段之间的确认合并到本级末尾。
static func _show_level_report(app, title: String, next: Callable) -> void:
	var lines := PackedStringArray([title])
	while true:
		var step = app.level_up_sequence.next(true)
		if step.kind == LevelUpSequence.LevelUpStepKind.LEVEL_END:
			break
		if step.kind == LevelUpSequence.LevelUpStepKind.MESSAGE:
			lines.append(_message_text(app, step))
	app.level_up_messages += lines.size()
	app.level_up_message = true
	if app.battle != null and app.battle_controller != null:
		GameBattleSurrender.show_source_aftermath_message(app, "\n".join(lines), next, false, 0x02A)
		return
	# 野外由普通对话框按实际行宽分页。
	var text := "".join(lines)
	GameDialogue.say(app, text, -1, next, false, false, DialogueWait.FRESH_AB)
	GameDialogue.configure_reference_field_dialogue(app, FieldTextLayout.from_revised(text, false))


static func advance_original_level_up(app) -> void:
	if not owns_original_level_up(app):
		cancel_original_level_ups(app)
		return
	var generation: int = app.level_up_generation
	set_original_level_up_prompt(app, false)
	while owns_original_level_up(app):
		app.level_up_step = app.level_up_sequence.next()
		# 连升时序列会先检查下一级。等该级正文出现，再同步左侧的历练数字。
		if app.battle_controller != null and app.battle_controller.presentation.post_victory_summary \
				and (app.level_up_step.kind == LevelUpSequence.LevelUpStepKind.MESSAGE \
				or not app.database.revised_dialogues.has(0x02A)):
			app.battle_controller.presentation.summary_level = app.state.level
		if app.level_up_step.kind == LevelUpSequence.LevelUpStepKind.COMPLETE:
			var completed: Callable = app.level_up_completed
			app.level_up_sequence = null
			app.level_up_step = null
			app.level_up_completed = null
			app.level_up_owner_state = null
			app.level_up_owner_battle = null
			app.recalculate_strategy_capacity()
			completed.call()
			return
		if app.level_up_step.kind == LevelUpSequence.LevelUpStepKind.MUSIC:
			if app.audio_player != null:
				app.audio_player.jingle(app.level_up_step.music_id)
			continue
		if app.level_up_step.kind == LevelUpSequence.LevelUpStepKind.HELD_AB_WAIT:
			# 野外升级由报告末尾确认，不再对空窗口或上一级已确认的文字重复提问。
			if app.battle == null and app.database.revised_dialogues.has(0x02A):
				continue
			app.level_up_wait_accepted = false
			app.level_up_wait_frames = 0
			app.level_up_wait_accumulator = 0.0
			app.level_up_prompt_accumulator = 0.0
			app.menu = null
			if app.battle != null:
				app.mode = ScreenMode.BATTLE
			else:
				if app.dialogue == null:
					GameDialogue.say(app, "", -1, func() -> void: pass, false, false, DialogueWait.AUTOMATIC)
				app.dialogue.source_record_window = true
				app.mode = ScreenMode.DIALOGUE
			set_original_level_up_prompt(app, true, app.level_up_prompt_ticks)
			return
		var message_step = app.level_up_step
		var text := _message_text(app, message_step)
		var next := func() -> void:
			if generation != app.level_up_generation or not owns_original_level_up(app) \
					or app.level_up_step != message_step:
				return
			app.level_up_message = false
			advance_original_level_up(app)
		if message_step.dialogue_id == 0x02A and app.database.revised_dialogues.has(0x02A):
			_show_level_report(app, text, next)
			return
		if app.battle != null and app.battle_controller != null:
			# The existing aftermath ticker owns typing. Only this
			# sequence owns the explicit B582 D456 boundaries.
			var aftermath_generation: int = app.surrender_generation
			app.source_aftermath_message = true
			app.level_up_message = true
			app.source_aftermath_page_delay = 0
			app.source_aftermath_page_accumulator = 0.0
			app.menu = null
			app.dialogue = null
			app.mode = ScreenMode.BATTLE
			var printed := func() -> void:
				if generation != app.level_up_generation or aftermath_generation != app.surrender_generation \
						or not owns_original_level_up(app) or app.level_up_step != message_step \
						or not app.source_aftermath_message:
					return
				app.source_aftermath_message = false
				app.source_aftermath_page_delay = 0
				app.source_aftermath_page_accumulator = 0.0
				next.call()
			# A43B/C999 prepares a fresh text context; D229 clears
			# the old reward only when the first D10D text starts.
			# Later fragments preserve the source message window.
			if app.level_up_messages == 0:
				app.level_up_messages += 1
				app.battle_controller.show_scripted_message(text, -1, 0, false, false, printed)
				app.battle_controller.presentation.source_aftermath_window = true
			else:
				app.level_up_messages += 1
				app.battle_controller.append_source_level_up_message(text, -1, 0, printed)
		else:
			var prefix: String = "" if app.dialogue == null else revealed_level_up_suffix(app.dialogue.current)
			var retained: String = "" if prefix.length() == 0 else prefix + "\n"
			GameDialogue.say(app, retained + text, -1, next, false, true, DialogueWait.AUTOMATIC)
			app.dialogue.source_record_window = true
			app.dialogue.reveal_source_prefix(retained.length())
			app.level_up_message = true
		return


static func revealed_level_up_suffix(text: String) -> String:
	var lines: PackedStringArray = (text if text != null else "").split("\n")
	var first: int = maxi(0, lines.size() - 3)
	var tail := PackedStringArray()
	for i in range(first, lines.size()):
		tail.append(lines[i])
	return "\n".join(tail)


static func update_original_level_ups(app, delta_time: float) -> bool:
	if app.level_up_sequence == null:
		return false
	if not owns_original_level_up(app):
		cancel_original_level_ups(app)
		return false
	if app.level_up_step == null \
			or app.level_up_step.kind != LevelUpSequence.LevelUpStepKind.HELD_AB_WAIT:
		return false
	var frames: float = minf(0.25, maxf(0.0, delta_time)) * 60.0
	if not app.level_up_wait_accepted:
		var instant := GameplaySettings.instant_dialogue()
		var buttons: int = app.fresh_dialogue_buttons if instant else app.held_dialogue_buttons
		# 连续升级时，上一级的最后一页和下一级的第一页之间也允许长按翻页。
		if instant and app.level_up_messages > 0 and app.battle_controller != null:
			buttons |= app.battle_controller.page_hold.repeat_button(delta_time, app.held_dialogue_buttons)
		if (buttons & DialogueWaitRulesScript.AB_MASK) != 0:
			app.level_up_wait_accepted = true
			app.level_up_wait_frames = 0 if instant else DialogueWaitRulesScript.CONFIRMATION_FRAMES
			# D35D resets5D whenAB is recognized, not atD456 entry.
			app.level_up_prompt_ticks = 0
			app.level_up_prompt_accumulator = 0.0
			app.level_up_wait_accumulator = 0.0
			set_original_level_up_prompt(app, false)
			if app.audio_player != null:
				app.audio_player.effect(DialogueWaitRulesScript.CONFIRMATION_EFFECT)
			if instant:
				advance_original_level_up(app)
		else:
			app.level_up_prompt_accumulator += frames
			var ticks: int = int(app.level_up_prompt_accumulator)
			app.level_up_prompt_accumulator -= float(ticks)
			app.level_up_prompt_ticks += ticks
			set_original_level_up_prompt(app, true, app.level_up_prompt_ticks)
		return true
	app.level_up_wait_accumulator += frames
	var elapsed: int = int(app.level_up_wait_accumulator)
	app.level_up_wait_accumulator -= float(elapsed)
	app.level_up_wait_frames = maxi(0, app.level_up_wait_frames - elapsed)
	if app.level_up_wait_frames == 0:
		advance_original_level_up(app)
	return true


static func cancel_original_level_ups(app) -> void:
	app.level_up_generation += 1
	set_original_level_up_prompt(app, false)
	if app.level_up_message:
		app.source_aftermath_message = false
		app.source_aftermath_page_delay = 0
		app.source_aftermath_page_accumulator = 0.0
	app.level_up_sequence = null
	app.level_up_step = null
	app.level_up_completed = Callable()
	app.level_up_owner_state = null
	app.level_up_owner_battle = null
	app.level_up_wait_frames = 0
	app.level_up_prompt_ticks = 0
	app.level_up_messages = 0
	app.level_up_wait_accumulator = 0.0
	app.level_up_prompt_accumulator = 0.0
	app.level_up_wait_accepted = false
	app.level_up_message = false
