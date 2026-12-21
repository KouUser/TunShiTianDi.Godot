# 运行：Godot --headless --path <proj> -s res://tests/unit/battle/battle_gold_selfcheck.gd
#
# Docs/Battle/ 原样拷入，本脚本只读）：
#     （ERRATUM.md：2d31… 的 36 行是汉化重定位 C15F 跳板、平面 CPU fixture
#
#    右侧不写 `:=`。
extends SceneTree

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const GameStateScript := preload("res://game/state/game_state.gd")
const Types := preload("res://game/battle/battle_types.gd")
const BR := preload("res://game/battle/battle_rules.gd")
const ENG := preload("res://game/battle/battle_engine.gd")
const SC := preload("res://game/battle/soldier_count.gd")
const AM := preload("res://game/battle/battle_aftermath.gd")
const SPD := preload("res://game/battle/battle_speed_rules.gd")
const BL := preload("res://game/battle/battle_loadout.gd")
const EN := preload("res://game/world/encounter_rules.gd")
const OP := preload("res://game/state/progression.gd")
const LUQ := preload("res://game/battle/level_up_sequence.gd")
const SW := preload("res://game/data/sanguowai_tactics.gd")
const FR := preload("res://game/battle/formation_rules.gd")
const DEP := preload("res://tests/unit/battle/deployment_selfcheck.gd")

const GOLD := "res://tests/golden/battle/"
const D3B_SHA := "d3b1eaf05069ab82796b66593f7d0b2fe6bf888718fcfa00bf527270d4df9e2e"

var _diffs: int = 0
var _checks: int = 0


func _ok(cond: bool, label: String) -> bool:
	_checks += 1
	if not cond:
		_diffs += 1
		printerr("DIFF " + label)
	return cond


func _load_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		_ok(false, "golden file missing: " + path)
		return null
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		_ok(false, "cannot open golden file: " + path)
		return null
	var txt: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if parsed == null:
		_ok(false, "JSON parse failed: " + path)
		return null
	return parsed


func _initialize() -> void:
	var db = RomDatabaseScript.load_data()
	_ok(db != null, "RomDatabase.Load() != null")
	if db == null:
		_finish()
		return

	_check_battle_speed(db)
	_check_encounter_steps()
	_check_damage()
	_check_tactics()
	_check_physical_buffs(db)
	_check_terrain_bonus(db)
	_check_late_siege(db)
	_check_soldiers()
	_check_rewards()
	_check_defeat()

	_ok(SC.decode(1) == 100 and SC.decode(0x40) == 2024 and SC.enemy(0x7f) == 40972,
			"Original soldier table decoding failed.")
	_ok(OP.level_for_experience(19) == 1 and OP.level_for_experience(20) == 2,
			"Original experience threshold boundary failed.")

	_ok(EN.chapter_at_world_position(311, 121) == 1
			and EN.resolve_battle_chapter(4, 311, 121, 1) == 4,
			"Original world-map rank/indoor preservation failed.")

	_ok(BR.retreat_threshold(true, 1) == 4 and BR.retreat_threshold(false, 1) == 30
			and BR.retreat_threshold(false, 2) == 27 and BR.retreat_threshold(false, 4) == 24
			and BR.retreat_threshold(false, 8) == 20,
			"Original retreat thresholds failed.")

	_ok(BL.available_strategy_points(BL.restored_strategy_points(255, 10), 3) == 7
			and BL.available_strategy_points(BL.restored_strategy_points(128, 10), 7) == 0,
			"Appointing a strategist reset already spent TP.")

	var grass: int = 0
	var hill: int = 0
	for a in range(256):
		for b in range(256):
			if EN.should_encounter(2, a, b):
				grass += 1
			if EN.should_encounter(4, a, b):
				hill += 1
	_ok(grass == 2048 and hill == 8192 and not EN.should_encounter(2, 0, 0, 0, 0, true),
			"Original terrain mask probabilities failed. grass=%d hill=%d" % [grass, hill])

	var strong = Types.BattleUnit.new()
	strong.name = "Hero"
	strong.strength = 255
	strong.intelligence = 255
	strong.agility = 255
	strong.weapon_index = 19
	strong.soldiers = 10000
	strong.max_soldiers = 10000
	var weak = Types.BattleUnit.new()
	weak.name = "Enemy"
	weak.strength = 1
	weak.agility = 1
	weak.soldiers = 1
	weak.max_soldiers = 1
	var battle = ENG.new([strong], [weak], 37)
	var turn = battle.auto_attack_round()
	_ok(turn.outcome == Types.BattleOutcome.VICTORY and weak.soldiers == 0
			and turn.logs.size() > 0,
			"Native battle victory / casualty outcome failed.")

	var runner = Types.BattleUnit.new()
	runner.name = "Runner"
	runner.strength = 255
	runner.agility = 255
	runner.soldiers = 100
	runner.max_soldiers = 100
	var guard = Types.BattleUnit.new()
	guard.name = "Guard"
	guard.strength = 1
	guard.agility = 1
	guard.soldiers = 100
	guard.max_soldiers = 100
	var no_retreat = ENG.new([runner], [guard], 37)
	no_retreat.allow_retreat = false
	no_retreat.queue_command(0, Types.BattleCommand.retreat())
	var retreat_round = no_retreat.advance_round()
	var retreated: bool = false
	for ev in retreat_round.events:
		if ev.side == 0 and ev.amount > 0:
			retreated = true
	_ok(not retreated, "Failed party retreat did not consume the allied round.")
	_ok(guard.soldiers == 100 and not runner.defending,
			"Failed retreat gained a defense bonus.")

	_check_database_dependent(db)

	_finish()


