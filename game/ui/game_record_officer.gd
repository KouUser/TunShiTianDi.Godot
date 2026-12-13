extends RefCounted
class_name GameRecordOfficer

## 源: void ClearRecordOfficerCaller()
static func clear_record_officer_caller(app) -> void:
	if app.record_officer_caller_menu != null:
		app.record_officer_caller_menu.retain_during_dialogue = app.record_officer_caller_previous_retain
		app.record_officer_caller_menu.content_draw = app.record_officer_caller_previous_content
	app.record_officer_caller_menu = null
	app.record_officer_caller_rows = null
	app.record_officer_caller_previous_content = Callable()


## 源: void CaptureRecordOfficerCaller()
static func capture_record_officer_caller(app) -> void:
	var caller = app.menu
	var uses_fc_layout: bool = caller != null and caller.fc_layout and caller.x == 177 \
			and caller.y == 17 and caller.width == 62 and caller.height == 94 \
			and caller.entries.size() == 5
	if uses_fc_layout and caller == app.record_officer_caller_menu:
		return
	clear_record_officer_caller(app)
	if uses_fc_layout:
		app.record_officer_caller_menu = caller
		app.record_officer_caller_previous_retain = caller.retain_during_dialogue
		app.record_officer_caller_previous_content = caller.content_draw
		var rows: Array = []
		for i in range(caller.entries.size()):
			rows.append(caller.entries[i].menu_label)
		app.record_officer_caller_rows = rows
		caller.retain_during_dialogue = true
		caller.content_draw = func(target, painter, _panel: MenuPanel) -> void:
			draw_record_officer_caller(app, target, painter)


static func draw_record_officer_caller(app, target, painter) -> void:
	var caller = app.record_officer_caller_menu
	if caller == null:
		return
	_draw_surrender_menu(target, painter, app.record_officer_caller_rows, caller.x, caller.y, caller.width,
			caller.selection)


## 源: void UpdateRecordOfficerCursor(float deltaTime)
static func update_record_officer_cursor(app, delta_time: float) -> void:
	if app.mode != ScreenMode.MENU or app.record_officer_retained_menu == null or app.record_officer_cursor_retained \
			or app.menu != app.record_officer_retained_menu:
		return
	app.record_officer_cursor_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
	var ticks: int = int(app.record_officer_cursor_accumulator)
	app.record_officer_cursor_accumulator -= ticks
	app.record_officer_cursor_ticks += ticks


static func draw_record_officer_window(app, target, painter, owner, confirmation: bool) -> void:
	var show_cursor: bool = app.record_officer_cursor_retained or (app.record_officer_cursor_ticks & 16) == 0
	if confirmation:
		app.draw_reference_confirmation(target, owner, owner.selection if show_cursor else -1)
		return
	UiSkin.frame(target, Rect2i(owner.x, owner.y, owner.width, owner.height))
	for row in range(owner.entries.size()):
		UiSkin.choice_row(target, owner.entries[row].menu_label,
				Rect2i(owner.x + 2, owner.y + 7 + row * 16, owner.width - 4, 16),
				10, show_cursor and row == owner.selection)


## 源: void ConfigureRecordOfficerWindow(bool confirmation)
static func configure_record_officer_window(app, confirmation: bool) -> void:
	if confirmation:
		app.configure_confirmation_menu()
	else:
		app.configure_menu(177, 145, 62, 2)
	var owner = app.menu
	owner.retain_during_dialogue = true
	owner.dialogue_backdrop = app.dialogue
	owner.background_draw = func(target, painter) -> void: draw_record_officer_dialogue_backdrop(app, target, painter)
	owner.content_draw = func(target, painter, panel: MenuPanel) -> void:
		draw_record_officer_window(app, target, painter, panel, confirmation)
	app.record_officer_retained_menu = owner
	app.record_officer_cursor_ticks = 0
	app.record_officer_cursor_accumulator = 0
	app.record_officer_cursor_retained = false


