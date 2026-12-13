extends SceneTree

const GameStateScript := preload("res://game/state/game_state.gd")
const ENDING := preload("res://game/ending/game_ending.gd")
const FIELD_TALK := preload("res://game/ui/game_field_talk.gd")
const ENDING_RULES := preload("res://game/ending/ending_rules.gd")
const CREDITS := preload("res://game/ending/ending_credits.gd")
const CATALOG := preload("res://game/world/character_catalog.gd")

const CONFIRM_BUTTON: int = 0x80
const FIELD_TALK_PHASE_CLOSING: int = 4               # game_field_talk.gd enum（源序）
const FIELD_TALK_PHASE_NONE: int = 0

const SCOPE: String = "Windows Player. Final Liu Bei dialogue 2F6, real-time playback of 178 ending stages and 8 maps, 9 localized credit cards, catalog portraits and persistent terminal screen. Includes software and native display captures."

const WATCHDOG_SECONDS: float = 600.0

var app: Node = null
var output: String = ""
var report: Dictionary = {"passed": false, "scope": SCOPE, "checks": []}
var _run_finished: bool = false
var _finished: bool = false


func _initialize() -> void:
	_start_watchdog()
	var args: Array = OS.get_cmdline_user_args()
	if args.is_empty():
		args = OS.get_cmdline_args()
	var at: int = args.find("--native-output")
	output = String(args[at + 1]) if at >= 0 and at + 1 < args.size() \
		else "user://EndingVerification"
	DirAccess.make_dir_recursive_absolute(output)
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	for frame in 30:
		await process_frame
	await _run()
	if not _run_finished:
		check_result(false, "Ending fixture exception", "driver terminated mid-fixture")
	report.passed = (report.checks as Array).size() > 0 \
		and _all_checks_passed()
	_write_text(_join(output, "ending-smoke.json"), JSON.stringify(report, "\t"))
	print("Native ending fixtures finished: " + str(report.passed))
	_finish()


func _start_watchdog() -> void:
	await create_timer(WATCHDOG_SECONDS).timeout
	if not _finished:
		check_result(false, "Ending fixture exception",
			"driver terminated mid-fixture (watchdog after %ds)" % int(WATCHDOG_SECONDS))
		report.passed = false
		_write_text(_join(output, "ending-smoke.json"), JSON.stringify(report, "\t"))
		_finish()


func _finish() -> void:
	_finished = true
	var fails := 0
	for check in (report.checks as Array):
		if not check.passed:
			fails += 1
	print("── native_ending_smoke: checks=", (report.checks as Array).size(),
			" fails=", fails, " ──")
	if fails == 0:
		print("SMOKE SD-B OK")
	else:
		print("SMOKE SD-B PARTIAL ", fails)
	quit(0 if report.passed else 1)


func _all_checks_passed() -> bool:
	for check in (report.checks as Array):
		if not check.passed:
			return false
	return true


func check_result(passed: bool, check_name: String, detail: String = "") -> bool:
	(report.checks as Array).append({"name": check_name, "detail": detail, "passed": passed})
	if not passed:
		printerr("Native ending failed: " + check_name + " " + detail)
	return passed



func validation_is_world() -> bool:
	return app.mode == ScreenMode.WORLD


func validation_is_menu() -> bool:
	return app.mode == ScreenMode.MENU or (app.mode == ScreenMode.BATTLE \
		and app.battle_controller != null and app.battle_controller.is_command)


func validation_is_dialogue() -> bool:
	return app.mode == ScreenMode.DIALOGUE \
		or (app.mode == ScreenMode.WAITING and app.field_talk_phase != FIELD_TALK_PHASE_NONE) \
		or (app.mode == ScreenMode.TRANSITION and app.field_talk_phase == FIELD_TALK_PHASE_CLOSING) \
		or (app.mode == ScreenMode.BATTLE and app.battle_controller != null \
			and app.battle_controller.is_message)


func validation_dialogue_current() -> String:
	return "" if app.dialogue == null else String(app.dialogue.current)


