## Godot --headless --path . -s res://tests/smoke/stitched_map_smoke.gd
## 核对固定地表图块、人物移动、传送落点及动态覆盖。
extends SceneTree

const WORLD := preload("res://game/world/world.tscn")
const WIDTH := 428

var cells := 0
var overlays := 0
var failures := 0


func _initialize() -> void:
	var app: GameApplication = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	app.begin_new_game()
	app.return_to_world()
	var stitched := app.world_scene
	if stitched.backdrop == null:
		printerr("Stitched maps disabled or unavailable")
		quit(1)
		return
	var classic: WorldScene = WORLD.instantiate()
	classic.use_stitched_maps = false
	classic.setup(app.world_view)
	_check_walk(app, stitched)
	_check_scroll(app, stitched)
	_check_return(app, stitched)
	var destinations := {}
	for warp in app.database.data.warps:
		var dest := Vector3i(warp.destination_x, warp.destination_y, warp.place)
		if destinations.has(dest):
			continue
		destinations[dest] = true
		app.state.x = dest.x
		app.state.y = dest.y
		app.state.place = dest.z
		if app.navigation.category(dest.z) == 3:
			stitched.backdrop.restore_palace_position(app.state)
		var tile := Vector2i(app.state.x, ViewportRules.encoded_tile_y_to_continuous_tile_y(app.state.y))
		for renderer: WorldScene in [stitched, classic]:
			renderer.render(app.state, tile.x * 16, tile.y * 16, 0.0, 1.0, false, WIDTH, false)
		if stitched.backdrop.block_at(tile) < 0:
			_fail(dest, "missing arrival page")
		_check_ground(dest, stitched, classic)
		_check_layer(dest, stitched.water_layer, classic.water_layer)
		_check_layer(dest, stitched.shore_layer, classic.shore_layer)
		_check_layer(dest, stitched.soil_layer, classic.soil_layer)
	classic.free()
	_check_edit(app, stitched)
	_check_house_walls(app, stitched)
	_check_village_edge(app, stitched)
	_check_bank_animation(app, stitched)
	_check_changsha_river(app, stitched)
	_check_world_fringe(app, stitched)
	_check_world_banks(app, stitched)
	_check_pass_edges(app, stitched)
	_check_town_edges(app, stitched)
	_check_cave_event(app, stitched)
	_check_xu_shu_passage(app, stitched)
	_check_palaces(app, stitched)
	_check_dungeons(app, stitched)
	_check_authored_places(stitched.backdrop)
	print("Map arrivals: ", app.database.data.warps.size(), " routes, ", destinations.size(),
			" destinations, ", cells, " cells, ", overlays, " overlays, ", failures, " errors")
	if failures == 0 and cells > overlays and overlays > 0:
		print("SMOKE STITCHED-MAPS OK")
		quit(0)
	else:
		quit(1)


# 在出生房间向下走一格。额外显示帧不能多走一步，落脚时也不能跳过最后一个像素。
func _check_walk(app: GameApplication, world: WorldScene) -> void:
	var old_fps := Engine.max_fps
	Engine.max_fps = 120
	app.render_frame()
	var start := world.camera.position
	var dest := Vector3i(app.state.x, app.state.y, app.state.place)
	var steps := app.state.steps
	var head := world.actor_pool[world.visible_actor_count() - 1]
	var anchor := head.position - start
	var ground: TileMapLayer = world.backdrop.get_node("PlaceGround")
	var original := ground.tile_map_data
	if not head is Sprite2D or original.is_empty():
		_fail(dest, "expected character sprite over populated tile layer")
	if not app.move_direction(2) or not app.moving:
		_fail(dest, "first step blocked")
	else:
		for tick in 8:
			app.advance_world_movement(1)
			for fraction: float in [0.0, 0.3125, 0.5]:
				app.walk_frame_accumulator = fraction
				app.render_frame()
				var expected := start + Vector2.DOWN * (tick * 2 + roundf(fraction * 8) / 4.0)
				if world.camera.position != expected or head.position - expected != anchor:
					_fail(dest, "camera or leader drift at tick %d, fraction %s" % [tick, fraction])
		if app.moving or app.state.steps != steps + 1 or app.visual_y != ViewportRules.tile_y_to_pixel_y(app.state.y):
			_fail(dest, "rendering changed step completion")
		app.reset_world_visuals()
		app.render_frame()
		if world.camera.position != start + Vector2.DOWN * 16:
			_fail(dest, "stale movement after reset")
	if ground.tile_map_data != original or ground.position != Vector2.ZERO:
		_fail(dest, "walking changed the ground layer")
	Engine.max_fps = old_fps


