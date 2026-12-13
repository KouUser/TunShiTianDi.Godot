extends RefCounted
class_name GameRecords

class RecordWindow extends RefCounted:
	var template: int = 0
	var selection: int = 0
	var rows: Array = []      # string[]
	var slots = null          # int[] 或 null（摘要页才有槽位）
	var summary: bool = false
	var cursor: bool = false


## 源: internal RecordStore RecordDirectory()
static func record_directory(app):
	if app.record_store == null or not (app.record_backing == app.saves):
		app.record_backing = app.saves
		app.record_store = RecordStore.new(app.saves)
	return app.record_store


## 源: void EnterOriginalRecords()
static func enter_original_records(app) -> void:
	cancel_records(app)
	app.records_active = true
	app.records_accumulator = 0
	app.menu = null
	app.dialogue = null
	app.mode = ScreenMode.MENU
	var recovery: Array = record_directory(app).try_recover()
	if not recovery[0]:
		record_storage_error(app, recovery[1], app.restart_title)
		return
	show_original_records_main(app)


## 源: void CancelOriginalRecords()
static func cancel_records(app) -> void:
	app.records_generation += 1
	app.records_menu_epoch += 1
	app.record_officer_generation += 1
	app.record_officer_retained_menu = null
	app.clear_record_officer_caller()
	if app.records_menu != null and app.menu == app.records_menu:
		app.menu = null
	app.records_active = false
	app.records_menu = null
	app.records_window = null
	if app.records_retained != null:
		app.records_retained.clear()
	app.records_prompt = ""
	app.records_revealed = 0
	app.records_prompt_completed = Callable()
	app.records_accumulator = 0
	app.records_glyph_elapsed = 0
	app.records_pending_buttons = 0
	app.records_cursor_ticks = 0
	app.records_repeat_ticks = 0
	app.records_held_direction = -1
	app.records_source_slot = 0


## 源: void ClearOriginalRecordPage()
static func clear_original_record_page(app) -> void:
	app.records_menu = null
	app.records_window = null
	app.records_prompt = ""
	app.records_revealed = 0
	app.records_prompt_completed = Callable()


## 源: string OriginalRecordText(int id)
static func original_record_text(app, id: int) -> String:
	var text: String = app.format_rom_text(app.database.dialogue(id), RomTextContext.new())
	var layout = app.database.reference_field_layout(id, text)
	return text if layout == null else layout.text


## 源: void RecordPrompt(int id, Action completed)
static func record_prompt(app, id: int, completed: Callable) -> void:
	app.menu = null
	app.records_menu = null
	app.records_window = null
	app.records_prompt = "\n".join(FieldTextLayout.wrap_chinese(original_record_text(app, id), 14))
	app.records_revealed = 0
	app.records_glyph_elapsed = 0
	var generation: int = app.records_generation
	app.records_prompt_completed = func() -> void:
		if app.records_active and generation == app.records_generation:
			completed.call()
	app.mode = ScreenMode.MENU


## 源: void RecordStorageError(string error, Action back)
static func record_storage_error(app, error, back: Callable) -> void:
	clear_original_record_page(app)
	var message: String = "无法读取存档，原文件已保留。" if error == null or String(error) == "" else String(error)
	app.records_prompt = "\n".join(FieldTextLayout.wrap_chinese(message, 14))
	app.records_revealed = app.records_prompt.length()
	show_original_record_menu(app, 0x2A, [app.ui("yes", "是")], null, false, 0,
			func(index: int) -> void: back.call(), back, false)


