extends SceneTree
## 通过行军菜单和实际 Label 节点核对军师任免、试穿、卸下及物品和装备的单行说明。

var app: GameApplication
var failures := 0
var home_frames: Array[Rect2] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, note: String) -> void:
	if not ok:
		failures += 1
		push_error(note)


func _press(action: StringName) -> void:
	if GameDisplay.touch_enabled:
		var index := TouchControls.ACTIONS.find(action)
		var button: Control = app.get_node("TouchControls/DirectionPad")
		var offset := Vector2.ZERO
		if index < TouchControls.A:
			offset = [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT][index] * button.size.x * 0.3
		else:
			button = app.get_node("TouchControls/Confirm" if index == TouchControls.A else "TouchControls/Cancel")
		var point := button.get_global_transform_with_canvas() * (button.size * 0.5 + offset)
		for pressed in [true, false]:
			var event := InputEventScreenTouch.new()
			event.position = point
			event.pressed = pressed
			Input.parse_input_event(event)
			Input.flush_buffered_events()
	else:
		Input.action_press(action)
		await process_frame
		await process_frame
		Input.action_release(action)
	for i in 4:
		await process_frame


func _labels() -> Array:
	await process_frame
	await process_frame
	var labels := []
	for node in app.ui_scene.get_node("Menu").get_children():
		if node is Label and node.is_visible_in_tree():
			labels.append(node.text)
	return labels


func _equipment_frames() -> Array[Rect2]:
	var frames: Array[Rect2] = []
	for node in app.ui_scene.get_node("Menu").get_children():
		if node is NinePatchRect and node.is_visible_in_tree():
			frames.append(node.get_global_rect())
	frames.sort_custom(func(a, b): return a.size.x > b.size.x if a.size.x != b.size.x else a.size.y < b.size.y)
	return frames


