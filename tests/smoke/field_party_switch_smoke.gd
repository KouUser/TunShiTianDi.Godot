extends "res://tests/smoke/field_equipment_smoke.gd"
## 窗口输入回归。用与物理槽位不同的队列，检查列队兵力、武将表字和装备页换人。


func _capture(name: String) -> void:
	await create_timer(UiScene.WINDOW_ENTRANCE + 0.12).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://" + name + ".png")


func _check_order() -> void:
	GameMenus.show_formation(app)
	var labels: Array = await _labels()
	_check(labels.has("待选") and labels.has("已排") and labels.count("兵力") == 2, "队列两栏显示兵力")
	for member in app.state.party:
		_check(labels.count("%d/%d" % [member.soldiers, member.maximum_soldiers]) == 1, "兵力对应武将 %d" % member.id)
	await _press("move_down")
	await _press("fc_confirm")
	var gan = app.state.member(0xCF)
	_check(app.field_order.selected == [gan.physical_slot], "按显示顺序选中甘宁")
	await _press("fc_cancel")
	_check(app.field_order.selected.is_empty() and app.field_order.remaining[1] == gan.physical_slot, "撤销后恢复原位")
	await _press("fc_confirm")
	await _press("fc_confirm")
	labels = await _labels()
	_check(labels.count("%d/%d" % [gan.soldiers, gan.maximum_soldiers]) == 1 and labels.has("诸葛亮★"), "移到已排后兵力不丢失，军师保留标记")
	await _capture("order")
	for i in 5:
		await _press("fc_confirm")
	_check(app.field_order.remaining.is_empty() and app.state.formation[1] == gan.id, "七人队列排完")
	await _press("fc_confirm")


func _check_switch() -> void:
	var liu = app.state.member(0xA8)
	var gan = app.state.member(0xCF)
	app.state.equipment_bag.clear()
	liu.accessory = OfficerLoot.TIGER_TALLY
	gan.accessory = 0
	app.selected_member = app.state.party.find(liu)
	GameMenus.show_member_equipment(app)
	await _labels()
	for slot in OfficerInventory.SLOTS.size():
		if slot > 0:
			await _press("move_down")
		await _press("move_right")
		_check(app.menu.selection == slot and app.state.party[app.selected_member] == gan, "关闭记忆时向右换将保持部位 %d" % slot)
		await _press("move_left")
		_check(app.menu.selection == slot and app.state.party[app.selected_member] == liu, "向左切回保持部位 %d" % slot)
	_check(liu.accessory == OfficerLoot.TIGER_TALLY and gan.accessory == 0 and app.state.equipment_bag.is_empty(), "换将不改变装备或背包")
	await _press("move_down")
	await _press("move_right")
	_check(app.menu.selection == 6 and app.state.party[app.selected_member] == liu, "顶部左右只切换整套操作")
	await _press("move_left")
	_check(app.menu.selection == 5, "返回最强装备")
	await _press("move_up")
	await _press("move_left")
	_check(app.menu.selection == 4 and app.state.party[app.selected_member].id == app.state.formation.back(), "向左绕到队尾并保留饰品位")
	await _press("move_right")
	_check(app.menu.selection == 4 and app.state.party[app.selected_member] == liu, "向右绕回队首")
	await _press("move_right")
	_check(app.menu.selection == 4 and app.state.party[app.selected_member] == gan and (await _labels()).has("甘宁"), "按队列向右换将并刷新姓名")
	await _capture("gear")
	await _press("fc_confirm")
	_check(app.menu.entries.is_empty(), "无可穿戴饰品")
	await _press("move_left")
	_check(app.menu.entries.size() == 1 and app.menu.entries[0].menu_label == "卸下", "空列表也能切回有装备的武将")
	await _press("fc_confirm")
	_finish_messages()
	_check(liu.accessory == 0 and gan.accessory == 0 and app.state.equipment_bag == [OfficerLoot.TIGER_TALLY], "卸下正确武将的饰品")
	GameplaySettings.settings.input_memory = true
	GameMenus.show_member_equipment(app, 4)
	await _labels()
	await _press("fc_confirm")
	await _press("move_right")
	await _press("fc_confirm")
	_finish_messages()
	_check(liu.accessory == 0 and gan.accessory == OfficerLoot.TIGER_TALLY and app.state.equipment_bag.is_empty(), "切换后仅新武将穿戴")
	await _press("fc_cancel")
	_check(app.menu.selection == 1, "返回列表保留换将后的队列位置")


func _run() -> void:
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.begin_new_game()
	app.return_to_world()
	for id in [0x5F, 0xCF, 0xD5, 0x55]:
		app.state.recruit(id, app.database)
	app.state.formation.assign([0xA8, 0xCF, 0x5F, 0xD5, 0x55, 0xAA, 0xA9])
	app.state.strategist_id = 0xD5
	for member in app.state.party:
		member.base_soldiers = 123450 + member.physical_slot
		member.soldiers = 0 if member.id == 0x55 else 100000 + member.physical_slot
	await _check_order()
	for id in [0xCF, 0x5F]:
		GameOfficerSheet.show_officer_sheet(app, id, false, app.return_to_world)
		await _capture("officer-%d" % id)
		var style := "兴霸" if id == 0xCF else "文珪"
		var found := false
		for label in app.ui_scene.find_children("*", "Label", true, false):
			if label.is_visible_in_tree() and label.text == style:
				found = true
		_check(found, "武将表字 %d" % id)
	app.return_to_world()
	await _check_switch()
	print("Field party touch=", GameDisplay.touch_enabled, " failures=", failures)
	quit(0 if failures == 0 else 1)
