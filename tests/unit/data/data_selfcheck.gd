## 用法: Godot --headless --path <proj> -s res://tests/unit/data/data_selfcheck.gd
## 断言来源：game_data.json / reference_zh.json / chest_map_data.json 独立重解析
extends SceneTree

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const SupplementalItemsScript := preload("res://game/data/supplemental_items.gd")
const ChestMapRulesScript := preload("res://game/world/chest_map_rules.gd")
const OfficerLootScript := preload("res://game/data/officer_loot.gd")
const SanguowaiTacticsScript := preload("res://game/data/sanguowai_tactics.gd")
const NostalgicOfficerScript := preload("res://game/data/nostalgic_officer.gd")

const GAME_SHA := "2d31d89989cf0fa69737d39cf83aec49efb1d0e6cd55412015180e9150c35d66"
const REF_SHA := "d3b1eaf05069ab82796b66593f7d0b2fe6bf888718fcfa00bf527270d4df9e2e"

var _fails := 0


func _initialize():
	_run()
	print("data_selfcheck: FAILS=", _fails)
	quit(1 if _fails > 0 else 0)


func _check(cond: bool, label: String) -> void:
	if not cond:
		_fails += 1
		print("  FAIL: ", label)


func _load_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _run() -> void:
	print("== TunShiTianDi data self-check ==")
	var db = RomDatabaseScript.load_data()
	_check(db != null, "RomDatabase.Load() != null")
	if db == null:
		return

	var raw := _load_json(RomDatabaseScript.GAME_DATA_RESOURCE_PATH)
	print("sourceSha256 = ", db.data.source_sha256)
	print("counts: characters=", db.characters.size(),
		" items=", db.items.size(),
		" tactics=", db.tactics.size(),
		" dialogues=", db.dialogues.size(),
		" places=", db.places.size(),
		" glyphs=", db.glyphs.size())
	print("counts(extra): regions=", db.data.regions.size(),
		" regionRecords=", db.data.region_records.size(),
		" eventVariants=", db.data.event_variants.size(),
		" tilesets=", db.data.tilesets.size(),
		" warps=", db.data.warps.size(), " npcs=", db.data.npcs.size(),
		" battles=", db.data.battles.size(), " shops=", db.data.shops.size(),
		" treasures=", db.data.treasures.size(),
		" extraTables=", db.data.extra_tables.size(), " names=", db.data.names.size())
	print("BattleTactics=", db.battle_tactics.size(),
		" TranslationSha256=", db.translation_sha256,
		" ReferenceFontResource=", db.reference_font_resource,
		" HasReferenceEndingTail=", db.has_reference_ending_tail)

	_check(db.data.source_sha256 == GAME_SHA, "sourceSha256 固定值")
	_check(db.data.regions.size() == 2048, "regions.size()==2048 (断言)")
	_check(db.data.schema_version == 1, "schemaVersion==1")
	_check(db.characters.size() == (raw.get("characters", []) as Array).size(), "characters 数与 JSON 一致")
	_check(db.dialogues.size() == (raw.get("dialogues", []) as Array).size(), "dialogues 数与 JSON 一致")
	_check(db.places.size() == (raw.get("places", []) as Array).size(), "places 数与 JSON 一致")
	# items = ROM items + 2 supply + OfficerLoot（ROM item ids < 0x100，无重复）
	var loot_count := 0
	for it in OfficerLootScript.items():
		if not _contains_array(raw.get("items", []), it.id):
			loot_count += 1
	_check(db.items.size() >= (raw.get("items", []) as Array).size() + 2, "items ≥ ROM+supply")

	# —— 翻译覆盖层 ——
	_check(db.translation_sha256 == REF_SHA, "TranslationSha256")
	_check(db.reference_font_resource == "Localization/reference_font", "ReferenceFontResource")
	_check(not db.is_reference_glyph(48) and not db.is_reference_glyph(57), "数字字形不归 reference 所有")
	_check(db.item(0x70) != null and db.item(0x70).name == "野营帐" and db.item(0x70).price == 500, "野营帐 0x70")
	_check(db.item(0x71) != null and db.item(0x71).name == "智复丹" and db.item(0x71).price == 1500, "智复丹 0x71")
	for id in range(0x35, 0x39):
		var pill = db.item(id)
		_check(pill.name == "会心丹" and pill.price == 1000 and pill.display_price == 1000, "会心丹 %02X 同价" % id)
	_check(SupplementalItemsScript.contains(0x70) and SupplementalItemsScript.contains(0x71)
			and not SupplementalItemsScript.contains(0x72), "SupplementalItems.Contains")
	_check(db.item(OfficerLootScript.BASE_ID + 0x08) != null
			and db.item(OfficerLootScript.BASE_ID + 0x08).name == "短剑", "掉落短剑 0x108 注入")

	# —— NostalgicOver 属性覆盖（赵云 0xD7 HasReference）——
	var zhaoyun = db.character(0xD7)
	_check(zhaoyun != null and zhaoyun.strength == 250 and zhaoyun.intelligence == 210
			and zhaoyun.agility == 204, "赵云共用武将表 (250/210/204)")
	var prof = NostalgicOfficerScript.get_entry(0xD7)
	_check(prof != null and prof.style_name == "子龙" and prof.enemy_level == 3, "档案 0xD7 子龙/敌将等级")
	# 同名武将会在不同剧情使用多个编号，逐条核对加载结果，防止旧 ROM 数值盖过新档案。
	for id in range(0x08, 0xD9):
		if id == 0xB3:  # 零陵路人
			continue
		var officer = db.character(id)
		var profile = NostalgicOfficerScript.get_entry(id)
		_check(officer.strength == profile.strength and officer.intelligence == profile.intelligence
				and officer.agility == profile.speed, "武将 0x%02X 属性和档案一致" % id)
		_check(officer.strength <= 255 and officer.intelligence <= 255 and officer.agility <= 255,
				"武将 0x%02X 的三项基础属性不超过 255" % id)
		_check(NostalgicOfficerScript.can_advise(officer) == (not profile.lessons().is_empty()),
				"武将 0x%02X 军师资格与学技表一致" % id)
	for id in [0xB5, 0xB6, 0xB7, 0xBC, 0xC0, 0xC4]:
		_check(db.character(id).strength == 255, "各阶段吕布 0x%02X 武力为 255" % id)
	for id in [0x55, 0x56]:
		var sun_ce = db.character(id)
		_check(sun_ce.strength == 240 and sun_ce.intelligence == 175 and sun_ce.agility == 195,
				"孙策 0x%02X 的三项基础属性" % id)
	_check(db.character(0x1A).intelligence == 245 and db.character(0x7B).agility == 205
			and db.character(0xCB).strength == 210, "贾诩智力、夏侯渊速度和丁奉武力")
	_check(NostalgicOfficerScript.get_entry(0x08) != null and NostalgicOfficerScript.get_entry(0x08).lessons().is_empty(),
			"周超 learnset0=空")
	_check(NostalgicOfficerScript.get_entry(0x17).lessons() == NostalgicOfficerScript.get_entry(0xA8).lessons(),
			"李儒(int 200) 智力档回退 = 刘备(195≤int<205) 教练模板")
	_check(NostalgicOfficerScript.get_entry(-1) == null and NostalgicOfficerScript.get_entry(256) == null, "Get 越界返回 null")
	_check(EncounterRules.TROOP_COUNTS[1] == [100, 100, 120, 140]
			and EncounterRules.TROOP_COUNTS[8] == [1500, 1650, 1800, 1900], "一代野兵首尾两章兵力")

	# —— Sanguowai 计策表 ——
	var spell_rows := SanguowaiTacticsScript.rows()
	_check(spell_rows.size() == 55 and spell_rows[0x2C] == null and db.tactics.size() == 53
			and db.tactic(0x6C) == null and spell_rows[0x2E] == db.tactic(0x6E), "心乱计空位保留，后续计策编号不变")
	for group in SanguowaiTacticsScript.schools() + SanguowaiTacticsScript.enemy_profiles():
		_check(not group.has(0x2C), "计策模板无已移除的编号")
	for id in range(0x08, 0xD9):
		_check(not SanguowaiTacticsScript.lessons(id).has(0x2C)
				and not SanguowaiTacticsScript.player_tactics(id, 99, true).has(0x6C)
				and not SanguowaiTacticsScript.enemy_tactics(id, 99).has(0x6C), "双方不再习得心乱计 %02X" % id)
	var guard = db.tactic(SanguowaiTacticsScript.GUARD)
	var boost = db.tactic(SanguowaiTacticsScript.DOUBLE_STRIKE)
	_check(guard.name == "击柔计" and guard.sp_cost == 5 and guard.cursor_attribute == 0
			and boost.name == "倍击计" and boost.sp_cost == 10 and boost.cursor_attribute == 1, "吞一计策名称、消耗与目标")
	_check(SanguowaiTacticsScript.learned_at(0x17, 17).has(guard)
			and not SanguowaiTacticsScript.player_tactics(0x17, 16).has(guard.id)
			and not SanguowaiTacticsScript.player_tactics(0x6C, 50).has(guard.id), "同一军师模板按各自智力区分199和200")
	_check(SanguowaiTacticsScript.learned_at(0x69, 18).has(boost)
			and not SanguowaiTacticsScript.player_tactics(0x69, 17).has(boost.id)
			and not SanguowaiTacticsScript.player_tactics(0xA8, 50).has(boost.id), "倍击计要求智力240且历练18")
	_check(SanguowaiTacticsScript.enemy_tactics(0x88, 18, 240).has(boost.id)
			and not SanguowaiTacticsScript.enemy_tactics(0x88, 18, 239).has(boost.id), "敌将倍击计智力门槛")
	_check(db.tactic(0x55) != null and db.tactic(0x55).category == 4, "tactics 已由 Sanguowai 重建(散开阵 0x55 cat4)")
	var expect_battle := 0
	for row in SanguowaiTacticsScript.rows():
		if row != null and row.category != 4:
			expect_battle += 1
	_check(db.battle_tactics.size() == expect_battle, "BattleTactics 过滤 cat4")
	var tiers := SanguowaiTacticsScript.player_tactics(0xD5, 40)
	print("PlayerTactics(0xD5,40) = ", tiers)
	_check(not tiers.is_empty(), "PlayerTactics 非空")
	_check_support_tactics()
	_check(SanguowaiTacticsScript.enemy_strategy_points(-1, 5) == 0, "EnemyStrategyPoints 越界=0")
	_check(SanguowaiTacticsScript.enemy_strategy_points(0xD8, 1) == 0, "未解锁阵型的低智敌将没有计策点")
	_check(SanguowaiTacticsScript.knows_formation(0xD5, 1, 0) == true, "KnowsFormation(Scatter)=true")
	_check(SanguowaiTacticsScript.knows_formation(0xD5, 1, 9) == false, "KnowsFormation(Bagua,lv1)=false")
	var chixin = SanguowaiTacticsScript.rows()[0x10]
	_check(SanguowaiTacticsScript.healing(chixin, 100, 100) == 66, "Healing Q8 floor(170*100/256)=66")
	_check(SanguowaiTacticsScript.trap_damage(100, false) == 30, "陷井扣当前兵力三成")

	# —— OfficerLoot 纯逻辑 ——
	_check(OfficerLootScript.native_id(0x54) == 0x31 and OfficerLootScript.native_id(0x5D) == 0x70
			and OfficerLootScript.native_id(0x5E) == 0x2B and OfficerLootScript.native_id(0x62) == 0x30
			and OfficerLootScript.native_id(0x08) == 0x108, "NativeId 映射")
	_check(OfficerLootScript.roll(0x0C, 0, 0) == 0x108, "Roll(张角 pick0)=短剑 0x108")
	_check(OfficerLootScript.roll(-1, 0, 0) == 0 and OfficerLootScript.roll(0, 32, 0) == 0
			and OfficerLootScript.roll(0, 0, 64) == 0, "Roll 边界=0")
	_check(OfficerLootScript.damage_coefficient(100) == 435, "DamageCoefficient(100)=435")
	_check(OfficerLootScript.equipment_group(OfficerLootScript.BASE_ID + 0x08) == 0, "短剑 EquipmentGroup=0")
	_check(OfficerLootScript.equipment_group(OfficerLootScript.SILVER_STONE) == -1, "银仙石 EquipmentGroup=-1")
	_check(OfficerLootScript.inventory_id(0x152) == 0x152 and OfficerLootScript.inventory_id(0xF4) == 0x74,
			"InventoryId")

	# —— ChestMapRules ——
	_check(ChestMapRulesScript.supports_source(GAME_SHA) == true, "SupportsSource(game)")
	_check(ChestMapRulesScript.supports_source("deadbeef") == false, "SupportsSource(bogus)")
	_check(ChestMapRulesScript.flag_key(0, 0) == ((0x6600 + 0) << 8) | 0x80, "FlagKey(0,0)")
	_check(ChestMapRulesScript.flag_key(128, 0) == -1 and ChestMapRulesScript.hidden_flag_key(64) == -1,
			"FlagKey/HiddenFlagKey 越界=-1")
	var chest_data = ChestMapRulesScript.data()
	_check(chest_data != null and chest_data.places.size() == 128, "chest places=128")
	var slot0 = chest_data.places[0].slots[0]
	_check(ChestMapRulesScript.resolve_block(1, 0, slot0.x, slot0.y, 0x80) == 2
			and ChestMapRulesScript.resolve_block(1, 0, slot0.x, slot0.y, 0) == 1
			and ChestMapRulesScript.resolve_block(9, 0, slot0.x, slot0.y, 0xFF) == 9,
			"ResolveBlock 开/关/非宝箱")
	var raw_chest := _load_json(ChestMapRulesScript.CHEST_MAP_RESOURCE_PATH)
	var cur0: Dictionary = (raw_chest.get("currencies", []) as Array)[0]
	var got = ChestMapRulesScript.try_currency_award(int(cur0.get("code", 0)), 77)
	_check(got[0] == true and got[1] == int(cur0.get("baseAmount", 0)) + (77 & int(cur0.get("randomMask", 0)))
			and got[2] == bool(cur0.get("isFood", false)), "TryCurrencyAward(code0,77) 与 JSON 重算一致")
	_check(ChestMapRulesScript.classify_payload(0) == ChestMapRulesScript.SearchPayloadKind.EMPTY
			and ChestMapRulesScript.classify_payload(5) == ChestMapRulesScript.SearchPayloadKind.CURRENCY
			and ChestMapRulesScript.classify_payload(13) == ChestMapRulesScript.SearchPayloadKind.UNSUPPORTED,
			"ClassifyPayload 0/5/0x0D")
	_check(ChestMapRulesScript.can_discard_for_pending_award(0x28) == true
			and ChestMapRulesScript.can_discard_for_pending_award(0x27) == false
			and ChestMapRulesScript.can_discard_for_pending_award(OfficerLootScript.SILVER_STONE) == true,
			"CanDiscardForPendingAward")

	# —— 地图查询（$D83E）独立推导 ——
	var samples := [[0, 0], [16, 16], [17, 33], [255, 255], [128, 600], [511, 1023]]
	for category in range(3):
		for pt in samples:
			var gx: int = pt[0]
			var gy: int = pt[1]
			var expected: int = _authored_block(db, gx, gy, category)
			var got_block: int = db.block_at(gx, gy, category)
			_check(got_block == expected, "BlockAt(%d,%d,cat%d)=%d 与独立推导一致" % [gx, gy, category, got_block])
			_check(db.behavior_at(gx, gy, category)
					== db.data.tilesets[_tileset_for_category(category)].behaviors[got_block],
					"BehaviorAt(%d,%d,cat%d) 自洽" % [gx, gy, category])
	print("map sample: BlockAt(255,255,c0..2)=", db.block_at(255, 255, 0), "/",
		db.block_at(255, 255, 1), "/", db.block_at(255, 255, 2),
		"  BehaviorAt=", db.behavior_at(255, 255, 0), "/",
		db.behavior_at(255, 255, 1), "/", db.behavior_at(255, 255, 2))
	_check(db.block_at(-1, 0, 0) == 0 and db.block_at(512, 0, 0) == 0
			and db.block_at(0, 1024, 0) == 0 and db.block_at(0, -1, 0) == 0, "BlockAt 越界=0")
	_check(db.rom_block_at(-1, 0, 0) == 0, "RomBlockAt 越界=0")
	_check(db.behavior_at(-1, 0, 0) == 0x15 and db.behavior_at(512, 0, 2) == 0x15, "BehaviorAt 越界=0x15")

	var cases := [
		["「甲」", "甲"], ["說「甲」好", "說「甲」好"], ["「甲", "甲"], ["甲」", "甲"],
		["前言\n「行一」\n之後", "前言\n行一\n之後"], ["「甲」　", "甲　"],
		["「甲」 \n", "甲 \n"], ["", ""], ["「」", ""], ["「甲\n乙」", "甲\n乙"],
	]
	for c in cases:
		_check(RomDatabaseScript._strip_dialogue_marks(c[0]) == c[1], "StripDialogueMarks " + JSON.stringify(c[0]))

	# —— 覆盖层查询接口 ——
	_check(db.reference_menu_header(0) == [250, 3, 8], "ReferenceMenuHeader(0)==[250,3,8]")
	_check(db.ui("talk", "?") == "对话", "Ui(talk)")
	var ref := _load_json(RomDatabaseScript.REFERENCE_TRANSLATION_RESOURCE_PATH)
	var wl := [0x02, 0x1C, 0x21, 0x24, 0x25, 0x29, 0x2A]
	var wl_hit := false
	for menu in (ref.get("menus", []) as Array):
		var mid := int(menu.get("id", -1))
		var hdr: Variant = menu.get("header")
		if wl.has(mid) and bool(menu.get("valid", false)) and menu.get("text") != null \
				and hdr is Array and (hdr as Array).size() == 3:
			wl_hit = true
			_check(db.reference_menu(mid) != null, "ReferenceMenu(%d)" % mid)
	_check(wl_hit, "白名单菜单至少一条")
	_check(db.reference_menu(0) == null, "id0 不在白名单 → 不注册")
	var dialog0 = db.dialogue(0)
	_check(db.get_reference_dialogue_raw(0) != null, "ReferenceDialogueRaw(0)")
	if dialog0 != null:
		var layout = db.reference_field_layout(0, dialog0.text)
		_check(layout != null, "ReferenceFieldLayout(0) 非空")
		if layout != null:
			var form_feeds := 0
			for i in range(dialog0.text.length()):
				if dialog0.text.unicode_at(i) == 12:
					form_feeds += 1
			_check(layout.continue_pages.size() == form_feeds, "ContinuePages 数 == \\f 数")
			print("layout(0): text=", JSON.stringify(layout.text), " pages=", layout.continue_pages)
	_check(db.glyph(20013) != null, "Glyph(20013=中)")
	_check(db.is_reference_glyph(24320), "IsReferenceGlyph(24320 人)")
	var ref_glyphs_arr: Array = ref.get("glyphs", [])
	if not ref_glyphs_arr.is_empty():
		var g0: Dictionary = ref_glyphs_arr[0]
		_check(db.reference_character(int(g0.get("romCode", -1))) == int(g0.get("unicode", 0)),
				"ReferenceCharacter(romCode0)")
	_check(db.reference_character(1000000) == 65295, "ReferenceCharacter 默认 '？'=65295")
	_check(db.try_glyph(20013)[0] == true and db.try_glyph(-5)[0] == false, "TryGlyph")
	_check(db.name_table_value((ref.get("nameTable", []) as Array)[0].get("id", -1)) != null, "NameTableValue")
	# 无条件覆盖，但不适合做非空断言样本）。
	var applied_name: String = ""
	for row in (ref.get("characters", []) as Array):
		var rname := String(row.get("name", ""))
		if bool(row.get("valid", false)) and not rname.is_empty() \
				and db.character(int(row.get("id", -1))) != null:
			applied_name = rname
			_check(db.character(int(row.get("id", -1))).name == applied_name,
					"角色 %d 名已覆盖为 %s" % [int(row.get("id", -1)), applied_name])
			break
	_check(not applied_name.is_empty(), "至少一条翻译名生效")
	_check(db.has_reference_ending_tail == _ending_tail_expected(ref), "HasReferenceEndingTail 与 JSON 一致")

	print("== data self-check done ==")


