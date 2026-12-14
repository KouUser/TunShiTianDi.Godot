extends SceneTree
## 在真实窗口中经过 ScreenTouch → Input Map → 游戏逻辑，存档与正式游戏隔离。
const V := preload("res://tests/smoke/native_smoke_validation.gd")
const OUTPUT := "res://build/android/preview"
var app: GameApplication
var pad: TouchControls
var errors := 0


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, label: String) -> void:
	print(("ok   " if value else "FAIL ") + label)
	if not value:
		errors += 1


func point(node: Control) -> Vector2:
	return node.get_global_transform_with_canvas() * (node.size * 0.5)


func check_transparency(key: TextureRect, has_ink: bool) -> void:
	var pixels := key.texture.get_image()
	var clear := 0
	var ink := 0
	var detail := 0
	for y in pixels.get_height():
		for x in pixels.get_width():
			var alpha := pixels.get_pixel(x, y).a
			if alpha < 0.01:
				clear += 1
			elif alpha >= 0.28 and alpha <= 0.50:
				ink += 1
			elif alpha >= 0.8:
				detail += 1
	var area := float(pixels.get_width() * pixels.get_height())
	check(detail / area > 0.025 and (clear + ink) / area > 0.70, "%s readable markings" % key.name)
	if has_ink:
		check(ink / area > 0.35 and clear / area > 0.27, "%s translucent face, clear corners" % key.name)
	else:
		check(clear / area > 0.82, "%s clear around arrow" % key.name)