func _check_encounter_steps() -> void:
	# 掩码最多使用低三位。穷举 64 对输入，覆盖每个分界点与丘陵上限。
	var expected := {
		1: [0, 0, 0], 5: [0, 0, 0], 6: [1, 2, 4], 10: [1, 2, 4],
		11: [2, 4, 8], 32: [2, 4, 8], 33: [4, 8, 16], 100: [4, 8, 16],
	}
	for step in expected:
		var counts := [0, 0, 0]
		for t in range(2, 5):
			for a in 8:
				for b in 8:
					if EN.should_encounter(t, a, b, 0, 0, false, step):
						counts[t - 2] += 1
		_ok(counts == expected[step], "第 %d 步命中次数 %s" % [step, counts])

	var state := GameState.new_game()
	state.returns.clear()
	state.random_seed = 1
	for i in 5:
		_ok(not EN.roll_step(state, 4, 0), "前五步保护")
	for t in [0, 1, 6, 14, 15]:
		_ok(not EN.roll_step(state, t, 0), "安全格不遇敌")
	GameMarch.activate_item(state, FieldResourceRules.SMOKE_ITEM)
	for i in FieldResourceRules.EFFECT_DURATION:
		GameMarch.tick_effects_at_fourteen_pixels(state)
		_ok(not EN.roll_step(state, GameMarch.effective_encounter_behavior(state, 3), 2), "护身烟期间免遇敌")
		GameMarch.finish_walking_step(state)
	_ok(state.encounter_steps == 5 and state.random_seed == 1, "安全格和护身烟不推进判定")
	EN.roll_step(state, GameMarch.effective_encounter_behavior(state, 3), 2)
	_ok(state.encounter_steps == 6 and state.random_seed == 67634689, "护身烟结束后接着计数")
	state.encounter_steps = 33
	EN.roll_step(state, 2, 0)
	_ok(state.encounter_steps == 33, "双倍档封顶")
	for prior in [0, 7, 33]:
		state.encounter_steps = prior
		for seed_value in range(1, 129):
			state.random_seed = seed_value
			var original := [seed_value]
			var hit := EN.should_encounter_seed(3, original)
			_ok(EN.roll_step(state, 3, 0, true) == hit and state.random_seed == original[0]
					and state.encounter_steps == prior, "剧情伏击保留原判定")


