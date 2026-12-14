extends SceneTree
## 窗口模式运行。模拟设备接入、拔出和摇杆事件，动作从项目 Input Map 进入游戏。
## 同一脚本也可加 -- --touch-controls 验证手机的按键与安全区切换。

const PAD := 5
var app: GameApplication
var controls: TouchControls
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(test: bool, label: String) -> void:
	if not test:
		failures += 1
		printerr("FAIL ", label)


func frames(count: int) -> void:
	for i in count:
		await process_frame


func send(event: InputEvent) -> void:
	event.device = PAD
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func button(code: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = code
	event.pressed = down
	send(event)


func stick(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	send(event)


func tap(code: JoyButton) -> void:
	button(code, true)
	await frames(4)
	button(code, false)
	await frames(5)


func _check_map() -> void:
	var buttons := {JOY_BUTTON_A: "fc_confirm", JOY_BUTTON_B: "fc_cancel", JOY_BUTTON_START: "fc_start",
			JOY_BUTTON_BACK: "fc_select", JOY_BUTTON_DPAD_UP: "move_up", JOY_BUTTON_DPAD_DOWN: "move_down",
			JOY_BUTTON_DPAD_LEFT: "move_left", JOY_BUTTON_DPAD_RIGHT: "move_right"}
	for code in buttons:
		button(code, true)
		check(Input.is_action_pressed(buttons[code]), buttons[code] + " down")
		button(code, false)
		check(not Input.is_action_pressed(buttons[code]), buttons[code] + " up")
	for axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		var actions := ["move_left", "move_right"] if axis == JOY_AXIS_LEFT_X else ["move_up", "move_down"]
		for direction in [-1.0, 1.0]:
			var name: String = actions[0 if direction < 0 else 1]
			stick(axis, direction * 0.25)
			check(not Input.is_action_pressed(name), name + " deadzone")
			stick(axis, direction * 0.85)
			check(Input.is_action_pressed(name), name + " stick")
			stick(axis, 0.0)
			check(not Input.is_action_pressed(name), name + " neutral")


func _run() -> void:
	GameplaySettings.settings_path = "user://PadProbe/settings.json"
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	controls = app.get_node("TouchControls")
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1440, 648)
	app.saves = SaveStore.new("user://PadProbe/records")
	await frames(8)
	var touch := GameDisplay.touch_enabled
	var prompt: Label = app.get_node("TitleScene/Headings/StartPrompt")
	check(GameDisplay.gamepad_connected == (not Input.get_connected_joypads().is_empty()), "boot detection")
	for existing in Input.get_connected_joypads():
		Input.joy_connection_changed.emit(existing, false)
	await frames(2)
	check(controls.visible == touch, "initial virtual controls")
	var original := GameDisplay.hud_width(500)
	if touch:
		var finger := InputEventScreenTouch.new()
		finger.pressed = true
		finger.index = 1
		finger.position = controls._center(controls._keys[TouchControls.A])
		send(finger)
		check(Input.is_action_pressed("fc_confirm"), "finger down")
	Input.joy_connection_changed.emit(PAD, true)
	await frames(3)
	check(GameDisplay.gamepad_connected and not controls.visible, "switch to gamepad")
	check(not Input.is_action_pressed("fc_confirm") and controls._down == 0, "cancel touch on connect")
	check(prompt.text == "按 A 开始", "start prompt")
	if touch:
		check(GameDisplay.hud_width(500) == original, "no HUD jump when controls hide")
	_check_map()
	# 片头动画中按 A 只会跳过动画。进入实际等待输入的标题帧后再验证进档。
	app.title_clock.frame = app.title_clock.data.title_wait_start_frame + 12
	await frames(3)
	await tap(JOY_BUTTON_A)
	check(app.records_active, "A opens records")
	app.begin_new_game()
	app.start_village_preview()
	await frames(15)
	var start: int = app.state.x
	stick(JOY_AXIS_LEFT_X, 0.9)
	await frames(20)
	stick(JOY_AXIS_LEFT_X, 0.0)
	await frames(16)
	check(app.state.x > start, "analog movement")
	await tap(JOY_BUTTON_B)
	check(app.mode == ScreenMode.MENU and app.menu != null, "B opens menu")
	if app.mode == ScreenMode.MENU:
		var index: int = app.menu.selection
		await tap(JOY_BUTTON_DPAD_DOWN)
		check(app.menu.selection != index, "D-pad moves cursor")
		await tap(JOY_BUTTON_B)
		check(app.mode == ScreenMode.WORLD, "B returns")
	Input.joy_connection_changed.emit(PAD + 1, true)
	Input.joy_connection_changed.emit(PAD, false)
	check(GameDisplay.gamepad_connected and not controls.visible, "second pad still present")
	Input.joy_connection_changed.emit(PAD + 1, false)
	await frames(2)
	check(not GameDisplay.gamepad_connected and controls.visible == touch, "unplug last pad")
	check(GameDisplay.hud_width(500) == original, "restore layout")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_X
	key.pressed = true
	send(key)
	await frames(5)
	key.pressed = false
	send(key)
	await frames(5)
	check(app.mode == ScreenMode.MENU, "keyboard after unplug")
	print("GAMEPAD touch=", touch, " failures=", failures)
	quit(1 if failures else 0)
