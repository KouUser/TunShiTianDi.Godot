extends SceneTree
## 窗口实测。遍历所有地点和地图分页，检查转场、五人阵位、八种战场、灯光与环境粒子。

const AIR := HdAtmosphere.Kind

var app: GameApplication
var output := "user://hd2d_check"
var failed := false


func _initialize() -> void:
	call_deferred("_run")


func _expect(ok: bool, what: String) -> void:
	if not ok:
		failed = true
		push_error(what)


func _settle(count := 6) -> void:
	for i in count:
		await RenderingServer.frame_post_draw


func _shot(tag: String) -> void:
	await _settle()
	var image := root.get_texture().get_image()
	_expect(image.save_png(output.path_join(tag + ".png")) == OK, "capture " + tag)
	print(tag, " ", image.get_size(), " tile=", app.state.x, ",", app.state.y)


func _check_air(stage: HdField, expected: int, tag: String) -> void:
	var air := stage.atmosphere
	var active := expected != AIR.CLEAR
	var count := air.drift.multimesh.visible_instance_count
	_expect(air.kind == expected and air.visible == active, tag + " atmosphere")
	_expect((count > 0) == active, tag + " particles")
	_expect(air.shafts.visible == (expected in [AIR.CITY, AIR.COAST]), tag + " sunbeams")
	_expect(air.particles.get_shader_parameter("extent") == Vector2(stage.size) / StitchedMap.DETAIL,
		tag + " particle canvas")


func _particle_motion() -> void:
	# 只拍相机的环境层，排除水波、人物和树影造成的帧差。
	var field: HdField = load("res://game/world/hd2d/hd_field.tscn").instantiate()
	root.add_child(field)
	field.ground.hide()
	field.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var air := field.atmosphere
	for width in [256, 428]:
		field.frame_ground(Vector2i(width, 240) * StitchedMap.DETAIL, Vector2.ZERO)
		air.clear()
		await _settle(2)
		var empty := field.get_texture().get_image().get_data()
		for effect in [AIR.SNOW, AIR.PETALS, AIR.DUST, AIR.CITY, AIR.COAST, AIR.BREEZE]:
			air._select(effect)
			air.scroll(Vector2.ZERO, 1.0)
			await _settle(2)
			var start := field.get_texture().get_image()
			air.scroll(Vector2.ZERO, 2.5)
			await _settle(2)
			var end := field.get_texture().get_image()
			_expect(start.get_data() != empty and start.get_data() != end.get_data(),
				"no motion at width %d effect %d" % [width, effect])
			if width > 256 and effect == AIR.SNOW:
				var side := Rect2i(0, 0, (width - 256) * StitchedMap.DETAIL / 2, field.size.y)
				for x in [0, field.size.x - side.size.x]:
					side.position.x = x
					_expect(start.get_region(side).get_data() != end.get_region(side).get_data(),
						"missing snow at x=%d" % x)
	field.queue_free()


func _visit(x: int, y: int, place: int, tag: String, mood: int, direction := 2) -> void:
	app.state.x = x
	app.state.y = y
	app.state.place = place
	app.state.direction = direction
	app.reset_world_visuals(true)
	app.return_to_world()
	await _shot(tag)
	var stage := app.world_scene.hd_field
	_expect(stage.lighting.mood == mood, tag + " lighting")
	_expect(stage.scenery.mesh != null, tag + " missing scenery")
	_expect((stage.petals.multimesh != null) == (place == 127), tag + " petals")
	var effects := {"blossom": AIR.PETALS, "city": AIR.CITY, "camp": AIR.DUST,
		"snow": AIR.SNOW, "jizhou": AIR.SNOW, "changshan": AIR.SNOW}
	_check_air(stage, effects.get(tag, AIR.CLEAR), tag)