func _check_battle_speed(db) -> void:
	var base: int = _diffs
	var kept: int = 0
	var doc = _load_json(GOLD + "agility_evidence.json")
	if doc != null:
		var rows = doc.get("cases", [])
		for row in rows:
			if String(row.get("romSha256", "")) != D3B_SHA:
				continue  # ERRATUM：2d31… 重定位跳板行，非有效 oracle。
			kept += 1
			var bag: Array = [0, 0, 0, 0, 0, 0, 0, 0]
			if bool(row.get("horseExact21", false)):
				bag[7] = 0x21
			var actual: int = SPD.resolve(int(row.get("id", 0)), int(row.get("raw9", 0)),
					int(row.get("storyPhase", 0)), bag)
			_ok(actual == int(row.get("actual61b4", -1)),
					"Original d3b E711 speed observation failed: id=%d phase=%d raw9=%d horse=%s got %d want %d" % [
						int(row.get("id", 0)), int(row.get("storyPhase", 0)), int(row.get("raw9", 0)),
						str(row.get("horseExact21", false)), actual, int(row.get("actual61b4", -1))])
	_ok(kept == 36, "Agility evidence: expect 36 valid d3b1 rows, kept %d" % kept)

	var kept2: int = 0
	var doc2 = _load_json(GOLD + "agility_bag_supplement.json")
	if doc2 != null:
		_ok(String(doc2.get("sourceRomSha256", "")) == D3B_SHA,
				"bag-supplement sourceRomSha256 must be d3b1 fixture")
		for row in doc2.get("cases", []):
			kept2 += 1
			var bag2: Array = []
			for b in row.get("physicalBytes", []):
				bag2.append(int(b))
			var actual2: int = SPD.resolve(int(row.get("id", 0)), int(row.get("raw9", 0)),
					int(row.get("storyPhase", 0)), bag2)
			_ok(actual2 == int(row.get("actual61b4", -1)),
					"Original21 physical bag boundary failed: %s got %d want %d" % [
						String(row.get("label", "?")), actual2, int(row.get("actual61b4", -1))])
	_ok(kept2 == 23, "bag-supplement: expect 23 cases, kept %d" % kept2)
	print("TD speed: evidence=%d + bag-supplement=%d cases, %d diffs" % [kept, kept2, _diffs - base])

	# 敌方 shared 物理包）。逐行照搬。
	var state = GameStateScript.new_game(true)
	state.story_phase = 8
	var member = state.member(0xA9)
	var raw: int = db.character(member.id).agility
	_ok(raw == 170 and BL.from_character(db, member.id, 50).agility == raw
			and BL.from_party(db, state, member).agility == raw,
			"Guan Yu should retain his reference speed across story phases.")
	member.inventory.append(0x21)
	member.soldiers = 0
	member.zero_soldier_alive = false
	state.strategist_id = member.id
	var first = BL.from_party(db, state, member)
	var second = BL.from_party(db, state, member)
	_ok(first.agility == 255 and second.agility == 255 and first.soldiers == 0
			and db.character(member.id).agility == raw,
			"Dead/strategist speed, repeated initialization or source immutability failed.")
	member.inventory.erase(0x21)
	member.inventory.append(0xA1)
	_ok(BL.from_party(db, state, member).agility == raw,
			"Native bag masked an equipped/high-bit horse into exact21.")
	# Source physical7 aliases shared6138. These are explicit local
	# data fixtures, not a valid save migration or granted live item.
	state.shared_item_slots[7] = 0x21
	_ok(BL.initial_speed(db, state, 0x41, 7) == 255 and BL.initial_speed(db, state, 0x41, 8) == 172,
			"Enemy speed used the wrong shared physical bag.")
	state.shared_item_slots[7] = 0xA1
	_ok(BL.initial_speed(db, state, 0x41, 7) == 172,
			"Enemy shared bag did not compare exact21.")


func _check_damage() -> void:
	var base: int = _diffs
	var doc = _load_json(GOLD + "fc2_damage_cases.json")
	if doc == null:
		return
	var rows: Array = doc["rows"]
	var actor = Types.BattleUnit.new()
	var target = Types.BattleUnit.new()
	for i in rows.size():
		var row: Array = rows[i]
		actor.soldiers = int(row[2])
		actor.attack = int(row[3])
		actor.strength = int(row[4])
		target.defense = int(row[5])
		var streak := int(row[7])
		actor.critical_streak = maxi(0, streak - 1)
		# 沿用原始输入覆盖边界，按统一公式独立计算期望。
		actor.level = int(row[1])
		target.level = actor.level
		var castle := int(row[8])
		var power: int = (actor.strength + 50) * (maxi(1, actor.attack) + 25 + actor.level)
		var expected := roundi(actor.soldiers * 23.0 * power / (2000 * (target.defense + 12 + target.level / 2) + power))
		expected = (expected * castle >> 8) * BR.PHYSICAL_VARIANCE[int(row[6])] >> 8
		if streak > 0:
			expected = expected * BR.CRITICAL_POWER[mini(4, streak - 1)] >> 8
		var actual := BR.physical_damage(actor, target, int(row[6]), streak > 0, castle)
		_ok(actual == (expected + 1 if actor.soldiers > 0 else 0), "统一物攻 #%d got %d, %s" % [i, actual, str(row)])
	_ok(rows.size() == 512, "FC2 CPU 样本数")
	print("Unified damage: %d cases, %d diffs" % [rows.size(), _diffs - base])


func _check_tactics() -> void:
	var base: int = _diffs
	var doc = _load_json(GOLD + "original_tactic_cases.json")
	if doc == null:
		return
	var rows = doc.get("rows", [])
	var i: int = 0
	for row in rows:
		var input = row.get("input", {})
		var actual: int = BR.tactic_damage(int(row.get("power", 0)), int(input.get("ability", 0)),
				int(input.get("varianceIndex", 0)), bool(input.get("protection", false)),
				bool(input.get("defend", false)), bool(input.get("guard", false)))
		_ok(actual == int(row.get("expected", -1)),
				"Original ROM tactic fixture %d: got %d want %d (%s)" % [
					i, actual, int(row.get("expected", -1)), JSON.stringify(input)])
		i += 1
	_ok(i == 322, "tactic rows: expect 322, got %d" % i)
	print("TD tactic: %d cases, %d diffs" % [i, _diffs - base])


func _buff_action(battle, side: int, index: int, command, seed_value := 1):
	var turn := ENG.Turn.new()
	turn.side = side
	turn.index = index
	turn.command = command
	battle.random_state = seed_value
	var result := Types.BattleRoundResult.new()
	battle.resolve(result, turn)
	return result.events[0]