func _check_support_tactics() -> void:
	for field in [false, true]:
		var before := SanguowaiTacticsScript.player_tactics(0xD5, 18, field)
		var after := SanguowaiTacticsScript.player_tactics(0xD5, 19, field)
		_check(before.has(0x69) and not before.has(0x6A) and not after.has(0x69)
				and after.count(0x6A) == 1 and before.find(0x69) == after.find(0x6A),
				"诸葛亮 19 级伪退原位替换嘲骂，行军=%s" % field)
		for level in [14, 15, 25, 26, 28, 29, 38, 39, 99]:
			var tactics := SanguowaiTacticsScript.player_tactics(0xD5, level, field)
			for lesson in [[0x16, 15], [0x17, 26], [0x67, 29], [0x66, 39]]:
				_check(tactics.count(lesson[0]) == int(level >= lesson[1]),
						"诸葛亮 %d 级独立习得控制计 %02X，行军=%s" % [level, lesson[0], field])
	var guan_suo := SanguowaiTacticsScript.player_tactics(0xA2, 99)
	var guan_yu := SanguowaiTacticsScript.player_tactics(0xA9, 99)
	_check(guan_suo.has(0x16) and not guan_suo.has(0x67), "关索满级保留疑心计")
	_check(guan_yu.has(0x67) and guan_yu.has(0x16) and guan_yu.has(0x17)
			and not guan_yu.has(0x66), "关羽满级保留疑心、缚杀、离间，不会叛离")
	for stats in [[38, 225], [39, 224], [39, 225]]:
		var enemy := SanguowaiTacticsScript.enemy_tactics(0x88, stats[0], stats[1], 100)
		var knows_defection: bool = stats[0] >= 39 and stats[1] >= 225
		_check(enemy.count(0x17) == 1 and enemy.has(0x66) == knows_defection,
				"敌将保留离间，等级与智力达标后另学叛离 %s" % [stats])


