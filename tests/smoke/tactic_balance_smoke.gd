## 装备后的军师、饰品、目标校验和协同选招。
extends SceneTree

const C := BattleTypes.BattleCommand
const K := BattleTypes.BattleActionKind
const T := preload("res://game/data/sanguowai_tactics.gd")
const L := preload("res://game/data/officer_loot.gd")

var db: RomDatabase
var failures := 0
var checks := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func equipped(id: int, item: int):
	var state := GameState.new_game(true)
	state.level = 50
	if state.member(id) == null:
		state.recruit(id, db)
	NostalgicOfficer.restore_party_caps(state, db)
	state.heal_party()
	var member = state.member(id)
	check(member.add_item(item) and member.toggle_equipment(OfficerInventory.SPARES + member.equipment_bag.size() - 1), "佩戴饰品")
	var unit = BattleLoadout.from_party(db, state, member)
	check(unit.accessory == item, unit.name + " 战斗配装")
	return unit


func guard(id: int):
	return BattleLoadout.from_character(db, id, 1, true, 50)


func fight(us, them, fixed := true) -> BattleEngine:
	var b := BattleEngine.new(us, them, 2717)
	b.database = db
	b.chapter = 8
	b.is_fixed_battle = fixed
	b.fixed_battle_id = 0x41 if fixed else -1
	b.allied_sp = 208
	b.allied_strategist_id = 213
	b.allied_tactic_ids = T.player_tactics(213, 50)
	b.formation_level = 50
	b.initialize_enemy_tactics()
	b.use_enhanced_enemy_ai = true
	return b


func cast(b, side: int, id: int, index: int, caster := 0):
	var turn := BattleEngine.Turn.new()
	turn.side = side
	turn.index = caster
	turn.command = C.tactic(id, index)
	var result := BattleTypes.BattleRoundResult.new()
	b.use_tactic(result, turn)
	return result


func _initialize():
	db = RomDatabase.load_data()
	check_party_strategy()
	check_field_revival()
	check_battle_descriptions()
	check_costs_and_power()
	check_stone_and_assassination()
	check_smoke_and_dispel()
	check_damage_formations()
	check_reflected_volley()
	check_siege_tactics()
	check_bind_protection()
	check_dunjia_defection()
	check_planning()
	check_enemy_endurance()
	print("SMOKE tactic balance checks=", checks, " FAILS=", failures)
	quit(1 if failures else 0)


func check_party_strategy() -> void:
	var state := GameState.new_game(true)
	state.level = 50
	state.maximum_sp = 255
	for id in [213, 214, 212, 154]:
		state.recruit(id, db)
	state.strategist_id = 213
	state.spent_sp = 144
	var app := {"database": db, "state": state}
	GameProgression.recalculate_strategy_capacity(app)
	check(state.strategy_capacity == 623 and state.sp == 479, "诸葛亮贡献 255，其他智将合计 1105 贡献 368")
	var b := fight(GameBattle.build_allies(app), [guard(0x88)])
	app.battle = b
	b.allied_strategy_capacity = state.strategy_capacity
	b.allied_sp = state.sp
	b.allied_starting_sp_spent = state.spent_sp
	b.queue_command(0, C.tactic(5, 0))
	check(b.command_strategy_points == 471 and b.allied_sp == 479, "火神计先预留八点")
	b.clear_queued_command(0)
	var result = cast(b, 0, 5, 0)
	GameBattle.commit_battle_state(app, result)
	check(state.sp == 471 and state.spent_sp == 152, "火神计执行后仅扣一次")
	var guan = b.allies.filter(func(u): return u.id == 169).front()
	guan.soldiers = 0
	GameBattle.commit_battle_state(app, result)
	check(b.allied_strategy_capacity == 561 and b.allied_sp == 409, "关羽败退后下一轮扣除其贡献 62 点")
	guan.soldiers = 1
	GameBattle.commit_battle_state(app, result)
	check(b.allied_sp == 471 and state.sp == 471, "复活后恢复队伍点数上限")
	var turn := BattleEngine.Turn.new()
	turn.side = 0
	turn.index = 0
	turn.command = C.item(SupplementalItems.TACTICS_PILL, 0)
	b.allies[0].add_item(SupplementalItems.TACTICS_PILL)
	b.use_item(result, turn)
	GameBattle.commit_battle_state(app, result)
	check(state.sp == 501 and b.allied_sp == 501 and state.spent_sp == 122, "智复丹对全队仅补三十点")