# 复用已有区域时，与同一位置新建场景的四层格子逐一对比，包含斜移、折返和水面换帧。
func _check_scroll(app: GameApplication, world: WorldScene) -> void:
	for start: Vector3i in [Vector3i(298, 116, 0), Vector3i(381, 361, 127), Vector3i(425, 429, 101),
			Vector3i(119, 366, 32), Vector3i(119, 401, 33), Vector3i(135, 487, 40),
			Vector3i(369, 95, 103), Vector3i(397, 353, 127)]:
		var builds := 0
		var tick := 0
		for offset: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i(1, 1), Vector2i(-3, -2), Vector2i.ZERO]:
			var tile := Vector2i(start.x, start.y) + offset
			app.state.place = start.z
			app.state.x = tile.x
			app.state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(tile.y)
			var fresh: WorldScene = WORLD.instantiate()
			fresh.setup(app.world_view, world.backdrop)
			for view: WorldScene in [world, fresh]:
				view.render(app.state, tile.x * 16, tile.y * 16, (tick + 0.1) / 60.0, 1.0, false, WIDTH, false)
			if tick == 0:
				builds = world.map_rebuilds
			if world.map_rebuilds != builds:
				_fail(start, "full terrain rebuild while scrolling at %s" % tile)
			_check_layer(start, world.map_layer, fresh.map_layer)
			_check_layer(start, world.water_layer, fresh.water_layer)
			_check_layer(start, world.shore_layer, fresh.shore_layer)
			_check_layer(start, world.soil_layer, fresh.soil_layer)
			fresh.free()
			tick += 8


func _visit(app: GameApplication, dest: Vector3i, tick: int) -> void:
	app.state.place = dest.z
	app.state.x = dest.x
	app.state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(dest.y)
	app.world_scene.render(app.state, dest.x * 16, dest.y * 16, (tick + 0.1) / 60.0, 1.0, false, WIDTH, false)


# 在洞内开箱后立刻离开，再从另一边折返，不能取回关着的箱子。
func _check_return(app: GameApplication, world: WorldScene) -> void:
	var field := Vector3i(298, 116, 0)
	var chest = ChestMapRules.data().places[4].slots[0]
	var cave := Vector3i(chest.x, ViewportRules.encoded_tile_y_to_continuous_tile_y(chest.y), 4)
	var cell := Vector2i(cave.x, cave.y)
	var flag := ChestMapRules.flag_key(cave.z, 0)
	var saved: bool = app.state.flag(flag)
	app.state.set_flag(flag, false)
	_visit(app, cave, 0)
	if world.map_layer.get_cell_atlas_coords(cell) != Vector2i(1, 0):
		_fail(cave, "missing closed chest")
	app.state.set_flag(flag, true)
	_visit(app, field, 8)
	_visit(app, cave, 16)
	if world.map_layer.get_cell_atlas_coords(cell) != Vector2i(2, 0):
		_fail(cave, "chest closed after re-entry")
	var builds := world.map_rebuilds
	_visit(app, field, 24)
	var next := cave + Vector3i(1, 1, 0)
	_visit(app, next, 32)
	if world.map_rebuilds != builds:
		_fail(next, "recent map rebuilt")
	var fresh: WorldScene = WORLD.instantiate()
	fresh.setup(app.world_view, world.backdrop)
	fresh.render(app.state, next.x * 16, next.y * 16, 32.1 / 60.0, 1.0, false, WIDTH, false)
	_check_layer(next, world.map_layer, fresh.map_layer)
	_check_layer(next, world.water_layer, fresh.water_layer)
	_check_layer(next, world._bank_water, fresh._bank_water)
	_check_layer(next, world.shore_layer, fresh.shore_layer)
	_check_layer(next, world.soil_layer, fresh.soil_layer)
	fresh.free()
	app.state.set_flag(flag, saved)
	world.backdrop.show_area(-1, world._map_area)
	if world.backdrop.has_visible_pages() or world.backdrop.block_at(cell) >= 0:
		_fail(next, "missing map kept previous pages")
	world.backdrop.show_area(cave.z, world._map_area)