## 源: void ShowOriginalRecordsMain()
static func show_original_records_main(app) -> void:
	clear_original_record_page(app)
	var directory = record_directory(app)
	var valid: int = directory.valid_mask
	var occupied: int = directory.occupied_mask
	if valid == 0 and occupied == 3:
		var error: String = "无法读取存档，原文件已保留。"
		for slot in range(1, 3):
			var info = directory.get_slot(slot)
			if info.kind == RecordRules.RecordSlotKind.UNREADABLE:
				if info.error != null and String(info.error) != "":
					error = String(info.error)
				break
		record_storage_error(app, error, app.restart_title)
		return
	# A damaged native file remains occupied without hiding a good
	# sibling slot or offering to overwrite the damaged artifact.
	var actions: Array = []
	if valid != 0 and occupied == 3:
		actions = [RecordRules.RecordAction.START,
			RecordRules.RecordAction.DELETE]
	elif valid == 0 and occupied != 0:
		actions = [RecordRules.RecordAction.CREATE]
	else:
		actions = RecordRules.main_actions(valid)
	var rows: Array = []
	for i in range(actions.size()):
		if actions[i] == RecordRules.RecordAction.START:
			rows.append("开始游戏")
		elif actions[i] == RecordRules.RecordAction.CREATE:
			rows.append("建立存档")
		elif actions[i] == RecordRules.RecordAction.DELETE:
			rows.append("删除存档")
		else:
			rows.append("复制存档")
	var choose := func(index: int) -> void:
		if actions[index] == RecordRules.RecordAction.START:
			show_original_record_start(app)
		elif actions[index] == RecordRules.RecordAction.CREATE:
			show_original_record_create(app)
		elif actions[index] == RecordRules.RecordAction.DELETE:
			show_original_record_delete(app)
		else:
			show_original_record_copy_source(app)
	# Main27 ignores the returned carry: source B executes its current
	# selection just like A. All following selectors own their Back.
	show_original_record_menu(app, 0x27, rows, null, false, 0, choose, Callable(), true)


## 源: void ShowOriginalRecordStart()
static func show_original_record_start(app) -> void:
	clear_original_record_page(app)
	var slots := func() -> void:
		show_original_record_slots(app, 0x28, record_directory(app).valid_mask, true, func(slot: int) -> void:
			app.records_source_slot = slot
			retain_original_record_window(app)
			show_original_record_speed(app)
		, func() -> void: show_original_records_main(app))
	record_prompt(app, 0x292, slots)


## 源: void ShowOriginalRecordSpeed()
static func show_original_record_speed(app) -> void:
	var speed = app.database.reference_menu(0x29)
	if speed == null:
		push_error("InvalidOperationException: Missing source record speed menu29.")
		return
	var rows: Array = record_literal_rows(speed.text)
	if rows.size() != 3:
		push_error("InvalidOperationException: Expected source fast/middle/slow rows.")
		return
	# 多行 lambda 作为调用实参时，GDScript 要求收尾回到语句缩进 → 先落成局部变量再传参。
	var choose := func(index: int) -> void:
		app.set_text_speed(RecordRules.raw_text_speed(index))
		var slot: int = app.records_source_slot
		var info = record_directory(app).get_slot(slot)
		app.active_slot = slot
		if info.kind == RecordRules.RecordSlotKind.ESTABLISHED_UNSTARTED:
			start_original_record_new_game(app)
			return
		if info.kind != RecordRules.RecordSlotKind.STARTED:
			record_storage_error(app, info.error, func() -> void: show_original_records_main(app))
			return
		app.load_record(slot)
	show_original_record_menu(app, 0x29, rows, null, false, RecordRules.DEFAULT_SPEED_SELECTION,
			choose, func() -> void: show_original_record_start(app), false)


## 源: void ShowOriginalRecordCreate()
static func show_original_record_create(app) -> void:
	clear_original_record_page(app)
	record_prompt(app, 0x294, func() -> void:
		show_original_record_slots(app, 0x2B, 3 ^ record_directory(app).occupied_mask, false, func(slot: int) -> void:
			var result: Array = record_directory(app).try_create(slot)
			if not result[0]:
				record_storage_error(app, result[1], func() -> void: show_original_records_main(app))
				return
			app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.RECORD_SAVED))
			show_original_records_main(app)
		, func() -> void: show_original_records_main(app))
	)