func check_field_revival():
	var state := GameState.new_game(true)
	state.level = 50
	state.recruit(213, db)
	state.strategist_id = 213
	state.maximum_sp = 208
	NostalgicOfficer.restore_party_caps(state, db)
	state.heal_party()
	for pair in [[169, L.TIGER_TALLY], [213, L.MENGDE_BOOK]]:
		var member = state.member(pair[0])
		check(member.add_item(pair[1]) and member.toggle_equipment(OfficerInventory.SPARES + member.equipment_bag.size() - 1), "行军配装")
	var general = state.member(169)
	general.soldiers = 0
	var app := {"database": db, "state": state}
	var result := GameFieldTactics.check_field_tactic(app, T.REVIVAL, 169)
	check(result[0] == null and result[1] == T.revival_soldiers(general.maximum_soldiers), "野外招魂按虎符兵力计算")
	state.spent_sp = 208
	check(GameFieldTactics.check_field_tactic(app, T.REVIVAL, 169)[0] == null, "军师个人点数耗尽后可用刘备贡献施计")
	GameProgression.recalculate_strategy_capacity(app)
	state.spent_sp = state.strategy_capacity
	check(GameFieldTactics.check_field_tactic(app, T.REVIVAL, 169)[0] != null, "野外策略点不足时拦截招魂")


func check_battle_descriptions() -> void:
	var caster = equipped(213, L.TAIPING_ART)
	var count := 0
	for tactic in db.battle_tactics:
		if not T.unlocked(tactic, 99) or tactic.id in [T.DETOX, 0x1D]:
			continue
		var line := BattleTacticText.description(tactic, caster, false, false, 0)
		check(not line.is_empty() and not "\n" in line and "命中率" not in line, "战斗说明 " + tactic.name)
		count += 1
	for id in FormationRules.MENU_ORDER:
		check(not BattleTacticText.FORMATIONS.get(id, "").is_empty(), "战中阵型说明 " + FormationRules.name(id))
	print("战斗计策说明 ", count, " 阵型 ", FormationRules.MENU_ORDER.size())


func check_costs_and_power():
	var z = equipped(213, L.TAIPING_ART)
	var pang = equipped(157, L.MENGDE_BOOK)
	var guan = equipped(169, L.TIGER_TALLY)
	var zhang = equipped(170, L.QINGNANG_BOOK)
	var target = guard(0x88)
	var b := fight([z, pang, guan, zhang], [target, guard(0x71), guard(0x0D), guard(0x65), guard(0xCB)])
	check(pang.intelligence == 255 and target.accessory == L.DUNJIA_BOOK, "孟德新书和司马懿天书")
	check(guan.max_soldiers == BattleLoadout.troop_limit(NostalgicOfficer.army_cap(db.character(169), 50, false), L.TIGER_TALLY), "虎符兵力")
	check(db.tactic(14).sp_cost == 8 and db.tactic(T.REVIVAL).sp_cost == 20, "金仙与招魂耗点")
	for formation in [0, 4, 9]:
		b.set_formation(1, formation, 0)
		var previous := 0
		for intelligence in range(1, 256):
			var threshold := b.tactic_threshold(0, intelligence, target.intelligence, 5)
			check(threshold >= previous and threshold >= 1, "提高智力不能降低命中")
			previous = threshold
	check(b.tactic_threshold(0, 251, 253, 5) == 2 and b.tactic_threshold(0, 251, 253, 112) == 5, "八卦抗计不影响解阵")
	check(b.tactic_threshold(0, 255, 253, 112) == 6, "解阵不被减半")
	check(b.tactic_threshold(0, guan.intelligence, 253, T.ESCAPE) >= 12, "固定战血路至少四分之三")
	b.allow_retreat = false
	cast(b, 0, T.ESCAPE, 0)
	check(b.allied_sp == 208 and b.outcome == BattleTypes.BattleOutcome.ONGOING, "禁退不可绕过且不扣点")
	b.allow_retreat = true
	b.set_formation(0, 7, -1)
	cast(b, 0, T.ESCAPE, 0)
	check(b.allied_sp == 208 and b.outcome == BattleTypes.BattleOutcome.ONGOING, "背水禁退")
	b.set_formation(0, 0, -1)
	var rng := b.random_state
	cast(b, 0, T.REFLECT, 1, 3)
	check(b.effects[0].tactic_reflections.has(1) and b.random_state == rng, "低智张飞给满智庞统策返必成")
	cast(b, 0, T.REFLECT, 1)
	check(b.allied_sp == 200, "不重复消耗策返")
	cast(b, 1, 5, 1)
	check(not b.effects[0].tactic_reflections.has(1), "单次反弹后消失")
	guan.soldiers = 0
	cast(b, 0, T.REVIVAL, 2)
	check(guan.soldiers == mini(4000, guan.max_soldiers / 10) and b.allied_sp == 180, "按佩戴虎符后的上限招魂")
	var old: int = guan.soldiers
	cast(b, 0, 14, 2)
	check(guan.soldiers - old == 21_498 and b.allied_sp == 172, "金仙单体实际治疗")
	check(T.revival_soldiers(300) == 300 and T.revival_soldiers(1700) == 400 and T.revival_soldiers(50000) == 4000, "招魂边界")
	zhang.soldiers = 0
	b.recover_accessories(BattleTypes.BattleRoundResult.new())
	check(zhang.soldiers == ItemDetails.healing_amount(0x30) and zhang.soldiers == 400, "青囊书与招魂丹仍为400")
	var jade = b.enemies[1]
	check(jade.accessory == L.JADE_GUI and T.trap_damage(50000, false) == 9000 and T.trap_damage(50000, true) == 4500, "陷井上限与减策")
	check(b.adjusted_tactic_damage(db.tactic(T.TRAP), z, jade, 1, T.trap_damage(30000, false)) == 8505, "陷井计先封顶再算太平要术与玉圭")
	var zhou = guard(0x66)
	check(zhou.accessory == L.WHITE_FEATHER_FAN, "周瑜装备白羽扇")
	check(BattleEnemyAi.expected_tactic_damage(b, zhou, jade, db.tactic(T.TRAP), 1, 30000) == 8910, "白羽扇与玉圭同时生效")
	jade.soldiers = jade.max_soldiers
	var forecast: int = BattleEnemyAi.expected_tactic_damage(b, jade, z, db.tactic(T.TRAP), 1, z.soldiers)
	check(forecast == b.adjusted_tactic_damage(db.tactic(T.TRAP), jade, z, 0, T.trap_damage(z.soldiers, false)), "敌方陷井预估一致")
	b.is_fixed_battle = false
	cast(b, 0, T.ESCAPE, 0, 2)
	check(b.outcome == BattleTypes.BattleOutcome.ESCAPED, "普通战血路必退")


