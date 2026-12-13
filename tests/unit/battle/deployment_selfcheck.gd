extends SceneTree

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const Types := preload("res://game/battle/battle_types.gd")
const ENG := preload("res://game/battle/battle_engine.gd")


static func _fighter(id: int, soldiers: int):
	var u = Types.BattleUnit.new()
	u.id = id
	u.name = "Ally"
	u.strength = 255
	u.intelligence = 7
	u.agility = 255
	u.soldiers = soldiers
	u.max_soldiers = 10000
	u.weapon_index = 0
	return u


static func _enemy(lethal: bool):
	var u = Types.BattleUnit.new()
	u.id = 8
	u.name = "Enemy"
	u.strength = 255 if lethal else 1
	u.intelligence = 1
	u.agility = 255 if lethal else 0
	u.soldiers = 10000
	u.max_soldiers = 10000
	u.weapon_index = 40 if lethal else 0
	u.attack = 255 if lethal else 0
	return u


static func run(database) -> Dictionary:
	var notes: Array = []
	var detail: Array = []
	var diffs: int = 0
	if database == null:
		notes.append("Strategist lifecycle database checks skipped")
		return {"notes": notes, "diffs": 0, "detail": detail}
	var ordinary: Array = []
	for i in range(5):
		ordinary.append(_fighter(0xA8 + i, 1 if i == 0 else 1000))
	var external = ENG.new(ordinary, [_enemy(false)], 71)
	external.database = database
	external.allied_strategist_id = 0xD5
	external.allied_sp = 3
	external.allied_tactic_ids = [11]
	external.queue_command(0, Types.BattleCommand.tactic(11, 0))
	for i in range(1, 5):
		external.queue_command(i, Types.BattleCommand.defend())
	var external_turn = external.advance_round()
	var healed: bool = false
	for ev in external_turn.events:
		if ev.side == 0 and ev.data_id == 11 and ev.amount < 0:
			healed = true
	diffs += _check(healed and external.has_living_allied_strategist and not external.allied_strategist_lost
			and external.allied_sp_spent == database.tactic(11).sp_cost,
			"Five ordinary officers lost the off-field strategist's shared tactic.", detail)

	var before_round_caster = _fighter(0xA8, 500)
	var already_dead = _fighter(0xD5, 0)
	var before_round = ENG.new([before_round_caster, already_dead], [_enemy(false)], 71)
	before_round.database = database
	before_round.allied_strategist_id = 0xD5
	before_round.allied_sp = 9
	before_round.allied_tactic_ids = [11]
	before_round.queue_command(0, Types.BattleCommand.tactic(11, 0))
	var denied = before_round.advance_round()
	for ev in denied.events:
		diffs += _check(ev.side != 0 or ev.kind != Types.BattleActionKind.TACTIC or ev.failed,
				"A strategist already dead before command selection supplied a queued tactic.", detail)
	diffs += _check(before_round.allied_strategist_lost and before_round.allied_sp == 0
			and before_round.allied_sp_spent == 0,
			"Pre-round strategist death did not clear available TP without charging it.", detail)

	# 同回合复活不恢复任命；新回合菜单无战法且不再扣费。
	var casualty = null
	var seed: int = 1
	while seed <= 64 and casualty == null:
		var fighter = _fighter(0xA8, 9000)
		fighter.agility = 0
		var strategist = _fighter(0xD5, 1)
		strategist.agility = 0
		var candidate = ENG.new([fighter, strategist], [_enemy(true)], seed)
		candidate.database = database
		candidate.allied_strategist_id = 0xD5
		candidate.allied_sp = 9
		candidate.allied_tactic_ids = [11]
		candidate.queue_command(0, Types.BattleCommand.tactic(11, 0))
		candidate.queue_command(1, Types.BattleCommand.defend())
		var result = candidate.advance_round()
		seed += 1
		if not candidate.allied_strategist_lost:
			continue
		var queued_heal: bool = false
		for ev in result.events:
			if ev.side == 0 and ev.data_id == 11 and not ev.failed and ev.amount < 0:
				queued_heal = true
		diffs += _check(queued_heal,
				"Previously selected tactic was incorrectly erased by an earlier strategist casualty.", detail)
		casualty = candidate
	diffs += _check(casualty != null,
			"Deterministic enemy fixtures never killed the deployed strategist.", detail)
	if casualty == null:
		return {"notes": notes, "diffs": diffs, "detail": detail}
	diffs += _check(casualty.allied_sp == 0 and casualty.allied_sp_spent == database.tactic(11).sp_cost
			and casualty.available_tactic_ids(0, 0).size() == 0,
			"Dead strategist retained shared tactics/TP or counted lost TP as paid cost.", detail)
	# After observing the actual lethal attack, isolate the next-round
	# revival boundary from an unrelated second lethal enemy hit.
	casualty.enemies[0].strength = 1
	casualty.enemies[0].attack = 0
	casualty.enemies[0].weapon_index = 0
	casualty.enemies[0].agility = 0
	casualty.allies[0].inventory.append(0x30)
	casualty.queue_command(0, Types.BattleCommand.item(0x30, 1))
	casualty.advance_round()
	diffs += _check(casualty.allies[1].soldiers > 0 and casualty.allied_strategist_lost
			and not casualty.has_living_allied_strategist
			and casualty.available_tactic_ids(0, 0).size() == 0
			and casualty.allied_sp_spent == database.tactic(11).sp_cost,
			"Revival automatically restored the deceased strategist's appointment.", detail)
	casualty.queue_command(0, Types.BattleCommand.tactic(11, 0))
	casualty.queue_command(1, Types.BattleCommand.defend())
	var stale = casualty.advance_round()
	for ev in stale.events:
		diffs += _check(ev.side != 0 or ev.kind != Types.BattleActionKind.TACTIC or ev.failed,
				"A new-round tactic retained the deceased strategist's old six-slot cache.", detail)
	diffs += _check(casualty.allied_sp_spent == database.tactic(11).sp_cost,
			"A forbidden new-round tactic charged extra TP.", detail)

	diffs += _check_death_and_revival_same_round(database, detail)

	# 之后补兵不得复活旧任命。
	var payer = _fighter(0xA8, 1)
	var adviser = _fighter(0xD5, 1000)
	var paid = ENG.new([payer, adviser], [_enemy(false)], 71)
	paid.database = database
	paid.allied_strategist_id = 0xD5
	paid.allied_sp = 9
	paid.allied_tactic_ids = [11]
	paid.queue_command(0, Types.BattleCommand.tactic(11, 0))
	paid.queue_command(1, Types.BattleCommand.defend())
	paid.advance_round()
	diffs += _check(paid.allied_sp_spent == database.tactic(11).sp_cost
			and paid.allied_sp == 9 - database.tactic(11).sp_cost,
			"Actual allied tactic charge was not recorded separately.", detail)
	adviser.soldiers = 0
	diffs += _check(paid.allied_strategist_lost and paid.allied_sp == 0
			and paid.allied_sp_spent == database.tactic(11).sp_cost,
			"Strategist death converted the remaining TP into extra spent TP.", detail)
	adviser.soldiers = 400
	diffs += _check(paid.allied_strategist_lost and paid.available_tactic_ids(0, 0).size() == 0,
			"A later healed soldier count restored an old strategist appointment.", detail)

	notes.append("Off-field strategist with five ordinary fighters passed")
	notes.append("In-round strategist death retains previously queued tactics and charges actual fees")
	notes.append("Same-round revival does not restore appointment; new-round menu has no tactics")
	notes.append("Resurrection keeps strategist removed; paid TP is preserved")
	return {"notes": notes, "diffs": diffs, "detail": detail}


