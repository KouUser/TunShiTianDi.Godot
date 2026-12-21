extends SceneTree
## 窗口模式测试部将、五人战斗和战后音乐。加 -- --touch-controls 检查手机横屏。
var app: GameApplication
var failures := 0
var output: String
var sheet_bounds: Array[Rect2] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, note: String) -> void:
	if not ok:
		failures += 1
		push_error(note)


func _frame(tag: String) -> Array[String]:
	# 面板淡入使用实际时钟，先渲染一次注册窗口，再等透明度稳定。
	app.render_frame()
	var ready := Time.get_ticks_msec() + ceili(UiScene.WINDOW_ENTRANCE * 1000) + 40
	while Time.get_ticks_msec() < ready:
		await process_frame
	await app.capture_frame_async(output + tag + ".png")
	var labels: Array[String] = []
	for node in app.ui_scene.find_children("*", "Label", true, false):
		if node.is_visible_in_tree():
			labels.append(node.text)
	return labels


func _check_sheet(labels: Array[String]) -> void:
	for name in ["历练", "兵力", "地形", "会心", "当前装备", "习得计策", "习得阵法"] + GameOfficerSheet.STAT_LABELS:
		_check(labels.has(name), "部将缺少 " + name)
	var arrows := 0
	var tracks: Array[Rect2] = []
	var panels: Array[Rect2] = []
	for node in app.ui_scene.get_node("OfficerSheet").get_children():
		if not node.is_visible_in_tree():
			continue
		if node is NinePatchRect and node.texture == UiSkin.BOARD:
			panels.append(node.get_global_rect())
		if node is ColorRect and node.color == GameOfficerSheet.TRACK:
			tracks.append(node.get_global_rect())
		if node is TextureRect and node.texture in [UiSkin.left_cursor, UiSkin.right_cursor]:
			arrows += 1
			_check(absf(node.get_global_rect().get_center().y - root.size.y * 0.5) <= 1.0,
					"换将箭头居屏幕半高")
	_check(arrows == 2 and tracks.size() == 6, "两枚换将箭头和六条属性底槽")
	_check(panels.size() == 5, "部将资料由五块面板组成")
	if sheet_bounds.is_empty():
		sheet_bounds = panels
	for i in mini(panels.size(), sheet_bounds.size()):
		_check(panels[i].is_equal_approx(sheet_bounds[i]), "行军、编成所、战斗换将后各框位置与高度不变 %d" % i)
		_check(panels[i].position.y >= 0 and panels[i].end.y <= root.size.y, "部将面板保持在屏内")
	for rect in tracks:
		_check(rect.size.is_equal_approx(tracks[0].size) and is_equal_approx(rect.position.x, tracks[0].position.x),
				"属性底槽同宽同高并左对齐")