func check_stone_and_assassination() -> void:
	var pang = equipped(157, L.MENGDE_BOOK)
	var b := fight([pang], [guard(0x88), guard(0x71), guard(0x0D)])
	b.allied_strategist_id = pang.id
	b.allied_tactic_ids = T.player_tactics(pang.id, 35)
	b.battle_terrain = BattleBackdrop.BackdropTerrain.CITY
	var stone = db.tactic(0x4E)
	check(stone.power == 1120 and stone.sp_cost == 8 and b.allied_tactic_ids.has(0x4E), "35 级投石计威力与耗点")
	var siege = b.is_fixed_battle
	b.is_fixed_battle = false
	var field_damage := b.adjusted_tactic_damage(stone, pang, b.enemies[0], 1, stone.power)
	b.is_fixed_battle = true
	check(field_damage >= stone.power and b.adjusted_tactic_damage(stone, pang, b.enemies[0], 1, stone.power) == field_damage, "投石计无攻城倍率")
	b.is_fixed_battle = siege
	b.allied_tactic_ids = T.player_tactics(pang.id, 47)
	check(db.tactic(0x1A).sp_cost == 12 and b.allied_tactic_ids.has(0x1A), "47 级暗杀计耗 12 点")
	var immune = cast(b, 0, 0x1A, 1)
	check(immune.events[0].failed and b.allied_sp == 208, "曹丕天生免疫，选人时拦截")
	var blocked = cast(b, 0, 0x1A, 0)
	check(blocked.events[0].failed and b.enemies[0].is_alive and b.allied_sp == 196, "司马懿天书挡暗杀仍扣 12 点")
	b.allied_sp = 12
	b.random_state = 2
	cast(b, 0, 0x1A, 2)
	check(not b.enemies[2].is_alive and b.allied_sp == 0, "恰好 12 点可对普通目标施展暗杀")