func validation_npc_at(x: int, y: int):
	return app.world_actors.npc_at(app.state.place, x, y)


func validation_use_fixture_state(fixture) -> bool:
	if not NativeSmokeDriver.validation_use_fixture_state(app, fixture):
		check_result(false, "Ending fixture exception", "Fixture replacement requires a settled field.")
		return false
	return true


## NativeSmokeDriver 模块 static 态（按 app 实例分桶），经 game_luo_gate.gd
## 同构；驱动不再持有节拍态、不再直写 held/freshDialogueButtons（本体每帧重算面）。
func validation_confirm() -> void:
	NativeSmokeDriver.validation_confirm(app)


## 覆盖位，held/fresh 由 game_luo_gate.SampleFieldButtons 本体复算。
func validation_press_mapped_button(button: int) -> void:
	await NativeSmokeDriver.validation_press_mapped_button(app, button)


func _join(base: String, leaf: String) -> String:
	return base + "/" + leaf


func _write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("CaptureFrame/报告写入失败: " + path)
		return
	file.store_string(text)
	file.close()


func capture_frame(path: String) -> void:
	var before: int = FileAccess.get_modified_time(path)
	await app.capture_frame_async(path)
	if FileAccess.get_modified_time(path) != before:
		return
	_write_pixels(path)


## 无图形设备的测试只生成参考图。窗口模式的截图由真实视口提供。
func _write_pixels(path: String) -> void:
	var frame := CanvasReference.of(app).render(app)
	var buffer: Array = frame.copy_top_left_pixels()
	var canvas_width: int = frame.canvas_width
	if buffer.size() < canvas_width * PixelScreen.HEIGHT:
		return
	var image := Image.create(canvas_width, PixelScreen.HEIGHT, false, Image.FORMAT_RGBA8)
	for y in PixelScreen.HEIGHT:
		for x in canvas_width:
			var c: Color = buffer[y * canvas_width + x]
			image.set_pixel(x, y, c)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	image.save_png(path)


func _capture_display(path: String) -> String:
	if DisplayServer.get_name() == "headless":
		return "headless: no native display surface"
	var viewport: Viewport = app.get_viewport()
	if viewport == null or viewport.get_texture() == null:
		return "no viewport texture"
	var image: Image = viewport.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	image.save_png(path)
	return ""


