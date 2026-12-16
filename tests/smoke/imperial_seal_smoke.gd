extends "res://tests/smoke/time_rift_smoke.gd"
## 窗口模式逐格行军。两个存档分别停在第一次交谈前、领印后，复用通关挑战的交互和读档驱动。
const SEAL := OfficerLoot.IMPERIAL_SEAL


func _passable(p: Vector2i, cheat := false) -> bool:
	var v := TimeRiftMap.encoded(p)
	var behavior := app.database.behavior_at(v.x, v.y, app.navigation.category(app.state.place),
			app.state.map_variants, app.state.place)
	return behavior < 0x0e and super._passable(p, cheat)


func _visit_ruins() -> bool:
	app.state.chapter = 2
	app.state.story_phase = 2
	app.state.food = 60000
	app.state.place = LuoyangRuins.PLACE
	app.state.x = 464
	app.state.y = 237
	app.state.zuo_ci_route.assign([113, 102, 126])
	app.state.returns.clear()
	var ret := GameState.WorldReturn.new()
	ret.place = 0
	ret.x = 119
	ret.y = 419
	app.state.returns.append(ret)
	app.reset_world_visuals()
	_expect(app.world_actors.definitions.has(TimeRift.SLOT), "废城访客")
	if not _walk(Vector2i(479, 210)):
		return false
	app.state.direction = 0
	await _picture("gate")
	if not _walk(Vector2i(492, 198)):
		return false
	app.state.direction = 0
	_expect(app.saves.save(app.state, 1), "交谈前存档")
	_reload(1)
	_expect(app.try_field_interaction() and app.dialogue.speaker_name == "林克斯", "访客身份")
	await _picture("intro")
	app.tick_field_dialogue_input(0.2, app.CONFIRM_BUTTON, app.CONFIRM_BUTTON)
	_expect("刘备将军" in app.dialogue.current, "按领队称呼")
	await _picture("trust")
	_advance_text()
	_expect(app.state.flag(TimeRift.SEAL_RECEIVED) and app.state.equipment_bag.count(SEAL) == 1, "领印")
	_expect(app.saves.save(app.state, 2), "领取后存档")
	_reload(2)
	_expect(app.try_field_interaction() and "拜托将军" in app.dialogue.current, "重访台词")
	await _picture("again")
	_advance_text()
	_expect(app.state.equipment_bag.count(SEAL) == 1, "不可重复领取")
	_expect(not OfficerLoot.has_imperial_seal(GameBattle.build_allies(app)), "放在装备袋不生效")
	GameMenus.show_equipment_menu(app)
	app.menu.entries[0].selected.call()
	app.menu.entries[4].selected.call()
	await _picture("equipment")
	app.menu.entries[0].selected.call()
	app.return_to_world()
	_expect(OfficerLoot.has_imperial_seal(GameBattle.build_allies(app)), "穿戴后生效")
	if not _walk(Vector2i(479, 208)):
		return false
	_step(0)
	_expect(app.state.place == 0, "正常出城")
	return not failed


func _reunion(slot: int) -> bool:
	_reload(slot)
	if slot == 2:
		_expect(app.state.remove_item(SEAL), "移除实物后仍应记得受托")
	app.state.campaign_cleared = true
	TimeRift.home(app.state)
	app.reset_world_visuals()
	if not _walk(Vector2i(188, 378)):
		return false
	app.state.direction = 0
	_expect(app.try_field_interaction(), "通关交谈")
	_expect(("交给你保管" in app.dialogue.current) == (slot == 2), "只在领过玉玺的存档追忆")
	await _picture("memory" if slot == 2 else "first_meeting")
	_advance_text()
	_expect(app.mode == ScreenMode.MENU, "保留挑战选项")
	app.menu.entries[1].selected.call()
	return not failed


func _run() -> void:
	await _setup_game("SEAL_OUT", "user://ImperialSealSmoke")
	var ok := await _visit_ruins()
	for slot in [1, 2]:
		if ok:
			ok = await _reunion(slot)
	print("Imperial seal ", "OK" if ok else "FAIL")
	quit(0 if ok else 1)