func check_smoke_and_dispel() -> void:
	const F := FormationRules.FormationId
	var z = equipped(213, L.TAIPING_ART)
	var zhang = equipped(170, L.BROCADE_BRACER)
	var b := fight([z, zhang], [guard(0x88), guard(0x71), guard(0x0D), guard(0x65), guard(0xCB)])
	b.set_formation(1, F.BAGUA, 0)
	b.random_state = 15
	cast(b, 0, T.SMOKE, -1, 1)
	check(b.effects[0].smoke_shield and b.allied_sp == 200 and b.random_state == 15, "张飞对八卦阵开烟盾必成，不掷命中")
	check(b.tactic_probability(0, zhang, b.enemies[0], db.tactic(T.SMOKE)) == 1.0, "烟盾选招估值必成")
	check(BattleRules.physical_miss_odds(true, F.SCATTER) == Vector2i(53, 160)
			and BattleRules.physical_miss_odds(true, F.SILENCE) == Vector2i(53, 160)
			and BattleRules.physical_miss_odds(false, F.SILENCE) == Vector2i(72, 256), "烟盾加 30 个百分点，与静寂取高")
	var plan := BattleEnemyAi.EnemyRoundPlan.new(b)
	var protected: float = BattleEnemyAi.estimate_enemy_attack(b, 0, 1, plan, false)[1]
	b.effects[0].smoke_shield = false
	var ordinary: float = BattleEnemyAi.estimate_enemy_attack(b, 0, 1, plan, false)[1]
	check(ordinary > 0 and is_equal_approx(protected / ordinary, 0.66875 / 0.96875), "敌将估伤同步烟盾效果")
	for side in 2:
		var own = b.effects[side]
		var other = b.effects[side ^ 1]
		var partner = b.units(side)[1]
		own.guard = true
		own.feigned_retreat = true
		own.tactic_immunity = 1
		own.bound_officers = [1]
		own.reduced_tactic_damage = true
		partner.confusion_turns = 1
		other.guard = true
		other.smoke_shield = true
		other.double_strike = [0]
		other.feigned_retreat = true
		b.random_state = 15
		var spent := b.allied_sp
		var partial = cast(b, side, T.DISPEL, -1)
		var report: String = partial.events[0].text
		var self_army := "我军" if side == 0 else "敌军"
		var other_army := "敌军" if side == 0 else "我军"
		check("部分成功" in report and self_army + "解除了封策、减策、伪退、缚杀、离间" in report
				and "未能驱散" + other_army + "的击柔、烟盾、倍击" in report, "解策同时报解控与驱散失败")
		check(not partial.events[0].failed and own.tactic_immunity == 0 and own.bound_officers.is_empty()
				and not own.reduced_tactic_damage and not own.feigned_retreat and partner.confusion_turns == 0,
				"敌我解策必解本方异常")
		check(own.guard and other.guard and other.smoke_shield and other.double_strike == [0] and other.feigned_retreat,
				"驱散失败不移除双方增益和对方异常")
		check(b.allied_sp == spent - (8 if side == 0 else 0), "解策只扣一次费用")
		b.random_state = 15
		var resisted = cast(b, side, T.DISPEL, -1).events[0]
		check(resisted.failed and "失败" in resisted.text and "未能驱散" in resisted.text
				and other.smoke_shield, "只有敌方增益且驱散失败时报告未命中")
		b.random_state = 1
		var dispelled = cast(b, side, T.DISPEL, -1).events[0]
		check("成功" in dispelled.text and "驱散了" + other_army + "的击柔、烟盾、倍击" in dispelled.text
				and "解除了" not in dispelled.text, "驱散成功只报实际增益")
		check(not other.has_buffs() and own.guard and other.feigned_retreat, "成功驱散只清对方增益")
		own.tactic_immunity = 1
		b.random_state = 15
		var freed = cast(b, side, T.DISPEL, -1).events[0]
		check("解除了封策" in freed.text and "驱散" not in freed.text, "只解本方异常")
		check(own.tactic_immunity == 0 and b.random_state == 15, "仅解己方封策无需命中判定")
		var empty = cast(b, side, T.DISPEL, -1).events[0]
		check(empty.failed and "无可解除" in empty.text and b.random_state == 15, "双方无状态不误报成功")
		check(partial.events[0].text == report, "后续出手不改变解策战报")