func _check_panel(item: String, effect: String, expected: Array, blocked := false) -> void:
	# 入场动画会改变文字的透明度，完成后再比对实际渲染颜色。
	await create_timer(UiScene.WINDOW_ENTRANCE).timeout
	var labels: Array = await _labels()
	var regular := FieldEquipmentView.ATTRIBUTES.slice(0, FieldEquipmentView.CRITICAL)
	for label in regular + expected:
		_check(labels.has(label), "%s 缺少 %s" % [item, label])
	_check(labels.has("会心") == expected.has("会心"), "会心只在几率变化时出现 " + item)
	for title in ["属性", "当前", "变化", "装备后", "卸下后", "当前装备", "装备大背包", "大背包"]:
		_check(not labels.has(title), "不再显示纵向表头 " + title)
	if blocked or item == "暂无装备":
		_check(not labels.has("↗") and not labels.has("↘"), "不能试穿时不显示增减")
	var frames := _equipment_frames()
	_check(frames.size() == 6 and frames == home_frames, "选中部位后沿用装备页原有六个框，位置和尺寸不变")
	if frames.size() != 6:
		return
	var footer: Rect2 = frames[0]
	var stats: Rect2 = frames[1]
	var officer: Rect2 = frames[2]
	var badge: Rect2 = frames[5]
	var resources: Rect2 = frames[3] if frames[3].intersects(badge) else frames[4]
	# 历练框在逻辑像素里取整数中心，奇数高度在放大后会差半个逻辑像素。
	var badge_height := roundi(badge.size.y / app.ui_scene.ratio)
	var resource_top := badge.position.y + (badge_height >> 1) * app.ui_scene.ratio
	_check(labels.has("金钱") and labels.has("历练") and resources.intersects(badge)
			and absf(resources.get_center().x - badge.get_center().x) <= 1.0
			and absf(resources.position.y - resource_top) <= 0.01, "历练小框独立居中，资源行显示金钱")
	_check(is_equal_approx(footer.size.x, stats.size.x) and stats.end.y < footer.position.y, "整行属性下方独立一行说明")
	_check(officer.end.y < stats.position.y and is_equal_approx(officer.position.x, stats.position.x), "武将框与下方属性表左对齐")
	for i in frames.size():
		for j in i:
			if frames[i] == badge and frames[j] == resources:
				continue
			_check(not frames[i].grow(-0.5).intersects(frames[j]), "装备页窗口互不遮挡")
	var headings := {}
	var stat_labels := []
	var line := ""
	var last_x := footer.end.x
	var end_x := 0.0
	for node in app.ui_scene.get_node("Menu").get_children():
		if not node is Label or not node.is_visible_in_tree():
			continue
		var pos: Vector2 = node.global_position
		if node.text in ["武器", "护甲", "头盔", "盾牌", "饰品"] or node.text.ends_with("★"):
			_check(officer.has_point(pos), "武将和当前装备在同一框内 " + node.text)
		if node.text in ["卸下", "暂无可用装备", "最强装备", "全部卸下"] or (item != "暂无装备" and node.text == item):
			_check(officer.has_point(pos) and pos.x > officer.get_center().x, "换装操作和备选装备都在原装备区内 " + node.text)
		if node.text in regular:
			_check(stats.has_point(pos), "六项属性放在同一长框内")
			headings[pos.y] = headings.get(pos.y, 0) + 1
		if stats.has_point(pos):
			stat_labels.append(node)
		if node.text == "↗" or node.text == "↘":
			var ink := ItemDetails.change_color(1 if node.text == "↗" else -1)
			_check(node.modulate.is_equal_approx(ink), "增加用绿色，减少用红色")
		if pos.y < stats.position.y:
			_check(not node.text.begins_with("攻击 ") and not node.text.begins_with("防御 "), "装备列表不重复数值")
		if not footer.has_point(pos):
			continue
		if node.text == "无法装备" or node.text == "会心":
			last_x = pos.x
			continue
		if node.text in ["↗", "↘"] or (node.text.ends_with("%") and not node.text.begins_with(item)):
			continue
		_check(line.is_empty() and node.get_line_count() == 1, "底部说明只占一行")
		line = node.text
		var font: Font = node.get_theme_font("font")
		var size: int = node.get_theme_font_size("font_size")
		end_x = node.global_position.x + node.scale.x * font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_check(line.begins_with(item) and (effect.is_empty() or line.contains(effect)), "说明与光标不符 " + line)
	_check(blocked == labels.has("无法装备") and end_x <= last_x, "说明须在右边界内，不能覆盖禁用提示")
	_check(headings.size() == 2 and headings.values().count(3) == 2, "常规属性固定三列两行")
	for i in stat_labels.size():
		var arrow: Label = stat_labels[i]
		if arrow.text not in ["↗", "↘"]:
			continue
		var old: Label = stat_labels[i - 1]
		var result: Label = stat_labels[i + 1]
		_check(old.global_position.x < arrow.global_position.x and arrow.global_position.x < result.global_position.x
				and old.global_position.y == result.global_position.y and result.modulate == arrow.modulate
				and (result.text.to_int() > old.text.to_int()) == (arrow.text == "↗"),
				"原值、箭头、换装结果同行，颜色与升降一致 " + item)


