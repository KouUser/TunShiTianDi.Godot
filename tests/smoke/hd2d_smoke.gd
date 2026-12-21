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
	var count: int = air.drift.multimesh.visible_instance_count
	_expect(air.kind == expected and air.visible == active, tag + " atmosphere")
	_expect((count > 0) == active, tag + " particles")
	var beams: float = stage.landscape.get_shader_parameter("beam_strength")
	_expect((beams > 0.0) == (expected in [AIR.CITY, AIR.COAST]), tag + " sunbeams")
	var extent := Vector2(stage.size) / StitchedMap.DETAIL if stage is HdBattlefield else stage.projection.extent
	_expect(air.particles.get_shader_parameter("extent") == extent, tag + " particle canvas")


func _particle_motion() -> void:
	# 只拍相机的环境层，排除水波、人物和树影造成的帧差。
	var field: HdField = load("res://game/world/hd2d/canvas_field.tscn").instantiate()
	root.add_child(field)
	field.canvas.ground.hide()
	field.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var air := field.atmosphere
	for width in [256, 428]:
		field.frame_ground(Vector2i(width, 240) * StitchedMap.DETAIL)
		air.clear()
		await _settle(2)
		var empty := field.get_texture().get_image().get_data()
		for effect in [AIR.SNOW, AIR.PETALS, AIR.DUST, AIR.CITY, AIR.COAST, AIR.BREEZE, AIR.EMBERS, AIR.CAVERN]:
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


func _field_motion(stage: HdField, tag: String, river: bool) -> void:
	# 冻结角色、底图的逐格水纹、天气与镜头。分别只推进云影时间、波光时间。
	app.set_process(false)
	var material := stage.landscape
	var clock: float = material.get_shader_parameter("seconds")
	var beams: float = material.get_shader_parameter("beam_strength")
	material.set_shader_parameter("beam_strength", 0.0)
	material.set_shader_parameter("cloud_seconds", 0.0)
	await _settle(3)
	var before := stage.get_texture().get_image()
	material.set_shader_parameter("cloud_seconds", 8.0)
	await _settle(3)
	var clouds := stage.get_texture().get_image()
	material.set_shader_parameter("cloud_seconds", 0.0)
	var flow: Image
	if river:
		material.set_shader_parameter("seconds", clock + 2.0)
		await _settle(3)
		flow = stage.get_texture().get_image()
	material.set_shader_parameter("seconds", clock)
	material.set_shader_parameter("cloud_seconds", -1.0)
	material.set_shader_parameter("beam_strength", beams)
	app.set_process(true)
	var shade := 0
	var glints := 0
	for y in range(0, stage.size.y, 8):
		for x in range(0, stage.size.x, 8):
			var pixel := before.get_pixel(x, y)
			if absf(pixel.v - clouds.get_pixel(x, y).v) > 0.02:
				shade += 1
			if river and pixel.b > pixel.r + 0.15 and absf(pixel.g - flow.get_pixel(x, y).g) > 0.02:
				glints += 1
	if tag == "cave":
		_expect(shade == 0, "clouds inside cave")
	else:
		_expect(shade > stage.size.x * stage.size.y / (64 * 20), tag + " field clouds")
	if river:
		_expect(glints > 5, tag + " missing river reflections")
	print("Field motion ", tag, " cloud=", shade, " water=", glints)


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
	var lens := stage.projection
	var presets := {"blossom": HdProjection.TOWN, "city": HdProjection.TOWN,
		"overworld": HdProjection.WORLD, "snow": HdProjection.WORLD,
		"court": HdProjection.HALL, "camp": HdProjection.CAMP, "inn": HdProjection.FLAT,
		"tent": HdProjection.FLAT, "cave": HdProjection.CAVE}
	if presets.has(tag):
		_expect(lens.lens == presets[tag], tag + " lens")
	var flat := lens.lens == HdProjection.FLAT
	_expect((stage.canvas.lit_surface.material == null) == flat, tag + " surface lens")
	if not flat:
		_expect(lens.actor_scale(40) < lens.actor_scale(200), tag + " actor perspective")
		for ink: ShaderMaterial in [stage.canvas.surface_material, stage.canvas.actor_material,
				stage.canvas.contact_material, stage.atmosphere.particles]:
			_expect(ink.get_shader_parameter("lens") == lens.lens, tag + " inconsistent lens")
	_expect(stage.canvas._height_map != null and stage.focus.get_shader_parameter("relief")
			== stage.canvas._height_map, tag + " missing relief")
	_expect((stage.canvas.petals.multimesh != null) == (place == 127), tag + " petals")
	var effects := {"blossom": AIR.PETALS, "city": AIR.CITY, "camp": AIR.DUST,
		"north_corner": AIR.CITY, "river_wall": AIR.CITY,
		"snow": AIR.SNOW, "jizhou": AIR.SNOW, "changshan": AIR.SNOW,
		"cave": AIR.CAVERN, "ruins": AIR.EMBERS, "rebuilt": AIR.CITY}
	_check_air(stage, effects.get(tag, AIR.CLEAR), tag)
	if tag in ["blossom", "city", "coast", "overworld", "cave"]:
		await _field_motion(stage, tag, tag in ["blossom", "city", "coast"])