func check_damage_formations() -> void:
	const F := FormationRules.FormationId
	var caster = guard(213)
	var target = guard(170)
	caster.accessory = 0
	target.accessory = 0
	var b := fight([caster], [target])
	b.wood_nearby = true
	b.allied_tactic_ids = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 0x4B, 0x4C, 0x4D, 0x4E, 0x4F, T.TRAP]
	for id in b.allied_tactic_ids:
		var tactic = db.tactic(id)
		b.water_nearby = tactic.category == 1
		var hits := []
		# 固定首个命中判定为 5，伤害浮动为第 7 档，与 AI 估值一致。
		for formation in [F.SCATTER, F.WHITE_HORSE, F.BACKWATER]:
			b.formations[0].id = F.SCATTER
			b.formations[1].id = formation
			b.random_state = 20
			b.allied_sp = 208
			target.soldiers = 30000
			cast(b, 0, id, 0)
			var loss: int = 30000 - target.soldiers
			hits.append(loss)
			b.formations[0].id = formation
			b.formations[1].id = F.SCATTER
			check(BattleEnemyAi.expected_tactic_damage(b, caster, target, tactic, 1, 30000) == loss,
					"%s 阵法 %d 敌方估值与实扣兵力" % [tactic.name, formation])
		print(tactic.name, " 散开/白马/背水 ", hits)
		check(hits[0] > 0 and hits[1] == roundi(hits[0] * 1.5) and hits[2] == hits[0] * 2,
				tactic.name + " 按受击方阵法增伤")
		if b.water_nearby:
			b.formations[0].id = F.WHITE_HORSE
			b.random_state = 20
			target.soldiers = 30000
			cast(b, 0, id, 0)
			check(30000 - target.soldiers == hits[0], tactic.name + " 白马施计威力正常")
			b.water_nearby = false
			check(not b.tactic_cast_error(0, tactic, 208).is_empty(), "无水仍不能用水计")
	b.formations[0].id = F.WHITE_HORSE
	b.formations[1].id = F.BACKWATER
	b.effects[1].tactic_reflections.append(0)
	b.random_state = 20
	caster.soldiers = 30000
	target.soldiers = 30000
	cast(b, 0, T.TRAP, 0)
	check(caster.soldiers == 16500 and target.soldiers == 30000, "反弹陷井只按白马增伤一次")


func check_reflected_volley() -> void:
	const F := FormationRules.FormationId
	var caster = guard(213)
	var b := fight([caster], [guard(170), guard(169), guard(168)])
	b.allied_tactic_ids = [1, 0x0B]
	b.formations[0].id = F.WHITE_HORSE
	b.formations[1].id = F.BACKWATER
	for unit in b.allies + b.enemies:
		unit.accessory = 0
		unit.max_soldiers = 30000
		unit.soldiers = 30000
	b.effects[1].tactic_reflections.append(1)
	b.random_state = 20
	var volley = cast(b, 0, 1, C.ALL_TARGETS)
	var group := BattleTacticEffects.GroupCast.new(volley.events.duplicate(), db)
	var summary := BattleTacticText.group_result(group, false)
	check("我军损兵%d" % (30000 - caster.soldiers) in summary
			and "敌军损兵%d" % (60000 - b.enemies[0].soldiers - b.enemies[2].soldiers) in summary,
			"群攻反弹后分开显示双方实际损兵")
	# 三个目标的伤害浮动分别为 7、6、3，先分摊，再按各自实际承伤方计算。
	var first := T.elemental_damage(db.tactic(1), caster.intelligence, 7, 2, false)
	var last := T.elemental_damage(db.tactic(1), caster.intelligence, 3, 2, false)
	check(30000 - b.enemies[0].soldiers == first * 2 and 30000 - b.enemies[2].soldiers == last * 2,
			"群攻首尾目标按背水阵翻倍")
	check(b.enemies[1].soldiers == 30000 and 30000 - caster.soldiers == roundi(first * 1.5),
			"群攻中间目标策返，施计者按白马阵承伤")
	for formation in [F.WHITE_HORSE, F.BACKWATER]:
		b.formations[0].id = formation
		caster.soldiers = 1000
		cast(b, 0, 0x0B, 0)
		check(caster.soldiers - 1000 == T.healing(db.tactic(0x0B), caster.strength, caster.intelligence),
				"恢复计不受阵法伤害倍率影响")