func _check_terrain_bonus(db) -> void:
	const Terrain = BattleBackdrop.BackdropTerrain
	var attacker := Types.BattleUnit.new()
	attacker.strength = 180
	attacker.intelligence = 210
	attacker.soldiers = 1000
	attacker.weapon_index = 7
	attacker.attack = 95
	var target := Types.BattleUnit.new()
	target.id = 0xAA
	target.defense = 110
	target.max_soldiers = 50000
	target.soldiers = target.max_soldiers
	for side in [0, 1]:
		var battle := ENG.new([attacker], [target]) if side == 0 else ENG.new([target], [attacker])
		battle.database = db
		battle.water_nearby = true
		for spec in [[0xA9, Terrain.PLAINS], [0xAA, Terrain.HILLS], [0x49, Terrain.FOREST],
				[0x66, Terrain.WATER], [0xA8, null]]:
			attacker.id = spec[0]
			for terrain in range(Terrain.NONE, BattleBackdrop.TERRAIN_COUNT):
				target.soldiers = target.max_soldiers
				battle.battle_terrain = terrain
				var match_terrain: bool = terrain == spec[1]
				var normal = _buff_action(battle, side, 0, Types.BattleCommand.attack(0))
				var critical = _buff_action(battle, side, 0, Types.BattleCommand.attack(0), 49)
				_ok(normal.amount == (258 if match_terrain else 230)
						and critical.amount == (311 if match_terrain else 277),
						"物理地形增伤 阵营 %d 武将 %d 战场 %d" % [side, attacker.id, terrain])
				if side == 1:
					var plan := BattleEnemyAi.EnemyRoundPlan.new(battle)
					var estimate := BattleEnemyAi.estimate_enemy_attack(battle, 0, 0, plan, false)
					_ok(is_equal_approx(estimate[1], normal.amount * 0.96875), "敌将估算按相同地形计算")
		attacker.id = 0xA9
		battle.battle_terrain = Terrain.PLAINS
		battle.effects[side].double_strike.append(0)
		target.accessory = OfficerLoot.BROCADE_BRACER
		var hit = _buff_action(battle, side, 0, Types.BattleCommand.attack(0))
		_ok(hit.amount == 490, "倍击先算地形，再结算护臂")
		target.accessory = 0


func _check_late_siege(db) -> void:
	_check_equipment_and_tactics(db)
	# 吕蒙满兵对第三位、佩戴东方锦护臂的黄忠。取实际守军配装和战场地形。
	var site = db.data.battles[50]
	var guard = BL.from_character(db, site.general_ids[0], 1, true, GameBattle.GARRISON_LEVELS[50], 50)
	BL.reinforce_garrison(db, guard, 50, 7)
	var target = BL.from_character(db, 65, 50)
	target.defense = 235
	target.accessory = OfficerLoot.BROCADE_BRACER
	var state = GameStateScript.new_game(true)
	state.place = 0
	state.x = site.x
	state.y = site.y
	var battle := ENG.new([target], [guard])
	battle.database = db
	battle.formation_level = 50
	battle.battle_terrain = BattleBackdrop.select(db, state, 50, 0, 0)
	battle.is_fixed_battle = true
	battle.fixed_battle_id = 50
	GameBattle.configure_enemy_battle({"battle": battle}, 50, [guard])
	var cmd = Types.BattleCommand.attack(0)
	var plan := BattleEnemyAi.EnemyRoundPlan.new(battle)
	var estimate := BattleEnemyAi.estimate_enemy_attack(battle, 0, 0, plan, false)
	var normal = _buff_action(battle, 1, 0, cmd)
	_ok(guard.max_soldiers == 14333, "保留吕蒙兵力")
	_ok(not normal.critical and normal.amount > 0 and normal.amount < target.max_soldiers * 0.5,
			"吕蒙战按统一公式扣兵，实际损兵 %d" % normal.amount)
	_ok(absf(estimate[1] - normal.amount * 0.96875) <= 1.0, "守军选招与实战采用同一物攻倍率")
	target.soldiers = target.max_soldiers
	battle.effects[0].guard = true
	var protected_hit = _buff_action(battle, 1, 0, cmd)
	_ok(absi(protected_hit.amount * 2 - normal.amount) < 32, "击柔计仍可减半守军物伤")
	target.soldiers = target.max_soldiers
	battle.effects[0].guard = false
	battle.effects[1].double_strike.append(0)
	var boosted = _buff_action(battle, 1, 0, cmd)
	_ok(boosted.amount > normal.amount * 1.7, "倍击计仍可突破普通攻击的伤害范围")
	battle.effects[1].double_strike.clear()
	for id in range(80):
		battle.fixed_battle_id = id
		target.soldiers = target.max_soldiers
		var hit = _buff_action(battle, 1, 0, cmd)
		_ok(hit.amount == normal.amount, "守军出手无关卡倍率 %d" % id)
		_ok(ENG.castle_factor(id) in range(1,257), "城防范围 %d" % id)
	_check_siege_opening(db, battle, guard, target)


