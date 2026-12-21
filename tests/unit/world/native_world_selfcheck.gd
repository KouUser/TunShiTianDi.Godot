# tests/unit/world/native_world_selfcheck.gd
# 原生世界呈现器（WorldScene：TileMapLayer×4 + Sprite2D 池 + Camera2D）
# 运行：Godot --headless --path <proj> -s res://tests/unit/world/native_world_selfcheck.gd
#
# 断言面：
#  1. 节点面：四个 TileMapLayer、Camera2D（FIXED_TOP_LEFT、anchor == 相机公式值）、
#     SubViewport（canvas×240）、Sprite2D 演员池。
#  2. 地图格：命令流 "Map" 层 16×16 精灵命令 → 世界格 (source, atlas) 全量与
#     TileMapLayer 一致（双向：命令流↔图层计数相等）。
#  3. 水象限 8×8 / 土地条 8×16 同样全量对照；水相位 16 帧推进 → atlas.x 递增。
#  4. 演员：collect_actors 序 → Sprite2D 池序（z_index 递增、世界坐标
#     draw+camera、原图 16×16 行走帧、flip 与 RomArt.draw_character 同式）。
#  5. 宽画布 428：视口宽 428、相机左缘 -86、演员世界坐标不变（canvas 位移与
#     camera_x 相消）。
#  6. 键控门控：同键重复 render 不重建（map_rebuilds/water_rebuilds 不涨），
#     宝箱位掩码变化触发重建。
extends "res://tests/unit/self_check.gd"

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const GameStateScript := preload("res://game/state/game_state.gd")
const WorldNavigationScript := preload("res://game/world/world_navigation.gd")
const WorldActorsScript := preload("res://game/world/world_actors.gd")
const PartyTrailScript := preload("res://game/state/party_trail.gd")
const CampaignRuntimeScript := preload("res://game/story/campaign_runtime.gd")
const WorldViewScript := preload("res://game/world/world_view.gd")


func _cell_count(layer: TileMapLayer) -> int:
	var count := 0
	var rect := layer.get_used_rect()
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if layer.get_cell_source_id(Vector2i(x, y)) >= 0:
				count += 1
	return count


func _cell_set(layer: TileMapLayer) -> Dictionary:
	# Vector2i → [source, atlas]（仅含已放置格）。
	var cells := {}
	var rect := layer.get_used_rect()
	if rect.size.x <= 0:
		return cells
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var source: int = layer.get_cell_source_id(Vector2i(x, y))
			if source >= 0:
				var atlas: Vector2i = layer.get_cell_atlas_coords(Vector2i(x, y))
				cells[Vector2i(x, y)] = [source, atlas]
	return cells


func _check_sima_beds(database: RomDatabase, art: RomArt) -> void:
	var state := GameState.new_game()
	state.place = 1
	state.x = 52
	state.y = 21
	state.direction = 2
	var trail := PartyTrail.new()
	var actors := WorldActors.new(database, trail)
	var navigation := WorldNavigation.new(database)
	navigation.lookup_npc = actors.npc_at
	var view := WorldView.new(database, navigation, art, actors, trail)
	var campaign := CampaignRuntime.new(database)
	for count in [3, 2, 1]:
		state.party.resize(count)
		trail.reset(state, true)
		actors.enter_scene(state, campaign)
		var original := actors.actors.duplicate()
		var party := state.map_party_ids()
		actors.begin_sima_bed_scene(state)
		_ok(trail.visibility_mask == 0, "卧床期间隐藏行走队伍")
		for width in [256, 428, 534]:
			var draws := []
			view.collect_actors(width, state, state.x * 16, ViewportRules.tile_y_to_pixel_y(state.y), 1.0, draws)
			var sleepers := {}
			for draw: WorldActorDraw in draws:
				if draw.bed and draw.under_quilt:
					sleepers[draw.id] = draw.world_position
			_ok(sleepers.size() == count, "%d 宽、%d 名卧床人物" % [width, count])
			for i in party.size():
				var y := 22 - 2 * i
				var pillow := Vector2(51 * 16, ViewportRules.tile_y_to_pixel_y(y) + WorldVisualRules.SPRITE_Y_OFFSET)
				_ok(sleepers.get(party[i]) == pillow, "第 %d 人头朝左，落在第 %d 行的枕头上" % [i + 1, y])
		actors.end_sima_bed_scene(state)
		actors.restore_sima_return_party_flags(state)
		_ok(actors.actors == original and trail.visibility_mask == (1 << count) - 1, "起身后只留下原客栈 NPC 和行走队伍")
		for i in count:
			var cell = state.world_trail[i]
			_ok(view.navigation.can_enter(state, cell.x, cell.y) and
					trail.pixel_position(state, i, 1.0) == Vector2((52 + i) * 16, ViewportRules.tile_y_to_pixel_y(21)),
					"第 %d 人在过道起身" % [i + 1])