func check_siege_tactics() -> void:
	const F = FormationRules.FormationId
	var caster = equipped(213, L.TAIPING_ART)
	var leader = guard(0x88)
	var deputy = guard(0x7F)
	var b := fight([caster], [leader, deputy])
	for id in [0x69, 0x6A]:
		var tactic = db.tactic(id)
		var target := 0 if id == 0x69 else -1
		b.formation_level = 18 if id == 0x69 else 19
		b.allied_tactic_ids = T.player_tactics(caster.id, b.formation_level)
		b.is_fixed_battle = false
		var before := b.allied_sp
		cast(b, 0, id, target)
		check(b.allied_sp == before, tactic.name + "野战拒绝施放且不扣点")
		b.is_fixed_battle = true
		for formation in [F.SCATTER, F.FISH]:
			b.formations[1].id = formation
			var threshold := b.tactic_threshold(0, caster.intelligence, leader.intelligence, id)
			check(is_equal_approx(b.tactic_probability(0, caster, leader, tactic), threshold / 16.0),
					tactic.name + "命中估值只按智力和阵法计算")
			for seed_value in range(16, 32):
				b.effects[1].taunted_officers.clear()
				b.effects[1].feigned_retreat = false
				b.random_state = seed_value
				var expected := b.next(16) < threshold
				var expected_state := b.random_state
				b.random_state = seed_value
				b.allied_sp = 208
				cast(b, 0, id, target)
				check(b.random_state == expected_state and b.allied_sp == 208 - tactic.sp_cost,
						tactic.name + "仅判定一次并扣一次点")
				check(b.effects[1].taunted_officers.has(0) == (expected and id == 0x69)
						and b.effects[1].feigned_retreat == (expected and id == 0x6A),
						tactic.name + "命中后引出对应守军")
	var saved_sp := b.allied_sp
	cast(b, 0, 0x69, 0)
	check(b.allied_sp == saved_sp, "学会伪退后无法再下令嘲骂")
	for id in [0x66, 0x67]:
		var threshold := b.tactic_threshold(0, caster.intelligence, deputy.intelligence, id)
		check(is_equal_approx(b.tactic_probability(0, caster, deputy, db.tactic(id)), threshold / 32.0),
				"叛离和缚杀保留额外判定 %02X" % id)


func check_bind_protection():
	var general = equipped(213, L.TAIPING_ART)
	var setup := {"database": db, "state": GameState.new_game(true)}
	var guarded := 0
	var ordinary := 0
	for record in db.data.battles:
		var troops := GameBattle.build_garrison(setup, record)
		if troops.is_empty():
			continue
		var b := fight([general], troops)
		b.fixed_battle_id = record.id
		for i in troops.size():
			var unit = troops[i]
			if unit.id <= 4 or unit.id == 0xB4:
				continue
			# 换戴玉圭，排除天书免疫掩盖身份保护。
			unit.accessory = L.JADE_GUI
			if i == 0 or T.assassination_immune(unit.id) or GameBattle.is_lu_bu(unit.id) or L.boss_weapon(record.id, unit.id) != 0:
				check(b.enemy_bind_immune(unit), unit.name + " 关键武将")
			if b.enemy_bind_immune(unit):
				guarded += 1
				var before := b.allied_sp
				cast(b, 0, 0x67, i)
				check(b.allied_sp == before and not b.effects[1].bound_officers.has(i), unit.name + " 缚杀拦截")
			else:
				ordinary += 1
	check(guarded > 70 and ordinary > 0, "覆盖主将和普通副将")
	print("守将及特殊武将 ", guarded, " 普通副将 ", ordinary)
	var boss = guard(0x88)
	boss.accessory = L.JADE_GUI
	var regular = guard(0x7F)
	regular.accessory = L.BROCADE_BRACER
	var b := fight([general], [boss, regular])
	boss.tactic_ids.append(0x67)
	b.effects[0].tactic_reflections.append(0)
	cast(b, 1, 0x67, 0)
	check(b.effects[0].tactic_reflections.is_empty() and b.effects[1].bound_officers.is_empty(), "缚杀反弹到敌方大将仍免疫")
	for i in 128:
		b.allied_sp = 208
		cast(b, 0, 0x67, 1)
		if b.effects[1].bound_officers.has(1):
			break
	check(b.effects[1].bound_officers.has(1), "普通副将仍可缚杀")
	check(b.effects[1].bound_officers.size() == 1, "无重复状态")


func check_dunjia_defection():
	var ally = equipped(213, L.DUNJIA_BOOK)
	var sima = guard(0x88)
	var b := fight([ally], [sima])
	var before := b.allied_sp
	var cost: int = db.tactic(0x66).sp_cost
	var failure := "叛离计 未能奏效。"
	check(b.tactic_target_error(db.tactic(0x66), 0).is_empty(), "选中司马懿可正常确认叛离计")
	b.random_state = 2
	var result = cast(b, 0, 0x66, 0)
	check(result.events.back().failed and result.logs == [failure], "天书只显示叛离计施放失败")
	check(b.allied_sp == before - cost and b.allied_sp_spent == cost, "叛离计照常扣点")
	check(b.effects[1].defectors.is_empty(), "司马懿未倒戈")
	result = cast(b, 1, 0x66, 0)
	check(result.events.back().failed and result.logs == [failure] and b.effects[0].defectors.is_empty(), "我军天书同样只显示施计失败")
	ally.accessory = L.JADE_GUI
	b.effects[0].tactic_reflections.append(0)
	result = cast(b, 1, 0x66, 0)
	check(b.effects[0].tactic_reflections.is_empty() and result.events.back().failed and result.events.back().text == failure
			and b.effects[1].defectors.is_empty(), "策返后天书仍保护实际受计者")
	# 同一随机种子下，换下天书的司马懿仍会倒戈。
	sima.accessory = L.JADE_GUI
	b.random_state = 2
	cast(b, 0, 0x66, 0)
	check(b.effects[1].defectors.has(0) and b.allied_sp == before - 2 * cost, "叛离免疫来自天书")


