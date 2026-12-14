## Godot --headless --path . -s res://tests/smoke/raised_banks_smoke.gd
## 只拦住凸出的土台。桥面、引道、转角和普通水岸不能受影响，五树只占原有树格。
extends SceneTree

var app: GameApplication
var failures := 0


func _expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr(label)


func _initialize() -> void:
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	app.begin_new_game()
	app.return_to_world()
	_check_cells()
	_check_groves()
	_check_movement()
	_check_water()
	_check_town_shores()
	_check_narrow_moat()
	print("Raised banks errors=", failures)
	quit(int(failures > 0))


func _check_cells() -> void:
	var db := app.database
	var state := app.state
	var ledges := 0
	for place in [90, 93, 96, 126, 127]:
		state.place = place
		var layout := app.world_scene.backdrop.layout_for(place)
		var count := 0
		for page: TerrainPage in layout.pages:
			var width := page.bounds.size.x
			for i in page.baked.size():
				var id := page.baked[i]
				var cell := page.bounds.position + Vector2i(i % width, i / width)
				var y := ViewportRules.continuous_tile_y_to_encoded_tile_y(cell.y)
				var sides := WorldVisualRules.land_bank_at(place, page.baked, i, width)
				var original: int = db.data.tilesets[RomDatabase.tileset_for_category(5)].behaviors[id]
				if original >= 0x0e or db.block_at(cell.x, y, 5, state.map_variants, place) != id:
					continue
				var behavior := db.behavior_at(cell.x, y, 5, state.map_variants, place)
				if WorldVisualRules.exposed_bank(place, id, sides):
					count += 1
					_expect(behavior >= 0x10 and not app.navigation.can_enter(state, cell.x, y),
							"walkable ledge %d %s" % [place, cell])
					state.x = cell.x
					state.y = y
					app.party_trail.reset(state)
					app.navigation.restore_bank_position(state, app.party_trail)
					_expect(db.behavior_at(state.x, state.y, 5, state.map_variants, place) < 6,
							"resume on solid ground failed %d %s" % [place, cell])
				else:
					_expect(behavior == original, "blocked road %d %s" % [place, cell])
		_expect(count > 0, "missing banks in %d" % place)
		ledges += count
		for npc in app.navigation.get_npcs(place):
			_expect(not db.on_land_bank(place, npc.x, npc.y, state.map_variants),
					"NPC on ledge %d slot %d" % [place, npc.slot])
	print("Blocked former walkable banks=", ledges)


func _check_groves() -> void:
	var backdrop := app.world_scene.backdrop
	var tiles := backdrop.get_node("PlaceGround").tile_set as TileSet
	var ground := (tiles.get_source(0) as TileSetAtlasSource).texture.get_image()
	var cutouts := (load("res://assets/tilesets/scenery_cutouts.png") as Texture2D).get_image()
	ground.convert(Image.FORMAT_RGBA8)
	cutouts.convert(Image.FORMAT_RGBA8)
	var patterns := {}
	for n in tiles.get_patterns_count():
		var pattern := tiles.get_pattern(n)
		patterns[pattern.resource_name] = pattern
	var totals := {0x2f: 0, 0x37: 0}
	for place in 128:
		if app.navigation.category(place) != 5:
			continue
		var layout := backdrop.layout_for(place)
		if layout == null:
			continue
		for page: TerrainPage in layout.pages:
			var width := page.bounds.size.x
			var pattern: TileMapPattern = patterns[page.image_path.get_file()]
			var used := {}
			for i in WorldVisualRules.grove_origins(page.baked, width):
				var tree := page.baked[i]
				totals[tree] += 1
				for q in 4:
					var j: int = i + (q & 1) + (q >> 1) * width
					_expect(page.baked[j] == tree and not used.has(j), "mixed or overlapping grove")
					_expect(WorldVisualRules.land_bank_at(place, page.baked, j, width) == 0,
							"grove on bank %d cell %d" % [place, j])
					used[j] = true
					# 中间第五棵树跨四格，前景不能把它切成四块缺角的单树。
					var cell := Vector2i(j % width, j / width + TerrainPage.wall_margin(place, 5))
					var inner := Vector2i(1 - (q & 1), 1 - (q >> 1)) * 8
					var rect := Rect2i(pattern.get_cell_atlas_coords(cell) * 16 + inner, Vector2i(8, 8))
					var canopy := ground.get_region(rect)
					rect.position.y += HdField.STATIC_ROW * 16
					_expect(canopy.get_data() == cutouts.get_region(rect).get_data(),
							"incomplete canopy %d cell %d" % [place, j])
	_expect(totals[0x2f] > 0 and totals[0x37] > 0, "missing green or peach groves")
	print("Five-tree groves green=", totals[0x2f], " peach=", totals[0x37])