## 墙帽和各排砖共用墙脚，纵墙沿街连续延伸。覆盖北侧补景、南侧外延和临水单层墙。
func _check_wall(canvas: CanvasTerrain, top: Vector2i, rows: int, cap: int) -> void:
	var pos := (top - canvas._area.position) * 16 + Vector2i(6, 0)
	var roof := canvas._relief.get_pixelv(pos)
	var face := canvas._relief.get_pixelv(pos + Vector2i(0, cap))
	var foot := canvas._relief.get_pixelv(pos + Vector2i(0, rows * 16 - 1))
	for pixel in [roof, face, foot]:
		_expect(pixel.r8 == HdScenery.Surface.CITY_WALL, "missing wall " + str(top))
	_expect(roof.b8 > face.b8 and face.b8 == foot.b8, "wall face slope " + str(top))
	_expect((roof.a8 - 1) >> 4 == rows and (face.a8 - 1) >> 4 == rows
		and (foot.a8 - 1) >> 4 == 1, "wall baseline " + str(top))


## 徐州南门，脚下的石路紧贴右侧墙砖。对照未裁切和无投影两帧，避免整片抹掉脚影。
func _check_gate_shadow() -> void:
	var gate := Vector2i(31, 133)
	app.state.x = gate.x
	app.state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(gate.y)
	app.state.direction = 0
	app.reset_world_visuals(true)
	app.return_to_world()
	await _settle()
	app.set_process(false)
	var field := app.world_scene.hd_field
	var canvas := field.canvas
	_check_wall(canvas, Vector2i(33, 134), 2, 8)
	var projection := field.projection
	var start := Vector2(gate + Vector2i.DOWN) * 16 - app.world_scene.camera.position
	var clipped := field.get_texture().get_image()
	canvas.contact_material.set_shader_parameter("clip_to_ground", false)
	await _settle(2)
	var raw := field.get_texture().get_image()
	canvas.contact_material.set_shader_parameter("clip_to_ground", true)
	canvas.hide_unused(0)
	await _settle(2)
	var clean := field.get_texture().get_image()
	app.set_process(true)
	# 城门的路和右侧墙沿在画面上是梯形。沿投影后的两条边逐行核对每个输出像素。
	var detail := app.world_scene.scale.x
	for part in [Rect2(0, 0, 16, 8), Rect2(16, 0, 12, 8)]:
		var nw := projection.ground(start + part.position) * detail
		var se := projection.ground(start + part.end) * detail
		var ne := projection.ground(start + Vector2(part.end.x, 0)) * detail
		var sw := projection.ground(start + Vector2(part.position.x, 8)) * detail
		var samples := 0
		var errors := 0
		for y in range(ceili(nw.y - 0.5), ceili(se.y - 0.5)):
			var t := inverse_lerp(nw.y, se.y, y + 0.5)
			var left := lerpf(nw.x, sw.x, t)
			var right := lerpf(ne.x, se.x, t)
			for x in range(ceili(left - 0.5), ceili(right - 0.5)):
				var full := raw.get_pixel(x, y)
				var bare := clean.get_pixel(x, y)
				samples += int(full != bare)
				errors += int(clipped.get_pixel(x, y) != (full if part.position.x == 0 else bare))
		print("Gate ", part, " samples=", samples, " errors=", errors)
		_expect(samples > 0 and errors == 0, "gate shadow missing or misplaced " + str(part))