static func _check_death_and_revival_same_round(database, detail: Array) -> int:
	var observed: bool = false
	var diffs: int = 0
	var seed: int = 1
	while seed <= 128 and not observed:
		var caster = _fighter(0xA8, 9000)
		caster.agility = 0
		var reviver = _fighter(0xA9, 9000)
		reviver.agility = 100
		reviver.inventory.append(0x30)
		var strategist = _fighter(0xD5, 1)
		strategist.agility = 0
		var battle = ENG.new([caster, reviver, strategist], [_enemy(true)], seed)
		battle.database = database
		battle.allied_strategist_id = 0xD5
		battle.allied_sp = 9
		battle.allied_tactic_ids = [11]
		battle.queue_command(0, Types.BattleCommand.tactic(11, 0))
		battle.queue_command(1, Types.BattleCommand.item(0x30, 2))
		battle.queue_command(2, Types.BattleCommand.defend())
		var result = battle.advance_round()
		seed += 1
		# ——观察条件是"军师阵亡 且 同回合已被复活（兵数>0）"。
		if not battle.allied_strategist_lost or strategist.soldiers <= 0:
			continue
		var revived_at: int = -1
		var cast_at: int = -1
		for i in range(result.events.size()):
			var ev = result.events[i]
			if ev.side == 0 and ev.kind == Types.BattleActionKind.ITEM and ev.data_id == 0x30:
				revived_at = i
			if ev.side == 0 and ev.kind == Types.BattleActionKind.TACTIC and ev.data_id == 11 and not ev.failed:
				cast_at = i
		diffs += _check(revived_at >= 0 and cast_at > revived_at,
				"Same-round revival fixture failed the original queue order.", detail)
		diffs += _check(not battle.has_living_allied_strategist and battle.allied_sp == 0
				and battle.allied_sp_spent == database.tactic(11).sp_cost
				and battle.available_tactic_ids(0, 0).size() == 0,
				"Same-round revival restored C0 or erased a previously selected tactic fee.", detail)
		observed = true
	diffs += _check(observed,
			"Same-round strategist death/revival was not observed in deterministic combat fixtures.", detail)
	return diffs


static func _check(condition: bool, message: String, detail: Array) -> int:
	if condition:
		return 0
	detail.append(message)
	return 1


func _initialize() -> void:
	var db = RomDatabaseScript.load_data()
	var report = run(db)
	for n in report["notes"]:
		print("  ok  " + String(n))
	for d in report["detail"]:
		printerr("DIFF " + String(d))
	var diffs: int = int(report["diffs"])
	print("TD deployment selfcheck: %d diffs" % diffs)
	if diffs == 0:
		print("SMOKE TD-DEP OK")
	quit(0)