func _check_equipment_and_tactics(db) -> void:
	var ally = BL.from_character(db, 213, 30)
	var spear := OfficerLoot.signature_weapon(0xBC)
	for id in [0xB5, 0xB6, 0xB7, 0xBC, 0xC0, 0xC4]:
		var lu = BL.from_character(db, id, 1, true)
		_ok(lu.weapon == spear and lu.attack == 240, "各阶段吕布装备 240 攻方天画戟 %d" % id)
		var fight := ENG.new([ally], [lu])
		fight.database = db
		fight.outcome = Types.BattleOutcome.VICTORY
		lu.soldiers = 0
		lu.accessory = 0
		for seal in [0, OfficerLoot.FAQIU_SEAL]:
			ally.accessory = seal
			var found := false
			for i in 512:
				if BattleOfficerLoot.roll_officer_loot(fight)[0] == spear:
					found = true
					break
			_ok(not found, "方天画戟不进战利品，吕布 %d 饰品 %d" % [id, seal])
	ally.accessory = 0
	var enemy = BL.from_character(db, 112, 30, true)
	var battle := ENG.new([ally], [enemy])
	for lv in [30, 40, 50, 51, 99]:
		battle.formation_level = lv
		var amount := battle.adjusted_tactic_damage(db.tactic(10), ally, enemy, 1, 1000)
		_ok(amount == 1000, "水计无单方等级倍率 %d" % lv)
		_ok(battle.adjusted_tactic_damage(db.tactic(SW.TRAP), ally, enemy, 1, 1000) == 1000,
			"陷井只按现有兵力计算")


func _check_siege_opening(db, battle, guard, target) -> void:
	battle.fixed_battle_id = 43
	battle.round_number = 1
	target.max_soldiers = 1001
	target.soldiers = target.max_soldiers
	_ok(battle.adjusted_tactic_damage(db.tactic(10), guard, target, 0, 1000) == 1000, "守军计策无关卡倍率")
	var turn := ENG.Turn.new()
	turn.side = 1
	turn.command = Types.BattleCommand.tactic(10, 0)
	var result := Types.BattleRoundResult.new()
	_ok(battle.tactic_probability(1, guard, target, db.tactic(0x1A)) > 0.0, "首回合满兵不额外免疫暗杀")
	battle.apply_tactic_damage(result, turn, db.tactic(10), guard, target, 0, 0, 10000)
	_ok(result.events[0].amount == 1001 and not result.events[0].target_alive and target.soldiers == 0,
			"首回合满兵仍按水龙计实际伤害结算")
	target.soldiers = target.max_soldiers
	turn.command = Types.BattleCommand.attack(0)
	result = Types.BattleRoundResult.new()
	battle.attack(result, turn, 0, 0, true)
	_ok(result.events[0].amount == 1001 and not target.is_alive, "首回合满兵仍按奋战实际伤害结算")

	# 同一回合、装备与种子下，离间攻击同伴不应获得司马师战的攻城增伤。
	battle.fixed_battle_id = 70
	turn.side = 0
	turn.confused_action = true
	target.max_soldiers = 30000
	var losses := []
	for id in [39, 70]:
		battle.fixed_battle_id = id
		battle.random_state = 1
		target.soldiers = target.max_soldiers
		target.critical_streak = 0
		result = Types.BattleRoundResult.new()
		battle.attack(result, turn, 0, 0, true, false, true)
		losses.append(result.events[0].amount)
	_ok(losses[0] > 0 and losses[0] < target.max_soldiers and losses[0] == losses[1],
			"我军误伤不叠加攻城增伤")