func _check_movement() -> void:
	var state := app.state
	state.place = 127
	state.x = 381
	state.y = 386
	app.reset_world_visuals()
	app.return_to_world()
	_expect(not app.move_direction(2) and not app.moving, "player stepped onto south bank")
	# 让游走 NPC 同样向南迈一步，先试岸壁，再试旁边的平路。
	for start_y in [386, 385]:
		var actor := NpcMotionRules.NpcMotionState.new()
		actor.flags = 0x81
		actor.x = 380
		actor.y = start_y
		var random := NpcMotionRules.NpcRandom.new()
		random.ae = 1
		NpcMotionRules.tick([actor], 12, app.world_actors._behavior_at.bind(127, state, 0),
				app.world_actors._occupied.bind(state), random)
		_expect(actor.y == 386, "villager step from y=%d landed at %d" % [start_y, actor.y])
	for rect: Rect2i in [Rect2i(383, 384, 1, 3), Rect2i(384, 385, 2, 1),
			Rect2i(386, 384, 2, 6), Rect2i(378, 390, 10, 1), Rect2i(378, 391, 9, 1),
			Rect2i(378, 392, 2, 2)]:
		for x in range(rect.position.x, rect.end.x):
			for y in range(rect.position.y, rect.end.y):
				_expect(app.database.behavior_at(x, y, 5, state.map_variants, 127) < 6,
						"village path closed %d,%d" % [x, y])
	_expect(app.database.behavior_at(387, 391, 5, state.map_variants, 127) >= 0x10,
			"peach grove at the road bend lost collision")
	# 原先存档可站在南沿；恢复时不能把人移到河对岸或门上。
	for x in range(378, 384):
		state.x = x
		state.y = 387
		app.party_trail.reset(state)
		app.navigation.restore_bank_position(state, app.party_trail)
		_expect(state.y < 387 and app.navigation.can_enter(state, state.x, state.y),
				"unsafe resume at %d,%d" % [state.x, state.y])


func _check_water() -> void:
	var world := app.world_scene
	var tiles := world.backdrop.get_node("PlaceGround").tile_set as TileSet
	var ground := (tiles.get_source(0) as TileSetAtlasSource).texture.get_image()
	var samples := 0
	for point: Vector3i in [Vector3i(381, 387, 127), Vector3i(294, 412, 90),
			Vector3i(326, 408, 93), Vector3i(375, 426, 96), Vector3i(27, 126, 126),
			Vector3i(485, 472, 100), Vector3i(439, 454, 101), Vector3i(429, 366, 106)]:
		app.state.place = point.z
		app.state.x = point.x
		app.state.y = point.y
		var cell := Vector2i(point.x, ViewportRules.encoded_tile_y_to_continuous_tile_y(point.y))
		for frame in [0, 5]:
			world.render(app.state, cell.x * 16, cell.y * 16, frame, 1.0, false, 428, false)
			var start := world.backdrop.atlas_coords(cell) * 16
			var visible := 0
			for x in 16:
				if ground.get_pixelv(start + Vector2i(x, 15)).a > 0:
					continue
				visible += 1
				var q := cell * 2 + Vector2i(x / 8, 1)
				var water := world._bank_water
				_expect(water.get_cell_source_id(q) >= 0 and water.get_cell_atlas_coords(q).x == world._water_phase,
						"dry or frozen bank %s" % point)
			_expect(visible >= 10, "solid black floor %s" % point)
			samples += visible
	print("Water visible through feet of banks=", samples)


func _check_town_shores() -> void:
	var world := app.world_scene
	var checked := 0
	# 地图局部水格、连续长度、朝向。桥心单独留空，不能让岸线横穿桥面。
	for run in [[111, 4, 5, 1, 8], [111, 9, 6, 23, 4], [110, 16, 18, 2, 4],
			[106, 25, 22, 2, 1], [106, 25, 32, 6, 4], [106, 32, 32, 7, 4],
			[112, 21, 5, 7, 2], [82, 14, 4, 3, 1], [101, 30, 7, 1, 4],
			[126, 8, 10, 2, 2], [126, 17, 10, 2, 8],
			[90, 28, 23, 6, 2], [93, 28, 19, 6, 2]]:
		var place: int = run[0]
		var page: TerrainPage = world.backdrop.layout_for(place).pages[0]
		var start := page.bounds.position + Vector2i(run[1], run[2])
		var step := Vector2i.DOWN if run[4] in [2, 8] else Vector2i.RIGHT
		var center := start + step * int(run[3] / 2)
		app.state.place = place
		app.state.x = center.x
		app.state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(center.y)
		for frame in [0, 5]:
			world.render(app.state, center.x * 16, center.y * 16, frame, 1.0, false, 428, false)
			for j in range(run[3]):
				var cell := start + step * j
				var uv := world.shore_layer.get_cell_atlas_coords(cell)
				_expect(uv.y == 0 and (uv.x & run[4]) != 0, "missing grass bank %d %s %s" % [place, cell, uv])
				checked += 1
			if place == 106 and run[2] == 32:
				var south := world.shore_layer.get_cell_atlas_coords(page.bounds.position + Vector2i(29, 30))
				_expect(south.y != 0 or (south.x & 1) == 0, "palace platform turned into grass")
				_expect(world.shore_layer.get_cell_source_id(page.bounds.position + Vector2i(31, 32)) == -1,
						"bank on stone bridge")
	print("Town shoreline samples=", checked)


func _check_narrow_moat() -> void:
	var world := app.world_scene
	var page: TerrainPage = world.backdrop.layout_for(111).pages[0]
	var start := page.bounds.position + Vector2i(12, 14)
	app.state.place = 111
	app.state.x = start.x + 3
	app.state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(start.y)
	var source := world.shore_tileset.get_source(1) as TileSetAtlasSource
	var atlas := source.texture.get_image()
	for clock in [0.0, 1.6]:
		world.render(app.state, app.state.x * 16, start.y * 16, clock, 1.0, false, 428, false)
		for dx in 8:
			var cell := start + Vector2i(dx, 0)
			if dx in [3, 4]:
				_expect(world.shore_layer.get_cell_source_id(cell) == -1, "bank over Chang'an walkway")
				continue
			var uv := world.shore_layer.get_cell_atlas_coords(cell)
			if uv.y != 3 or uv.x < 9:
				_expect(false, "missing two-sided bank at " + str(cell))
				continue
			var strip := atlas.get_region(Rect2i(uv * 16, Vector2i(16, 16)))
			_expect(strip.get_pixel(8, 2).a > 0 and strip.get_pixel(8, 15).a > 0
					and strip.get_pixel(8, 8).a == 0, "moat must show rock, water and grass " + str(cell))
