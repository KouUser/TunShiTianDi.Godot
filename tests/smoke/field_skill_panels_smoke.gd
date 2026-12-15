extends SceneTree
## 用实际菜单节点检查行军计策、阵法的上下分框和确认选项。

var app: GameApplication
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, note: String) -> void:
	if not ok:
		failures += 1
		push_error(note)


func _press(action: StringName) -> void:
	Input.action_press(action)
	await process_frame
	await process_frame
	Input.action_release(action)
	for i in 4:
		await process_frame


func _inspect(cost: int, note := "") -> void:
	await process_frame
	await process_frame
	var frames: Array[Rect2] = []
	var labels: Array[Label] = []
	for node in app.ui_scene.get_node("Menu").get_children():
		if not node.is_visible_in_tree():
			continue
		if node is NinePatchRect:
			frames.append(node.get_global_rect())
		elif node is Label:
			labels.append(node)
	frames.sort_custom(func(a, b): return a.position.x < b.position.x)
	_check(frames.size() == 5, "左侧列表、说明和右侧指令、历练及资源框")
	if frames.size() != 5:
		return
	var top := frames[0] if frames[0].position.y < frames[1].position.y else frames[1]
	var bottom := frames[1] if top == frames[0] else frames[0]
	_check(top.end.y < bottom.position.y and top.size.x == bottom.size.x, "说明必须在列表下方独立成框")
	var names := []
	var details := []
	var lines := []
	for label in labels:
		var pos := label.global_position
		if top.has_point(pos):
			names.append(label.text)
		if bottom.has_point(pos):
			details.append(label.text)
			if pos.x < bottom.get_center().x:
				lines.append(pos.y)
	_check(names == app.menu.entries.map(func(e): return e.menu_label), "上框只显示名称")
	_check(details.has("消耗　%d 点" % cost), "消耗与当前选择一致")
	_check(lines.size() == 2 and lines[0] < lines[1], "效果分为两行")
	_check(note.is_empty() or details.has(note), "状态提示 " + note)


func _inspect_confirmation() -> void:
	var frames: Array[Rect2] = []
	var answers := {}
	for node in app.ui_scene.get_node("Menu").get_children():
		if not node.is_visible_in_tree():
			continue
		if node is NinePatchRect:
			frames.append(node.get_global_rect())
		elif node is Label and node.text in ["是", "否"]:
			answers[node.text] = node.global_position
	_check(answers.size() == 2, "确认选项完整")
	if answers.size() != 2:
		return
	var yes: Vector2 = answers["是"]
	var no: Vector2 = answers["否"]
	for frame in frames:
		if not frame.has_point(yes):
			continue
		_check(frame.has_point(no) and no.y > yes.y and no.y - yes.y <= frame.size.y * 0.33,
				"是、否在同一个小框内紧凑排列")
		for other in frames:
			_check(frame == other or not frame.intersects(other), "确认框不遮挡问题、列表和右栏")
		return
	_check(false, "缺少确认选项框")


func _run() -> void:
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.begin_new_game()
	app.return_to_world()
	app.state.level = 50
	for id in [213, 176]:
		app.state.recruit(id, app.database)
	app.state.strategist_id = 213
	app.state.maximum_sp = 208
	NostalgicOfficer.restore_party_caps(app.state, app.database)
	app.state.heal_party()
	app.recalculate_strategy_capacity()
	GameFieldTactics.show_field_tactic_list(app)
	await _inspect(8)
	await _press("move_right")
	await _inspect(4)
	app.state.spent_sp = app.state.strategy_capacity
	GameFieldTactics.show_field_tactic_list(app)
	await _inspect(8, "策略点不足")
	app.state.spent_sp = 0
	GameFormation.show_field_formations(app)
	_check(app.menu.entries.size() == FormationRules.MENU_ORDER.size(), "全部阵法")
	for i in app.menu.entries.size():
		app.menu.selection = i
		var id: int = FormationRules.MENU_ORDER[i]
		await _inspect(FormationRules.cost(id), "" if FormationRules.can_carry(id) else "只能在战中布阵")
	app.menu.selection = 1
	await _press("fc_confirm")
	_check(app.menu.entries.size() == 2 and app.menu.entries[0].menu_label == "是", "打开布阵确认")
	_inspect_confirmation()
	await _press("move_down")
	_check(app.menu.selection == 1, "选择否")
	await _press("fc_confirm")
	await _inspect(0, "当前阵法")
	_check(app.state.spent_sp == 0, "取消布阵不扣点")
	print("Field skill panels touch=", GameDisplay.touch_enabled, " failures=", failures)
	quit(0 if failures == 0 else 1)