## 源: void ShowOriginalRecordDelete()
static func show_original_record_delete(app) -> void:
	clear_original_record_page(app)
	record_prompt(app, 0x295, func() -> void:
		show_original_record_slots(app, 0x28, record_directory(app).valid_mask, true, func(slot: int) -> void:
			app.records_source_slot = slot
			var summary = app.records_window
			clear_original_record_page(app)
			app.records_retained.append(summary)
			record_prompt(app, 0x296, func() -> void:
				var question = app.database.reference_menu(0x2A)
				# 多行 lambda 收尾缩进 → 先落成局部变量（同上）。
				var confirm := func(index: int) -> void:
					if index != 0:
						show_original_record_delete(app)
						return
					var result: Array = record_directory(app).try_delete_confirmed(app.records_source_slot)
					if not result[0]:
						record_storage_error(app, result[1], func() -> void: show_original_records_main(app))
						return
					show_original_records_main(app)
				show_original_record_menu(app, 0x2A, record_literal_rows(question.text), null, false, 0,
						confirm, func() -> void: show_original_record_delete(app), false)
			)
		, func() -> void: show_original_records_main(app))
	)


## 源: void ShowOriginalRecordCopySource()
static func show_original_record_copy_source(app) -> void:
	clear_original_record_page(app)
	record_prompt(app, 0x297, func() -> void:
		show_original_record_slots(app, 0x28, record_directory(app).valid_mask, true, func(slot: int) -> void:
			app.records_source_slot = slot
			show_original_record_copy_target(app)
		, func() -> void: show_original_records_main(app))
	)


## 源: void ShowOriginalRecordCopyTarget()
static func show_original_record_copy_target(app) -> void:
	var summary = app.records_window
	clear_original_record_page(app)
	if summary != null:
		app.records_retained.append(summary)
	record_prompt(app, 0x298, func() -> void:
		show_original_record_slots(app, 0x2C, 3 ^ record_directory(app).occupied_mask, false, func(slot: int) -> void:
			var result: Array = record_directory(app).try_copy(app.records_source_slot, slot)
			if not result[0]:
				record_storage_error(app, result[1], func() -> void: show_original_records_main(app))
				return
			app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.RECORD_SAVED))
			show_original_records_main(app)
		, func() -> void: show_original_record_copy_source(app))
	)


## 源: static string[] RecordLiteralRows(string text)
static func record_literal_rows(text) -> Array:
	var source: String = "" if text == null else String(text)
	return source.replace("\r", "").split("\n", false)


## 源: void ShowOriginalRecordSlots(int template, int mask, bool summary, Action<int> selected, Action back)
static func show_original_record_slots(app, template: int, mask: int, summary: bool, selected: Callable, back: Callable) -> void:
	var slots: Array = RecordRules.ui_slots(mask)
	var rows: Array = []
	for i in range(slots.size()):
		if summary:
			var level: int = record_directory(app).get_slot(int(slots[i])).display_level
			rows.append("%s   等级 %02d" % [slots[i], level])
		else:
			rows.append(str(slots[i]))
	if slots.is_empty():
		show_original_records_main(app)
		return
	show_original_record_menu(app, template, rows, slots, summary, 0,
			func(index: int) -> void: selected.call(int(slots[index])), back, false)


## 源: void ShowOriginalRecordMenu(int template, string[] rows, int[] slots, bool summary, int selection,
##                                Action<int> selected, Action back, bool mainCancel)
static func show_original_record_menu(app, template: int, rows: Array, slots, summary: bool,
		selection: int, selected: Callable, back: Callable, main_cancel: bool) -> void:
	var generation: int = app.records_generation
	app.records_menu_epoch += 1
	var epoch: int = app.records_menu_epoch
	var window := RecordWindow.new()
	window.template = template
	window.rows = rows
	window.slots = slots
	window.summary = summary
	window.selection = selection
	window.cursor = true
	var owner := MenuPanel.new("", [], Callable())
	var owner_id := owner.get_instance_id()
	var choose := func(index: int) -> void:
		if not app.records_active or generation != app.records_generation \
				or epoch != app.records_menu_epoch or app.menu == null or app.menu.get_instance_id() != owner_id:
			return
		# CDD7/CCA7 paints7A unconditionally when either A or B exits.
		window.selection = index
		window.cursor = true
		app.records_menu_epoch += 1
		app.records_window = window
		selected.call(index)
	var entries: Array = []
	for i in range(rows.size()):
		var index := i
		entries.append(MenuEntry.new(rows[i], func() -> void: choose.call(index)))
	var on_back := func() -> void:
		if not app.records_active or generation != app.records_generation \
				or epoch != app.records_menu_epoch or app.menu == null or app.menu.get_instance_id() != owner_id:
			return
		if main_cancel:
			choose.call(app.menu.selection)
			return
		app.records_menu_epoch += 1
		if back.is_valid():
			back.call()
	owner.entries = entries
	owner.back = on_back
	app.menu = owner
	app.records_menu = owner
	app.records_window = window
	app.mode = ScreenMode.MENU
	var header = app.database.reference_menu_header(template)
	if header == null or header.size() != 3:
		push_error("InvalidOperationException: Missing source record header%02X" % template)
		return
	app.configure_menu(((128 + header[1] * 16) & 255) + 1, ((112 + header[0] * 16) & 255) + 1,
			header[2] * 8 - 2, rows.size())
	app.menu.selection = selection
	# 8B76 entersCDB6 directly for29, retaining the previous5D phase.
	if template != 0x29:
		app.records_cursor_ticks = 0
		app.records_repeat_ticks = 0
	app.records_held_direction = -1
	app.menu.content_draw = func(target, painter, _panel: MenuPanel) -> void:
		draw_original_record_window(app, target, painter, window, (app.records_cursor_ticks & 16) == 0)