func _initialize() -> void:
	var database = RomDatabaseScript.load_data()
	_ok(database != null, "RomDatabase.Load")
	if database == null:
		printerr("SMOKE NATIVE-WORLD FAILS=1 (no database)")
		quit(1)
		return
	var state = GameStateScript.new_game()
	var spawn = state.returns[0]
	state.x = spawn.x
	state.y = spawn.y
	state.place = spawn.place
	state.direction = spawn.direction

	var trail = PartyTrailScript.new()
	trail.attach(state)
	var campaign = CampaignRuntimeScript.new(database)
	var navigation = WorldNavigationScript.new(database)
	var art = RomArt.new(database)
	var actors = WorldActorsScript.new(database, trail)
	actors.enter_scene(state, campaign)
	var view = WorldViewScript.new(database, navigation, art, actors, trail)
	var visual_x := float(state.x * 16)
	var visual_y := float(ViewportRules.tile_y_to_pixel_y(state.y))

	var screen := PixelScreen.new()
	screen.rasterize = false
	screen.clear(Color8(0, 0, 0, 255))
	CanvasReference.draw_world(view, screen, state, visual_x, visual_y, 0.0, 1.0)
	var camera_x: int = roundi(visual_x - 128.0)
	var camera_y: int = roundi(visual_y - 112.0)

	# ── native：同输入渲染 ──
	var scene = load("res://game/world/world.tscn").instantiate()
	# 先验证逐格图集路径，后面用同一帧逐格核对拼接底图与覆盖层的合成结果。
	scene.use_stitched_maps = false
	scene.setup(view)
	for layer: TileMapLayer in [scene.map_layer, scene.water_layer, scene.shore_layer, scene.soil_layer]:
		_ok(not layer.navigation_enabled, layer.name + " 不向精简版引擎请求导航地图")
	scene.render(state, visual_x, visual_y, 0.0, 1.0, false, PixelScreen.WIDTH)

	# 1. 节点面
	_ok(scene.map_layer is TileMapLayer and scene.water_layer is TileMapLayer \
			and scene.shore_layer is TileMapLayer and scene.soil_layer is TileMapLayer,
			"四个 TileMapLayer 实例（map/water/shore/soil）")
	_ok(scene.camera is Camera2D and scene.camera.anchor_mode == Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT,
			"Camera2D FIXED_TOP_LEFT")
	_ok(scene.camera.position == Vector2(camera_x, camera_y),
			"相机位置 (%s) == (round(visualX-128), round(visualY-112))" % scene.camera.position)
	_ok(scene.viewport.size == Vector2i(PixelScreen.WIDTH, 240), "SubViewport 256×240")

	# 2. 地图格全量对照（命令流 → 期望；native → 实际）
	var tex_to_source := {}
	for c in 7:
		if art.maps[c] != null and art.maps[c].source_texture != null:
			tex_to_source[art.maps[c].source_texture] = c
	var expected_map := {}
	var expected_water := {}
	var expected_soil := {}
	for command in screen.commands:
		if command.layer != "Map" or command.texture == null:
			continue
		if command.width == 16 and command.height == 16 and tex_to_source.has(command.texture):
			var cell := Vector2i((command.x + camera_x) / 16, (command.y + camera_y) / 16)
			expected_map[cell] = [tex_to_source[command.texture],
					Vector2i(command.source_x / 16, command.source_y / 16)]
		elif command.width == 8 and command.height == 8 and command.texture == art.water.source_texture:
			var cell := Vector2i((command.x + camera_x) / 8, (command.y + camera_y) / 8)
			expected_water[cell] = [0, Vector2i(command.source_x / 8, command.source_y / 8)]
		elif command.width == 8 and command.height == 16 and command.texture == art.maps[4].source_texture:
			var cell := Vector2i((command.x + camera_x) / 8, (command.y + camera_y) / 16)
			expected_soil[cell] = [0, Vector2i(command.source_x / 8, command.source_y / 16)]
	_ok(expected_map.size() >= 280, "oracle 地图格命令 %d ≥ 280（17×17 窗口）" % expected_map.size())
	var native_map := _cell_set(scene.map_layer)
	var map_mismatches := 0
	for cell: Vector2i in expected_map:
		if not native_map.has(cell) or native_map[cell] != expected_map[cell]:
			map_mismatches += 1
			if map_mismatches <= 6:
				printerr("    map[%d,%d] exp=%s nat=%s" % [cell.x, cell.y,
						str(expected_map[cell]), str(native_map.get(cell, null))])
	for cell: Vector2i in native_map:
		if not expected_map.has(cell):
			map_mismatches += 1
			if map_mismatches <= 6:
				printerr("    map[%d,%d] exp=MISSING nat=%s" % [cell.x, cell.y, str(native_map[cell])])
	_ok(map_mismatches == 0, "地图 TileMapLayer 与命令流逐格一致（%d 格，失配 %d）" % [expected_map.size(), map_mismatches])

	# 3. 水象限 / 土地条
	var native_water := _cell_set(scene.water_layer)
	var water_mismatches := 0
	for cell: Vector2i in expected_water:
		if not native_water.has(cell) or native_water[cell] != expected_water[cell]:
			water_mismatches += 1
			if water_mismatches <= 6:
				printerr("    water[%d,%d] exp=%s nat=%s" % [cell.x, cell.y,
						str(expected_water[cell]), str(native_water.get(cell, null))])
	for cell: Vector2i in native_water:
		if not expected_water.has(cell):
			water_mismatches += 1
			if water_mismatches <= 6:
				printerr("    water[%d,%d] exp=MISSING nat=%s" % [cell.x, cell.y, str(native_water[cell])])
	_ok(water_mismatches == 0, "水象限 TileMapLayer 与命令流逐格一致（%d 格，失配 %d）" % [expected_water.size(), water_mismatches])
	var native_soil := _cell_set(scene.soil_layer)
	var soil_mismatches := 0
	for cell: Vector2i in expected_soil:
		if not native_soil.has(cell) or native_soil[cell] != expected_soil[cell]:
			soil_mismatches += 1
	for cell: Vector2i in native_soil:
		if not expected_soil.has(cell):
			soil_mismatches += 1
	_ok(soil_mismatches == 0, "帐墙土地条 TileMapLayer 与命令流逐格一致（%d 格，失配 %d）" % [expected_soil.size(), soil_mismatches])

	# 4. 演员 Sprite2D 池 == collect_actors 序
	var draws: Array = view.actor_draws
	_ok(draws.size() == 3 and scene.actor_pool.size() == 3,
			"演员池 3 == collect_actors 3（party A8/A9/AA）")
	var actor_ok := true
	for i in draws.size():
		var draw = draws[i]
		var sprite: FieldActor = scene.actor_pool[i]
		var frame: int = (2 if draw.direction == 0 else 0 if draw.direction == 2 else 4) + (draw.animation & 1)
		var flip: bool = bool(draw.flip_x) if draw.flip_x != null else draw.direction == 3
		if frame >= 4:
			flip = not flip
		var sheet: PixelImage = art.characters.field_walk(draw.id)
		var expected := sheet.source_texture.get_image().get_region(Rect2i(frame * 16, 0, 16, 16))
		var actual := sprite.current_texture().get_image()
		var same := actual.get_size() == Vector2i(16, 16) and actual.get_data() == expected.get_data()
		if not same or not sprite.visible \
				or sprite.position != Vector2(float(draw.x + camera_x + 8), float(draw.y + camera_y + 8)) \
				or sprite.flip_h != flip or sprite.z_index != i:
			actor_ok = false
			printerr("    actor[%d] id=%d tex=%s pos=%s flip=%s z=%d" % [i, draw.id,
					same, sprite.position, sprite.flip_h, sprite.z_index])
	_ok(actor_ok, "演员纹理/世界坐标/flip/z 序与命令流逐式一致")

	# 5. 宽画布 428：视口与相机（side=86），演员世界坐标不变
	var leader_pos = scene.actor_pool[0].position
	scene.render(state, visual_x, visual_y, 0.0, 1.0, false, 428)
	_ok(scene.viewport.size == Vector2i(428, 240), "宽画布视口 428×240")
	_ok(is_equal_approx(scene.camera.position.x, float(camera_x - 86)) \
			and is_equal_approx(scene.camera.position.y, float(camera_y)),
			"宽画布相机左缘 = round(visualX-128)-86")
	_ok(scene.actor_pool[0].position == leader_pos, "宽画布下演员世界坐标不变")
	_ok(_cell_count(scene.map_layer) >= expected_map.size(), "宽画布地图格为 256 画布超集")

	var stitched: WorldScene = load("res://game/world/world.tscn").instantiate()
	stitched.setup(view)
	stitched.render(state, visual_x, visual_y, 0.0, 1.0, false, 428)
	_ok(stitched.backdrop != null and stitched.viewport.size == Vector2i(1712, 960)
			and stitched.camera.position == scene.camera.position, "拼接地图使用四倍画布，取景不变")
	if stitched.backdrop != null:
		var covered := 0
		var wrong := 0
		for cell: Vector2i in scene.map_layer.get_used_cells():
			var expected: Vector2i = scene.map_layer.get_cell_atlas_coords(cell)
			if stitched.map_layer.get_cell_source_id(cell) >= 0:
				if stitched.map_layer.get_cell_atlas_coords(cell) != expected:
					wrong += 1
			else:
				covered += 1
				if stitched.backdrop.block_at(cell) != expected.x + expected.y * 16:
					wrong += 1
		_ok(covered > 0 and wrong == 0, "底图与变化格合成一致（底图 %d 格，失配 %d）" % [covered, wrong])
		_ok(_cell_set(stitched.water_layer) == _cell_set(scene.water_layer)
				and _cell_set(stitched.shore_layer) == _cell_set(scene.shore_layer),
				"拼接地图保留水面和岸线")
	_check_sima_beds(database, art)
	stitched.free()

	# 6. 键控门控：同键不重建；宝箱位掩码（开宝箱）触发重建
	var map_before: int = scene.map_rebuilds
	var water_before: int = scene.water_rebuilds
	scene.render(state, visual_x, visual_y, 0.0, 1.0, false, 428)
	_ok(scene.map_rebuilds == map_before and scene.water_rebuilds == water_before,
			"同键重复 render 不重建（map=%d water=%d）" % [scene.map_rebuilds, scene.water_rebuilds])
	state.map_variants[0] = int(state.map_variants[0]) ^ 1
	scene.render(state, visual_x, visual_y, 0.0, 1.0, false, 428)
	_ok(scene.map_rebuilds == map_before + 1, "map_variants 变化 → 地图重建一次")
	state.map_variants[0] = int(state.map_variants[0]) ^ 1
	scene.render(state, visual_x, visual_y, 0.0, 1.0, false, 428)
	var phase_map_before: int = scene.map_rebuilds
	var phase_water_before: int = scene.water_rebuilds
	scene.render(state, visual_x, visual_y, 16.0 / 60.0, 1.0, false, 428)
	_ok(scene.water_rebuilds == phase_water_before + 1 and scene.map_rebuilds == phase_map_before,
			"水相位推进仅重建水层（phase 帧 16 → atlas.x=1）")
	var any_water_phase1 := true
	for cell: Vector2i in _cell_set(scene.water_layer):
		if scene.water_layer.get_cell_atlas_coords(cell).x != 1:
			any_water_phase1 = false
	_ok(any_water_phase1 and not _cell_set(scene.water_layer).is_empty(), "水相位 1 的 atlas 列 == 1")

	# 7. 楼桑岸线预合成图集 == 命令流逐边叠放光栅（15 掩码 × 16×16，a>0 处比对）。
	var shore_src := scene.shore_tileset.get_source(0) as TileSetAtlasSource
	if art.lousang_shore == null or shore_src == null:
		print("  --  lousang shore art 缺席，跳过岸线合成比对")
	else:
		var atlas: Image = shore_src.texture.get_image()
		atlas.convert(Image.FORMAT_RGBA8)
		var shore_bad := 0
		for mask in range(1, 16):
			var oracle := PixelScreen.new()
			oracle.rasterize = true
			oracle.clear(Color8(0, 0, 0, 0))
			for edge in 4:
				if (mask & (1 << edge)) != 0:
					oracle.blit(art.lousang_shore, edge * 16, 0, 16, 16, 0, 0)
			var oimg: Image = oracle.ensure_texture().get_image()
			oimg.convert(Image.FORMAT_RGBA8)
			for y in 16:
				for x in 16:
					var po: Color = oimg.get_pixel(x, y)
					var pa: Color = atlas.get_pixel(mask * 16 + x, y)
					if po.a8 > 0 and (pa.a8 == 0 or pa.r8 != po.r8 or pa.g8 != po.g8 or pa.b8 != po.b8):
						shore_bad += 1
		_ok(shore_bad == 0, "岸线合成图集与命令流叠放光栅一致（15 掩码，失配 %d）" % shore_bad)

	scene.free()
	if _fails == 0:
		print("SMOKE NATIVE-WORLD OK")
		quit(0)
	else:
		printerr("SMOKE NATIVE-WORLD FAILS=", _fails)
		quit(1)