## 分别撤去物件的高度。柱、鼎和卧榻只投影到地面，撤去王座后的屏风应不影响地面。
func _check_hall_shadows() -> void:
	app.set_process(false)
	var stage := app.world_scene.hd_field
	var canvas := stage.canvas
	var light := canvas.light_map
	var base := light.get_texture().get_image()
	var origin: Vector2 = stage.landscape.get_shader_parameter("origin")
	var offset: Vector2 = stage.landscape.get_shader_parameter("cell_origin")
	var start := Vector2i((origin * 16).floor() - (offset * 16).round())
	var relief := canvas._relief
	var frame: Vector4 = stage.landscape.get_shader_parameter("interior_frame")
	var throne := Vector2i((stage._base + Vector2(frame.x, frame.y)).floor())
	for dx in range(-4, 5):
		var point := (throne + Vector2i(dx, -1) - canvas._area.position) * 16 + Vector2i(8, 12)
		var expected := HdScenery.Surface.HALL_SCREEN if abs(dx) <= 3 else HdScenery.Surface.STONE
		_expect(relief.get_pixelv(point).r8 == expected, "palace screen boundary " + str(dx))
	for kind in [HdScenery.Surface.PILLAR, HdScenery.Surface.HALL_PROP, HdScenery.Surface.HALL_SCREEN]:
		var flat := relief.duplicate() as Image
		for y in flat.get_height():
			for x in flat.get_width():
				if flat.get_pixel(x, y).r8 == kind:
					flat.set_pixel(x, y, Color.TRANSPARENT)
		stage.landscape.set_shader_parameter("relief", ImageTexture.create_from_image(flat))
		light.render_target_update_mode = SubViewport.UPDATE_ONCE
		await _settle(2)
		var without := light.get_texture().get_image()
		var floor_pixels := 0
		var wall_pixels := 0
		for y in base.get_height():
			for x in base.get_width():
				if without.get_pixel(x, y).v - base.get_pixel(x, y).v < 0.05:
					continue
				var surface := relief.get_pixelv(start + Vector2i(x, y))
				if surface.a8 == 0:
					floor_pixels += 1
				elif surface.r8 == HdScenery.Surface.STONE:
					wall_pixels += 1
		print("Court shadow ", kind, " floor=", floor_pixels, " wall=", wall_pixels)
		if kind == HdScenery.Surface.HALL_SCREEN:
			_expect(floor_pixels == 0 and wall_pixels == 0, "shadow stripe in front of palace screen")
		else:
			_expect(floor_pixels >= 24 and wall_pixels == 0, "court shadow on wrong surface " + str(kind))
	stage.landscape.set_shader_parameter("relief", canvas._height_map)
	light.render_target_update_mode = SubViewport.UPDATE_ONCE
	await _settle(2)
	app.set_process(true)


## 洞窟火把旁的箱子。只移除箱体高度，对比同一块地面，避免把黑描边或岩壁的影子当成投影。
func _check_chest_shadow() -> void:
	var field := app.world_scene.hd_field
	var tile := Vector2i(66, 48)
	var key := ChestMapRules.flag_key(4, 0)
	var saved := app.state.flag(key)
	for opened in [false, true]:
		app.state.set_flag(key, opened)
		await _settle(3)
		var tag := "open chest" if opened else "closed chest"
		_expect(app.world_scene.map_layer.get_cell_atlas_coords(tile) == Vector2i(2 if opened else 1, 0),
				tag + " overlay")
		var start := (tile - field.canvas._area.position) * 16
		var flat := field.canvas._relief.duplicate() as Image
		var origin: Vector2 = field.landscape.get_shader_parameter("origin")
		var pos := Vector2i(((Vector2(tile) - field._base - origin) * 16).ceil())
		var lit := field.canvas.light_map.get_texture()
		var shaded := lit.get_image()
		flat.fill_rect(Rect2i(start, Vector2i(16, 16)), Color.TRANSPARENT)
		field.landscape.set_shader_parameter("relief", ImageTexture.create_from_image(flat))
		await _settle(3)
		var clear := lit.get_image()
		field.landscape.set_shader_parameter("relief", field.canvas._height_map)
		for side in [Rect2i(16, 7, 3, 8), Rect2i(7, 16, 8, 3)]:
			var dark := 0
			for y in range(side.position.y, side.end.y):
				for x in range(side.position.x, side.end.x):
					var p := pos + Vector2i(x, y)
					dark += int(clear.get_pixelv(p).v - shaded.get_pixelv(p).v > 0.10)
			_expect(dark >= 12, tag + " faint ground shadow " + str(side))
	app.state.set_flag(key, saved)