func _check_ground(dest: Vector3i, stitched: WorldScene, classic: WorldScene) -> void:
	for cell in classic.map_layer.get_used_cells():
		var expected := classic.map_layer.get_cell_atlas_coords(cell)
		cells += 1
		if stitched.map_layer.get_cell_source_id(cell) >= 0:
			overlays += 1
			if not _same_cell(stitched.map_layer, classic.map_layer, cell):
				_fail(dest, "overlay at %s" % cell)
		elif stitched.backdrop.block_at(cell) != expected.x + expected.y * 16:
			_fail(dest, "ground at %s" % cell)


func _check_layer(dest: Vector3i, actual: TileMapLayer, expected: TileMapLayer) -> void:
	var used := actual.get_used_cells()
	if used.size() != expected.get_used_cells().size():
		_fail(dest, "%s cell count" % actual.name)
	for cell in used:
		if not _same_cell(actual, expected, cell):
			_fail(dest, "%s at %s" % [actual.name, cell])


func _same_cell(a: TileMapLayer, b: TileMapLayer, cell: Vector2i) -> bool:
	return a.get_cell_source_id(cell) == b.get_cell_source_id(cell) \
			and a.get_cell_atlas_coords(cell) == b.get_cell_atlas_coords(cell)


func _fail(dest: Vector3i, message: String) -> void:
	failures += 1
	if failures <= 10:
		printerr("Place %d (%d,%d): %s" % [dest.z, dest.x, dest.y, message])


func _check_edit(app: GameApplication, world: WorldScene) -> void:
	var dest := Vector3i(380, 377, 127)
	var cell := Vector2i(dest.x, ViewportRules.encoded_tile_y_to_continuous_tile_y(dest.y))
	var terrain := world.backdrop.layout_for(dest.z)
	var original := terrain.painted_block(cell)
	var category := terrain.category
	var db := app.database
	var before := db.behavior_at(dest.x, dest.y, category, null, dest.z)
	var rules = db.data.tilesets[db.tileset_for_category(category)].behaviors
	var replacement := -1
	for block in rules.size():
		if rules[block] != before and block > 2:
			replacement = block
			break
	if replacement < 0:
		_fail(dest, "missing alternative tile")
		return
	app.state.place = dest.z
	app.state.x = dest.x
	app.state.y = dest.y
	world.render(app.state, cell.x * 16, cell.y * 16, 0.0, 1.0, false, WIDTH, false)
	var painted := Vector2i(replacement & 15, replacement >> 4)
	terrain.paint_block(cell, replacement)
	world.render(app.state, cell.x * 16, cell.y * 16, 0.0, 1.0, false, WIDTH, false)
	if db.behavior_at(dest.x, dest.y, category, null, dest.z) != rules[replacement] \
			or world.map_layer.get_cell_atlas_coords(cell) != painted:
		_fail(dest, "painted tile %s, drawn %s, behavior %d/%d, revision %d" % [
				painted, world.map_layer.get_cell_atlas_coords(cell),
				db.behavior_at(dest.x, dest.y, category, null, dest.z), rules[replacement],
				world.backdrop.revision])
	terrain.paint_block(cell, original)
	if db.behavior_at(dest.x, dest.y, category, null, dest.z) != before:
		_fail(dest, "undo tile edit")


# 同户型民居的墙只由整张底图绘制。静态墙顶、侧墙和隔墙不能再盖一遍地图格。
func _check_house_walls(app: GameApplication, world: WorldScene) -> void:
	for place in [5, 7, 8, 20, 30, 49]:
		var origin := Vector2i(160, 705) if place == 30 else Vector2i(448, 15)
		var focus := origin + Vector2i(6, 4)
		app.state.place = place
		app.state.x = focus.x
		app.state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(focus.y)
		world.render(app.state, focus.x * 16, focus.y * 16, 0.0, 1.0, false, WIDTH, false)
		var house := Rect2i(origin + Vector2i(3, -1), Vector2i(11, 11))
		for layer: TileMapLayer in [world.map_layer, world.water_layer, world.shore_layer, world.soil_layer]:
			for cell in layer.get_used_cells():
				if house.has_point(cell * layer.tile_set.tile_size / 16):
					_fail(Vector3i(focus.x, app.state.y, place), "unexpected %s at %s" % [layer.name, cell])


