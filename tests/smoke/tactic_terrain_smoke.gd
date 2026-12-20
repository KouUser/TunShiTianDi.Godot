extends SceneTree

const Terrain = BattleBackdrop.BackdropTerrain
var db
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func cast(id: int, terrain: int, near_wood: bool, water := false, fixed := true) -> int:
	var caster = BattleLoadout.from_character(db, 0xD5, 44)
	var target = BattleLoadout.from_character(db, 0xAA, 1, true, 44)
	target.soldiers = 30000
	target.max_soldiers = 30000
	var engine := BattleEngine.new([caster], [target], 1)
	engine.database = db
	engine.battle_terrain = terrain
	engine.is_fixed_battle = fixed
	engine.wood_nearby = near_wood
	engine.water_nearby = water
	engine.allied_sp = 100
	engine.allied_strategist_id = caster.id
	engine.allied_tactic_ids = SanguowaiTactics.player_tactics(caster.id, db.tactic(id).learned_at_levels[0])
	var turn := BattleEngine.Turn.new()
	turn.command = BattleTypes.BattleCommand.tactic(id, 0)
	engine.use_tactic(BattleTypes.BattleRoundResult.new(), turn)
	check(target.suspicion_turns == 0, "unexpected suspicion")
	if engine.allied_sp == 100:
		return -1
	check(engine.allied_sp == 100 - db.tactic(id).sp_cost, "SP")
	return 30000 - target.soldiers

func check_level_growth() -> void:
	# 敌我使用相同的武将和属性，验证所有等级的双方计伤一致。
	var caster = BattleLoadout.from_character(db, 0xD5, 99)
	var mirror = BattleLoadout.from_character(db, 0xD5, 99)
	var engine := BattleEngine.new([caster], [mirror])
	# 目标兵力 13500 时最高加成 100%。以固定样例验证首级、逐级取整、封顶及低阶计策。
	caster.max_soldiers = 13500
	mirror.max_soldiers = 13500
	var samples := [1000, 1143, 1286, 1429, 1571, 1714, 1857, 2000]
	for id in range(1, 11) + range(0x4B, 0x50):
		var tactic = db.tactic(id)
		for level in range(1, 100):
			caster.level = level
			mirror.level = level
			var expected := 1000
			if id in [4, 5, 9, 10, 0x4D, 0x4E, 0x4F]:
				expected = samples[clampi(level - 30, 0, 7)]
			check(engine.adjusted_tactic_damage(tactic, caster, mirror, 1, 1000) == expected,
				"%s 等级 %d" % [tactic.name, level])
			check(engine.adjusted_tactic_damage(tactic, mirror, caster, 0, 1000) == expected,
				"敌方%s 等级 %d" % [tactic.name, level])
	check(engine.adjusted_tactic_damage(db.tactic(10), caster, caster, 0, 1000) == 2000,
		"我方水计被策返时只结算一次成长")
	check(engine.adjusted_tactic_damage(db.tactic(10), mirror, mirror, 1, 1000) == 2000,
		"敌方水计被策返时只结算一次成长")
	check(engine.adjusted_tactic_damage(db.tactic(SanguowaiTactics.TRAP), caster, mirror, 1, 9000) == 9000,
		"陷井计不随等级增加伤害")
	mirror.max_soldiers = 4000
	engine.battle_terrain = Terrain.FOREST
	caster.accessory = OfficerLoot.TAIPING_ART
	mirror.accessory = OfficerLoot.JADE_GUI
	check(engine.adjusted_tactic_damage(db.tactic(5), caster, mirror, 1, 1000) == 1229,
		"小规模目标只结算地形和饰品")

func _initialize():
	db = RomDatabase.load_data()
	check_level_growth()
	for id in [1, 2, 3, 4, 5, 0x4B, 0x4C, 0x4D, 0x4E, 0x4F]:
		var base := cast(id, Terrain.PLAINS, true)
		var forest := cast(id, Terrain.FOREST, true)
		var city := cast(id, Terrain.CITY, true)
		var bonus := roundi(base * 1.3)
		print(db.tactic(id).name, " plain=", base, " forest=", forest, " city=", city)
		check(base > 0, "miss")
		check(forest == (bonus if id <= 5 else base), "forest")
		check(city == base, "city")
		check(cast(id, Terrain.FORTIFIED_CAMP, true) == base, "camp")
		check(cast(id, Terrain.CITY, true, false, false) == base, "non-siege")
		if id <= 5:
			check(cast(id, Terrain.FOREST, true, true) == -1, "water blocks fire")
		else:
			check(cast(id, Terrain.CITY, false) == (base if id >= 0x4D else -1), "siege permission")
			check(cast(id, Terrain.PLAINS, false) == -1, "open field")
	var a = BattleLoadout.from_character(db, 0xD5, 44)
	var b = BattleLoadout.from_character(db, 0xAA, 1, true, 44)
	var engine := BattleEngine.new([a], [b])
	a.max_soldiers = 4000
	engine.is_fixed_battle = true
	engine.battle_terrain = Terrain.CITY
	check(engine.adjusted_tactic_damage(db.tactic(0x4F), b, a, 0, 1000) == 1000, "defender")
	engine.battle_terrain = Terrain.FOREST
	check(engine.adjusted_tactic_damage(db.tactic(5), b, a, 0, 1000) == 1300, "enemy fire")
	b.accessory = OfficerLoot.TAIPING_ART
	a.accessory = OfficerLoot.JADE_GUI
	check(engine.adjusted_tactic_damage(db.tactic(5), b, a, 0, 1000) == 1229, "accessories")
	print("FAILS=", failures)
	quit(failures)