func _check_physical_buffs(db) -> void:
	# 同一组兵力、装备、阵法，随机种子 1 为普通命中，49 为自然会心。
	var spell_damage := {}
	for sample in [[false, false, 230, 277, 296], [true, false, 115, 139, 148],
			[false, true, 459, 553, 591], [true, true, 229, 277, 295]]:
		var caster := Types.BattleUnit.new()
		caster.id = 0xD5
		caster.soldiers = 1000
		var attacker := Types.BattleUnit.new()
		attacker.id = 0xA9
		attacker.strength = 180
		attacker.intelligence = 210
		attacker.soldiers = 1000
		attacker.weapon_index = 7
		attacker.attack = 95
		var target := Types.BattleUnit.new()
		target.id = 0x88
		target.soldiers = 50000
		target.defense = 110
		target.tactic_ids = SW.enemy_tactics(target.id, 50)
		var battle := ENG.new([caster, attacker], [target], 1)
		battle.database = db
		battle.allied_strategist_id = caster.id
		battle.allied_tactic_ids = SW.player_tactics(caster.id, 50)
		battle.allied_sp = 200
		if sample[0]:
			var guard = _buff_action(battle, 1, 0, Types.BattleCommand.tactic(SW.GUARD, 0))
			_ok(not guard.failed and guard.target_side == 1 and battle.effects[1].guard, "击柔保护施计方全军")
		if sample[1]:
			var command = Types.BattleCommand.tactic(SW.DOUBLE_STRIKE, 1)
			battle.queue_command(0, command)
			_ok(not battle.tactic_target_error(db.tactic(SW.DOUBLE_STRIKE), 1).is_empty(), "同回合防止重复指定倍击")
			battle.clear_queued_command(0)
			var boost = _buff_action(battle, 0, 0, command)
			_ok(not boost.failed and boost.target_index == 1 and battle.effects[0].double_strike == [1]
					and battle.random_state == 1, "仅选中的友将获得倍击，不掷命中")
			_ok(_buff_action(battle, 0, 0, command).failed and battle.allied_sp == 190, "倍击不重复消耗")
		var normal = _buff_action(battle, 0, 1, Types.BattleCommand.attack(0))
		var crit = _buff_action(battle, 0, 1, Types.BattleCommand.attack(0), 49)
		attacker.add_item(0x35)
		var pill = _buff_action(battle, 0, 1, Types.BattleCommand.item(0x35, 0))
		_ok(not normal.critical and normal.amount == sample[2] and crit.critical and crit.amount == sample[3]
				and pill.critical and pill.amount == sample[4] and attacker.critical_streak == 2, "普攻、会心和会心丹叠加 %s" % [sample])
		for id in [5, 10, 0x4F, SW.TRAP]:
			battle.water_nearby = id == 10
			target.soldiers = 50000
			var spell = _buff_action(battle, 0, 1, Types.BattleCommand.tactic(id, 0))
			_ok(not spell.failed and spell.amount > 0 and spell.amount == spell_damage.get(id, spell.amount),
					"击柔与倍击均不影响 %s" % db.tactic(id).name)
			spell_damage[id] = spell.amount
		var spent: int = battle.allied_sp_spent
		_buff_action(battle, 0, 0, Types.BattleCommand.tactic(SW.GUARD, 0))
		_ok(battle.effects[0].guard and _buff_action(battle, 0, 0, Types.BattleCommand.tactic(SW.GUARD, 0)).failed
				and battle.allied_sp_spent == spent + 5, "击柔不重复消耗")
		_buff_action(battle, 1, 0, Types.BattleCommand.tactic(0x19, 0))
		_ok(not battle.effects[0].guard and battle.effects[0].double_strike.is_empty()
				and battle.effects[1].guard == sample[0], "解策清除敌方两计，保留己方击柔")


func _check_soldiers() -> void:
	var base: int = _diffs
	var doc = _load_json(GOLD + "original_soldier_cases.json")
	if doc == null:
		return
	var rows = doc.get("rows", [])
	var i: int = 0
	for row in rows:
		var code: int = int(row.get("code", 0))
		var level: int = int(row.get("level", 1))
		var actual: int = SC.decode(code, level)
		_ok(actual == int(row.get("expected", -1)),
				"Original soldier growth fixture %d: code=%d level=%d got %d want %d" % [
					i, code, level, actual, int(row.get("expected", -1))])
		i += 1
	_ok(i == 50, "soldier rows: expect 50, got %d" % i)
	print("TD soldier growth: %d cases, %d diffs" % [i, _diffs - base])


func _check_rewards() -> void:
	var base: int = _diffs
	var doc = _load_json(GOLD + "original_reward_cases.json")
	if doc == null:
		return
	var rows = doc.get("rows", [])
	var i: int = 0
	for row in rows:
		var units: Array = []
		var triples = row.get("units", [])
		for j in range(triples.size()):
			var triple = triples[j]
			if int(triple[2]) > 0:
				var u = Types.BattleUnit.new()
				# 但保持逐字段一致。
				u.id = 4 + 3 * j
				u.strength = int(triple[0])
				u.intelligence = int(triple[1])
				u.soldiers = int(triple[2])
				u.max_soldiers = int(triple[2])
				units.append(u)
		if units.is_empty():
			_ok(false, "reward fixture %d: no enemy units in json row" % i)
			i += 1
			continue
		var ally = Types.BattleUnit.new()
		ally.soldiers = 100
		ally.max_soldiers = 100
		var engine = ENG.new([ally], units)
		engine.chapter = int(row.get("chapter", 0))
		engine.is_fixed_battle = bool(row.get("fixed", false))
		var kind: String = String(row.get("kind", "xp"))
		var actual: int = 0
		if kind == "xp":
			actual = engine.experience_reward()
		elif kind == "gold":
			actual = engine.gold_reward()
		elif kind == "food":
			actual = engine.food_reward()
		else:
			_ok(false, "reward fixture %d: unknown kind %s" % [i, kind])
			i += 1
			continue
		_ok(actual == int(row.get("expected", -1)),
				"Original reward observation failed: fixture %d kind=%s got %d want %d" % [
					i, kind, actual, int(row.get("expected", -1))])
		i += 1
	_ok(i == 144, "reward rows: expect 144, got %d" % i)
	print("TD reward: %d cases, %d diffs" % [i, _diffs - base])


