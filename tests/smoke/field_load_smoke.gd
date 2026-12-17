extends SceneTree
## 使用独立的三档目录走行军菜单，比较同一存档反复读取后的遇敌和战斗乱数。

var app: GameApplication
var failures := 0
var output: String


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, note: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", note)


func press(action: StringName) -> void:
	if GameDisplay.touch_enabled:
		var key := app.touch_controls._keys[TouchControls.ACTIONS.find(action)]
		for down in [true, false]:
			var event := InputEventScreenTouch.new()
			event.pressed = down
			event.position = key.get_global_transform_with_canvas() * (key.size * 0.5)
			Input.parse_input_event(event)
			Input.flush_buffered_events()
	else:
		Input.action_press(action)
		await process_frame
		await process_frame
		Input.action_release(action)
	for i in 6:
		await process_frame


func capture(page: String) -> void:
	if DisplayServer.get_name() != "headless":
		await create_timer(0.25).timeout
		await app.capture_frame_async(output.path_join(page + ".png"))


func _run() -> void:
	output = "res://build/menu-load/" + ("touch" if GameDisplay.touch_enabled else "desktop")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.start_village_preview()
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	GameplaySettings.settings.input_memory = true
	var store := SaveStore.new("user://LoadSmoke/%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	app.saves = store
	app.state.gold = 4321
	app.state.random_seed = 12345678
	app.state.encounter_steps = 3
	var village := Vector3i(app.state.place, app.state.x, app.state.y)
	check(store.save(app.state, 2), "建立村庄测试档")
	var digest := FileAccess.get_sha256(store.path_for(2))
	app.begin_new_game()
	app.return_to_world()
	var previous := app.state
	var original_seed := previous.random_seed
	await press("fc_cancel")
	await press("move_up")
	await press("move_up")
	check(app.menu.selection == GameMenus.FieldCommand.LOAD, "从设置向上选择读取")
	await capture("commands")
	await press("fc_confirm")
	check(app.menu is RecordPanel and app.menu.selection == 1 and not app.records_active, "直接打开选档页")
	await capture("slots")
	await press("move_up")
	await press("fc_confirm")
	check(app.menu.selection == 0 and app.menu.question.is_empty(), "空档不执行读取")
	await press("move_down")
	await press("fc_confirm")
	check(app.menu.selection == 1 and app.menu.focus_slot == 2, "默认取消")
	await capture("confirm")
	await press("fc_cancel")
	check(app.menu.selection == 1 and app.menu.question.is_empty(), "退回原档位")
	await press("fc_cancel")
	check(app.shows_field_overview and app.menu.selection == GameMenus.FieldCommand.LOAD, "退回读取")
	await press("fc_confirm")
	await press("fc_confirm")
	# 选档后文件失效，读失败必须保留当前进度和乱数，并回原来的行军界面。
	app.saves = SaveStore.new(store.path_for(2) + "-unavailable")
	await press("move_up")
	await press("fc_confirm")
	check(not app.menu.question.is_empty() and app.menu.entries.size() == 1, "读取失败提示")
	app.saves = store
	await press("fc_confirm")
	check(app.menu.selection == 1 and not app.records_active and app.state == previous
			and app.active_slot == 1 and app.state.random_seed == original_seed, "取消和失败不改变当前游戏")
	await press("fc_confirm")
	await press("move_up")
	await press("fc_confirm")
	var rolls := {}
	var encounters := []
	for n in 12:
		if n > 0:
			if n % 2 == 1:
				app.show_records()
				app.menu.entries[1].selected.call()
			else:
				GameMenus.show_field_command_menu(app, GameMenus.FieldCommand.LOAD)
				app.menu.entries[app.menu.selection].selected.call()
			app.menu.entries[1].selected.call()
			if n % 2 == 0:
				app.menu.entries[0].selected.call()
		for frame in 100:
			if app.mode == ScreenMode.WORLD:
				break
			await process_frame
		check(app.mode == ScreenMode.WORLD and app.menu == null and not app.records_active
				and app.active_slot == 2 and app.state.gold == 4321 and app.state != previous
				and Vector3i(app.state.place, app.state.x, app.state.y) == village, "恢复村庄位置、档位和金钱")
		if n == 0:
			await capture("restored")
		var fresh := app.state.random_seed
		check(fresh != 0 and fresh != 12345678, "成功读取刷新乱数")
		check(app.state.encounter_steps == 3, "读档保留遇敌保护的剩余步数")
		var field := GameState.from_dict(app.state.to_dict())
		field.returns.clear()
		var steps := 1
		while steps < 512 and not EncounterRules.roll_step(field, 2, 0):
			steps += 1
		check(steps >= 3, "读档后还剩两步保护")
		encounters.append(steps)
		var enemies := GameBattle.build_garrison(app, app.database.data.battles[0])
		var battle := BattleEngine.new(GameBattle.build_allies(app), enemies, app.state.random_seed)
		rolls[battle.next(65536)] = true
	check(rolls.size() > 1 and encounters.min() != encounters.max(), "重复读取能改变战斗与遇敌结果")
	check(FileAccess.get_sha256(store.path_for(2)) == digest and store.try_load(2)[1].random_seed == 12345678,
			"反复读取不改写磁盘上的存档")
	GameMenus.show_field_save(app)
	check(app.menu.selection == 1, "再次保存默认指向读取的档位")
	print("Field load touch=", GameDisplay.touch_enabled, " rolls=", rolls.keys(),
			" encounter steps=", encounters, " failures=", failures)
	quit(0 if failures == 0 else 1)