# 横跨两侧地图边界的补景须与村内两种原版土纹保持交错，不能回退到城镇草地。
func _check_village_edge(app: GameApplication, world: WorldScene) -> void:
	app.state.place = 127
	for x in [378, 397]:
		app.state.x = x
		app.state.y = 377
		world.render(app.state, x * 16, 354 * 16, 0.0, 1.0, false, WIDTH, false)
		for y in range(350, 358):
			var edge := Vector2i(367 if x == 378 else 400, y)
			if edge.x == 400 and y >= 352 and y <= 355:
				if y == 352 or y == 355:
					var ledge := Vector2i(8 if y == 352 else 4, WorldVisualRules.VILLAGE_BANK_ROW)
					if world.map_layer.get_cell_atlas_coords(edge) != ledge:
						_fail(Vector3i(x, 377, 127), "missing riverbank at %s" % edge)
				else:
					for q in 4:
						var shade := y == 353 and q < 2
						var cell := edge * 2 + Vector2i(q & 1, q >> 1)
						if world.water_layer.get_cell_source_id(cell) != WorldScene.LOUSANG_WATER_SOURCE \
								or world._water_cells[cell].z != int(shade):
							_fail(Vector3i(x, 377, 127), "wrong river quarter at %s/%d" % [edge, q])
				continue
			var soil := Vector2i(2 + ((edge.x + y + 1) & 1), 8)
			if world.map_layer.get_cell_source_id(edge) != WorldScene.LOUSANG_MAP_SOURCE \
					or world.map_layer.get_cell_atlas_coords(edge) != soil:
				_fail(Vector3i(x, 377, 127), "wrong village margin at %s" % edge)


# 楼桑村北岸、木桥上下和河心共用时钟。岸线与桥面不应随波纹重建。
func _check_bank_animation(app: GameApplication, world: WorldScene) -> void:
	var dest := Vector3i(381, 385, 127)
	app.state.place = dest.z
	app.state.x = dest.x
	app.state.y = dest.y
	var samples := {
		Vector2i(378, 364): 3, Vector2i(378, 365): 0,
		Vector2i(386, 357): 7, Vector2i(388, 357): 1,
		Vector2i(384, 359): 5, Vector2i(384, 360): 5, Vector2i(384, 362): 5,
	}
	var builds := 0
	for tick in 9:
		world.render(app.state, 381 * 16, 361 * 16, (tick * 16 + 0.1) / 60.0, 1.0, false, WIDTH, false)
		if tick == 0:
			builds = world.map_rebuilds
		if world.map_rebuilds != builds or world.water_layer.get_cell_source_id(Vector2i(384, 361) * 2) != -1:
			_fail(dest, "bridge changed while water advanced")
		for tile: Vector2i in samples:
			for q in 4:
				var cell := tile * 2 + Vector2i(q & 1, q >> 1)
				var source := world.water_layer.get_cell_source_id(cell)
				var shaded := bool(samples[tile] & (1 << q))
				var frame := world.water_layer.get_cell_atlas_coords(cell)
				if source != WorldScene.LOUSANG_WATER_SOURCE or world._water_cells[cell].z != int(shaded) \
						or frame.x != tick % 8:
					_fail(dest, "wrong bank animation at %s: %d %s" % [cell, source, frame])


# 西口超出城图后仍连续流动。石桥、草岸不能被水层或多余的封口遮住。
func _check_changsha_river(app: GameApplication, world: WorldScene) -> void:
	var dest := Vector3i(425, 457, 101)
	app.state.place = dest.z
	app.state.x = dest.x
	app.state.y = dest.y
	world.render(app.state, 425 * 16, 429 * 16, 0.0, 1.0, false, WIDTH, false)
	for x in range(413, 431):
		for y in range(425, 430):
			var cell := Vector2i(x, y)
			var river := y >= 426 and y <= 428 and x != 429
			for q in 4:
				var water := world.water_layer.get_cell_source_id(cell * 2 + Vector2i(q & 1, q >> 1)) >= 0
				if water != river:
					_fail(dest, "river interrupted at %s" % cell)
			if x == 416 and y == 427 and world.shore_layer.get_cell_source_id(cell) >= 0:
				_fail(dest, "unexpected bank at west edge")