func _run() -> void:
	check_result(app.is_ready and app.database.has_reference_ending_tail,
		"Only the selected reference ending tail is enabled")
	var state = GameStateScript.new_game()
	state.story_phase = 8
	state.chapter = 7
	state.set_flag(CampaignContracts.CampaignFlags.story_bit(0x1D), true)
	state.set_flag(0x607E51, true)
	state.set_flag(0x607F51, true)
	state.detach_physical_slot(2, true)
	var reserved: Array = state.recruit(0x0A, 100)
	reserved = state.recruit(0xD5, 100)
	state.set_flag(0x630B90, true)
	state.set_flag(CampaignContracts.CampaignFlags.story_bit(0x10), true)
	state.map_variants[2] = 1
	state.map_variants[7] = 1
	state.map_variants[10] = 1
	state.returns.clear()
	var world_return = GameStateScript.WorldReturn.new()
	world_return.place = 0x51
	world_return.x = 175
	world_return.y = 430
	world_return.direction = 2
	state.returns.append(world_return)
	state.place = 0x35
	state.x = 488
	state.y = 295
	state.direction = 0
	if not validation_use_fixture_state(state):
		_run_finished = true
		return
	var npc = validation_npc_at(488, 294)
	check_result(npc != null and npc.general_id == 0xA8,
		"Original final palace loads LiuBei at488/294")
	#Original NPC is adjacent294; palace295 is floor, not a counter.
	app.talk()
	check_result(validation_is_dialogue(), "Actual final NPC Talk opens ending2F6",
		validation_dialogue_current())
	await capture_frame(_join(output, "00-final-palace-dialogue.png"))
	# 末页没有姓名占位符，用当前 2F6 誓词和面板状态一起确认，避免依赖某个译词。
	var final_page: String = app.database.dialogue(0x2F6).text.split("\f")[-1]
	var held_checked := false
	var frames := 0
	while not ENDING.validation_ending_active(app) and frames < 600:
		frames += 1
		if validation_is_dialogue():
			if app.dialogue.is_last_page and app.dialogue.automatic_completion \
					and validation_dialogue_current() == final_page:
				ENDING.validation_ending_final_page_with_held_confirm(app)
				held_checked = true
				check_result(ENDING.validation_ending_active(app),
					"Automatic final page survives simultaneous held-confirm input")
			else:
				validation_confirm()
		await process_frame
	check_result(held_checked and ENDING.validation_ending_active(app),
		"2F6 enters actual ending without an extra final A")
	var maps := {}
	var cards := {}
	var iterations := 0
	var last: String = ""
	var data = ENDING_RULES.data()
	while ENDING.validation_ending_active(app) \
			and ENDING.validation_ending_frame(app) < data.total_frames + 120 \
			and iterations < 18000:
		iterations += 1
		var stage: String = ENDING.validation_ending_stage(app)
		if stage != last:
			last = stage
			if stage.begins_with("Map") and stage.ends_with("Hold") \
					and not maps.has(ENDING.validation_ending_scene(app)):
				maps[ENDING.validation_ending_scene(app)] = true
				await process_frame
				check_result(ENDING.validation_ending_native_world(app) \
						and not app.has_node("WorldLayer"),
					stage + " uses the live world camera and no replay layer")
				var cells := ENDING.validation_ending_native_tile_count(app)
				var terrain = app.world_scene.backdrop
				check_result(cells > 0 or (terrain != null and terrain.has_visible_pages()),
					stage + " has visible stitched terrain or populated TileMapLayer cells")
				check_result(ENDING.validation_ending_native_actor_count(app) >= 3 \
						and not ENDING.validation_ending_frozen_frame(app),
					stage + " displays animated actors in the world viewport")
				check_result(app.ending_actors.size() >= 3 \
						and not ENDING.validation_ending_frozen_frame(app),
					stage + " displays animated actors outside transition snapshots",
					"endingActors " + str(app.ending_actors.size()))
				if ENDING.validation_ending_scene(app) == 0:
					check_result(ENDING.validation_ending_deployed_actor_count(app) == 9 \
							and not ENDING.validation_ending_actor_deployed(app, 0x0A) \
							and not ENDING.validation_ending_actor_deployed(app, 0x0B),
						"Source general C0/90 SongRen/Yong are hidden from ending village",
						"Deployed=" + str(ENDING.validation_ending_deployed_actor_count(app)) \
								+ ", on-screen graphics=" + str(ENDING.validation_ending_native_actor_count(app)))
				if ENDING.validation_ending_scene(app) == 4:
					check_result(ENDING.validation_ending_native_actor_count(app) == 5,
						"Ending resetsD5 state and story10 so owned KongMing reappears in cottage")
					check_result(ENDING.validation_ending_deployed_actor_count(app) == 5,
						"Ending resetsD5 state and story10 so owned KongMing reappears in cottage (PixelScreen)",
						"poses=" + str(ENDING.validation_ending_deployed_actor_count(app)))
				check_result(ENDING.validation_ending_actual_music(app) == 0x2D,
					stage + " keeps source ending music2D")
				await capture_frame(_join(output, stage + ".png"))
				write_progress(stage)
			elif (stage.begins_with("Credit") and stage.ends_with("Hold") \
					or stage == "SpecialThanksHold" or stage == "Terminal") \
					and not cards.has(stage):
				cards[stage] = true
				await process_frame
				check_result(not ENDING.validation_ending_native_world(app) \
						and not ENDING.validation_ending_frozen_frame(app),
					stage + " displays the live credit card")
				var number := 0
				for item in data.stages:
					if item.key == stage:
						number = item.card
						break
				check_credit_card(number)
				if number == 0 or number == 7 or number == 8:
					var display_detail: String = _capture_display(
						_join(output, stage + "-display.png"))
					if display_detail != "":
						print("  note ", stage, " display capture: ", display_detail)
				await capture_frame(_join(output, stage + ".png"))
				write_progress(stage)
		if stage == "Terminal":
			var x: int = state.x
			var y: int = state.y
			validation_confirm()
			check_result(not app.move_direction(2) and ENDING.validation_ending_active(app) \
					and state.x == x and state.y == y,
				"Terminal confirm/direction do not leave the original persistent card")
			while ENDING.validation_ending_frame(app) < data.total_frames + 120:
				await process_frame
			break
		await process_frame
	check_result(maps.size() == 8 and cards.size() == 9,
		"All8 native map tableaux and9 original cards were displayed",
		"maps " + str(maps.size()) + " cards " + str(cards.size()))
	var actual: Array = ENDING.validation_ending_entered_stages(app)
	var expected: Array = data.stages
	var ordered: bool = actual.size() == expected.size()
	for i in range(mini(actual.size(), expected.size())):
		ordered = ordered and actual[i] == expected[i].key
	check_result(ordered, "All178 source stages entered in exact order",
		"actual " + str(actual.size()) + " / expected " + str(expected.size()))
	check_result(ENDING.validation_ending_stage(app) == "Terminal" \
			and ENDING.validation_ending_frame(app) >= 6408,
		"Original CAPCOM thanks card persists for at least120 further logical frames")
	check_result(state.story_phase == 8 and state.flag(0x671901) and state.flag(0x63D580) \
			and not state.flag(CampaignContracts.CampaignFlags.story_bit(0x10)),
		"Original ending phase and flags are applied")
	check_result(state.map_variants[2] == 1 and state.map_variants[7] == 1 \
			and state.map_variants[10] == 1,
		"Ending preserves the actual completed campaign map variants")
	_run_finished = true