## 源: void ShowRecordOfficerChoice(List<MenuEntry> entries, Action back, bool confirmation = false)
static func show_record_officer_choice(app, entries: Array, back: Callable, confirmation: bool = false) -> void:
	var generation: int = app.record_officer_generation
	app.record_officer_menu_epoch += 1
	var epoch: int = app.record_officer_menu_epoch
	var owner := MenuPanel.new("", [], Callable())
	var owner_id := owner.get_instance_id()
	var guarded := func(next: Callable) -> Callable:
		return func() -> void:
			if generation != app.record_officer_generation or epoch != app.record_officer_menu_epoch \
					or app.menu == null or app.menu.get_instance_id() != owner_id:
				return
			app.record_officer_menu_epoch += 1
			app.record_officer_cursor_retained = true
			next.call()
	var guarded_entries: Array = []
	for entry in entries:
		guarded_entries.append(MenuEntry.new(entry.menu_label, guarded.call(entry.selected)))
	owner.entries = guarded_entries
	owner.back = guarded.call(back)
	app.menu = owner
	app.mode = ScreenMode.MENU
	configure_record_officer_window(app, confirmation)


## 源: void FinishRecordOfficerMessages()
static func finish_record_officer_messages(app) -> void:
	app.menu = null
	app.record_officer_retained_menu = null
	clear_record_officer_caller(app)
	app.pump_actions()


## 源: void ShowRecordOfficer()
static func show_record_officer(app) -> void:
	app.release_field_talk()
	app.record_officer_generation += 1
	app.record_officer_retained_menu = null
	var entries: Array = [
		MenuEntry.new(app.ui("save", "存档"), func() -> void: show_record_officer_save_prompt(app)),
		MenuEntry.new(app.ui("call", "呼叫"), func() -> void: call_court_officer(app)),
	]
	show_record_officer_choice(app, entries,
			func() -> void: record_officer_say(app, 0x077), false)


static func draw_record_officer_dialogue_backdrop(app, target, painter) -> void:
	draw_record_officer_caller(app, target, painter)
	if app.dialogue == null:
		return
	var previous: String = target.draw_layer
	target.draw_layer = "Dialogue"
	app.dialogue.draw(target, painter, app.clock)
	target.draw_layer = previous


# 只有确认存档和朝廷到达还有后续步骤。其它消息结束后统一释放窗口并恢复剧情队列。
static func _after_message(app, next: Callable = Callable()) -> Callable:
	var generation: int = app.record_officer_generation
	return func() -> void:
		if generation != app.record_officer_generation:
			return
		if next.is_valid():
			next.call()
		else:
			finish_record_officer_messages(app)


static func record_officer_say(app, dialogue_id: int, completed: Callable = Callable()) -> void:
	var retained = app.record_officer_retained_menu
	app.menu = null
	# All terminal9E65 branches return throughC4A6/D43C/D442.
	# Only072 opens02 and075 precedes the arrival fade automatically.
	var automatic: int = DialogueWaitRules.DialogueWait.AUTOMATIC
	var wait: int = automatic if dialogue_id == 0x072 or dialogue_id == 0x075 \
			else DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON
	app.say_reference_field(dialogue_id, app.create_rom_dialogue_context(dialogue_id), app.speaker_id,
			_after_message(app, completed), wait, wait == automatic)
	if app.dialogue != null:
		app.dialogue.source_record_window = true
	if retained != null:
		retained.dialogue_backdrop = app.dialogue
		retained.background_draw = func(target, painter) -> void: draw_record_officer_dialogue_backdrop(app, target, painter)
		app.menu = retained


## 源: void ShowRecordOfficerSavePrompt()
static func show_record_officer_save_prompt(app) -> void:
	record_officer_say(app, 0x072, func() -> void:
		var entries: Array = [
			MenuEntry.new(app.ui("yes", "是"), func() -> void: save_at_record_officer(app)),
			MenuEntry.new("否", func() -> void: record_officer_say(app, 0x077)),
		]
		show_record_officer_choice(app, entries,
				func() -> void: record_officer_say(app, 0x077), true)
	)