func check_enemy_endurance():
	var leader = guard(0x88)
	var ally = guard(0x71)
	var b := fight([ally], [leader])
	leader.tactic_ids = [5]
	b.effects[0].physical_immunity = 1
	var accepted := 0
	for i in 48:
		b.round_number = i + 1
		ally.soldiers = ally.max_soldiers
		var command = b.plan_enemy_round()[0]
		b.last_tactic_id = 0
		cast(b, 1, 5, 0)
		if b.last_tactic_id == 5:
			accepted += 1
		if i == 47:
			check(command.kind == K.TACTIC and command.data_id == 5, "持久战后仍可选火神计")
	check(accepted == 48 and b.allied_sp == 208, "敌方连续施计不耗尽谋略点，也不扣我方点数")
	ally.soldiers = ally.max_soldiers
	b = fight([ally], [leader, guard(0x97), guard(0x0D), guard(0x65), guard(0xCB)])
	b.effects[1].tactic_immunity = 1
	b.last_tactic_id = 0
	cast(b, 1, 5, 0)
	check(b.last_tactic_id == 0 and b.formation_error(1, 0, 1) != null, "封策仍阻止敌方施计和布阵")
	b.effects[1].tactic_immunity = 0
	b.water_nearby = true
	cast(b, 1, 5, 0)
	check(b.last_tactic_id == 0, "水边仍然禁止火计")
	b.water_nearby = false
	leader.tactic_ids = []
	cast(b, 1, 5, 0)
	check(b.last_tactic_id == 0, "未学会的计策仍不可用")
	var changed := 0
	for i in 20:
		b.start_formation_round()
		var turn := BattleEngine.Turn.new()
		turn.side = 1
		turn.index = 0
		var form := FormationRules.FormationId.BAGUA if i % 2 == 0 else FormationRules.FormationId.CRANE
		turn.command = C.change_formation(form, 2)
		b.apply_formation(BattleTypes.BattleRoundResult.new(), turn)
		if b.formation(1) == form:
			changed += 1
	check(changed == 20 and b.allied_sp == 208, "敌方多轮换阵不耗点")
	b.allied_tactic_ids = [5]
	b.allied_sp = db.tactic(5).sp_cost
	cast(b, 0, 5, 0)
	check(b.allied_sp == 0 and b.allied_sp_spent == db.tactic(5).sp_cost, "我方仍按费用扣点")
	b.last_tactic_id = 0
	cast(b, 0, 5, 0)
	check(b.last_tactic_id == 0, "我方点数不足时禁止再施计")

	# 用首章初始化，检查个人谋略不受章数限制，已移除的指令无法扣减任一方的谋略。
	var victim = guard(0x88)
	var other = guard(0x97)
	b = fight([ally], [victim, other])
	b.chapter = 1
	b.initialize_enemy_tactics()
	var full := b.enemy_points(0)
	var untouched := b.enemy_points(1)
	check(full == T.enemy_strategy_points(victim.id, victim.level, victim.intelligence) and full > 6, "取消按章截断敌将谋略点")
	check(db.tactic(0x6C) == null and not victim.tactic_ids.has(0x6C), "移除心乱计及敌方选招")
	b.allied_tactic_ids = [0x6C]
	victim.tactic_ids = [0x6C]
	for side in [0, 1]:
		var rejected = cast(b, side, 0x6C, 0)
		check(rejected.events[0].failed and b.allied_sp == 208 and b.enemy_points(0) == full
				and b.enemy_points(1) == untouched and b.enemy_sp == full + untouched, "失效指令不扣点 %d" % side)
	check(b.plan_enemy_round()[0].kind != K.TACTIC, "敌军跳过失效的计策编号")
	other.tactic_ids = [5]
	cast(b, 1, 5, 0, 1)
	check(b.last_tactic_id == 5 and b.enemy_points(1) == untouched, "同伴仍可正常出招")