func check_credit_card(index: int) -> void:
	var page: GamePanel = app.ending_scene.card_page()
	if page == null:
		check_result(false, "Missing visible credit card " + str(index))
		return
	var headers: Array = ["游戏设计", "角色设计", "场景美术", "动画制作", "音效制作", "程序开发", "版本制作", "制作人", "玩到最后！"]
	var bylines := 0
	var portraits: Array = [[0xAA, 0xBC], [0xB0], [0x88, 0xA9], [0xD7, 0xAD],
		[0xAC], [0xD5, 0xD4], [0xA8], [], []]
	var header_found := false
	var kana_found := false
	for label in page.find_children("*", "Label"):
		if not label.visible:
			continue
		if label.text == headers[index]:
			header_found = true
		elif index < 8:
			bylines += 1
			check_result(label.text == "林克斯", "Credit byline", label.text)
		for i in label.text.length():
			var code: int = label.text.unicode_at(i)
			if code >= 0x3040 and code <= 0x30FF:
				kana_found = true
	check_result(header_found and not kana_found and (index == 8 or bylines == 1), "Chinese credit card " + str(index + 1),
		String(headers[index]))
	var catalog = CATALOG.load_data()
	var side := 0
	while side < (portraits[index] as Array).size():
		var general_id: int = (portraits[index] as Array)[side]
		var sprite: AtlasTexture = null
		if catalog != null and general_id >= 0 and general_id < catalog.entries.size():
			sprite = catalog.entries[general_id].portrait
		var matches := 0
		for rect in page.find_children("*", "TextureRect"):
			if sprite != null and rect.visible and rect.texture == sprite.atlas \
					and rect.flip_h == (side == 1):
				matches += 1
		var officer = app.database.character(general_id)
		check_result(sprite != null and matches == 1,
			"Credit portrait matches current officer catalog",
			String(officer.name) if officer != null else str(general_id))
		side += 1


func write_progress(stage: String) -> void:
	_write_text(_join(output, "progress.json"),
		"{\"stage\":\"" + stage + "\",\"frame\":" + str(ENDING.validation_ending_frame(app)) + "}")