## 源: void SaveAtRecordOfficer()
static func save_at_record_officer(app) -> void:
	app.record_officer_generation += 1
	var generation: int = app.record_officer_generation
	# atBlack 写入、completed 读取必须共用 1 元素盒（否则 completed 永远读到初值）。
	var saved: Array = [false]
	var err: Array = [""]
	var at_black := func() -> void:
		if generation != app.record_officer_generation:
			return
		var result: Array = app.record_directory().try_save(app.state, app.active_slot)
		saved[0] = result[0]
		err[0] = result[1]
		if saved[0]:
			app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.RECORD_SAVED))
	var completed := func() -> void:
		if generation != app.record_officer_generation:
			return
		if saved[0]:
			record_officer_say(app, 0x073)
		else:
			var message: String = "无法登录。" if err[0] == null or String(err[0]) == "" else String(err[0])
			app.say(message, app.speaker_id, _after_message(app), false, false,
					DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON)
			if app.dialogue != null:
				app.dialogue.source_record_window = true
			app.menu = app.record_officer_retained_menu
	start_record_officer_fade(app, completed, at_black)


## 源: void CallCourtOfficer()
static func call_court_officer(app) -> void:
	var call = CourtNoticeRules.project_call(app.state.story_phase, app.state.parent_place,
			CampaignRuntime.current_court(app.state), CampaignRuntime.pending_court(app.state),
			app.state.flag(CampaignContracts.CampaignFlags.story_bit(0x12)))
	if call.current_town_after_call != CampaignRuntime.current_court(app.state):
		for action in CampaignRuntime.relocate_court_actions(call.current_town_after_call):
			app.state.set_flag(action.id, action.value != 0)
	var arrival := func() -> void:
		start_record_officer_fade(app, func() -> void: record_officer_say(app, 0x076), Callable())
	record_officer_say(app, call.first_dialogue, arrival if call.requires_arrival_fade else Callable())


## 源: void StartRecordOfficerFade(Action completed, Action atBlack = null)
static func start_record_officer_fade(app, completed: Callable, at_black: Callable = Callable()) -> void:
	var generation: int = app.record_officer_generation
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	var stages: Array = []
	app.add_screen_fade(stages, true, false)
	var black := GameTransitions.VisualStage.new()
	black.frames = 60
	black.black = true
	black.enter = func() -> void:
		if generation != app.record_officer_generation:
			return
		var previous = app.dialogue
		app.menu = app.record_officer_retained_menu
		app.dialogue = null
		if app.menu != null:
			app.menu.dialogue_backdrop = previous
			app.menu.background_draw = func(target, painter) -> void:
				draw_record_officer_caller(app, target, painter)
				DialoguePanel.draw_field_frame(target)
		if at_black.is_valid():
			at_black.call()
		# 9E65 changes the destination court, not this clerk room's NPC
		# deployment. Liu Bei is projected when his palace is entered.
		app.capture_transition_destination(ScreenMode.WORLD if app.menu == null else ScreenMode.MENU)
	stages.append(black)
	app.add_screen_fade(stages, false, true)
	app.begin_visual_transition(stages, func() -> void:
		if generation != app.record_officer_generation:
			return
		app.mode = ScreenMode.WORLD
		completed.call()
	)


## BattleView 桩（scripts/presentation/original_battle_view.gd）只落了 ArmyReadoutLayer，
## BattleView.DrawSurrenderMenu(app 无关，静态)。
const DOCK_TEXT_SIZE: int = 9

static func _draw_surrender_menu(screen, art, rows: Array, x: int, y: int, width: int, selection: int) -> void:
	UiSkin.frame(screen, Rect2i(x, y, width, rows.size() * 16 + 14))
	for row in range(rows.size()):
		UiSkin.choice_row(screen, rows[row], Rect2i(x + 2, y + 7 + row * 16, width - 4, 16),
				DOCK_TEXT_SIZE, selection == row)


## 按装配契约经 `app.RecordDirectory()` 转发（见 archive/docs_generated/stubs_RTH.md），本模块不再重复实现。
