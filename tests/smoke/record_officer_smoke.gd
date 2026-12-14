## 走徐州存档屋实际输入链和存档读回。单独的测试目录不接触玩家档位。
extends SceneTree

var app: GameApplication
var errors := 0


func _initialize() -> void:
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.saves = SaveStore.new("user://test_record_officer/%s" % OS.get_process_id())
	app.begin_new_game()
	app.return_to_world()
	app.active_slot = 2
	var state := app.state
	state.place = 126
	state.x = 38
	state.y = 129
	state.returns.clear()
	if not WorldTransitionRules.try_apply(state, app.database, 0x0e) or state.place != 1:
		printerr("No record office")
		quit(1)
		return
	state.x = 22
	state.y = 469
	state.direction = 0
	app.reset_world_visuals()
	await wait_frames(8)
	for route in ["save", "call", "cancel", "no", "back", "save_error", "arrival", "same_town", "save"]:
		if not await visit(route):
			errors += 1
			printerr("Failed ", route, " mode=", app.mode, " pos=", [state.x,state.y], " menu=",app.menu)
			break
		print("passed ", route)
	print("Record officer errors=", errors)
	quit(0 if errors == 0 else 1)


func wait_frames(count: int) -> void:
	for i in count:
		await process_frame


func press(key: String) -> void:
	Input.action_press(key)
	await wait_frames(5)
	Input.action_release(key)
	await wait_frames(4)


func wait_for(target: int) -> bool:
	for i in 500:
		if app.mode == target:
			await wait_frames(3)
			return app.mode == target
		if app.mode == ScreenMode.DIALOGUE and app.dialogue != null and not app.dialogue.is_typing:
			await press("fc_confirm")
		else:
			await process_frame
	return false


func visit(route: String) -> bool:
	if route == "arrival":
		app.state.story_phase = 2
		if CampaignRuntime.current_court(app.state) == 126:
			return false
	app.active_slot = 1
	var old_hash := FileAccess.get_sha256(app.saves.path_for(2)) if app.saves.exists(2) else ""
	if route == "save_error":
		# 只有备份的档位也不允许被覆盖。
		var backup := FileAccess.open(app.saves.path_for(3) + ".backup", FileAccess.WRITE)
		backup.store_string("keep")
		backup.close()
	app.state.gold += 7
	await press("fc_confirm")
	if not await wait_for(ScreenMode.MENU) or app.menu == null or app.menu != app.record_officer_retained_menu:
		return false
	if route in ["call", "arrival", "same_town"]:
		await press("move_down")
		if app.menu.selection != 1:
			return false
		await press("fc_confirm")
	elif route == "cancel":
		await press("fc_cancel")
	else:
		await press("fc_confirm")
		if not app.menu is RecordPanel or app.menu.slots.size() != 3 or app.menu.selection != 0:
			return false
		await press("move_down")
		if route == "save_error":
			await press("move_down")
		if route != "back":
			await press("fc_confirm")
		if route == "save_error":
			if not app.menu.question.contains("恢复副本") or app.saves.exists(3):
				return false
			if FileAccess.get_file_as_string(app.saves.path_for(3) + ".backup") != "keep":
				return false
			await press("fc_confirm")
		elif route != "back" and not old_hash.is_empty():
			if app.menu.selection != 1 or app.menu.entries[1].menu_label != "取消":
				return false
			if route == "save":
				await press("move_up")
			await press("fc_confirm")
		if route == "save":
			if app.active_slot != 2 or not app.menu.question.contains("已保存"):
				return false
			await press("fc_confirm")
		else:
			if app.active_slot != 1 or FileAccess.get_sha256(app.saves.path_for(2)) != old_hash:
				return false
			await press("fc_cancel")
			if app.menu == null or app.menu != app.record_officer_retained_menu:
				return false
			await press("fc_cancel")
	if not await wait_for(ScreenMode.WORLD):
		return false
	if app.menu != null or app.dialogue != null or app.record_officer_retained_menu != null:
		return false
	if route == "save":
		var result: Array = app.record_directory().try_load(2)
		return result[0] and result[1].gold == app.state.gold and result[1].place == 1 and result[1].parent_place == 126
	if route in ["arrival", "same_town"]:
		return CampaignRuntime.current_court(app.state) == 126
	return true