func touch(id: int, pos: Vector2, down: bool, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = id
	event.position = pos
	event.pressed = down
	event.canceled = canceled
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func drag(id: int, pos: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = id
	event.position = pos
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func tap(node: Control) -> void:
	touch(0, point(node), true)
	touch(0, point(node), false)
	for i in 4:
		await process_frame


func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	var file := OUTPUT.path_join(str(root.size.x) + "-" + label + ".png")
	check(frame.save_png(file) == OK, file)


func resize(dimensions: Vector2i) -> void:
	root.size = dimensions
	for i in 5:
		await process_frame
	var play := GameDisplay.play_area(dimensions, Vector2i.ZERO)
	check(root.size == dimensions, "client %s" % dimensions)
	var area := GameDisplay.frame_rect(dimensions.x, dimensions.y)
	check(area.size.x <= play.size.x + 1 and area.size.y <= play.size.y + 1, "content fits")
	check(play.size == dimensions and is_equal_approx(area.size.y, float(dimensions.y)),
			"touch keys do not shrink the screen")
	var unit := minf(dimensions.x * 0.17, dimensions.y * 0.37) / 400.0
	for button in [pad.get_node("DirectionPad"), pad.get_node("Confirm"), pad.get_node("Cancel")]:
		var rect: Rect2 = button.get_global_rect()
		check(Rect2(play).encloses(rect), str(button.name) + " inside safe area")
		check(is_equal_approx(rect.size.x, button.size.x * unit * 0.9), str(button.name) + " visual scale")
	# 在图案之外、旧触摸范围内按下，防止缩小图案时顺带缩小热区。
	var edge := point(pad.get_node("DirectionPad")) + Vector2.RIGHT * 195.0 * unit
	check(pad._hit(edge) == 1, "right edge still active")
	for name in ["Confirm", "Cancel"]:
		edge = point(pad.get_node(name)) + Vector2.DOWN * 100.0 * unit
		check(pad._hit(edge) == (TouchControls.A if name == "Confirm" else TouchControls.B), name + " edge still active")
	# 模拟刘海、圆角和手势区，检查图案和整块触摸区，不依赖测试机是否真的有开孔。
	for safe in [play, Rect2i(90, 22, dimensions.x - 138, dimensions.y - 72)]:
		pad._layout_buttons(safe, dimensions)
		var a := point(pad.get_node("Confirm"))
		var b := point(pad.get_node("Cancel"))
		var d := point(pad.get_node("DirectionPad"))
		var radius := TouchControls.KEY_RADIUS * 1.22 * pad._unit
		var reach := TouchControls.PAD_RADIUS * 1.12 * pad._unit
		check(d.x - reach > safe.position.x and a.x + radius < safe.end.x
				and d.y + reach < safe.end.y and b.y + radius < safe.end.y, "extra clearance inside safe bounds")
		check(a.x - b.x > 2 * TouchControls.KEY_RADIUS * pad._unit and b.y > a.y
				and a.distance_to(b) > 2 * radius and pad._hit(a.lerp(b, 0.5)) == TouchControls.NONE,
				"diagonal A and B with separate hit areas")
	pad._layout()


func _run() -> void:
	if DisplayServer.get_name() == "headless" or not GameDisplay.touch_enabled:
		printerr("Use a window with -- --touch-controls")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	GameplaySettings.settings_path = "user://TouchCheck/settings.json"
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	app.saves = SaveStore.new(OUTPUT.path_join("records-%d" % OS.get_process_id()))
	pad = app.get_node("TouchControls")
	root.mode = Window.MODE_WINDOWED
	root.focus_entered.connect(V.simulate_touch_only)
	V.simulate_touch_only()
	await resize(Vector2i(1440, 648))
	check(pad.visible and not GameDisplay.can_toggle_fullscreen(), "touch enabled")
	check(app.get_node("TitleScene/Headings/StartPrompt").text == "按 A 开始", "A prompt")
	var a := pad.get_node("Confirm")
	var b := pad.get_node("Cancel")
	var dirs := pad.get_node("DirectionPad")
	for key in [dirs, a, b]:
		check_transparency(key, true)
	check_transparency(dirs.get_node("Up"), false)
	app.title_clock.frame = app.title_clock.data.title_wait_start_frame + 12
	for i in 10:
		await process_frame
	await capture("title")
	await tap(a)
	check(app.records_active, "quick A opens journey list")
	await capture("records")
	var deadline := app.clock + 70.0
	var dialogue_seen := false
	while app.mode != ScreenMode.WORLD and app.clock < deadline:
		if app.mode == ScreenMode.DIALOGUE:
			dialogue_seen = true
		await tap(a)
		for i in 10:
			await process_frame
	check(dialogue_seen and app.mode == ScreenMode.WORLD, "touch A through records, oath and first dialogue")
	if app.mode != ScreenMode.WORLD:
		quit(1)
		return
	app.start_village_preview()
	for i in 10:
		await process_frame
	await capture("village")
	var initial := Vector2i(app.state.x, app.state.y)
	# 出生点往南是河，往东沿桥行走。
	var east := point(dirs.get_node("Right"))
	touch(0, east, true)
	for i in 17:
		await process_frame
	touch(0, east, false)
	for i in 12:
		await process_frame
	check(app.state.x > initial.x, "hold right walks across bridge")
	await tap(b)
	check(app.mode == ScreenMode.MENU, "quick B opens commands")
	for i in 12:
		await process_frame
	await capture("menu")
	var before: int = app.menu.selection if app.menu != null else -1
	await tap(dirs.get_node("Down"))
	check(app.menu != null and app.menu.selection != before, "tap down moves cursor")
	await tap(b)
	check(app.mode == ScreenMode.WORLD, "quick B closes commands")
	pad.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	for i in 4:
		await process_frame
	check(app.mode == ScreenMode.MENU, "Android back acts as B")
	await tap(b)
	touch(3, point(dirs.get_node("Up")), true)
	for dir in ["Up", "Right", "Down", "Left"]:
		drag(3, point(dirs.get_node(dir)))
		check(Input.is_action_pressed("move_" + dir.to_lower()), "slide " + dir)
	touch(5, point(a), true)
	check(Input.is_action_pressed("fc_confirm") and Input.is_action_pressed("move_left"), "two fingers")
	await capture("pressed")
	touch(5, point(a), false)
	await process_frame
	check(not Input.is_action_pressed("fc_confirm") and Input.is_action_pressed("move_left"), "independent release")
	drag(3, point(dirs))
	check(not Input.is_action_pressed("move_left"), "neutral center")
	touch(3, east, false)
	touch(2, point(a), true)
	touch(2, point(a), false, true)
	check(not Input.is_action_pressed("fc_confirm"), "canceled tap")
	touch(3, east, true)
	touch(4, point(b), true)
	pad.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(not Input.is_action_pressed("fc_cancel") and not Input.is_action_pressed("move_right"), "pause resets input")
	for i in 14:
		await process_frame
	app.return_to_world()
	for dimensions in [Vector2i(1280, 720), Vector2i(960, 720), Vector2i(1920, 1080),
			Vector2i(2340, 1080), Vector2i(1440, 648)]:
		await resize(dimensions)
		app.say("黄巾贼正攻打青州，我们兄弟三人这就赶去救援！\n二弟、三弟，先在楼桑村准备好兵粮和装备。", 166, app.return_to_world)
		app.dialogue.complete_typing_for_validation()
		for i in 12:
			await process_frame
		await capture("dialogue")
		await tap(a)
		check(app.mode == ScreenMode.WORLD, "A advances dialogue")
		app.dialogue = null
		app.return_to_world()
		await tap(b)
		for i in 12:
			await process_frame
		await capture("menu")
		await tap(b)
		app.return_to_world()
	GameBattle.start_fixed_battle(app, 0)
	for i in 900:
		if V.validation_has_battle(app) and V.validation_battle_phase(app) == BattlePhase.FIRST_COMMAND:
			break
		if V.validation_is_dialogue(app):
			V.validation_confirm(app)
		await process_frame
	check(V.validation_has_battle(app) and V.validation_battle_phase(app) == BattlePhase.FIRST_COMMAND,
			"battle transition")
	for i in 12:
		await process_frame
	await capture("battle")
	print("TOUCH FAILS=", errors)
	quit(1 if errors else 0)
