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
	var target = BattleLoadout.from_character(db, 0xAA, 44)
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

func _initialize():
	db = RomDatabase.load_data()
	for id in [1, 2, 3, 4, 5, 0x4B, 0x4C, 0x4D, 0x4E, 0x4F]:
		var base := cast(id, Terrain.PLAINS, true)
		var forest := cast(id, Terrain.FOREST, true)
		var city := cast(id, Terrain.CITY, true)
		var bonus := roundi(base * 1.3)
		print(db.tactic(id).name, " plain=", base, " forest=", forest, " city=", city)
		check(base > 0, "miss")
		check(forest == (bonus if id <= 5 else base), "forest")
		check(city == (bonus if id >= 0x4D else base), "city")
		check(cast(id, Terrain.FORTIFIED_CAMP, true) == base, "camp")
		check(cast(id, Terrain.CITY, true, false, false) == base, "non-siege")
		if id <= 5:
			check(cast(id, Terrain.FOREST, true, true) == -1, "water blocks fire")
		else:
			check(cast(id, Terrain.CITY, false) == (bonus if id >= 0x4D else -1), "siege permission")
			check(cast(id, Terrain.PLAINS, false) == -1, "open field")
	var a = BattleLoadout.from_character(db, 0xD5, 44)
	var b = BattleLoadout.from_character(db, 0xAA, 44)
	var engine := BattleEngine.new([a], [b])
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