## 源: void RetainOriginalRecordWindow()
static func retain_original_record_window(app) -> void:
	if app.records_window != null:
		app.records_retained.append(app.records_window)


static func draw_original_record_window(app, target, painter, window, cursor: bool) -> void:
	var header = app.database.reference_menu_header(window.template)
	var x: int = ((128 + header[1] * 16) & 255) + 1
	var y: int = ((112 + header[0] * 16) & 255) + 1
	var width: int = header[2] * 8 - 2
	UiSkin.frame(target, Rect2i(x, y, width, window.rows.size() * 16 + 14))
	for row in range(window.rows.size()):
		var label: String = window.rows[row]
		@warning_ignore("integer_division")
		var font: int = clampi((width - 16) / maxi(1, label.length()), 7, 10)
		UiSkin.choice_row(target, label, Rect2i(x + 2, y + 7 + row * 16, width - 4, 16),
				font, cursor and window.selection == row)


static func draw_original_records(app, target) -> void:
	for retained in app.records_retained:
		draw_original_record_window(app, target, app.art, retained, retained.cursor)
	if app.records_prompt.length() == 0:
		return
	var bounds := Rect2i(49, 145, 158, 78)
	UiSkin.frame(target, bounds)
	var visible: String = app.records_prompt.substr(0,
			mini(app.records_revealed, app.records_prompt.length()))
	var lines: PackedStringArray = visible.split("\n")
	var first: int = maxi(0, lines.size() - 3)
	var top := UiSkin.centered_rows_top(bounds, 3, 16)
	for i in range(first, lines.size()):
		UiSkin.text(target, lines[i], 56, top + (i - first) * 16, 144, 16, 10,
				null, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)


## 源: bool UpdateOriginalRecords(float deltaTime)
static func update_original_records(app, delta_time: float) -> bool:
	if not app.records_active:
		return false
	app.records_pending_buttons = (app.records_pending_buttons | app.fresh_dialogue_buttons) \
			& app.held_dialogue_buttons & DialogueWaitRules.FIELD_MASK
	app.records_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
	while app.records_active and app.records_accumulator >= 1.0:
		app.records_accumulator -= 1.0
		var fresh: int = app.records_pending_buttons
		app.records_pending_buttons = 0
		if app.records_prompt_completed.is_valid():
			app.records_glyph_elapsed += 1
			while app.records_revealed < app.records_prompt.length():
				var next: int = app.records_prompt.unicode_at(app.records_revealed)
				var frames: int = 3 if next == 10 \
						else TextSpeedRules.glyph_frames(app.text_speed_raw,
								app.art.advance(next), next == 32)
				if app.records_glyph_elapsed < frames:
					break
				app.records_glyph_elapsed -= frames
				app.records_revealed += 1
				if not _is_white_space(next):
					app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.TEXT_GLYPH))
			if app.records_revealed >= app.records_prompt.length():
				var next: Callable = app.records_prompt_completed
				app.records_prompt_completed = Callable()
				next.call()
			continue
		if app.menu == null or app.menu != app.records_menu:
			continue
		app.records_cursor_ticks += 1
		var direction: int = 0
		var held: int = app.held_dialogue_buttons & 12
		app.records_held_direction = held
		if held == 0:
			app.records_repeat_ticks = 0xF0
		else:
			app.records_repeat_ticks = (app.records_repeat_ticks + 0x10) & 255
			if app.records_repeat_ticks == 0:
				direction = -1 if (held & 8) != 0 else 1
		if direction != 0:
			app.menu.move(direction)
			if app.records_window != null:
				app.records_window.selection = app.menu.selection
			app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.MENU_MOVE))
		if (fresh & app.CONFIRM_BUTTON) != 0 and app.menu.entries.size() != 0:
			app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.CONFIRM))
			app.menu.entries[app.menu.selection].selected.call()
		elif (fresh & app.CANCEL_BUTTON) != 0:
			if app.menu.back.is_valid():
				app.menu.back.call()
	return true