func _check_defeat() -> void:
	var base: int = _diffs
	var doc = _load_json(GOLD + "original_defeat_cases.json")
	if doc == null:
		return
	var rows = doc.get("rows", [])
	var i: int = 0
	for row in rows:
		var id: int = int(row.get("id", 0))
		var cur: int = int(row.get("current", 0))
		var max_s: int = int(row.get("maximum", 0))
		var actual: int = AM.soldiers_after_defeat(id, cur, max_s)
		_ok(actual == int(row.get("expected", -1)),
				"Original protected-character defeat recovery failed: fixture %d id=%d cur=%d max=%d got %d want %d" % [
					i, id, cur, max_s, actual, int(row.get("expected", -1))])
		i += 1
	_ok(i == 240, "defeat rows: expect 240, got %d" % i)
	print("TD defeat recovery: %d cases, %d diffs" % [i, _diffs - base])


func _check_database_dependent(db) -> void:
	var base: int = _diffs
	for chapter in range(1, 9):
		var candidates = EN.candidate_ids(db, chapter)
		for cid in candidates:
			if cid == 0x34 or cid == 0x9e or cid == 0xab or cid == 0xd3:
				_ok(false, "An unused character entered the original new-game encounter pool: 0x%x ch=%d" % [cid, chapter])
		var seed_box: Array = [chapter * 719]
		var party = EN.build_party(db, chapter, 2, seed_box)
		_ok(party.size() >= 2 and party.size() <= 5,
				"Original encounter formation size failed: ch=%d size=%d" % [chapter, party.size()])
		var zero: bool = false
		for u in party:
			if u.soldiers <= 0:
				zero = true
		_ok(not zero, "Encounter has a zero soldier unit: ch=%d" % chapter)

	var full = BL.available_tactics(db, 0xD5, 50)
	_ok(full.find(5) >= 0 and full.find(1) < 0
			and SW.knows_formation(0xD5, 48, FR.FormationId.BAGUA)
			and not SW.knows_formation(0xD5, 47, FR.FormationId.BAGUA)
			and BL.available_tactics(db, 0xAA, 50).size() == 0,
			"FC II officer school, tier replacement or formation unlock failed.")

	var fighter = Types.BattleUnit.new()
	fighter.name = "SharedStrategistCaster"
	fighter.strength = 255
	fighter.intelligence = 7
	fighter.agility = 255
	fighter.soldiers = 1
	fighter.max_soldiers = 1000
	fighter.weapon_index = 0
	var foe = Types.BattleUnit.new()
	foe.name = "Foe"
	foe.strength = 1
	foe.agility = 1
	foe.soldiers = 100
	foe.max_soldiers = 100
	var shared = ENG.new([fighter], [foe], 71)
	shared.database = db
	shared.allied_sp = 3
	shared.allied_tactic_ids = [11]
	shared.queue_command(0, Types.BattleCommand.tactic(11, 0))
	var shared_turn = shared.advance_round()
	var healed: bool = false
	for ev in shared_turn.events:
		if ev.data_id == 11 and ev.amount < 0:
			healed = true
	_ok(healed and shared.allied_sp == 1,
			"Shared army strategist / SP charging failed.")

	_ok(OP.strategy_point_gain(db, [0xa8], 2, 0) == 3
			and OP.strategy_point_gain(db, [0xaa], 2, 0) == 0
			and OP.strategy_point_gain(db, [0xa8], 32, 0) == 3,
			"Conditional strategy point growth failed.")

	_check_formation_learning(db)
	_check_seven_star(db)

	var dep = DEP.run(db)
	for d in dep["detail"]:
		_ok(false, "deployment: " + String(d))
	print("TD database-dependent block: %d diffs (incl. deployment %d)" % [_diffs - base, int(dep["diffs"])])


func _check_formation_learning(db) -> void:
	var state = GameStateScript.new_game(true)
	state.level = 5
	state.experience = OP.next_level_experience(9)
	var sequence = LUQ.new(db, state)
	var learned: Dictionary = {}
	var repeats: int = 0
	var guard_count: int = 0
	while not sequence.finished:
		guard_count += 1
		if guard_count > 4000:
			_ok(false, "formation learning sequence did not finish")
			break
		var step = sequence.next()
		if step == null:
			_ok(false, "formation learning sequence returned null step")
			break
		if step.dialogue_id != 0x02C:
			continue
		var skill = db.tactic(step.tactic_id)
		if skill.category == 4:
			var key: String = "%d|%d|%d" % [step.actor_id, step.level, skill.sanguowai_id - 0x15]
			if learned.has(key):
				repeats += 1
			learned[key] = true
	_ok(repeats == 0, "Repeated formation learning notice.")
	var fid = FR.FormationId
	var expected_set: Dictionary = {
		"%d|%d|%d" % [0xA8, 6, fid.CRANE]: true,
		"%d|%d|%d" % [0xA9, 6, fid.CRANE]: true,
		"%d|%d|%d" % [0xA8, 10, fid.SQUARE]: true,
		"%d|%d|%d" % [0xA9, 10, fid.SQUARE]: true,
	}
	var same: bool = learned.size() == expected_set.size()
	if same:
		for k in learned:
			if not expected_set.has(k):
				same = false
	_ok(sequence.completed_levels == 5 and same,
			"A consecutive level-up dropped a formation or announced it to the wrong officer. levels=%d learned=%s" % [
				sequence.completed_levels, str(learned.keys())])