func _check_item(expected: String, action := "") -> void:
	var labels: Array = await _labels()
	var frames: Array[Rect2] = []
	for node in app.ui_scene.get_node("Menu").get_children():
		if node is NinePatchRect and node.is_visible_in_tree():
			frames.append(node.get_global_rect())
	_check(frames.size() == (6 if action.is_empty() else 7) and labels.has("金钱") and labels.has("历练"),
			"物品说明和历练各有独立的框，左侧无重复说明框")
	frames.sort_custom(func(a, b): return a.size.x > b.size.x)
	var footer := frames[0]
	for frame in frames.slice(1):
		_check(not footer.intersects(frame), "物品说明与操作或目标列表互不遮挡")
	if not action.is_empty():
		_check(labels.has(action), "物品操作中保留原说明 " + action)
	var lines := []
	for node in app.ui_scene.get_node("Menu").get_children():
		if not node is Label or not node.is_visible_in_tree() or not footer.has_point(node.global_position):
			continue
		lines.append(node.text)
		var font: Font = node.get_theme_font("font")
		var size: int = node.get_theme_font_size("font_size")
		var width := font.get_string_size(node.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		_check(node.get_line_count() == 1 and node.global_position.x + width * node.scale.x <= footer.end.x,
				"物品说明一行内放得下 " + node.text)
	if expected.is_empty():
		_check(lines.is_empty() and labels.has("暂无物品"), "空背包清空说明")
	else:
		_check(lines.size() == 1 and lines[0].contains(expected) and labels.count(lines[0]) == 1,
				"光标和物品说明相符 " + expected)


func _finish_messages() -> void:
	for i in 6:
		if app.mode != ScreenMode.DIALOGUE:
			return
		app.dialogue.complete_typing_for_validation()
		app.dialogue.continue_page()
	_check(app.mode != ScreenMode.DIALOGUE, "菜单对白应正常结束")


func _check_recovery(owner) -> void:
	var guan = app.state.member(0xA9)
	guan.base_soldiers = 430
	guan.soldiers = 362
	GameFieldTactics.show_field_tactic_targets(app, 0x0B, Callable())
	var roster := await _labels()
	_check(roster.has("362 / 430"), "计策选人显示关羽的当前兵力和上限")
	var before: Dictionary = owner.to_dict()
	for id in [OfficerLoot.GOLD_STONE, 0x31]:
		GameMenus.show_item_actions(app, owner.inventory.find(id))
		await _press("fc_confirm")
		_check(await _labels() == roster, "行军用药和计策显示同一份队伍兵力列表")
		if id == OfficerLoot.GOLD_STONE:
			await _press("fc_cancel")
			_check(owner.to_dict() == before and app.selected_member == app.state.party.find(owner),
					"取消用药保留原持有人和物品")
			await _check_item("恢复一名武将100点兵力")
	await _press("move_down")
	await _press("fc_confirm")
	_finish_messages()
	_check(guan.soldiers == 430 and owner.soldiers == before["soldiers"] and owner.quantity(0x31) == 1,
			"选中关羽补到上限，只消耗刘备的一颗赤心丹")
	var seed_before: int = app.state.random_seed
	GameMenus.show_item_actions(app, owner.inventory.find(OfficerLoot.GOLD_STONE))
	await _press("fc_confirm")
	await _press("move_down")
	await _press("fc_confirm")
	_finish_messages()
	_check(owner.quantity(OfficerLoot.GOLD_STONE) == 1 and app.state.random_seed == seed_before,
			"满兵时不消耗灵石，也不抽取消耗概率")
	guan.soldiers = 0
	guan.zero_soldier_alive = false
	GameMenus.show_item_actions(app, owner.inventory.find(0x30))
	await _press("fc_confirm")
	_check(app.menu.entries.size() == 1 and (await _labels()).has("0 / 430"), "招魂丹只列出败退武将")
	await _press("fc_confirm")
	_finish_messages()
	_check(guan.soldiers == 400 and owner.quantity(0x30) == 0, "筛选后第一行仍对应关羽")


func _check_strategist_after_equipment() -> void:
	app.state.strategist_id = 0xA8
	app.recalculate_strategy_capacity()
	var before := [app.state.strategy_capacity, app.state.sp, app.state.spent_sp]
	# 从装备选人页退回主菜单，再通过队列进入军师名单。
	for action in ["fc_cancel", "move_up", "fc_confirm", "move_down", "fc_confirm", "move_down", "move_down"]:
		await _press(action)
	var picker := app.menu
	await _press("fc_confirm")
	var labels := await _labels()
	_check(app.mode == ScreenMode.DIALOGUE and app.menu == picker and labels.has("张飞")
			and not labels.has("最强装备") and app.dialogue.current.contains("张飞无法担任军师"),
			"智力不足的提示应留在军师名单上，不能打开装备页")
	if app.mode != ScreenMode.DIALOGUE:
		return
	app.dialogue.complete_typing_for_validation()
	await _press("fc_confirm")
	_check(app.mode == ScreenMode.MENU and app.menu.selection == 2, "任命失败后仍选中张飞")
	if app.mode != ScreenMode.MENU:
		return
	await _press("move_up")
	var guan = app.state.member(0xA9)
	var troops: int = guan.soldiers
	guan.soldiers = 0
	picker = app.menu
	await _press("fc_confirm")
	_check(app.mode == ScreenMode.DIALOGUE and app.menu == picker, "败退武将的提示应留在军师名单上")
	_finish_messages()
	_check(app.mode == ScreenMode.MENU and app.menu.selection == 1 and app.state.strategist_id == 0xA8
			and before == [app.state.strategy_capacity, app.state.sp, app.state.spent_sp],
			"败退时保留关羽光标，两次失败都不应更换军师或扣除谋略点")
	guan.soldiers = troops
	if app.mode != ScreenMode.MENU:
		return
	picker = app.menu
	await _press("fc_confirm")
	_check(app.mode == ScreenMode.DIALOGUE and app.menu == picker and app.state.strategist_id == guan.id,
			"恢复兵力后可直接改任关羽，提示不切到装备页")
	_finish_messages()
	_check(app.mode == ScreenMode.WORLD, "任命成功后回到地图")
	GameMenus.show_strategists(app, 1)
	picker = app.menu
	await _press("fc_confirm")
	_check(app.mode == ScreenMode.DIALOGUE and app.menu == picker and app.state.strategist_id == -1
			and app.state.sp == 0, "撤任提示不切到装备页")
	_finish_messages()
	_check(app.mode == ScreenMode.WORLD, "撤任后回到地图")


func _check_appointment_after_departure() -> void:
	var zhang = app.state.member(0xAA)
	GameMenus.show_equipment_menu(app, zhang)
	await _press("fc_confirm")
	_check(app.field_item_list.is_valid() and app.selected_member == 2, "查看第三名武将的装备")
	for i in 3:
		await _press("fc_cancel")
	_check(app.mode == ScreenMode.WORLD and not app.field_item_list.is_valid(), "退出装备页释放个人刷新操作")
	_check(app.state.detach_story_member(zhang.id) and app.state.party.size() == 2, "第三名武将离队")
	GameMenus.show_field_command_menu(app, GameMenus.FieldCommand.TEAM)
	for action in ["fc_confirm", "move_down", "fc_confirm"]:
		await _press(action)
	var picker := app.menu
	await _press("fc_confirm")
	_check(app.mode == ScreenMode.DIALOGUE and app.menu == picker and app.state.strategist_id == 0xA8
			and app.dialogue.current.contains("刘备出任军师"), "任命刘备不读取已经离队的武将")
	_finish_messages()
	_check(app.mode == ScreenMode.WORLD, "任命刘备后正常回到地图")


func _run() -> void:
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	GameplaySettings.settings.input_memory = true
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.begin_new_game()
	app.return_to_world()
	var liu = app.state.member(0xA8)
	GameMenus.show_field_command_menu(app, GameMenus.FieldCommand.EQUIPMENT)
	_check("★" not in "".join(await _labels()), "空缺时不标军师")
	app.state.strategist_id = liu.id
	GameMenus.show_equipment_menu(app)
	var roster: Array = await _labels()
	_check(roster.count("刘备★") == 3 and roster.has("关羽") and app.field_name(liu) == "刘备", "军师显示在大将、队伍和军师栏")
	liu.base_soldiers = 1000
	liu.soldiers = 700
	liu.accessory = OfficerLoot.TIGER_TALLY
	liu.equipment_bag = [OfficerLoot.MENGDE_BOOK, OfficerLoot.TAIPING_ART, OfficerLoot.FAQIU_SEAL,
			OfficerLoot.SPEED_SHOES, OfficerLoot.XIANG_YU_GLOVES, 0x14B, 0x241]
	var before: Dictionary = liu.to_dict()
	var bag_before: Array = app.state.equipment_bag.duplicate()
	await _press("fc_confirm")
	await create_timer(UiScene.WINDOW_ENTRANCE).timeout
	var home: Array = await _labels()
	home_frames = _equipment_frames()
	_check(home_frames.size() == 6, "首页不另设背包框")
	_check(app.menu.entries.size() == 7 and home.has("武器") and home.has("虎符") and home.has("全部卸下")
			and not home.has("当前装备") and not home.has("装备大背包") and not home.has("大背包")
			and not home.has("孟德新书") and not home.has("卸下") and not home.has("↘"), "首页隐藏背包、表头与换装预览")
	app.menu.selection = 4
	await _press("fc_confirm")
	_check(app.menu.entries.size() == 6 and app.menu.entries[0].menu_label == "卸下", "只列出卸下和可用饰品")
	await _press("move_down")
	await _check_panel("孟德新书", "智力+20", ["刘备★", "1200", "↘", "1000", "203", "↗", "223"])
	await _press("move_down")
	await _check_panel("太平要术", "计策伤害提高5%", ["1200", "↘", "1000"])
	await _press("move_down")
	await _check_panel("发丘印", "增加20个百分点，多枚不叠加", ["1200", "↘", "1000"])
	await _press("fc_cancel")
	_check(app.menu.selection == 4 and not (await _labels()).has("孟德新书"), "取消收起列表并回到饰品行")
	app.menu.selection = 0
	await _press("fc_confirm")
	await _check_panel("铜剑", "攻击 20", ["卸下", "20", "↘", "0"])
	_check(not (await _labels()).has("八宝麒麟弓"), "刘备不能使用的弓不列入可换武器")
	await _press("fc_cancel")
	_check(liu.to_dict() == before, "试穿、预览卸下和取消不能改变兵力或装备")
	var preview := FieldEquipmentView.new(app, liu)
	for index in liu.gear_indices():
		preview.preview(app, liu, index)
		var real := GameState.PartyMember.from_dict(before)
		real.equipment_bag = bag_before.duplicate()
		if real.toggle_equipment(index):
			_check(preview.projected == FieldEquipmentView.attributes(app, real), "试穿与实际装备不符 %d" % index)
		else:
			_check(preview.blocked and preview.projected.is_empty(), "武器不匹配时不显示虚假的加成")
	_check(liu.to_dict() == before and app.state.equipment_bag == bag_before, "预览不写回背包")
	await _press("fc_confirm")
	await _press("fc_confirm")
	_finish_messages()
	_check(liu.weapon == 0 and app.menu.selection == 0 and app.menu.entries.size() == 7
			and app.state.equipment_bag.has(0x109), "确认卸下后武器回到共享库存，光标留在原部位")
	await _press("fc_confirm")
	_check(app.menu.entries[0].menu_label != "卸下" and not (await _labels()).has("交给"), "空位可直接换装")
	app.menu.selection = app.menu.entries.size() - 1
	await _press("fc_confirm")
	_finish_messages()
	_check(liu.to_dict() == before and app.state.equipment_bag == bag_before, "直接重新装备后物品和属性守恒")
	await _press("move_up")
	_check(app.menu.selection == 5, "从武器上移选中最强装备")
	var labels: Array = await _labels()
	var positions := {}
	for node in app.ui_scene.get_node("Menu").get_children():
		if node is Label and node.is_visible_in_tree() and node.text in ["最强装备", "全部卸下", "武器"]:
			positions[node.text] = node.get_global_rect().get_center()
	_check(positions.size() == 3 and positions["最强装备"].x < positions["全部卸下"].x
			and absf(positions["最强装备"].y - positions["全部卸下"].y) < 1.0
			and positions["最强装备"].y < positions["武器"].y, "最强装备和全部卸下在武器上方同一行")
	_check(labels.has("最强装备") and labels.has("全部卸下") and liu.to_dict() == before
			and app.state.equipment_bag == bag_before, "整套预览不消耗库存")
	var best: Array = liu.best_loadout(app.database)
	await _press("fc_confirm")
	_check(liu.accessory == OfficerLoot.TIGER_TALLY and liu.weapon == best[0], "最强装备应用预览结果并保留饰品")
	await _press("move_right")
	_check(app.menu.selection == 6, "同一行向右选择全部卸下")
	await _press("fc_confirm")
	_check(liu.worn_indices().is_empty() and app.state.equipment_bag.size() == bag_before.size() + 5, "一键卸下全部五件")
	var zhang = app.state.member(0xAA)
	app.selected_member = app.state.party.find(zhang)
	zhang.equipment_bag = [OfficerLoot.CRITICAL_SPEAR, OfficerLoot.BENHU_TALLY]
	app.state.strategist_id = -1
	GameMenus.show_equipment_actions(app, 0)
	app.menu.selection = 1
	await _check_panel("会心枪", "攻击 200", ["20", "↗", "200", "会心", "6.25%", "21.09%"])
	zhang.weapon = OfficerLoot.CRITICAL_SPEAR
	GameMenus.show_equipment_actions(app, 4)
	await _check_panel("贲虎符", "80", ["会心", "21.09%", "↗", "100%"])
	zhang.base_soldiers = 55000
	zhang.accessory = OfficerLoot.BENHU_TALLY
	zhang.equipment_bag = [OfficerLoot.TIGER_TALLY]
	GameMenus.show_equipment_actions(app, 4)
	app.menu.selection = 1
	await _check_panel("虎符", "兵力", ["55000", "↗", "66000", "会心", "100%", "↘", "21.09%"])
	zhang.base_soldiers = 91340
	GameMenus.show_equipment_actions(app, 4)
	app.menu.selection = 1
	await _check_panel("虎符", "兵力", ["91340", "↗", "109608", "会心", "100%", "↘", "21.09%"])
	zhang.unequip_all()
	zhang.equipment_bag.clear()
	GameMenus.show_equipment_actions(app, 0)
	await _check_panel("暂无装备", "", ["暂无可用装备"])
	await _press("fc_cancel")
	_check(app.menu.selection == 0 and app.menu.entries.size() == 7, "空列表可正常返回")
	GameMenus.show_inventory(app)
	liu.inventory.clear()
	liu.item_counts.clear()
	for id in [0x31, 0x31, SupplementalItems.CAMPING_TENT, 0x28, 0x2B, 0x30,
			SupplementalItems.TACTICS_PILL, OfficerLoot.GOLD_STONE, OfficerLoot.STRATEGY_BOOK]:
		liu.add_item(id)
	GameMenus.show_member_inventory(app)
	await _check_item("恢复一名武将100点兵力")
	await _press("move_down")
	await _check_item("恢复全军兵力，补满策略点")
	app.menu.selection = 6
	await _check_item("1/4概率消耗")
	await _press("fc_confirm")
	await _check_item("1/4概率消耗", "丢弃")
	await _press("move_down")
	await _press("fc_confirm")
	await _check_item("1/4概率消耗", "关羽")
	await _press("fc_cancel")
	await _check_recovery(liu)
	liu.inventory.clear()
	liu.item_counts.clear()
	GameMenus.show_member_inventory(app)
	await _check_item("")
	for command in [GameMenus.FieldCommand.ITEMS, GameMenus.FieldCommand.EQUIPMENT]:
		GameMenus.show_field_command_menu(app, command)
		await _labels()
		await _press("fc_confirm")
		await _press("move_down")
		await _press("move_down")
		await _press("fc_confirm")
		await _press("fc_cancel")
		_check(app.menu.selection == 2 and app.state.party[app.selected_member] == zhang,
				"空列表返回后仍选中张飞 %d" % command)
		await _press("fc_cancel")
		_check(app.menu.selection == command, "再次返回保留主菜单指令 %d" % command)
		await _press("fc_confirm")
		_check(app.menu.selection == 2, "从主菜单重新进入仍选中张飞 %d" % command)
		await _press("move_up")
		await _press("fc_confirm")
		await _press("fc_cancel")
		_check(app.menu.selection == 1 and app.state.party[app.selected_member].id == 0xA9,
				"改选关羽后返回应停在关羽 %d" % command)
	await _check_strategist_after_equipment()
	await _check_appointment_after_departure()
	print("Field equipment touch=", GameDisplay.touch_enabled, " failures=", failures)
	quit(0 if failures == 0 else 1)