# 主地图中间只有一处完整使用记录 0。核对整区的地表和实际水层，另查图外存储的独立场景。
func _check_world_fringe(app: GameApplication, world: WorldScene) -> void:
	var dest := Vector3i(296, 279, 0)
	app.state.place = 0
	app.state.x = dest.x
	app.state.y = dest.y
	world.render(app.state, 296 * 16, 262 * 16, 0.0, 1.0, false, WIDTH, false)
	var layout := world.backdrop.layout_for(0)
	for y in range(255, 270):
		for x in range(288, 304):
			var cell := Vector2i(x, y)
			var id := app.database.rom_block_at(x, ViewportRules.continuous_tile_y_to_encoded_tile_y(y), 0)
			if layout.painted_block(cell) != id:
				_fail(dest, "lost region 0 at %s" % cell)
			var mask := 15 if id in WorldVisualRules.WORLD_BANKS else WorldVisualRules.water_mask(0, id)
			for q in 4:
				var wet := world.water_layer.get_cell_source_id(cell * 2 + Vector2i(q & 1, q >> 1)) >= 0
				if wet != bool(mask & (1 << q)):
					_fail(dest, "wrong world water at %s" % cell)
	for cell in [Vector2i(73, 45), Vector2i(55, 260), Vector2i(119, 373), Vector2i(119, 403)]:
		var expected := 0x55 if cell.y < 90 else (0x09 if cell.y < 330 else 0x04)
		if layout.painted_block(cell) != expected:
			_fail(dest, "foreign scene on world map at %s" % cell)


# 村东海岸的左半格以前不在动画里。弯角和直岸共用水面，原有地形保持静止。
func _check_world_banks(app: GameApplication, world: WorldScene) -> void:
	var dest := Vector3i(314, 123, 0)
	app.state.place = dest.z
	app.state.x = dest.x
	app.state.y = dest.y
	var builds := 0
	for tick in 9:
		world.render(app.state, 314 * 16, 116 * 16, (tick * 16 + 0.1) / 60.0, 1.0, false, WIDTH, false)
		if tick == 0:
			builds = world.map_rebuilds
		for y in range(112, 119):
			var tile := Vector2i(316, y)
			var id := 0x24 if y == 112 else (0x26 if y == 118 else 0x28)
			var expected := WorldVisualRules.shore_coords(WorldVisualRules.WORLD_RIM + WorldVisualRules.WORLD_BANKS.find(id))
			if world.map_rebuilds != builds or world.shore_layer.get_cell_source_id(tile) != 1 \
					or world.shore_layer.get_cell_atlas_coords(tile) != expected:
				_fail(dest, "wrong coast at %s" % tile)
			for q in 4:
				var cell := tile * 2 + Vector2i(q & 1, q >> 1)
				if world.water_layer.get_cell_source_id(cell) != 0 \
						or world.water_layer.get_cell_atlas_coords(cell) != Vector2i(tick % 8, q):
					_fail(dest, "static coastal water at %s" % cell)


func _check_pass_edges(app: GameApplication, world: WorldScene) -> void:
	for dest in [Vector3i(119, 389, 32), Vector3i(119, 426, 33), Vector3i(135, 520, 40)]:
		app.state.place = dest.z
		app.state.x = dest.x
		app.state.y = dest.y
		var page: TerrainPage = world.backdrop.layout_for(dest.z).pages[0]
		var area := page.bounds
		var center := area.get_center() * 16
		var middle := area.position.y + (11 if dest.z == 33 else 7)
		var atlas_row := WorldVisualRules.WOODS_ROW if dest.z == 33 else int(dest.z == 40)
		# 先扩再缩，接缝两侧的坡面都必须与相邻格相连，远端不能用草地截断。
		for width in [WIDTH, 854, 1536, 320]:
			world.render(app.state, center.x, center.y, 0.0, 1.0, false, width, false)
			for x in range(world._map_area.position.x, world._map_area.end.x):
				if x > area.position.x and x < area.end.x - 1:
					continue
				var cell := Vector2i(x, middle)
				var uv := world.map_layer.get_cell_atlas_coords(cell)
				var side := 1 if x <= area.position.x else 2
				if world.map_layer.get_cell_source_id(cell) != WorldScene.RIDGE_MAP_SOURCE \
						or uv.y != atlas_row or not (uv.x & side):
					_fail(dest, "broken flank at %s width %d" % [cell, width])
		# 原图 16×15 内的通路、关门和城楼仍取原来的地块。
		for x in range(area.position.x, area.end.x):
			for y in range(area.position.y, area.end.y):
				var cell := Vector2i(x, y)
				if world._resolved[cell].x != page.block_at(cell):
					_fail(dest, "changed pass interior at %s" % cell)