## 纵墙上下格的交界必须连续，否则每 16 像素会重现一次高光和暗边。
func _check_interior_walls(canvas: CanvasTerrain, page: TerrainPage, place: int) -> void:
	var relief := canvas._relief
	if place == TimeRiftMap.ROOMS:
		# 二代有两张无砖墙图。逐格检查原地形，避免漏掉短墙，也避免把陈设抬成墙。
		var visible := canvas._area.intersection(page.bounds)
		for y in range(visible.position.y, visible.end.y):
			for x in range(visible.position.x, visible.end.x):
				var cell := Vector2i(x, y)
				var center := (cell - canvas._area.position) * 16 + Vector2i(8, 8)
				var wall := relief.get_pixelv(center).r8 == HdScenery.Surface.STONE
				_expect(wall == (page.block_at(cell) == 0x16), page.image_path + " wall mask " + str(cell))
		if not page.baked.has(0x16):
			return
	var joints := 0
	for y in range(8, relief.get_height() - 16, 16):
		for x in range(8, relief.get_width(), 16):
			var upper := relief.get_pixel(x, y)
			if upper.r8 != HdScenery.Surface.STONE:
				continue
			var lower := relief.get_pixel(x, y + 16)
			if lower.r8 != HdScenery.Surface.STONE:
				continue
			# 与 height_at 的高度和坡度解码一致，允许 RGBA8 的量化误差。
			var end_height := upper.g * 4.0 + (upper.b * 8.0 - 4.0)
			if absf(end_height - lower.g * 4.0) > 0.035:
				_expect(false, page.image_path + " wall seam at " + str(canvas._area.position + Vector2i(x / 16, y / 16)))
				return
			joints += 1
	_expect(joints > 0, page.image_path + " no interior wall joints sampled")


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
				if world._water_cells[cell].x not in [0, WorldScene.LOUSANG_WATER_SOURCE]:
					_expect(false, page.image_path + " square water shadow at " + str(cell))
					break
			var field := world.hd_field
			_expect(field._place == place and field.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
				page.image_path + " stale stage")
			if layout.category == 2 or place == 17:
				_check_air(field, AIR.CAVERN, page.image_path)
			elif place == 113:
				_check_air(field, AIR.EMBERS, page.image_path)
			else:
				_expect(field.atmosphere.kind != AIR.EMBERS, page.image_path + " stale ember")
			# 分页房间沿用原先的镜头。侧殿不能拉偏正殿的灯光。
			if field.lighting.mood in [HdLighting.Mood.HOME, HdLighting.Mood.COURT]:
				_check_interior_walls(field.canvas, page, place)
				var region: Vector4 = field.landscape.get_shader_parameter("interior_frame")
				_expect(region.z > 0 and region.w > 0, page.image_path + " empty lighting bounds")
				var center := Vector2(region.x, region.y) + field._base
				var tile := Vector2i(center.floor())
				_expect(page.bounds.has_point(tile), page.image_path + " light on another page")
				if field.lighting.mood == HdLighting.Mood.COURT:
					_expect(page.bounds.has_point(tile) and page.block_at(tile) == 0x2c, page.image_path + " light off throne")
				else:
					_expect(field.projection.lens == HdProjection.FLAT, page.image_path + " changed room lens")
			var strength: float = field.landscape.get_shader_parameter("cloud_strength")
			_expect((strength > 0.0) == (layout.category in [0, 5]), page.image_path + " sunlight")
			var display := world.get_node("Display").texture as ViewportTexture
			_expect(field.disable_3d and display == field.get_texture() and world.viewport.disable_3d
				and world.actors_root.visible and world.actors_root.get_parent() == field.canvas,
				page.image_path + " duplicate presentation")
			var extent := Vector2(world.viewport.size) / StitchedMap.DETAIL
			_expect(field.size == Vector2i((extent * world.scale).round())
				and world.get_node("Display").global_scale.is_equal_approx(Vector2.ONE),
				page.image_path + " screen pixel alignment")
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


