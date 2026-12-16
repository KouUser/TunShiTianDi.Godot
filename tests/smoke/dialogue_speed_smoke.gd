extends "res://tests/smoke/dialogue_revision_smoke.gd"
## 将同一份带动态参数的正文分别交给地图和战斗的显示器，逐页走真实输入等待。
## 此处隔离事件副作用，带分支的对话由 campaign_progress_smoke 覆盖。

const A := 0x80
const FRAME := 1.0 / 60.0
const Wait := DialogueWaitRules.DialogueWait

var app: GameApplication
var pages := 0
var finished := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	await process_frame
	app.begin_new_game()
	app.state = GameState.new_game()
	app.state.legacy_search_migrated = true
	NativeSmokeDriver.validation_fixture_scene(app, 454, 18, 5, 0, false)
	var db := app.database
	var ctx := _context(db)
	for battle in [false, true]:
		for instant in [false, true]:
			GameplaySettings.settings.instant_dialogue = instant
			if battle:
				var enemy = BattleLoadout.from_character(db, 0x40, 2, true, 2)
				GameBattle.initialize_battle(app, [enemy], OfficerLoot.HAN_XUAN_SIEGE)
				app.mode = ScreenMode.BATTLE
				_check(app.battle_controller.instant_text == instant, 0, "battle speed setting")
			pages = 0
			for id: int in db.revised_dialogues:
				finished = 0
				var expected: String = app.format_rom_text(db.dialogue(id), ctx)
				var seen := _battle(id, ctx, instant) if battle else _field(id, ctx, instant)
				_check(finished == 1, id, "completion count %d" % finished)
				_check(seen == _body(expected), id, "missing or repeated text: " + seen)
			print("battle=", battle, " instant=", instant, " texts=", db.revised_dialogues.size(),
					" pages=", pages, " errors=", errors)
	quit(1 if errors else 0)


func _complete() -> void:
	finished += 1


func _body(text: String) -> String:
	return text.replace("\n", "").replace("\f", "")


func _page(id: int, text: String, width: int) -> String:
	pages += 1
	_check(not text.is_empty() and not text.contains("<") and text.count("\n") <= 2, id, text)
	for line in text.split("\n"):
		_check(not line.is_empty() and line.length() <= width, id, "line: " + line)
		_check(not "，。！？、：；”’）》】".contains(line.left(1)), id, "punctuation: " + line)
	return _body(text)


func _field(id: int, ctx: RomTextContext, instant: bool) -> String:
	app.say_reference_field(id, ctx, ctx.speaker_id, _complete, Wait.FRESH_AB)
	var panel: DialoguePanel = app.dialogue
	panel.glyph_sound = Callable()
	var seen := ""
	var count := panel.parts.size() + 1
	for index in count:
		_check(panel.is_typing != instant, id, "field speed")
		for frame in 180:
			app.tick_field_dialogue_input(0.1, 0, 0)
			if not panel.is_typing:
				break
		_check(finished == 0 and panel.revealed == panel.current.length(), id, "field wait")
		seen += _page(id, panel.current, 24 if panel.portrait else 30)
		app.tick_field_dialogue_input(FRAME, A, A)
		if not instant and app.field_dialogue_delay_frames > 0:
			app.tick_field_dialogue_input(0.2, 0, 0)
		_check(panel.completed if index == count - 1 else panel.parts.size() == count - index - 2,
				id, "field page advance")
	app.return_to_world()
	return seen


func _battle(id: int, ctx: RomTextContext, instant: bool) -> String:
	var ctrl: BattleController = app.battle_controller
	var view = ctrl.presentation
	ctrl.text_glyph_revealed = null
	GameBattle.show_reference_battle_text(app, id, ctx, ctx.speaker_id, 1, Wait.FRESH_FIELD_BUTTON, _complete)
	var seen := ""
	var count := ctrl.reference_message_pages.size() + 1
	for index in count:
		_check((view.revealed_characters == view.message.length()) == instant, id, "battle speed")
		for frame in 180:
			ctrl.tick_with_source_buttons(0.1, -1, false, false, false, 0, 0)
			if view.revealed_characters == view.message.length():
				break
		_check(finished == 0 and view.revealed_characters == view.message.length(), id, "battle wait")
		seen += _page(id, view.message, 18)
		ctrl.tick_with_source_buttons(FRAME, -1, true, false, true, A, A)
		if not instant and ctrl.source_message_wait_accepted:
			ctrl.tick_with_source_buttons(0.2, -1, false, false, false, 0, 0)
		_check(not ctrl.uses_reference_message if index == count - 1 else
				ctrl.reference_message_pages.size() == count - index - 2, id, "battle page advance")
	return seen
