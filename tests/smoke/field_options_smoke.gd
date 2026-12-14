## 通过野外菜单开关行军设置和像素字体，再在存档屋、世界地图和洞窟走实际格子。
extends SceneTree

var app: GameApplication
var errors := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ", label, " place=", app.state.place, " pos=", [app.state.x, app.state.y], " mode=", app.mode)
		errors += 1
	else:
		print("passed ", label)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func press(action: String) -> void:
	# 加速行军时一次显示帧可能推进多个逻辑帧。发出单格移动后立即松键。
	var step := app.mode == ScreenMode.WORLD and action.begins_with("move_")
	var start := Vector2i(app.state.x, app.state.y)
	Input.action_press(action)
	for i in 4:
		await process_frame
		if step and (app.moving or Vector2i(app.state.x, app.state.y) != start):
			break
	Input.action_release(action)
	await frames(8)


func spot(place: int, x: int, y: int) -> void:
	app.state.place = place
	app.state.x = x
	app.state.y = y
	app.reset_world_visuals()


func settings() -> bool:
	await press("fc_cancel")
	if app.mode != ScreenMode.MENU:
		return false
	await press("move_up")
	await press("fc_confirm")
	if app.mode != ScreenMode.MENU or app.menu.title != "设置":
		return false
	for i in 5:
		await press("move_down")
	return app.menu.selection == 5


func _initialize() -> void:
	GameplaySettings.settings_path = "user://field_options_smoke.json"
	var fixture := FileAccess.open(GameplaySettings.settings_path, FileAccess.WRITE)
	fixture.store_string('{"skipRandomEncounters":true}')
	fixture.close()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.begin_new_game()
	app.return_to_world()
	app.state.returns.clear()
	spot(1, 20, 469)
	await frames(8)
	var state := app.state
	await press("move_up")
	check(state.y == 469, "wall before toggle")
	if not await settings():
		printerr("Settings menu inaccessible ", app.mode, " ", app.menu)
		quit(1)
		return
	check(app.menu.entries[5].menu_label == "兵粮不消耗　关闭" and app.menu.entries[6].menu_label == "穿墙　关闭", "defaults off")
	await press("fc_confirm")
	check(app.menu.selection == 5 and GameplaySettings.no_food_consumption() and not GameplaySettings.walk_through_walls(), "food independent")
	await press("move_down")
	await press("fc_confirm")
	check(app.menu.selection == 6 and app.menu.entries[6].menu_label == "穿墙　开启", "wall toggle selected")
	await press("move_down")
	check(app.menu.entries[7].menu_label == "像素字体　开启", "old settings default to pixels")
	await press("fc_confirm")
	GameplaySettings.settings = null
	check(not GameplaySettings.pixel_font() and app.menu.selection == 7, "serif option persisted")
	await press("fc_confirm")
	check(app.menu.entries[7].menu_label == "像素字体　开启", "pixel font restored")
	await press("move_down")
	var track := app.audio_player.current_music
	var original := app.audio_player.looping_clip
	check(app.menu.entries[8].menu_label == "背景音乐　FC版" and "/FC/" in original.resource_path, "FC by default")
	await press("fc_confirm")
	GameplaySettings.settings = null
	var arranged := app.audio_player.looping_clip
	check(not GameplaySettings.fc_bgm() and app.menu.selection == 8 and app.menu.entries[8].menu_label == "背景音乐　新版", "arranged music persisted")
	check(app.audio_player.current_music == track and arranged != original and "/FC/" not in arranged.resource_path, "same track, new arrangement")
	await press("fc_confirm")
	GameplaySettings.settings = null
	check(GameplaySettings.fc_bgm() and app.audio_player.looping_clip == original, "FC music restored")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("user://field_options.png")
	GameplaySettings.settings = null
	check(GameplaySettings.no_food_consumption() and GameplaySettings.walk_through_walls(), "disk reload")
	check(GameplaySettings.pixel_font(), "pixel font persisted")
	await press("fc_cancel")
	await press("fc_cancel")
	await press("move_up")
	await press("move_up")
	check(state.y == 467 and not app.moving, "walk through room divider")
	check(not app.navigation.can_enter(state, 22, 467, true), "NPC collision")
	check(not app.navigation.can_enter(state, 16, 467, true), "room void")
	check(not app.navigation.can_enter(state, -1, 467, true), "map bounds")
	spot(0, 204, 164)
	state.food = 12
	state.food_march_counter = 1
	state.food_march_interval = 2
	state.food_march_cost = 3
	state.speed_steps = 12
	state.march_effects_explicit = true
	state.march_effect_flags = 0x42
	await press("move_up")
	check(state.y == 163 and state.food == 12 and state.food_march_counter == 1 and state.speed_steps == 11, "mountain, no food charge, speed ticks")
	await press("move_down")
	await press("move_down")
	check(state.y == 165 and state.food == 12, "river crossing")
	state.food = 0
	var troops: int = state.party[0].soldiers
	await press("move_up")
	check(state.y == 164 and state.party[0].soldiers == troops and app.mode == ScreenMode.WORLD, "empty rations")
	spot(41, 205, 522)
	await press("move_right")
	check(state.x == 206 and state.food_march_counter == 1 and app.mode == ScreenMode.WORLD, "cave wall and food")
	spot(126, 38, 130)
	await press("move_up")
	check(state.place == 1 and state.parent_place == 126, "normal shop entry")
	spot(1, 24, 473)
	await press("move_down")
	check(state.place == 126, "normal shop exit")
	spot(0, 204, 164)
	if not await settings():
		quit(1)
		return
	await press("fc_confirm")
	check(not GameplaySettings.no_food_consumption() and GameplaySettings.walk_through_walls(), "wall independent")
	await press("move_down")
	await press("fc_confirm")
	await press("fc_cancel")
	await press("fc_cancel")
	GameplaySettings.settings = null
	check(not GameplaySettings.no_food_consumption() and not GameplaySettings.walk_through_walls(), "off persisted")
	state.food = 12
	await press("move_up")
	check(state.y == 164 and state.food == 12, "blocked again")
	await press("move_right")
	check(state.x == 205 and state.food == 9 and state.food_march_counter == 0, "normal food charge resumes")
	print("Field options errors=", errors)
	quit(0 if errors == 0 else 1)