func _scenery_motion(stage: HdBattlefield) -> void:
	# 分别取草梢、云层、树冠、浪花、三种旗面和岩壁。关闭光束，避免其掩盖静止的远景。
	var kind := stage.terrain
	var name := BattleBackdrop.TERRAIN_NAMES[kind]
	var top: int = [19, 3, 1, 18, 15, 12, 13, 4][kind]
	var strip := Rect2i(0, top * StitchedMap.DETAIL, stage.size.x, 7 * StitchedMap.DETAIL)
	var material := stage.landscape
	var beams: float = material.get_shader_parameter("beam_strength")
	material.set_shader_parameter("beam_strength", 0.0)
	stage.atmosphere.particles.set_shader_parameter("seconds", 1.0)
	material.set_shader_parameter("scenery_seconds", 0.0)
	await _settle(3)
	var before := stage.get_texture().get_image().get_region(strip)
	material.set_shader_parameter("scenery_seconds", 2.0)
	await _settle(3)
	var after := stage.get_texture().get_image().get_region(strip)
	_expect(before.get_data() != after.get_data(), name + " static scenery")
	material.set_shader_parameter("scenery_seconds", -1.0)
	material.set_shader_parameter("beam_strength", beams)
	stage.atmosphere.particles.set_shader_parameter("seconds", -1.0)

	# 8×8 内两个点交错四像素，超高窗口可无缝续接。
	var floor_image := BattleBackdrop.panorama(kind).source_texture.get_image()
	var y: int = HdBattlefield.HORIZONS[kind] + 64
	var flat := floor_image.get_pixel(0, y)
	var dots: Array[Vector2i] = []
	for dy in 8:
		for x in 8:
			if floor_image.get_pixel(x, y + dy) != flat:
				dots.append(Vector2i(x, dy))
	_expect(dots == [Vector2i(1, 1), Vector2i(5, 5)], name + " sparse staggered dots")


