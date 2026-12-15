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


func _visible(caption: String) -> bool:
	for node in app.ui_scene.find_children("*", "Label", true, false):
		if node.is_visible_in_tree() and node.text == caption:
			return true
	return false


func _run() -> void:
	GameplaySettings.settings_path = "user://SettingsCycle/test.json"
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://SettingsCycle"))
	var file := FileAccess.open(GameplaySettings.settings_path, FileAccess.WRITE)
	file.store_string("{}")
	file.close()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	root.focus_entered.connect(NativeSmokeDriver.simulate_touch_only)
	NativeSmokeDriver.simulate_touch_only()
	await process_frame
	app.begin_new_game()
	app.return_to_world()
	_check(app.text_speed_raw == 0 and not GameplaySettings.instant_dialogue(), "normal uses the former fast speed")
	GameMenus._set_master_volume(0.75)
	GameMenus.show_field_settings(app)
	panel = app.menu
	for i in 8:
		await process_frame
	var toggle := ["关闭", "开启"]
	var rewards := ["0倍", "1倍", "2倍", "4倍", "8倍"]
	var choices := [["正常", "瞬间"], ["0%", "25%", "50%", "75%", "100%"], toggle,
			rewards, rewards, toggle, toggle, toggle, ["FC版", "新版"], toggle]
	var initial := [0, 3, 1, 1, 1, 0, 0, 1, 0, 1]
	_check(_visible("1/2") and _visible("文字速度") and not _visible("人物描边"), "first page")
	for row in choices.size():
		if row:
			await _press("move_down")
		if row == panel.visible_rows:
			_check(_visible("2/2") and _visible("人物描边") and not _visible("文字速度"), "next page")
			await _press("move_up")
			_check(panel.selection == row - 1 and _visible("1/2"), "previous page")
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
			GameplaySettings.settings = null
			_check(GameplaySettings.instant_dialogue() and _visible("瞬间"), "instant dialogue saved")
		elif row == 1:
			_check(is_equal_approx(GameMenus._get_master_volume(), 1.0), "volume at 100%")
		await _press("fc_confirm")
		_check(app.menu == panel and entry.value_text == values.front(), "Confirm at row %d" % row)
		if row == 0:
			_check(not GameplaySettings.instant_dialogue() and _visible("正常"), "normal dialogue restored")
		if entry.caption == "人物描边":
			_check(not GameplaySettings.actor_outline(), "disable outline")
		for i in initial[row]:
			await _press("move_right")
	_check(GameplaySettings.actor_outline(), "restore outline")
	if GameDisplay.can_toggle_fullscreen():
		var mode := root.mode
		await _press("move_down")
		await _press("move_right")
		_check(root.mode == mode and app.menu == panel and panel.selection == choices.size(), "fullscreen requires confirm")
	await _press("move_down")
	_check(panel.selection == panel.entries.size() - 1 and _visible("返回标题界面"), "return to title is last")
	await _press("move_left")
	await _press("move_right")
	_check(app.menu == panel and panel.selection == panel.entries.size() - 1, "directions cannot quit")
	await _press("move_down")
	_check(panel.selection == 0 and _visible("1/2"), "last row wraps to first page")
	await _press("move_up")
	_check(panel.selection == panel.entries.size() - 1 and _visible("2/2"), "first row wraps to last page")
	await _press("fc_cancel")
	_check(app.menu != panel and app.menu.selection == GameMenus.FieldCommand.SETTINGS, "back to commands")
	await _press("fc_confirm")
	await _press("move_up")
	await _press("fc_confirm")
	_check(app.mode == ScreenMode.TITLE and app.menu == null and app.state == null and not app.records_active,
			"confirm returns to title once")
	_check(app.title_scene.visible and app.title_music == SoundRules.TITLE_MUSIC, "title picture and music")
	await _press("fc_confirm")
	_check(app.records_active and app.menu is RecordPanel, "title accepts a fresh confirm")
	print("Inline settings touch=", GameDisplay.touch_enabled, " failures=", failures)
	quit(1 if failures else 0)