func _check_town_edges(app: GameApplication, world: WorldScene) -> void:
	# 连到左、右边界的山脊和河流。远端至少跨过一整页，不能再露出下一张地图。
	for route in [
			[84, 472, -1], [88, 458, -1], [103, 107, 0],
			[86, 410, 0], [90, 385, 0], [93, 380, 0], [101, 427, -1],
			[105, 226, 0], [106, 326, 0], [110, 266, 0], [110, 286, -1],
			[111, 139, 1], [127, 368, -1], [127, 353, 1]]:
		var place: int = route[0]
		var area: Rect2i = world.backdrop.layout_for(place).pages[0].bounds
		var center := Vector2i(area.get_center().x, route[1])
		app.state.place = place
		app.state.x = center.x
		app.state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(center.y)
		var dest := Vector3i(center.x, app.state.y, place)
		world.render(app.state, center.x * 16, center.y * 16, 0.0, 1.0, false, 1792, false)
		for direction in [-1, 1]:
			if route[2] != 0 and direction != route[2]:
				continue
			for distance in range(1, 21):
				var x := area.position.x - distance if direction < 0 else area.end.x - 1 + distance
				var cell := Vector2i(x, center.y)
				if place in [84, 88, 103]:
					if place == 103 and distance <= 8:
						continue # 城墙与山脚之间留出空地。
					var row := WorldVisualRules.CITY_SNOW_ROW if place == 103 else WorldVisualRules.CITY_RIDGE_ROW
					if world.map_layer.get_cell_source_id(cell) != WorldScene.RIDGE_MAP_SOURCE \
							or world.map_layer.get_cell_atlas_coords(cell).y != row:
						_fail(dest, "missing hillside at %s" % cell)
				else:
					for q in 4:
						if world.water_layer.get_cell_source_id(cell * 2 + Vector2i(q & 1, q >> 1)) < 0:
							_fail(dest, "missing water at %s" % cell)


# 青州韩忠洞开启时补齐北侧的山脊，洞门从东侧进入。撤销后应还原草地。
func _check_cave_event(app: GameApplication, world: WorldScene) -> void:
	var dest := Vector3i(301, 100, 0)
	var cell := Vector2i(297, 92)
	app.state.place = dest.z
	app.state.x = dest.x
	app.state.y = dest.y
	for active in [0, 1, 0]:
		app.state.map_variants[0] = active
		world.render(app.state, 301 * 16, 94 * 16, 0.0, 1.0, false, WIDTH, false)
		for delta in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP,
				Vector2i(-1, -1), Vector2i(-2, -1)]:
			var expected := WorldScene.RIDGE_MAP_SOURCE if active else -1
			if world.map_layer.get_cell_source_id(cell + delta) != expected:
				_fail(dest, "stale ridge %s on variant %d" % [cell + delta, active])
		for x in range(295, 298):
			if app.navigation.can_enter(app.state, x, 97) != (active == 0):
				_fail(dest, "incorrect ridge collision at %d,97" % x)
		if not app.navigation.can_enter(app.state, 298, 98) or not app.navigation.can_enter(app.state, 297, 98):
			_fail(dest, "east approach blocked")
		if active and world.map_layer.get_cell_atlas_coords(cell) != Vector2i(13, 2):
			_fail(dest, "missing east-facing cave arch")


# 同一机位切换封路、炸开和读入旧进度。炸开时直接露出底图，不能用带黑边的散格补路。
func _check_xu_shu_passage(app: GameApplication, world: WorldScene) -> void:
	var dest := Vector3i(23, ViewportRules.encoded_tile_y_to_continuous_tile_y(518), 0x17)
	var saved: int = app.state.map_variants[5]
	for opened in [0, 1, 0]:
		app.state.map_variants[5] = opened
		_visit(app, dest, 0)
		for row in 2:
			var cell := Vector2i(22, dest.y + row)
			if app.navigation.can_enter(app.state, cell.x, 518 + row) != (opened == 1):
				_fail(dest, "wrong boulder collision at %s" % cell)
			if world.backdrop.block_at(cell) != [0xc9, 0xbe][row]:
				_fail(dest, "rock baked into cave floor at %s" % cell)
			var floor_uv := world.backdrop.atlas_coords(cell)
			if floor_uv != world.backdrop.atlas_coords(cell + Vector2i.LEFT) \
					or floor_uv != world.backdrop.atlas_coords(cell + Vector2i.RIGHT):
				_fail(dest, "mismatched cave floor at %s" % cell)
			var stone := Vector2i(11, 13) if row == 0 else Vector2i(8, 11)
			var uv := Vector2i(-1, -1) if opened else stone
			if world.map_layer.get_cell_atlas_coords(cell) != uv:
				_fail(dest, "stale boulder or floor overlay at %s" % cell)
	app.state.map_variants[5] = saved