func _cloud_motion(stage: HdBattlefield) -> void:
	# 固定浮尘和远景的时钟，只比较地面的云影变化。
	stage.atmosphere.particles.set_shader_parameter("seconds", 1.0)
	var outside := stage.terrain == BattleBackdrop.BackdropTerrain.PLAINS
	var material := stage.landscape
	material.set_shader_parameter("scenery_seconds", 0.0)
	material.set_shader_parameter("cloud_seconds", 0.0)
	await _settle(3)
	var before := stage.get_texture().get_image()
	material.set_shader_parameter("cloud_seconds", 8.0)
	await _settle(3)
	var after := stage.get_texture().get_image()
	material.set_shader_parameter("scenery_seconds", -1.0)
	material.set_shader_parameter("cloud_seconds", -1.0)
	var changed := 0
	var samples := 0
	var warm := 0
	for y in range(stage.size.y / 4, stage.size.y * 3 / 4, 16):
		for x in range(0, stage.size.x, 16):
			samples += 1
			var pixel := before.get_pixel(x, y)
			if absf(pixel.v - after.get_pixel(x, y).v) > 0.02:
				changed += 1
			if pixel.r > pixel.b + 0.04:
				warm += 1
	var sky := Rect2i(0, 0, stage.size.x, stage.size.y / 16)
	_expect(before.get_region(sky).get_data() == after.get_region(sky).get_data(), "cloud above horizon")
	if outside:
		_expect(changed > samples / 10 and changed < samples * 0.95, "clouds must move locally")
	else:
		_expect(changed == 0, "clouds inside cave")
		# 允许零星浮尘，墙脚暖光不能在洞窟中段形成大面积橙色光柱。
		_expect(warm < samples / 100, "orange light shafts across cave floor")
	stage.atmosphere.particles.set_shader_parameter("seconds", -1.0)
	print("Cloud samples ", BattleBackdrop.TERRAIN_NAMES[stage.terrain], " ", changed, "/", samples)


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
	var effects := [AIR.CLEAR, AIR.DUST, AIR.BREEZE, AIR.COAST, AIR.DUST, AIR.CITY, AIR.DUST, AIR.CAVERN]
	for terrain in BattleBackdrop.TERRAIN_COUNT:
		state.backdrop = terrain
		app.ui_scene.begin(app.wide_canvas_width(), &"BattleHud", scene)
		view.draw(app.ui_scene, battle, state)
		app.ui_scene.finish()
		await _settle(10)
		_expect(scene.terrain_image.visible and scene.battlefield.terrain == terrain, "battle backdrop")
		_check_air(scene.battlefield, effects[terrain], BattleBackdrop.TERRAIN_NAMES[terrain])
		_expect(scene.battlefield._foot_count == 10, "contact shadows")
		_expect(scene.battlefield.landscape.get_shader_parameter("snow") == 0.0, "snow on dry ground")
		var strength: float = scene.battlefield.landscape.get_shader_parameter("cloud_strength")
		_expect((strength > 0.0) == (terrain != BattleBackdrop.BackdropTerrain.CAVE), "outdoor clouds")
		if terrain == BattleBackdrop.BackdropTerrain.FOREST:
			_expect(strength < 1.0, "canopy softens clouds")
		await _scenery_motion(scene.battlefield)
		if terrain in [BattleBackdrop.BackdropTerrain.PLAINS, BattleBackdrop.BackdropTerrain.CAVE]:
			await _cloud_motion(scene.battlefield)
		for side in 2:
			_expect(scene.unit(side, 0).body.position.y == 47 and scene.unit(side, 4).body.position.y == 159,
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
	var strength: float = stage.landscape.get_shader_parameter("cloud_strength")
	_expect(strength > 0.0 and strength < 1.0, "snow softens clouds")
	_expect(stage.landscape.get_shader_parameter("snow") > 0.0, "snow light on ground")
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
	_expect(capture.landscape != app.world_scene.hd_field.landscape
		and capture.landscape.get_shader_parameter("cloud_strength") > 0.0, "transition lighting")
	_expect(capture.focus != app.world_scene.hd_field.focus and capture.disable_3d, "transition focus")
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
	await _visit(310, 123, 0, "coast", HdLighting.Mood.DAY, 1)
	await _visit(178, 235, 0, "pass", HdLighting.Mood.DAY, 1)
	await _visit(175, 119, 0, "snow", HdLighting.Mood.DAY, 1)
	await _visit(415, 200, 102, "jizhou", HdLighting.Mood.DAY)
	await _visit(311, 27, 104, "changshan", HdLighting.Mood.DAY)
	await _visit(28, 130, 126, "city", HdLighting.Mood.DAY)
	await _check_gate_shadow()
	await _visit(22, 115, 126, "north_corner", HdLighting.Mood.DAY)
	var canvas := app.world_scene.hd_field.canvas
	_check_wall(canvas, Vector2i(19, 104), 2, 8)
	var walk := canvas._relief.get_pixelv((Vector2i(16, 107) - canvas._area.position) * 16 + Vector2i(6, 6))
	_expect(walk.r8 == HdScenery.Surface.WALL_WALK and walk.a8 == 1, "segmented side wall")
	await _visit(247, 437, 86, "river_wall", HdLighting.Mood.DAY)
	_check_wall(canvas, Vector2i(241, 410), 1, 4)
	await _visit(24, 60, 3, "court", HdLighting.Mood.COURT)
	await _check_hall_shadows()
	await _visit(58, 22, 1, "inn", HdLighting.Mood.HOME)
	await _visit(68, 391, 9, "cell", HdLighting.Mood.CELL)
	await _visit(66, 54, 4, "cave", HdLighting.Mood.CAVERN)
	await _check_chest_shadow()
	# 东西尽头各一格过渡，西墙投影压住半格水面。所有象限共享水纹动画。
	for y in [53, 54]:
		for x in range(70, 78):
			var tile := Vector2i(x, y)
			var side := 8 if x == 70 else (2 if x == 77 else 0)
			var rim := WorldVisualRules.CAVE_WALL_RIM if side else WorldVisualRules.CAVE_RIM
			rim += side + (1 if y == 53 else 4)
			_expect(app.world_scene.shore_layer.get_cell_atlas_coords(tile) == WorldVisualRules.shore_coords(rim),
					"cave river rim " + str(tile))
			for q in 4:
				var cell := tile * 2 + Vector2i(q & 1, q >> 1)
				var water := app.world_scene._water_cells.get(cell, Vector3i(-1, -1, -1)) as Vector3i
				_expect(water.z == int(x == 70 and (q & 1) == 0), "cave wall shadow " + str(cell))
	await _visit(26, 233, 124, "camp", HdLighting.Mood.DAY)
	await _visit(104, 470, 76, "tent", HdLighting.Mood.TENT)
	await _visit(480, 238, 113, "ruins", HdLighting.Mood.RUIN)
	await _visit(175, 430, 81, "rebuilt", HdLighting.Mood.DAY)
	app.set_process(false)
	await _all_maps()
	await _battlefields()
	await _snow_battle()
	var nodes := root.find_children("*", "Node3D", true, false)
	print("Canvas HD nodes in 3D=", nodes.size())
	_expect(nodes.is_empty() and root.disable_3d and app.battle_scene.battlefield.disable_3d,
		"3D enabled on canvas")
	_expect(app.battle_scene.battlefield.focus != app.world_scene.hd_field.focus, "shared battle focus")
	await _particle_motion()
	print("HD2D ", "FAILED" if failed else "OK")
	quit(1 if failed else 0)
