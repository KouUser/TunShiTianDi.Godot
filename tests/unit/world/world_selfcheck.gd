# 运行：Godot --headless --path <proj> -s res://tests/unit/world/world_selfcheck.gd
# 断言：place 0 / place 5 的 PlaceMap 尺寸与 NPC 数据 = game_data.json 直算；
#       抽样格 block == RomDatabase.RomBlockAt；MapCatalog 128 图全可解析。
extends "res://tests/unit/self_check.gd"

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const MapCatalogScript := preload("res://game/world/map_catalog.gd")
const PlaceMapScript := preload("res://game/world/place_map.gd")
const MapSceneryRulesScript := preload("res://game/world/map_scenery_rules.gd")
const ProgressionScript := preload("res://game/state/progression.gd")


func _initialize() -> void:
	var database = RomDatabaseScript.load_data()
	_ok(database != null, "RomDatabase.Load")
	if database == null:
		printerr("SMOKE W FAILS=1 (no database)")
		quit(1)
		return

	# ── game_data.json 直算参照 ──
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(
			"res://assets/resources/Rom/game_data.json"))
	_ok(raw is Dictionary, "game_data.json 直读")
	var json_npcs: Array = raw.get("npcs", [])
	var expect := {0: [], 5: []}
	for i in range(json_npcs.size()):
		var jn = json_npcs[i]
		var p: int = int(jn.get("place", -1))
		if p == 0 or p == 5:
			expect[p].append([i, int(jn.get("slot", -1)), int(jn.get("generalId", -1)),
					int(jn.get("x", -1)), int(jn.get("y", -1))])
	# 比较序：got/expect 均按 [index,...] 字典序整体排序（消除 slot 同值时的排位差）
	expect[0].sort()
	expect[5].sort()

	# ── MapCatalog：128 图全可解析 ──
	var catalog = MapCatalogScript.load_data(database)
	_ok(catalog != null, "MapCatalog.Load")
	if catalog == null:
		printerr("SMOKE W FAILS=1 (no catalog)")
		quit(1)
		return
	_ok(catalog.maps.size() == 128, "maps 数组 128 项")
	var resolved := 0
	var mismatch := ""
	for place in range(128):
		if not catalog.has_map(place):
			mismatch = "HasMap(%d)=false" % place
			break
		var m = catalog.load_place(place)
		var place_obj = database.place(place)
		if m == null or m.place != place or place_obj == null or m.category != place_obj.category \
				or m.place_name != place_obj.name:
			mismatch = "LoadPlace(%d) 校验失败" % place
			break
		resolved += 1
	_ok(resolved == 128, "MapCatalog 128 图全可解析（resolved=%d %s）" % [resolved, mismatch])

	# Entry.npcs（slot 升序 Placement）与 json 直算一致（含 place 0/5 与全库计数抽样）
	var catalog_npc_total := 0
	for place in range(128):
		catalog_npc_total += catalog.maps[place].npcs.size()
	_ok(catalog_npc_total == json_npcs.size(), "Entry.npcs 总数 %d == json npcs %d" % [catalog_npc_total, json_npcs.size()])

	# ── PlaceMap：place 0 与 place 5 ──
	var rules = MapSceneryRulesScript.new(database)
	_ok(rules != null and MapSceneryRulesScript.supports(0) and not MapSceneryRulesScript.supports(7) \
			and MapSceneryRulesScript.is_indoor(1), "MapSceneryRules 构建 + Supports/IsIndoor")
	for place in [0, 5]:
		var m = catalog.load_place(place)
		var expected: Array = expect[place]
		# 尺寸：数据路径覆盖 = ROM 全空间 512 × 1024(编码行)/960(连续行)
		_ok(PlaceMapScript.MAP_WIDTH == 512 and PlaceMapScript.ENCODED_HEIGHT == 1024 \
				and PlaceMapScript.CONTINUOUS_HEIGHT == 960,
				"place %d 尺寸 512x1024(编码)/960(连续)" % place)
		_ok(m.covers(PlaceMapScript.cell(511, 300)) and not m.covers(PlaceMapScript.cell(512, 300)) \
				and m.covers(PlaceMapScript.cell(0, 0)) and not m.covers(PlaceMapScript.cell(0, 1024)),
				"place %d Covers 边界 (x<512, ey<1024)" % place)
		# Cell/EncodedY 往返：连续行 33 → cell.y=-34 → 编码 y
		var back: int = PlaceMapScript.encoded_y(PlaceMapScript.cell(7, 16 * 5 + 9))
		_ok(back == 16 * 5 + 9, "place %d Cell/EncodedY 往返 (ey=89→%d)" % [place, back])
		# NPC 数与字段 = json 直算
		var got: Array = []
		for sp in m.npcs:
			got.append([sp.npc_index, sp.slot, sp.general_id, sp.cell.x,
					PlaceMapScript.encoded_y(sp.cell)])
		got.sort()
		_ok(got == expected, "place %d NPC %d 个 = json 直算（字典序,字段逐项）" % [m.npcs.size(), expected.size()])
		# 抽 1 格：block/behavior/water == ROM 直算
		var sx: int
		var sy: int
		if expected.size() > 0:
			sx = expected[0][3]
			sy = expected[0][4]
		elif place == 0:
			sx = 311
			sy = 121  # 新档出生点（world_navigation 同址）
		else:
			sx = 10
			sy = 16
		var tile = m.block(PlaceMapScript.cell(sx, sy), null)
		var direct: int = database.rom_block_at(sx, sy, m.category)
		var ts: int = RomDatabaseScript.tileset_for_category(m.category)
		_ok(tile != null and tile.block == direct, "place %d 抽样格 (%d,%d) block %d == RomBlockAt" % [place, sx, sy, tile.block if tile != null else -1])
		_ok(tile != null and tile.behavior == database.data.tilesets[ts].behaviors[direct & 255],
				"place %d 抽样格 behavior == tilesets[%d].behaviors" % [place, ts])
		_ok(tile != null and tile.water_mask == WorldVisualRules.water_mask(m.category, direct),
				"place %d 抽样格 waterMask == WorldVisualRules.WaterMask" % place)
		_ok(catalog.tile(m.category, direct) == tile, "place %d catalog.Tile 实例缓存共享" % place)
		# 覆盖层全扫描（不崩 + 自洽）
		m.rebuild_overlays(null)
		_ok(m.has_water == (m.water_quadrants.size() > 0),
				"place %d RebuildOverlays hasWater=%s quadrants=%d" % [place, str(m.has_water), m.water_quadrants.size()])
		if place == 0:
			_ok(m.has_water, "place 0（世界大地图含海水）hasWater=true")
		# 岸线仅楼桑村
		_ok(m.shore_cells.size() == 4 and m.has_shore == (place == PlaceMapScript.LOU_SANG_PLACE),
				"place %d 岸线仅楼桑村（hasShore=%s）" % [place, str(m.has_shore)])
		# scenery 可视小窗构建
		m.show_scenery(database, catalog, rules, null, int(sx * 16) - 64, int(sy * 16) - 64, 256, true, sx, sy)
		_ok(m.scenery_current, "place %d ShowScenery 构建完成（tiles=%d wet=%d）" % [place, m.scenery_tiles.size(), m.scenery_wet.size()])
		# 宝箱开启覆盖层（表存在时 ≤8 格）
		m.show_opened_chests(0xFF, null)
		_ok(m.opened_chest_cells.size() <= 8, "place %d ShowOpenedChests ≤8 格（=%d）" % [place, m.opened_chest_cells.size()])

	_ok(ProgressionScript.MAXIMUM_LEVEL == 99, "Progression.MaximumLevel=99")
	_ok(ProgressionScript.clamp_experience(-5) == 0
			and ProgressionScript.clamp_experience(0x1000000) == 0xFFFFFF
			and ProgressionScript.clamp_experience(12345) == 12345,
			"ClampExperience 负数/上限/原值")
	_ok(ProgressionScript.next_level_experience(1) == 20
			and ProgressionScript.next_level_experience(49) == 817116
			and ProgressionScript.next_level_experience(50) == 999999
			and ProgressionScript.next_level_experience(51) > ProgressionScript.next_level_experience(50),
			"NextLevelExperience 表内(1/50) + 50后线性外推(51)")
	_ok(ProgressionScript.level_for_experience(20) == 2
			and ProgressionScript.level_for_experience(19) == 1
			and ProgressionScript.level_for_experience(0x7FFFFFFF) == 99,
			"LevelForExperience 2/1/99")
	var previous_threshold := 0
	var previous_cost := 0
	for level in range(1, ProgressionScript.MAXIMUM_LEVEL):
		var threshold := ProgressionScript.next_level_experience(level)
		var cost := threshold - previous_threshold
		_ok(cost > previous_cost and ProgressionScript.level_for_experience(threshold - 1) == level
				and ProgressionScript.level_for_experience(threshold) == level + 1, "历练门槛与单级开销 %d" % level)
		previous_threshold = threshold
		previous_cost = cost
	_ok(ProgressionScript.battle_experience(6, false, 4200, 35, 34) == 1550
			and ProgressionScript.battle_experience(6, true, 9400, 35, 34) == 9500
			and ProgressionScript.battle_experience(6, false, 0, 35, 34) == 0,
			"蜀地野战与攻城分开结算")
	var large_army := ProgressionScript.battle_experience(6, false, 65535 * 5, 35, 34)
	_ok(large_army > 1550 and large_army < 3100
			and ProgressionScript.battle_experience(6, false, 4200, 35, 36) < 1550
			and ProgressionScript.battle_experience(6, false, 4200, 35, 50) == ProgressionScript.battle_experience(6, false, 4200, 35, 43),
			"大兵团经验收益递减，超出敌军八级后不再降低")
	_ok(BattleLoadout.restored_strategy_points(159, 10) == 0
			and BattleLoadout.restored_strategy_points(160, 10) == 6,
			"BattleLoadout 桩 RestoredStrategyPoints(智160,上限10)=10*160/255=6")

	if _fails == 0:
		print("SMOKE W OK")
		quit(0)
	else:
		printerr("SMOKE W FAILS=", _fails)
		quit(1)