## 源: string ApplyOriginalRecordParagraphIndent(int id, string text)
static func apply_original_record_paragraph_indent(app, id: int, text) -> String:
	if id != 0x071 and id != 0x072:
		return text
	var source: String = "" if text == null else String(text)
	var lines: PackedStringArray = source.replace("\r", "").split("\n")
	for i in range(1, lines.size()):
		if (id == 0x072 or i == 1) and lines[i].length() != 0 and not lines[i].begins_with(" "):
			lines[i] = " " + lines[i]
	return "\n".join(lines)


## 源: void StartOriginalRecordNewGame()
static func start_original_record_new_game(app) -> void:
	# 8B8D->9587 is three source ticks ofC439 black, with noC522.
	var generation: int = app.records_generation
	app.transition_music_held = false
	var stage := GameTransitions.VisualStage.new()
	stage.frames = 3
	stage.black = true
	app.begin_visual_transition([stage], func() -> void:
		if generation == app.records_generation and app.records_active:
			app.begin_new_game()
	)


## 源: void StartOriginalRecordResumeTransition()
static func start_original_record_resume_transition(app) -> void:
	# One native synchronous preparation tick is explicitly not the
	# original map-dependent22/26 PPU upload. The verifiedC51A tail
	# is four palette stages of three ticks, without anyC522 fadeout.
	var generation: int = app.records_generation
	app.transition_music_held = false
	var first := GameTransitions.VisualStage.new()
	first.frames = 1
	first.black = true
	first.enter = func() -> void: app.capture_transition_destination(ScreenMode.WORLD)
	var stages: Array = [first]
	app.add_screen_fade(stages, false, true, 3)
	app.begin_visual_transition(stages, func() -> void:
		if generation == app.records_generation:
			app.return_to_world()
	)


## 源: void ApplyOriginalRecordResumeLocation()
static func apply_original_record_resume_location(app) -> void:
	# Title8BA4->9FAB reconstructs the court's two return records.
	# This projects location only, never the defeat heal/gold/SP path.
	var destination = BattleOpeningRules.DefeatDestination.resolve(
			CampaignRuntime.current_court(app.state),
			app.state.flag(CampaignContracts.CampaignFlags.story_bit(0)))
	app.state.returns.clear()
	var world := GameState.WorldReturn.new()
	world.place = 0
	world.x = destination.world_x
	world.y = destination.world_y
	world.direction = 2
	app.state.returns.append(world)
	var town := GameState.WorldReturn.new()
	town.place = destination.town_place
	town.x = destination.town_x
	town.y = destination.town_y
	town.direction = 2
	app.state.returns.append(town)
	app.state.place = destination.place
	app.state.x = destination.x
	app.state.y = destination.y
	# Cold resume9FAB sets source87=0; facing is not part of the SRAM payload.
	app.state.direction = 0
	app.party_trail.reset(app.state, true)


## 源: public bool ValidationOriginalRecordsActive { get; }（属性 → 同名 static func）
static func validation_original_records_active(app) -> bool:
	return app.records_active


static func _is_white_space(code: int) -> bool:
	return code == 32 or (code >= 9 and code <= 13)