# 从各殿门走到王座、卧榻和侧阶。出口走向城里，侧阶往返不能碰到旧墙。
func _check_palaces(app: GameApplication, world: WorldScene) -> void:
	var count := 0
	for warp in app.database.data.warps:
		if warp.id >= 229 or app.navigation.category(warp.place) != 3:
			continue
		var place: int = warp.place
		var dest := Vector3i(warp.destination_x, warp.destination_y, place)
		var hall: TerrainPage = world.backdrop.layout_for(place).pages[0]
		var start := Vector2i(dest.x, ViewportRules.encoded_tile_y_to_continuous_tile_y(dest.y))
		var pending := [start]
		var reached := {start: true}
		var gates := 0
		var stairs := 0
		while not pending.is_empty():
			var curr: Vector2i = pending.pop_back()
			for delta: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
				var cell := curr + delta
				if reached.has(cell):
					continue
				if not hall.bounds.has_point(cell) or hall.block_at(cell) == 0:
					_fail(dest, "open wall at %s" % cell)
					continue
				var y := ViewportRules.continuous_tile_y_to_encoded_tile_y(cell.y)
				var b := app.database.behavior_at(cell.x, y, 3, app.state.map_variants, place)
				if b >= 0x10:
					continue
				reached[cell] = true
				if b == 0x0f:
					if WorldTransitionRules.find_stair(app.database, cell.x, y, place) == null:
						gates += 1
					else:
						stairs += 1
				else:
					pending.append(cell)
		if not reached.has(hall.bounds.position + Vector2i(hall.bounds.size.x - 8, 6)):
			_fail(dest, "throne unreachable")
		if gates != 3 or stairs != int(place in [9, 35]):
			_fail(dest, "unexpected exits %s and stairs %s" % [gates, stairs])
		if place == 3:
			for bed_x in [11, 12]:
				if not reached.has(Vector2i(bed_x, 55)) or reached.has(Vector2i(bed_x, 54)):
					_fail(dest, "west bed or approach at %d" % bed_x)
			app.state.place = 3
			app.state.x = 120
			app.state.y = 53
			world.backdrop.restore_palace_position(app.state)
			if Vector2i(app.state.x, app.state.y) != Vector2i(15, 59):
				_fail(dest, "old room save")
		count += 1
	if count != 13:
		_fail(Vector3i.ZERO, "missing palace routes: %d" % count)
	print("Palace walkable routes: ", count)


# 宫内下楼，地牢西廊回程。门锁开关必须只换掉门心，不能让旁边的砖墙变回宫墙。
func _check_dungeons(app: GameApplication, world: WorldScene) -> void:
	for place: int in [9, 35]:
		var layout := world.backdrop.layout_for(place)
		var stairs := layout.pages[0].bounds.position + Vector2i(1, 3)
		var cellar := layout.pages[1].bounds.position
		var dest := Vector3i(stairs.x, ViewportRules.continuous_tile_y_to_encoded_tile_y(stairs.y), place)
		var state := app.state
		state.place = place
		state.x = dest.x
		state.y = dest.y
		var down := app.database.behavior_at(state.x, state.y, 3, state.map_variants, place)
		if down != 0x0f or not WorldTransitionRules.try_apply(state, app.database, down):
			_fail(dest, "no down stair")
			continue
		app.reset_world_visuals()
		var landing := Vector2i(state.x, ViewportRules.encoded_tile_y_to_continuous_tile_y(state.y))
		if landing != cellar + Vector2i(1, 7) or state.place != place:
			_fail(dest, "bad dungeon landing")
		var gate := cellar + Vector2i(5, 5)
		var gate_y := ViewportRules.continuous_tile_y_to_encoded_tile_y(gate.y)
		for opened: int in [0, 1, 0]:
			state.map_variants[9] = opened
			world.render(state, landing.x * 16, landing.y * 16, 0.0, 1.0, false, WIDTH, false)
			var lock := app.database.behavior_at(gate.x, gate_y, 3, state.map_variants, place)
			var locked := place == 35 and opened == 0
			var changed := place == 35 and opened == 1
			if lock != (0x16 if locked else 0) or world.map_layer.get_cell_source_id(gate - Vector2i.RIGHT) != -1:
				_fail(dest, "bad lock or door frame")
			if world.map_layer.get_cell_source_id(gate) != (3 if changed else -1):
				_fail(dest, "wrong door overlay")
		state.x -= 1
		var up := app.database.behavior_at(state.x, state.y, 3, state.map_variants, place)
		if up != 0x0f or not WorldTransitionRules.try_apply(state, app.database, up):
			_fail(dest, "no return stair")
		app.reset_world_visuals()
		if Vector2i(state.x, ViewportRules.encoded_tile_y_to_continuous_tile_y(state.y)) != stairs + Vector2i.DOWN:
			_fail(dest, "bad palace return")