func check_planning():
	var ward = equipped(170, L.DUNJIA_BOOK)
	var brace = equipped(169, L.BROCADE_BRACER)
	var jade = equipped(168, L.JADE_GUI)
	var auto = equipped(157, L.QINGNANG_BOOK)
	var heal = equipped(213, L.QINGLING_BOOK)
	var b := fight([ward, brace, jade, auto, heal], [guard(0x88), guard(0x97), guard(0x0D), guard(0x65), guard(0xCB)])
	var plan := BattleEnemyAi.EnemyRoundPlan.new(b)
	for id in [0x16, 0x17, 0x1A, 0x66, 0x67]:
		check(BattleEnemyAi.score_opponent_tactic(b, 0, 0, db.tactic(id), plan) == 0, "不对天书浪费控制计")
	check(BattleEnemyAi.score_opponent_tactic(b, 0, 3, db.tactic(0x1A), plan) == 0, "暗杀避开待复归的青囊书")
	var amount := BattleEnemyAi.expected_tactic_damage(b, b.enemies[0], jade, db.tactic(5), 1, jade.soldiers)
	jade.accessory = 0
	var plain := BattleEnemyAi.expected_tactic_damage(b, b.enemies[0], jade, db.tactic(5), 1, jade.soldiers)
	jade.accessory = L.JADE_GUI
	check(amount == roundi(plain * 0.90), "AI 按玉圭实际减伤预估")
	var regen = b.enemies[2]
	regen.soldiers -= 1
	check(BattleEnemyAi.healing_value(b, plan, regen, regen.soldiers, 5000) == 0, "太平清领道足以回满时不补兵")
	b.enemies[3].soldiers = 0
	check(BattleEnemyAi.score_friendly_tactic(b, 0, 3, db.tactic(T.REVIVAL), plan) == 0, "青囊书待复归时不招魂")
	b.enemies[1].soldiers = 1
	b.enemies[4].soldiers = 0
	b.effects[1].tactic_immunity = 1
	var before := b.random_state
	var actions = b.plan_enemy_round()
	check(b.random_state == before, "计划不推进战斗随机数")
	check(actions.filter(func(cmd): return cmd.kind == K.TACTIC and cmd.data_id == 0x19).size() == 1, "封策后安排一人解策")
	b.effects[1].tactic_immunity = 0
	b.enemies[0].tactic_ids = [14, T.REVIVAL]
	b.enemies[1].tactic_ids = [14, T.REVIVAL]
	b.effects[0].physical_immunity = 1
	actions = b.plan_enemy_round()
	check(actions.any(func(cmd): return cmd.kind == K.TACTIC and cmd.data_id == T.REVIVAL and cmd.target_index == 4), "分工救起阵亡队友")
	check(actions.any(func(cmd): return cmd.kind == K.TACTIC and cmd.data_id == 14 and cmd.target_index == 1), "分工治疗濒危智将")
	b.enemies[0].tactic_ids = [0x16, 0x17, 5]
	b.enemies[1].tactic_ids = [0x16, 0x17, 5]
	b.effects[0].tactic_reflections.append(1)
	actions = b.plan_enemy_round()
	check(actions.filter(func(cmd): return cmd.kind == K.TACTIC and BattleEnemyAi.is_control(cmd.data_id)).size() <= 1, "同队避免重复控制")
	for cmd in actions:
		if cmd.kind == K.TACTIC and cmd.data_id in [0x16, 0x17]:
			check(cmd.target_index not in [0, 1], "控制避开天书和反弹")
	# 原先的治疗目标已经被同伴补满，保留治疗分工，避免超出本轮控制次数。
	b.enemies[0].tactic_ids = [14, 0x17, 5]
	b.enemies[2].soldiers = b.enemies[2].max_soldiers
	var replacement = BattleEnemyAi.recheck_target(b, 0, C.tactic(14, 2))
	check(replacement.kind == K.TACTIC and replacement.data_id == 14 and replacement.target_index == 1, "转救其他濒危同伴")
	b.enemies[1].soldiers = b.enemies[1].max_soldiers
	replacement = BattleEnemyAi.recheck_target(b, 0, C.tactic(14, 2))
	check(replacement.kind in [K.ATTACK, K.DEFEND], "没有伤员时不改用其他计策")
	# 晚于计划施加的策返仍然生效。
	var committed = C.tactic(5, 1)
	check(BattleEnemyAi.recheck_target(b, 0, committed) == committed, "不预判玩家新施加的策返")