func _contains_array(items: Array, id: int) -> bool:
	for it in items:
		if int((it as Dictionary).get("id", -1)) == id:
			return true
	return false


func _tileset_for_category(category: int) -> int:
	return 0 if category == 0 else (1 if category < 4 else 2)


func _authored_block(db, global_x: int, global_y: int, category: int) -> int:
	var region = db.data.regions[(global_y >> 4) * 32 + (global_x >> 4)]
	var record = db.data.region_records[region.record]
	var local_x := global_x & 15
	var local_y := global_y & 15
	var tile: int = record.tiles[(local_y >> 1) * 8 + (local_x >> 1)]
	return db.data.tilesets[_tileset_for_category(category)].metatiles[tile * 4 + (local_y & 1) * 2 + (local_x & 1)]


func _ending_tail_expected(ref: Dictionary) -> bool:
	for row in (ref.get("dialogues", []) as Array):
		if not bool(row.get("valid", false)) or not bool(row.get("logicIdExists", false)):
			continue
		if int(row.get("id", -1)) != 0x2F6:
			continue
		for cb in (row.get("referenceCallbacks", []) as Array):
			if int((cb as Dictionary).get("kind", 0)) == 0xF9 \
					and int((cb as Dictionary).get("address", 0)) == 0xB469:
				return true
	return false