func _all_maps() -> void:
	var world := app.world_scene
	var locations := 0
	var pages := 0
	var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/maps/index.json"))
	for key in index:
		var place := int(key)
		var layout := world.backdrop.layout_for(place)
		_expect(layout != null and layout.pages.size() == index[key].size(), "pages at %s" % place)
		if layout == null:
			continue
		locations += 1
		for page in layout.pages:
			# 选靠近中央的有效格。不能隔着室内的黑区观察相邻房间。
			var sample := page.bounds.get_center()
			var best := 1000000
			for i in page.baked.size():
				if page.baked[i] == 0:
					continue
				var cell := page.bounds.position + Vector2i(i % page.bounds.size.x, i / page.bounds.size.x)
				var distance := cell.distance_squared_to(page.bounds.get_center())
				if distance < best:
					best = distance
					sample = cell
					if best == 0:
						break
			app.state.x = sample.x
			app.state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(sample.y)
			app.state.place = place
			world.render(app.state, sample.x * 16, sample.y * 16, 1.0, 1.0, false, app.wide_canvas_width(), false)
			await _settle(2)
			for cell in world._water_cells:
				if world.water_layer.get_cell_source_id(cell) == WorldScene.SHADOW_WATER_SOURCE:
					_expect(false, page.image_path + " square water shadow at " + str(cell))
					break
			var field := world.hd_field
			_expect(field._place == place and field.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
				page.image_path + " stale stage")
			# 场景里序列化的 ViewportTexture 是代理，RID 与目标纹理不同。
			var display := world.get_node("Display").texture as ViewportTexture
			_expect(not world.actors_root.visible and world.get_node(display.viewport_path) == field,
				page.image_path + " duplicate presentation")
			_expect(field.size == world.viewport.size, page.image_path + " resolution")
			var frame := field.get_texture().get_image()
			var lit := false
			for dy in range(-64, 65, 8):
				for dx in range(-64, 65, 8):
					if frame.get_pixelv(frame.get_size() / 2 + Vector2i(dx, dy)).v > 0.09:
						lit = true
						break
				if lit:
					break
			_expect(lit, page.image_path + " empty center " + str(sample))
			pages += 1
	print("HD maps=", locations, " pages=", pages)


func _battlefields() -> void:
	app.world_scene.set_native_active(false)
	app.battle_scene.set_native_active(true)
	app.ui_scene.set_native_active(true)
	var allies := []
	var enemies := []
	for id in [0xa8, 0xa9, 0xaa, 0xb0, 0xd7]:
		allies.append(BattleLoadout.from_character(app.database, id, 40))
	for id in [0x70, 0x71, 0x78, 0x83, 0x88]:
		enemies.append(BattleLoadout.from_character(app.database, id, 40, true))
	var battle := BattleEngine.new(allies, enemies)
	battle.database = app.database
	var state := BattleViewState.new()
	state.phase = BattlePhase.FIRST_COMMAND
	var view := BattleView.new(app.database, app.art)
	var scene := app.battle_scene
	var effects := [AIR.CLEAR, AIR.DUST, AIR.BREEZE, AIR.COAST, AIR.DUST, AIR.CITY, AIR.DUST, AIR.CLEAR]
	for terrain in BattleBackdrop.TERRAIN_COUNT:
		state.backdrop = terrain
		app.ui_scene.begin(app.wide_canvas_width(), &"BattleHud", scene)
		view.draw(app.ui_scene, battle, state)
		app.ui_scene.finish()
		await _settle(10)
		_expect(scene.terrain_image.visible and scene.battlefield.terrain == terrain, "battle backdrop")
		_check_air(scene.battlefield, effects[terrain], BattleBackdrop.TERRAIN_NAMES[terrain])
		_expect(scene.battlefield._foot_count == 10, "contact shadows")
		for side in 2:
			_expect(scene.unit(side, 0).body.position.y == 47 and scene.unit(side, 4).body.position.y == 151,
				"formation moved with terrain")
		await _shot("battle_" + BattleBackdrop.TERRAIN_NAMES[terrain])
	scene.set_native_active(false)
	_expect(scene.battlefield.render_target_update_mode == SubViewport.UPDATE_DISABLED, "battle left running")