func _run() -> void:
	app = load("res://game/main/main.tscn").instantiate()
	# 依赖循环会让场景中的单位全部消失，运行时按需补建会掩盖这个错误。
	var scene := app.get_node("BattleScene") as BattleScene
	for side in 2:
		var officers := scene.get_child(side).get_children()
		_check(officers.size() == 7, "每侧预置七个阵位")
		for officer in officers:
			_check(officer is BattleUnitView, "战斗单位场景载入失败")
	root.add_child(app)
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(2160, 1080) if GameDisplay.touch_enabled else Vector2i(1280, 720)
	output = "user://officer-battle/" + ("touch-" if GameDisplay.touch_enabled else "pc-")
	app.begin_new_game()
	app.start_village_preview()
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	GameplaySettings.settings.input_memory = true
	GameplaySettings.settings.fc_bgm = GameDisplay.touch_enabled
	for i in 8:
		await process_frame
	var leader = app.state.party[0]
	app.state.strategist_id = leader.id
	GameMenus.show_member(app, leader)
	_check_sheet(await _frame("leader"))
	GameOfficerSheet.update_officer_sheet(app, FieldInputRules.RIGHT)
	_check_sheet(await _frame("next"))
	GameOfficerSheet.update_officer_sheet(app, app.CANCEL_BUTTON)
	_check(app.mode == ScreenMode.MENU and app.menu.selection == 1, "换将后一次返回定位到新武将")
	app.state.level = 50
	app.state.maximum_sp = 180
	for id in [0x88, 0x66]:
		app.state.recruit(id, app.database)
		GameOfficerSheet.show_officer_sheet(app, id, false, app.return_to_world)
		var labels := await _frame("officer-%d" % id)
		_check_sheet(labels)
		var tactics := BattleLoadout.available_field_tactics(id, app.state.level)
		for key in tactics:
			_check(labels.has(app.database.tactic(key).name), "未显示已习得计策 %d" % key)
		if id == 0x88:
			_check(tactics.size() == 23 and labels.has("伪退计") and not labels.has("嘲骂计")
					and not labels.has("心乱计") and labels.has("击柔计") and labels.has("倍击计"),
					"司马懿以伪退替代嘲骂，保留击柔和倍击")
		if id == 0x66:
			for form in FormationRules.MENU_ORDER:
				_check(labels.has(FormationRules.name(form)), "未显示已习得阵法 %d" % form)
	app.return_to_world()
	var reserve: Array = app.state.reserve.duplicate()
	app.state.reserve.assign([0xBC, 0xD5])
	GameRoster.show_roster_statistics(app, 0xBC)
	_check_sheet(await _frame("reserve"))
	GameOfficerSheet.update_officer_sheet(app, FieldInputRules.RIGHT)
	_check(app.statistics_officer == 0xD5, "编成所换将")
	_check_sheet(await _frame("reserve-next"))
	GameOfficerSheet.update_officer_sheet(app, app.CANCEL_BUTTON)
	_check(app.mode == ScreenMode.MENU and app.menu.selection == 1, "编成所返回时定位到新武将")
	app.state.reserve.assign(reserve)
	app.return_to_world()
	var enemies := []
	for id in [0xBC, 0xA9, 0xAA, 0xD7, 0x66]:
		enemies.append(BattleLoadout.from_character(app.database, id, 50, true, 50))
	GameBattle.initialize_battle(app, enemies, -1)
	_check(app.battle.allies.size() == 5, "五人满阵")
	var n := 0
	for unit in app.battle.allies + app.battle.enemies:
		unit.max_soldiers = 65535
		unit.soldiers = 65535 - n * 3827
		n += 1
	app.battle_controller.capture_army_state()
	app.battle_controller.begin_commands()
	await _frame("battle")
	var view = app.battle_controller.presentation
	app.battle_controller.selection = 5
	for i in 2:
		app.battle_controller.tick(1.0 / 60.0, -1, true, false, false)
	_check(view.phase == BattlePhase.STATISTICS and view.stats_index == 0, "战斗中打开首位敌将资料")
	_check_sheet(await _frame("enemy-first"))
	app.battle_controller.tick(1.0 / 60.0, 3, false, false, false)
	_check(view.stats_index == 4, "战斗换将可从首位跳至末位")
	var enemy_labels := await _frame("enemy")
	_check_sheet(enemy_labels)
	_check(not enemy_labels.has("心乱计"), "敌将资料不再显示心乱计")
	for key in enemies[4].tactic_ids:
		_check(enemy_labels.has(app.database.tactic(key).name), "敌将使用本场计策 %d" % key)
	app.battle_controller.begin_commands()
	app.state.gold = 3580
	app.state.experience = 11627
	app.state.food = 12345678
	var audio = app.audio_player
	var music := app.battle_music_for_presentation()
	var starts: int = audio.music_start_count(music)
	var wins: int = audio.music_start_count(SoundRules.VICTORY_MUSIC)
	_check(starts > 0 and audio.current_music == music, "战斗曲已开始")
	for enemy in enemies:
		enemy.soldiers = 0
	app.battle.update_outcome()
	app.battle_controller.capture_army_state()
	app.battle_controller.finish_outcome()
	_check(audio.current_music == SoundRules.VICTORY_MUSIC, "胜利消息立即切换音乐")
	for frame in 600:
		if app.battle_rewards_issued and view.revealed_characters >= view.message.length():
			break
		await process_frame
	_check(app.battle_rewards_issued, "正常发放战果")
	# 玩家停在结算画面，音乐仍由主循环选择。完整等待胜利曲自然结束。
	app.set_process(false)
	var end := Time.get_ticks_msec() + ceili((audio.looping_clip.get_length() + 0.25) * 1000)
	while Time.get_ticks_msec() < end:
		app.late_update()
		await process_frame
	_check(audio.music_start_count(music) == starts and not audio.looping.playing
			and audio.music_start_count(SoundRules.VICTORY_MUSIC) == wins + 1, "胜利曲只播一次，战斗曲未重启")
	var result := await _frame("result")
	_check(view.message.contains("获得兵粮") and view.revealed_characters >= view.message.length(), "战果三行全部显示")
	for key in ["历练", "经验", "金钱", "兵粮"]:
		_check(result.has(key), "结算缺少 " + key)
	_check(not result.has("等级"), "结算已改为历练")
	GameBattle.finish_battle_presentation(app)
	app.set_process(true)
	for frame in 180:
		if app.mode == ScreenMode.WORLD:
			break
		await process_frame
	_check(app.mode == ScreenMode.WORLD and audio.current_music == SoundRules.world_music(
			app.state, app.navigation.category(app.state.place)), "战后恢复地图音乐")
	GameBattle.initialize_battle(app, [BattleLoadout.from_character(app.database, 1, 1, true)], -1)
	app.late_update()
	_check(audio.current_music == app.battle_music_for_presentation() and audio.current_music >= 0, "下场正常播放战斗曲")
	print("OFFICER BATTLE ", root.size, " failures=", failures, " output=", ProjectSettings.globalize_path(output))
	quit(1 if failures else 0)