func _check_authored_places(backdrop: StitchedMap) -> void:
	var places := 0
	var pages := 0
	var count := 0
	var checked := 0
	var world: TileMapLayer = backdrop.get_node("WorldGround")
	var local: TileMapLayer = backdrop.get_node("PlaceGround")
	var atlas := world.tile_set.get_source(0) as TileSetAtlasSource
	var pixels := atlas.texture.get_image()
	var baseline := FileAccess.get_file_as_bytes("res://assets/maps/blocks.bytes")
	var index = JSON.parse_string(FileAccess.get_file_as_string("res://assets/maps/index.json"))
	for key in index:
		var layout := backdrop.layout_for(int(key))
		if layout == null or layout.pages.size() != index[key].size():
			_fail(Vector3i(0, 0, int(key)), "missing scene or page")
			continue
		places += 1
		backdrop.show_area(layout.place_id, layout.pages[0].bounds)
		var ground := world if layout.place_id == 0 else local
		var other := local if ground == world else world
		var mask := ground.get_viewport().canvas_cull_mask
		if not ground.visible or (ground.visibility_layer & mask) == 0 or (other.visibility_layer & mask) != 0:
			_fail(Vector3i(0, 0, layout.place_id), "incorrect ground layer visibility")
		for i in layout.pages.size():
			var page := layout.pages[i]
			pages += 1
			checked += _check_ground_pixels(ground, layout, page, pixels)
			var offset := int(index[key][i]["offset"])
			for y in page.bounds.size.y:
				for x in page.bounds.size.x:
					var cell := page.bounds.position + Vector2i(x, y)
					var block := int(baseline[offset + y * page.bounds.size.x + x])
					if layout.painted_block(cell) != block or page.block_at(cell) != block:
						_fail(Vector3i(cell.x, cell.y, layout.place_id), "unexpected terrain edit")
					count += 1
	print("Authored places: ", places, " scenes, ", pages, " pages, ", count, " cells, ", checked, " visual tiles")
	if count != baseline.size() or places != index.size():
		_fail(Vector3i.ZERO, "incomplete place conversion")


# 逐格核对实际铺出的地表，连墙脚、岸边、树冠等超出逻辑区域的像素也要一致。
func _check_ground_pixels(ground: TileMapLayer, layout: PlaceTerrain, page: TerrainPage, atlas: Image) -> int:
	var expected := Image.new()
	var origin := page.bounds.position - Vector2i(0, TerrainPage.wall_margin(layout.place_id, layout.category))
	if expected.load_png_from_buffer(FileAccess.get_file_as_bytes(page.image_path)) != OK:
		_fail(Vector3i(origin.x, origin.y, layout.place_id), "missing art " + page.image_path)
		return 0
	expected.convert(Image.FORMAT_RGBA8)
	var tile := ground.tile_set.tile_size
	var size := expected.get_size() / tile
	for y in size.y:
		for x in size.x:
			var cell := origin + Vector2i(x, y)
			var uv := ground.get_cell_atlas_coords(cell)
			if ground.get_cell_source_id(cell) != 0 or ground.get_cell_alternative_tile(cell) != 0 \
					or atlas.get_region(Rect2i(uv * tile, tile)).get_data() != expected.get_region(Rect2i(Vector2i(x, y) * tile, tile)).get_data():
				_fail(Vector3i(cell.x, cell.y, layout.place_id), "ground tile mismatch " + page.image_path)
				return 0
	return size.x * size.y
