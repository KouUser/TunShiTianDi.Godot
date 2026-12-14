extends SceneTree
## 分别用键盘动作和触屏方向盘验证设置行。测试只写入独立配置。

var app: GameApplication
var panel: MenuPanel
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _press(action: StringName) -> void:
	if GameDisplay.touch_enabled:
		var pad: TouchControls = app.get_node("TouchControls")
		var key := pad._keys[TouchControls.ACTIONS.find(action)]
		for down in [true, false]:
			var event := InputEventScreenTouch.new()
			event.index = 0
			event.position = key.get_global_transform_with_canvas() * (key.size * 0.5)
			event.pressed = down
			Input.parse_input_event(event)
			Input.flush_buffered_events()
			await process_frame
	else:
		Input.action_press(action)
		await process_frame
		await process_frame
		Input.action_release(action)
	for i in 5:
		await process_frame


func _run() -> void:
	GameplaySettings.settings_path = "user://SettingsCycle/test.json"
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://SettingsCycle"))
	var file := FileAccess.open(GameplaySettings.settings_path, FileAccess.WRITE)
	file.store_string("{}")
	file.close()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	NativeSmokeDriver.simulate_touch_only()
	await process_frame
	app.begin_new_game()
	app.return_to_world()
	app.set_text_speed(2)
	GameMenus._set_master_volume(0.75)
	GameMenus.show_field_settings(app)
	panel = app.menu
	for i in 8:
		await process_frame
	var toggle := ["关闭", "开启"]
	var rewards := ["0倍", "1倍", "2倍", "4倍", "8倍"]
	var choices := [["慢", "中", "快"], ["0%", "25%", "50%", "75%", "100%"], toggle,
			rewards, rewards, toggle, toggle, toggle, ["FC版", "新版"]]
	var initial := [1, 3, 1, 1, 1, 0, 0, 1, 0]
	for row in choices.size():
		if row:
			await _press("move_down")
		var entry: GameMenus.FieldSetting = panel.entries[row]
		var values: Array = choices[row]
		_check(entry.index == initial[row], "initial selection at row %d" % row)
		for i in initial[row] + 1:
			await _press("move_left")
		_check(entry.value_text == values.front() and not entry.can_adjust(-1), "left limit at row %d" % row)
		for i in range(1, values.size()):
			await _press("move_right")
			_check(app.menu == panel and panel.selection == row and entry.value_text == values[i],
					"Right at row %d: %s" % [row, entry.menu_label])
			_check(entry.can_adjust(-1) and entry.can_adjust(1) == (i < values.size() - 1),
					"arrows at row %d, index %d" % [row, i])
			if row == 3 and values[i] == "2倍":
				_check(GameplaySettings.experience_multiplier() == 2 and GameplaySettings.gold_multiplier() == 1,
						"independent rewards")
				if DisplayServer.get_name() != "headless":
					await RenderingServer.frame_post_draw
					var file_name := "touch.png" if GameDisplay.touch_enabled else "pc.png"
					root.get_texture().get_image().save_png("user://SettingsCycle/" + file_name)
		await _press("move_right")
		_check(entry.value_text == values.back() and not entry.can_adjust(1), "right limit at row %d" % row)
		if row == 0:
			_check(app.text_speed_raw == 0, "faster dialogue")
		elif row == 1:
			_check(is_equal_approx(GameMenus._get_master_volume(), 1.0), "volume at 100%")
		await _press("fc_confirm")
		_check(app.menu == panel and entry.value_text == values.front(), "Confirm at row %d" % row)
		for i in initial[row]:
			await _press("move_right")
	if GameDisplay.can_toggle_fullscreen():
		var mode := root.mode
		await _press("move_down")
		await _press("move_right")
		_check(root.mode == mode and app.menu == panel and panel.selection == 9, "fullscreen requires confirm")
	await _press("fc_cancel")
	_check(app.menu != panel and app.menu.selection == GameMenus.FieldCommand.SETTINGS, "back to commands")
	print("Inline settings touch=", GameDisplay.touch_enabled, " failures=", failures)
	quit(1 if failures else 0)