func _snow_battle() -> void:
	# 从冀州城外进入原来的攻城战，验证快照和实景不串材质，雪不会改变战场类别。
	app.state.place = 0
	app.state.x = 268
	app.state.y = 93
	app.reset_world_visuals(true)
	app.return_to_world()
	app.render_frame()
	await _shot("jizhou_road")
	_check_air(app.world_scene.hd_field, AIR.SNOW, "jizhou road")
	var record = app.database.data.battles[0x1a]
	GameBattle.initialize_battle(app, GameBattle.build_garrison(app, record), 0x1a)
	app.battle_controller.presentation.hide_army = false
	app.battle_controller.presentation.phase = BattlePhase.FIRST_COMMAND
	app.render_frame()
	await _shot("battle_snow")
	var stage := app.battle_scene.battlefield
	_expect(stage.terrain == BattleBackdrop.BackdropTerrain.CITY, "snow changed siege")
	_check_air(stage, AIR.SNOW, "snowy siege")
	_expect(stage.atmosphere.particles != app.world_scene.hd_field.atmosphere.particles, "shared weather")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("HD-2D smoke requires a window")
		quit(2)
		return
	if not OS.get_environment("HD_OUTPUT").is_empty():
		output = OS.get_environment("HD_OUTPUT")
	DirAccess.make_dir_recursive_absolute(output)
	GameplaySettings.settings_path = output.path_join("settings.json")
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.begin_new_game()
	app.return_to_world()
	await _shot("home")
	_expect(app.world_scene.hd_field.lighting.mood == HdLighting.Mood.HOME, "opening house")
	app.start_village_preview()
	_expect(app.saves.path_for(1).begins_with("user://HD2DPreview/"), "isolated preview save")
	_expect(app.state.returns.size() == 1 and app.state.returns[0].place == 0, "return to world")
	await _shot("bridge")
	# 0x28 页的 80、81 共用流动明水，阴影位置随原画的象限变化。
	var river := app.world_scene._water_cells
	for tile: Vector2i in [Vector2i(386, 357), Vector2i(388, 357)]:
		var mask := 0
		for q in 4:
			var cell := tile * 2 + Vector2i(q & 1, q >> 1)
			if river.has(cell) and river[cell].z:
				mask |= 1 << q
		_expect(mask == (7 if tile.x == 386 else 1), "FC2 river shadow at " + str(tile))
	var live := root.get_texture().get_image()
	var frozen := SceneCapture.new(app, app.wide_canvas_width())
	frozen.render_world(app, true)
	await _settle(4)
	var shot := frozen.texture().get_image()
	_expect(shot != null and not shot.is_empty(), "transition snapshot")
	var capture: HdField = frozen.viewport.get_node("WorldScene/HdField")
	_check_air(capture, AIR.PETALS, "bridge transition")
	_expect(capture.atmosphere.drift.multimesh != app.world_scene.hd_field.atmosphere.drift.multimesh,
		"shared transition particles")
	shot.save_png(output.path_join("transition.png"))
	# 队长的黑描边可能正好压住中心像素。对齐宽画布与窗口中心，比较桥头一圈的亮度。
	var lit := 0
	var retained := 0
	for y in range(-64, 65, 8):
		for x in range(-64, 65, 8):
			var delta := Vector2i(x, y)
			if live.get_pixelv(live.get_size() / 2 + delta).v > 0.08:
				lit += 1
				if shot.get_pixelv(shot.get_size() / 2 + delta).v > 0.08:
					retained += 1
	_expect(lit > 0 and retained >= lit * 0.8, "black transition at bridge")
	frozen = null
	var start := app.state.steps
	Input.action_press("move_right")
	for i in 60:
		await RenderingServer.frame_post_draw
		if app.state.steps > start:
			break
	Input.action_release("move_right")
	_expect(app.state.steps > start, "bridge blocked")
	await _visit(387, 389, 127, "blossom", HdLighting.Mood.DAY)
	GameMenus.show_field_settings(app)
	for entry: MenuEntry in app.menu.entries:
		_expect(not entry.menu_label.contains("HD-2D"), "obsolete switch")
	await _settle(18)
	await _shot("settings")
	await _visit(300, 125, 0, "overworld", HdLighting.Mood.DAY, 1)
	await _visit(178, 235, 0, "pass", HdLighting.Mood.DAY, 1)
	await _visit(175, 119, 0, "snow", HdLighting.Mood.DAY, 1)
	await _visit(415, 200, 102, "jizhou", HdLighting.Mood.DAY)
	await _visit(311, 27, 104, "changshan", HdLighting.Mood.DAY)
	await _visit(28, 130, 126, "city", HdLighting.Mood.DAY)
	await _visit(24, 60, 3, "court", HdLighting.Mood.COURT)
	await _visit(68, 391, 9, "cell", HdLighting.Mood.CELL)
	await _visit(66, 54, 4, "cave", HdLighting.Mood.CAVERN)
	await _visit(26, 233, 124, "camp", HdLighting.Mood.DAY)
	await _visit(104, 470, 76, "tent", HdLighting.Mood.TENT)
	await _visit(480, 238, 113, "ruins", HdLighting.Mood.RUIN)
	app.set_process(false)
	await _all_maps()
	await _battlefields()
	await _snow_battle()
	await _particle_motion()
	print("HD2D ", "FAILED" if failed else "OK")
	quit(1 if failed else 0)