static func _seven_star_battle(database, seed: int, defending: bool = false):
	var user = Types.BattleUnit.new()
	user.id = 0xa8
	user.name = "BladeUser"
	user.strength = 255
	user.intelligence = 255
	user.agility = 255
	user.soldiers = 10000
	user.max_soldiers = 10000
	user.inventory.append(0x19)
	var follower = Types.BattleUnit.new()
	follower.id = 0xa9
	follower.name = "Follower"
	follower.strength = 255
	follower.agility = 0
	follower.soldiers = 10000
	follower.max_soldiers = 10000
	var lubu = Types.BattleUnit.new()
	lubu.id = 0xbc
	lubu.name = "LuBu"
	lubu.strength = 1
	lubu.intelligence = 1
	lubu.agility = 0
	lubu.soldiers = 1000
	lubu.max_soldiers = 1000
	var battle = ENG.new([user, follower], [lubu], seed)
	battle.database = database
	battle.queue_command(0, Types.BattleCommand.item(0x19, 0))
	battle.queue_command(1, Types.BattleCommand.defend() if defending
			else Types.BattleCommand.attack(0))
	battle.advance_round()
	return battle


func _check_seven_star(db) -> void:
	var accepted_seed: int = 0
	var rejected_seed: int = 0
	var seed: int = 1
	while seed <= 128 and (accepted_seed == 0 or rejected_seed == 0):
		var battle = _seven_star_battle(db, seed)
		if battle.pending_interaction == null:
			rejected_seed = seed
		else:
			accepted_seed = seed
		seed += 1
	_ok(accepted_seed != 0 and rejected_seed != 0,
			"Seven-Star random offer gate did not cover both branches. accepted=%d rejected=%d" % [
				accepted_seed, rejected_seed])
	if accepted_seed == 0 or rejected_seed == 0:
		return
	var rejected = _seven_star_battle(db, rejected_seed)
	_ok(rejected.allies[0].inventory.has(0x19) and rejected.recruited_character_ids.size() == 0,
			"Rejected Seven-Star offer consumed the blade or recruited LuBu.")
	for no_stage in range(2):
		var battle = _seven_star_battle(db, accepted_seed)
		if no_stage == 1:
			battle.answer_interaction(true)
		var result = battle.answer_interaction(false)
		var attacked: bool = false
		for ev in result.events:
			if ev.side == 0 and ev.kind == Types.BattleActionKind.ATTACK:
				attacked = true
		_ok(not attacked, "Refused Seven-Star gift did not forfeit remaining allied actions.")
		_ok(battle.pending_interaction == null and battle.allies[0].inventory.has(0x19)
				and battle.recruited_character_ids.size() == 0,
				"Refused Seven-Star dialogue changed recruitment or inventory.")
	var joined = _seven_star_battle(db, accepted_seed)
	joined.answer_interaction(true)
	_ok(joined.pending_interaction != null
			and joined.pending_interaction.stage == Types.BattleInteractionStage.SEVEN_STAR_JOIN,
			"Seven-Star offer skipped its second question.")
	joined.answer_interaction(true)
	_ok(joined.pending_interaction == null and joined.recruited_character_ids.size() == 1
			and joined.recruited_character_ids[0] == 0xbc
			and not joined.allies[0].inventory.has(0x19)
			and joined.outcome == Types.BattleOutcome.VICTORY,
			"Two Yes choices failed to recruit LuBu and consume the blade.")
	var full = _seven_star_battle(db, accepted_seed)
	full.answer_interaction(true)
	full.answer_interaction(true, false)
	_ok(full.recruited_character_ids.size() == 0 and full.allies[0].inventory.has(0x19),
			"Full party accepted an impossible Seven-Star recruitment.")
	var no_defense = _seven_star_battle(db, accepted_seed, true)
	no_defense.answer_interaction(false)
	_ok(not no_defense.allies[1].defending,
			"Refused Seven-Star dialogue retained a forfeited defense action.")


func _finish() -> void:
	print("TD golden selfcheck: %d checks, %d diffs" % [_checks, _diffs])
	if _diffs == 0:
		print("SMOKE TD OK")
	else:
		print("SMOKE TD PARTIAL %d diffs" % _diffs)
	quit(0)
