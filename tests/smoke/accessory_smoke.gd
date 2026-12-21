extends SceneTree

const PER_MILLE := BattleOfficerLoot.PARTS_PER_MILLE
const PER_POINT := BattleOfficerLoot.PARTS_PER_POINT
const SEAL_RANGE := BattleOfficerLoot.SEAL_RANGE

class StrikeRolls extends BattleEngine:
	var rolls := []

	func next(limit: int) -> int:
		var value: int = rolls.pop_front()
		assert(value >= 0 and value < limit)
		return value

	func strike(side: int, hit: int, critical: int):
		var victim = units(side ^ 1)[0]
		victim.soldiers = victim.max_soldiers
		rolls = [hit, critical, 7]
		var turn := BattleEngine.Turn.new()
		turn.side = side
		turn.command = BattleTypes.BattleCommand.attack(0)
		var result := BattleTypes.BattleRoundResult.new()
		attack(result, turn, side ^ 1, 0, false)
		return result.events[0]

class Rolls:
	var outcome := BattleTypes.BattleOutcome.VICTORY
	var allies := []
	var enemies := []
	var chapter := 4
	var formation_level := 1
	var is_fixed_battle := false
	var fixed_battle_id := -1
	var roll_range := 1000
	var value := 0
	var slot_roll := 0
	var accessory_roll := 0
	var accessory_range := 0

	func units(side: int) -> Array:
		return allies if side == 0 else enemies

	func can_command_officer(_side: int, index: int) -> bool:
		return enemies[index].is_alive

	func next(limit: int) -> int:
		if limit <= 5: # 选择持有者或装备部位
			return slot_roll % limit
		if limit != roll_range and roll_range in [256, SEAL_RANGE]:
			accessory_range = limit
			return accessory_roll
		assert(limit == roll_range)
		return value

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func loot_counts(rolls: Rolls) -> Dictionary:
	var counts := {}
	for roll in rolls.roll_range:
		rolls.value = roll
		var id: int = BattleOfficerLoot.roll_officer_loot(rolls)[0]
		counts[id] = counts.get(id, 0) + 1
	return counts

func check_chapter_balance(db) -> void:
	var rolls := Rolls.new()
	rolls.roll_range = 256
	var cao = BattleLoadout.from_character(db, 0x76, 1, true)
	cao.soldiers = 0
	rolls.enemies = [cao]
	rolls.chapter = 1
	check(not loot_counts(rolls).has(cao.weapon), "超出基准 2.5 倍的随机名器不能提前掉落")
	rolls.chapter = 8
	check(cao.weapon == 0x311 and cao.strikes_twice and loot_counts(rolls).get(cao.weapon) == 16,
			"魏地曹休的铜雀弓按两击计，掉率 16/256")
	var ang = BattleLoadout.from_character(db, 0x74, 1, true)
	ang.soldiers = 0
	rolls.enemies = [ang]
	check(ang.weapon == 0x276 and loot_counts(rolls).get(ang.weapon) == 16, "魏地曹昂的轩辕剑掉率 16/256")
	var wen = BattleLoadout.from_character(db, 0x2D, 1, true)
	wen.soldiers = 0
	rolls.chapter = 4
	rolls.enemies = [wen]
	check(loot_counts(rolls).get(wen.weapon) == 16, "文丑的盘龙枪进入普通装备池也要折减")
	rolls.slot_roll = 1
	check(loot_counts(rolls).get(wen.armor) == 32, "同一持有者的护甲不因武器强而降率")

	var state := GameState.new_game(true)
	var ally = BattleLoadout.from_party(db, state, state.party[0])
	var soldier = BattleLoadout.from_character(db, 4, 1, true)
	BattleLoadout.equip_veteran(db, soldier, 3, 4)
	check(soldier.strikes_twice and BattleOfficerLoot.weapon_weight(3, soldier) == 2, "钢弓按两次攻击定档")
	soldier.soldiers = 0
	var fight := BattleEngine.new([ally], [soldier])
	fight.chapter = 3
	fight.update_outcome()
	for level in [14, 15, 16, 30]:
		fight.formation_level = level
		var weapons := 0
		var shields := 0
		# 覆盖首抽 2 种、次抽 4 种的全部组合各 64 次。
		for seed in range(512, 1024):
			fight.random_state = seed
			var reward := fight.roll_officer_loot()
			weapons += int(reward == [soldier.weapon, soldier])
			shields += int(reward == [soldier.shield, soldier])
		check(weapons == mini(256, 128 + (level - 14) * 64) and weapons + shields == 512, "精锐武器与盾牌随练兵调整 LV%d" % level)
	check(BattleOfficerLoot.veteran_weight(1, soldier, 50) == 0, "练兵不能解除过强武器的限制")
	var equipped := []
	for id in [0xA8, 0xA9, 0xAA, 10, 11]:
		var officer = BattleLoadout.from_character(db, id)
		officer.shield = soldier.shield
		BattleLoadout.apply_equipment(db, officer)
		equipped.append(officer)
	for size in [4, 5]:
		fight = BattleEngine.new(equipped.slice(0, size), [soldier])
		fight.chapter = 3
		for level in [14, 16]:
			fight.formation_level = level
			fight.random_state = 1 # 首次抽取为盾
			var prefer_weapon: bool = size == 5 and level == 16
			var expected: int = soldier.weapon if prefer_weapon else soldier.shield
			check(fight.roll_officer_loot() == [expected, soldier], "仅五人同盾且武器恢复正常掉率时转出武器")

	for item in BattleOfficerLoot.ACCESSORY_RATES:
		var previous := 0
		for chapter in range(1, 9):
			var rate := BattleOfficerLoot.accessory_rate(chapter, item)
			check(rate >= previous and rate <= BattleOfficerLoot.ACCESSORY_RATES[item], "饰品随章节恢复 " + db.item(item).name)
			var sealed := BattleOfficerLoot.accessory_rate(chapter, item, true)
			check(sealed == (mini(1000, rate + 200) if rate > 0 else 0), "佩印后饰品千分率 " + db.item(item).name)
			previous = rate
	check(BattleOfficerLoot.accessory_rate(1, OfficerLoot.QINGLING_BOOK) == 5
			and BattleOfficerLoot.accessory_rate(2, OfficerLoot.FAQIU_SEAL) == 40
			and BattleOfficerLoot.accessory_rate(4, OfficerLoot.JADE_GUI) == 48
			and BattleOfficerLoot.accessory_rate(5, OfficerLoot.TIGER_TALLY) == 30, "前五章饰品实际千分率")
	print("Chapter balance checked: named weapons, ordinary equipment, veterans and accessories")

func check_repeatable_drops(db) -> void:
	var rolls := Rolls.new()
	rolls.roll_range = 256
	var repeatable := 0
	for id in OfficerLoot.ACCESSORIES:
		var enemy = BattleLoadout.from_character(db, id, 1, true)
		rolls.chapter = db.character(id).chapter
		if not EncounterRules.candidate_ids(db, rolls.chapter).has(id):
			continue
		repeatable += 1
		enemy.soldiers = 0
		rolls.enemies = [enemy]
		# 强制饰品命中，遍历装备、名器、智复丹和空档，验证同一人只能出一件。
		var free := 0
		# 12 能均分给 1～4 个部位。越级武器与同一人身上的防具概率不同。
		for slot in 12:
			rolls.slot_roll = slot
			for i in 256:
				rolls.value = i
				var rewards := BattleOfficerLoot.roll_rewards(rolls)
				check(rewards.size() == 1 and rewards[0][1] == enemy, enemy.name + " 单掉落")
				if rewards == [[enemy.accessory, enemy]]:
					free += 1
		check(free > 0 and free < 256 * 12 and rolls.accessory_range * 12 == free * PER_POINT, enemy.name + " 饰品概率")
	check(repeatable == 13, "可重复遇到的饰品持有者")

	var liu = BattleLoadout.from_character(db, 0x35, 1, true)
	var jin = BattleLoadout.from_character(db, 0x3E, 1, true)
	liu.soldiers = 0
	jin.soldiers = 0
	rolls.chapter = 5
	rolls.slot_roll = 0
	rolls.enemies = [liu, jin]
	rolls.value = OfficerLoot.DROP_THRESHOLD
	check(BattleOfficerLoot.roll_rewards(rolls) == [[liu.weapon, liu], [jin.accessory, jin]], "不同武将各掉一件")
	check(rolls.accessory_range == (256 - 16 - 10) * PER_POINT, "金旋分到 16 点防具、10 点宵练剑，剩余判定虎符")
	print("Repeatable single drops=", repeatable)

func check_han_xuan(db, setup) -> void:
	var rolls := Rolls.new()
	rolls.chapter = 5
	rolls.is_fixed_battle = true
	rolls.fixed_battle_id = 0x1F
	rolls.enemies = GameBattle.build_garrison(setup, db.data.battles[0x1F])
	var han = rolls.enemies.filter(func(unit): return unit.id == 0x40)[0]
	check(han.weapon == 0x302 and han.accessory == OfficerLoot.TIGER_TALLY, "韩玄仍装备胜邪剑和虎符")
	for unit in rolls.enemies:
		unit.soldiers = 0
	var ally = BattleLoadout.from_party(db, setup.state, setup.state.party[0])
	ally.accessory = OfficerLoot.FAQIU_SEAL
	rolls.allies = [ally]
	rolls.roll_range = SEAL_RANGE
	rolls.accessory_roll = 999
	for outcome in [BattleTypes.BattleOutcome.ONGOING, BattleTypes.BattleOutcome.ESCAPED, BattleTypes.BattleOutcome.DEFEAT]:
		rolls.outcome = outcome
		check(BattleOfficerLoot.roll_rewards(rolls).is_empty(), "韩玄战未胜不发虎符")
	rolls.outcome = BattleTypes.BattleOutcome.VICTORY
	check(BattleOfficerLoot.roll_rewards(rolls) == [[OfficerLoot.TIGER_TALLY, han]], "佩发丘印仍只得一枚虎符")
	han.has_fled = true
	check(BattleOfficerLoot.roll_rewards(rolls).is_empty(), "韩玄逃走不发虎符")

	rolls.is_fixed_battle = false
	rolls.allies = []
	rolls.roll_range = 256
	han = BattleLoadout.from_character(db, 0x40, 1, true)
	han.soldiers = 0
	rolls.enemies = [han]
	check(loot_counts(rolls).get(0x302) == 10, "野战韩玄仍按 10/256 掉胜邪剑")
	rolls.value = 255
	rolls.accessory_roll = 30 * PER_MILLE - 1
	check(BattleOfficerLoot.roll_rewards(rolls) == [[OfficerLoot.TIGER_TALLY, han]], "野战韩玄虎符 3%")
	rolls.accessory_roll += 1
	check(BattleOfficerLoot.roll_rewards(rolls).is_empty(), "野战韩玄虎符上界")
	rolls.allies = [ally]
	rolls.roll_range = SEAL_RANGE
	rolls.value = SEAL_RANGE - 1
	rolls.accessory_roll = 230 * PER_MILLE - 1
	check(BattleOfficerLoot.roll_rewards(rolls) == [[OfficerLoot.TIGER_TALLY, han]], "佩印野战虎符 3% → 23%")
	rolls.accessory_roll += 1
	check(BattleOfficerLoot.roll_rewards(rolls).is_empty(), "佩印野战虎符上界")

func check_yan_liang(db, setup) -> void:
	var spear := OfficerLoot.CRITICAL_SPEAR
	var tally := OfficerLoot.BENHU_TALLY
	var yan = BattleLoadout.from_character(db, 0x2C, 1, true)
	check(EncounterRules.candidate_ids(db, 4).has(yan.id) and yan.weapon == spear and yan.accessory == tally, "颜良野战配装")
	check(db.item(tally).name == "贲虎符" and db.item(spear).price == 40000, "贲虎符与原会心枪")
	for id in [0x15, 0x48]:
		var guards := GameBattle.build_garrison(setup, db.data.battles[id])
		var guard = guards[1 if id == 0x15 else 3]
		check(guard.id == yan.id and guard.weapon == spear and guard.attack == 200 and guard.accessory == tally, "颜良守关配装")
	var state := GameState.new_game(true)
	check(state.recruit(yan.id, db)[0], "招降颜良")
	var recruit = state.member(yan.id)
	check(recruit.can_equip(spear) and not recruit.holds(spear) and not recruit.holds(tally), "颜良用枪，招降不赠战利品")
	recruit.weapon = 0x22C
	var legacy = SaveStore._deserialize(JSON.stringify(SaveStore._to_dict(state))).member(yan.id)
	check(legacy.weapon == 0 and legacy.equipment_bag.has(0x22C) and db.item(0x22C).name == "断岳刀", "旧档断岳刀转备用")

	var member = state.member(0xAA)
	for item in [OfficerLoot.TIGER_TALLY, tally, spear]:
		check(member.add_item(item), "张飞收到装备")
	for gear in [OfficerLoot.TIGER_TALLY, tally]:
		check(member.toggle_equipment(OfficerInventory.SPARES + member.equipment_bag.find(gear)), "张飞换符")
		var total := 1280 if gear == tally else 256
		for use_spear in [false, true]:
			if use_spear:
				check(member.toggle_equipment(OfficerInventory.SPARES + member.equipment_bag.find(spear)), "张飞换枪")
			var ally = BattleLoadout.from_party(db, state, member)
			var fight := StrikeRolls.new([ally], [yan])
			for formation in [0, FormationRules.FormationId.BACKWATER]:
				fight.formations[0].id = formation
				var hits := 0
				for i in total:
					hits += int(fight.strike(0, 160, i).critical)
				var enhanced: bool = use_spear or formation != 0
				var expected := (1280 if enhanced else 1104) if gear == tally else (54 if enhanced else 16)
				check(hits == expected, "奋战概率 %d/%d 兵器 %X 饰品 %X 阵 %d" % [hits, total, ally.weapon, gear, formation])
			if use_spear:
				check(member.toggle_equipment(OfficerInventory.SPARES + member.equipment_bag.find(0x113)), "换回铜枪")
	var saved = SaveStore._deserialize(JSON.stringify(SaveStore._to_dict(state)))
	check(saved.member(0xAA).accessory == tally, "贲虎符存档")
	var defender = BattleLoadout.from_party(db, state, member)
	yan.soldiers = yan.max_soldiers
	var battle := StrikeRolls.new([defender], [yan])
	var strikes := 0
	for roll in 1280:
		strikes += int(battle.strike(1, 8, roll).critical)
	check(strikes == 1280 and battle.strike(1, 7, 0).physical_miss, "颜良命中必奋战，仍会落空")
	battle.effects[0].physical_immunity = 1
	check(not battle.strike(1, 160, 0).critical, "贲虎符不能绕过击免")

	yan.soldiers = 0
	var rolls := Rolls.new()
	rolls.enemies = [yan]
	for boosted in [false, true]:
		if boosted:
			defender.accessory = OfficerLoot.FAQIU_SEAL
			rolls.allies = [defender]
		rolls.roll_range = SEAL_RANGE if boosted else 256
		var counts := loot_counts(rolls)
		check(counts.get(spear) == (8400 if boosted else 16) and not counts.has(tally), "会心枪 6.25%，佩印 26.25%")
		rolls.value = rolls.roll_range - 1
		rolls.accessory_roll = (210 if boosted else 10) * PER_MILLE - 1
		var available := 4125 * PER_MILLE / 10 if boosted else 208 * PER_POINT
		check(BattleOfficerLoot.roll_rewards(rolls) == [[tally, yan]] and rolls.accessory_range == available,
				"贲虎符实际掉率 1%，佩印 21%")
		rolls.accessory_roll += 1
		check(BattleOfficerLoot.roll_rewards(rolls).is_empty(), "贲虎符概率上界")
	var guards := GameBattle.build_garrison(setup, db.data.battles[0x15])
	for guard in guards:
		guard.soldiers = 0
	rolls.is_fixed_battle = true
	rolls.fixed_battle_id = 0x15
	rolls.allies = []
	rolls.enemies = guards
	rolls.roll_range = 256
	rolls.value = 104
	rolls.accessory_roll = 0
	check(BattleOfficerLoot.roll_rewards(rolls) == [[spear, guards[1]]], "许攸战颜良出枪时不再出符")
	rolls.value = 120
	check(BattleOfficerLoot.roll_rewards(rolls) == [[tally, guards[1]]], "许攸战颜良不出枪时可出符")
	print("颜良命中奋战=", strikes, "/1280")

func check_faqiu_seal(db, setup) -> void:
	var seal := OfficerLoot.FAQIU_SEAL
	var guards := GameBattle.build_garrison(setup, db.data.battles[0x0D])
	var jia = guards[2]
	check(jia.id == 0x1A and jia.accessory == seal and EncounterRules.candidate_ids(db, 2).has(jia.id), "贾诩守关和野战")
	check(db.item(seal).name == "发丘印" and ItemDetails.gear_power(db.item(seal)) == "全队掉率+20个百分点"
			and ItemDetails.effects(seal).has("加20个百分点"), "发丘印说明")
	var state := GameState.new_game()
	var member = state.party[0]
	var rolls := Rolls.new()
	jia.soldiers = 0
	rolls.enemies = [jia]
	rolls.chapter = 2
	rolls.value = 39
	var extra := BattleOfficerLoot.roll_accessories(rolls)
	check(extra == [[seal, jia]] and state.give_item(extra[0][0]), "发丘印入包")
	rolls.allies = [BattleLoadout.from_party(db, state, member)]
	rolls.value = 40
	check(BattleOfficerLoot.roll_accessories(rolls).is_empty(), "敌方佩戴或我方备用不加成")
	check(member.toggle_equipment(OfficerInventory.SPARES + member.equipment_bag.find(seal)), "装备发丘印")
	var saved = SaveStore._deserialize(JSON.stringify(SaveStore._to_dict(state)))
	check(saved.validate() and saved.party[0].accessory == seal, "发丘印存档")
	rolls.allies.append(BattleLoadout.from_party(db, saved, saved.party[0]))
	rolls.value = 239
	check(BattleOfficerLoot.roll_accessories(rolls) == [[seal, jia]], "佩印贾诩掉率 4% → 24%")
	rolls.value = 240
	check(BattleOfficerLoot.roll_accessories(rolls).is_empty(), "贾诩发丘印 24% 上界")
	var fan = BattleLoadout.from_character(db, 0x66, 1, true, 0, 0x2B)
	fan.soldiers = 0
	rolls.enemies = [fan]
	rolls.chapter = 7
	for copies in [1, 2]:
		if copies == 2:
			rolls.allies[0].accessory = seal
		var hits := 0
		for i in rolls.roll_range:
			rolls.value = i
			hits += BattleOfficerLoot.roll_accessories(rolls).size()
		check(hits == 250, "发丘印 %d 枚，白羽扇掉率 25%%" % copies)
	rolls.is_fixed_battle = true
	rolls.fixed_battle_id = 0x2B
	rolls.roll_range = SEAL_RANGE
	check(loot_counts(rolls) == {0x266: 14400, 0: 17600}, "荡寇刀 25% → 45%")
	rolls.value = 14399
	check(BattleOfficerLoot.roll_rewards(rolls) == [[fan.weapon, fan]], "佩印周瑜出刀时不出扇")
	rolls.value = 14400
	rolls.accessory_roll = 250 * PER_MILLE - 1
	check(BattleOfficerLoot.roll_rewards(rolls) == [[fan.accessory, fan]] and rolls.accessory_range == 550 * PER_MILLE,
			"佩印周瑜未出刀时按 25/55 出扇")
	rolls.accessory_roll = 250 * PER_MILLE
	check(BattleOfficerLoot.roll_rewards(rolls).is_empty(), "佩印周瑜仍可无掉落")
	rolls.fixed_battle_id = 0x0D
	rolls.chapter = 2
	guards[0].soldiers = 0
	rolls.enemies = guards
	check(loot_counts(rolls) == {0x30F: SEAL_RANGE}, "董卓必掉不变")
	rolls.accessory_roll = 0
	check(BattleOfficerLoot.roll_rewards(rolls) == [[0x30F, guards[0]], [seal, jia]], "董卓项羽刀与贾诩发丘印可同场获得")
	rolls.is_fixed_battle = false
	rolls.chapter = 5
	var enemy = BattleLoadout.from_character(db, 0x40, 1, true)
	enemy.soldiers = 0
	enemy.intelligence = 200
	rolls.enemies = [enemy]
	var counts := loot_counts(rolls)
	check(counts.get(enemy.weapon) == 7650 and counts.get(SupplementalItems.TACTICS_PILL) == 7400
			and counts.get(0) == 7360, "同一人合计超限时为虎符留足 23%，保留胜邪剑和智复丹加成")
	rolls.value = SEAL_RANGE - 1
	check(BattleOfficerLoot.roll_rewards(rolls) == [[enemy.accessory, enemy]], "仅剩虎符区间时必出虎符")
	rolls.chapter = 1
	var soldier := BattleTypes.BattleUnit.new()
	soldier.id = 4
	soldier.shield = 0x132
	rolls.enemies = [soldier]
	check(loot_counts(rolls) == {0x132: 22800, 0: 9200}, "黄巾皮盾额外 38.75%，普通装备 32.5%")
	var cao = BattleLoadout.from_character(db, 0x76, 1, true)
	cao.soldiers = 0
	rolls.enemies = [cao]
	rolls.value = 0
	check(BattleOfficerLoot.roll_officer_loot(rolls)[0] != cao.weapon, "发丘印不解锁本章掉率为零的铜雀弓")
	# 同类名器只加一次，两个持有者各占一半。另一个人的饰品仍可同场结算。
	var liu = BattleLoadout.from_character(db, 0x35, 1, true)
	var jin = BattleLoadout.from_character(db, 0x3E, 1, true)
	liu.soldiers = 0
	jin.soldiers = 0
	rolls.chapter = 5
	rolls.enemies = [liu, jin]
	for index in 2:
		var holder = rolls.enemies[index]
		var other = rolls.enemies[1 - index]
		rolls.slot_roll = index
		rolls.value = 10149 if index == 0 else 8899
		check(BattleOfficerLoot.roll_rewards(rolls) == [[holder.weapon, holder], [other.accessory, other]],
				"佩印同场各得一件 " + holder.name)
		rolls.value += 1
		check(BattleOfficerLoot.roll_officer_loot(rolls)[0] != holder.weapon, "名器只加一次 " + holder.name)

func check_white_feather_fan(db, setup) -> void:
	var fan := OfficerLoot.WHITE_FEATHER_FAN
	var item = db.item(fan)
	check(item.name == "白羽扇" and ItemDetails.gear_power(item) == "计伤加10%", "fan description")
	var state := GameState.new_game()
	var member = state.party[0]
	var ally = BattleLoadout.from_party(db, state, member)
	var guards := GameBattle.build_garrison(setup, db.data.battles[0x2B])
	var zhou = guards[0]
	check(zhou.id == 0x66 and zhou.accessory == fan, "Zhou Yu loadout")
	var siege := BattleEngine.new([ally], guards)
	siege.fixed_battle_id = 0x2B
	siege.chapter = 7
	siege.is_fixed_battle = true
	check(siege.adjusted_tactic_damage(db.tactic(1), zhou, ally, 0, 1000) == 1100, "enemy fan")
	for enemy in guards:
		enemy.soldiers = 0
	check(BattleOfficerLoot.roll_accessories(siege).is_empty(), "no fan before victory")
	siege.update_outcome()
	var outcomes := {}
	for seed in range(1, 1025):
		siege.random_state = seed
		var rewards := BattleOfficerLoot.roll_rewards(siege)
		check(rewards.size() <= 1 and (rewards.is_empty() or rewards[0][1] == zhou), "周瑜攻城单掉落")
		var dropped: int = 0 if rewards.is_empty() else rewards[0][0]
		outcomes[dropped] = true
		if dropped == fan and not state.has_item(fan):
			check(state.give_item(fan), "receive fan")
	check(outcomes.size() == 3 and outcomes.has_all([0, 0x266, fan]), "无掉落、荡寇刀、白羽扇三选一")
	member.accessory = OfficerLoot.TAIPING_ART
	check(member.toggle_equipment(OfficerInventory.SPARES + member.equipment_bag.find(fan)), "equip fan")
	var saved := GameState.from_dict(state.to_dict())
	member = saved.party[0]
	check(member.accessory == fan and saved.equipment_bag.has(OfficerLoot.TAIPING_ART), "save fan")
	var caster = BattleLoadout.from_party(db, state, member)
	var fight := BattleEngine.new([caster], [ally])
	check(fight.adjusted_tactic_damage(db.tactic(SanguowaiTactics.TRAP), caster, ally, 1, 1000) == 1100, "fan trap")
	ally.accessory = OfficerLoot.JADE_GUI
	fight.battle_terrain = BattleBackdrop.BackdropTerrain.FOREST
	check(fight.adjusted_tactic_damage(db.tactic(1), caster, ally, 1, 1000) == 1287, "fan + forest + jade")

func check_story_prizes(db, setup) -> void:
	var rolls := Rolls.new()
	rolls.roll_range = 256
	rolls.is_fixed_battle = true
	# 只留目标一人，强制饰品命中，遍历全套装备和药品区间。
	var expected := {
		0: [0x0E, OfficerLoot.QINGLING_BOOK], 1: [0x0D, OfficerLoot.QINGLING_BOOK],
		2: [0x0C, OfficerLoot.TAIPING_ART], 3: [0x0D, 0x310], 5: [0x0D, 0x310],
		0x1A: [0x26, 0x226], 0x1B: [0xC7, OfficerLoot.TIGER_TALLY],
		0x36: [0x57, 0x257], 0x39: [0x71, 0x271], 0x3E: [0x88, OfficerLoot.DUNJIA_BOOK],
		0x4B: [0x9D, OfficerLoot.DUNJIA_BOOK, 0x29B], 0x4E: [0x88, 0x288],
	}
	for id in expected:
		var prize: Array = expected[id]
		var unit = BattleLoadout.from_character(db, prize[0], 1, true, 0, id)
		unit.soldiers = 0
		rolls.chapter = db.character(unit.id).chapter
		rolls.fixed_battle_id = id
		rolls.enemies = [unit]
		var seen := {}
		for i in 256:
			rolls.value = i
			var drops := BattleOfficerLoot.roll_rewards(rolls)
			if drops.size() != 1 or drops[0][1] != unit or not prize.slice(1).has(drops[0][0]):
				check(false, "%02X %s 只掉一件珍品，判定值 %d" % [id, unit.name, i])
				break
			seen[drops[0][0]] = true
		check(seen.has_all(prize.slice(1)), "珍品均可取得 " + unit.name)
	for id in OfficerLoot.JADE_GARRISONS:
		var holder: int = OfficerLoot.JADE_GARRISONS[id]
		var guards := GameBattle.build_garrison(setup, db.data.battles[id])
		var slot := guards.find_custom(func(u): return u.id == holder)
		check(slot >= 0 and guards[slot].accessory == OfficerLoot.JADE_GUI, "玉圭实际佩戴 %02X" % id)
		if slot < 0:
			continue
		var unit = guards[slot]
		unit.soldiers = 0
		rolls.fixed_battle_id = id
		rolls.enemies = [unit]
		rolls.value = 255
		check(BattleOfficerLoot.roll_rewards(rolls) == [[OfficerLoot.JADE_GUI, unit]], "可获得玉圭 " + unit.name)
		check(OfficerLoot.enemy_accessory(holder) == 0, "野战不加玉圭 " + unit.name)
		unit.has_fled = true
		check(BattleOfficerLoot.roll_rewards(rolls).is_empty(), "逃走不掉玉圭")

	var ally = BattleLoadout.from_party(db, setup.state, setup.state.party[0])
	var front := BattleEngine.new([ally], GameBattle.build_garrison(setup, db.data.battles[0x46]))
	front.is_fixed_battle = true
	front.fixed_battle_id = 0x46
	for enemy in front.enemies:
		enemy.soldiers = 0
	front.update_outcome()
	check(BattleOfficerLoot.roll_rewards(front).is_empty(), "陈留前阵不发奖励")
	var rear := BattleEngine.new([ally], GameBattle.build_garrison(setup, db.data.battles[0x47]))
	rear.is_fixed_battle = true
	rear.fixed_battle_id = 0x47
	rear.previous_wave_loot = BattleOfficerLoot.previous_wave_reward(front, 0x47)
	var zhao = front.enemies[1]
	check(zhao.id == 0x8D and zhao.weapon == 0x276 and rear.enemies[0].weapon == 0x288, "司马昭用轩辕，司马懿用狼顾")
	for outcome in [BattleTypes.BattleOutcome.ONGOING, BattleTypes.BattleOutcome.ESCAPED, BattleTypes.BattleOutcome.DEFEAT]:
		rear.outcome = outcome
		check(BattleOfficerLoot.roll_rewards(rear).is_empty(), "后阵未胜不发轩辕剑")
	for enemy in rear.enemies:
		enemy.soldiers = 0
	rear.outcome = BattleTypes.BattleOutcome.VICTORY
	check(BattleOfficerLoot.roll_rewards(rear).has([0x276, zhao]), "连战告捷后取得司马昭的轩辕剑")
	check(BattleOfficerLoot.previous_wave_reward(front, 0x36) == [0, null], "不串到其他战斗")
	zhao.has_fled = true
	check(BattleOfficerLoot.previous_wave_reward(front, 0x47) == [0, null], "持有人逃走则无剑")
	print("Story prizes=", expected.size(), " jade=", OfficerLoot.JADE_GARRISONS.size(), " chained reward checked")

func check_tiger_tally_growth(db) -> void:
	var state := GameState.new_game(true)
	state.campaign_cleared = true
	state.level = 65
	state.recruit(0xD7, db)
	var zhao = state.member(0xD7)
	check(zhao.base_soldiers == 66_853, "通关后历练65赵云基础兵力")
	# 使用旧存档的大兵力继续验证超过 65535 的换装和读档兼容性。
	zhao.maximum_soldiers = 69340
	zhao.soldiers = 69340
	check(BattleLoadout.troop_limit(54614, OfficerLoot.TIGER_TALLY) == 65536
			and BattleLoadout.troop_limit(54614, OfficerLoot.TIGER_TALLY, true) == 54614,
			"跨越旧上限时我方按比例取整，敌方保持原兵力")
	zhao.add_item(OfficerLoot.TIGER_TALLY)
	var index: int = OfficerInventory.SPARES + zhao.equipment_bag.size() - 1
	var app := {"state": state, "database": db}
	var panel := FieldEquipmentView.new(app, zhao)
	panel.preview(app, zhao, index)
	check(panel.projected[0] == 83208 and zhao.soldiers == 69340, "虎符预览超过65535且不改变实兵")
	check(zhao.toggle_equipment(index) and zhao.soldiers == 83208, "满兵佩戴虎符仍为满兵")
	var unit = BattleLoadout.from_party(db, state, zhao)
	check(unit.max_soldiers == 83208 and unit.soldiers == 83208, "虎符战斗兵力与预览一致")
	var old: Dictionary = zhao.to_dict()
	old.erase("equippedMaximumSoldiers")
	for current in [65535, 21845, 0]:
		old["soldiers"] = current
		var migrated := GameState.PartyMember.from_dict(old)
		check(migrated.soldiers == current * 83208 / 65535, "旧档虎符按比例恢复 %d" % current)
	zhao.soldiers = 65535
	var saved = SaveStore._deserialize(JSON.stringify(SaveStore._to_dict(state)))
	zhao = saved.member(0xD7)
	check(zhao.soldiers == 65535 and zhao.maximum_soldiers == 83208, "新档伤兵不重复补偿")
	zhao.soldiers = 41604
	check(zhao.toggle_equipment(OfficerInventory.WORN + 4) and zhao.soldiers == 34670
			and zhao.maximum_soldiers == 69340, "卸下虎符保留半兵")
	NostalgicOfficer.restore_party_caps(saved, db)
	check(zhao.maximum_soldiers == 66_853 and zhao.soldiers == 33_427, "旧档换算到新兵力并保留伤兵比例")
	zhao.accessory = OfficerLoot.TIGER_TALLY
	zhao.soldiers = zhao.maximum_soldiers / 2
	LevelUpRules.apply_maximums(saved, LevelUpRules.project(db, saved, 76))
	check(zhao.maximum_soldiers == 103_501 and zhao.soldiers == 103_501 - 40_112, "虎符按新历练增加兵力并保留伤兵")


func _initialize() -> void:
	var db = RomDatabase.load_data()
	var rolls := Rolls.new()
	var setup := {"database": db, "state": GameState.new_game(true)}
	check_tiger_tally_growth(db)
	check_chapter_balance(db)
	check_repeatable_drops(db)
	check_han_xuan(db, setup)
	check_story_prizes(db, setup)
	check_yan_liang(db, setup)
	check_faqiu_seal(db, setup)
	check_white_feather_fan(db, setup)
	var encounters := {}
	for record in db.data.battles:
		for guard in GameBattle.build_garrison(setup, record):
			if OfficerLoot.ACCESSORIES.has(guard.id):
				check(guard.accessory == OfficerLoot.ACCESSORIES[guard.id], guard.name)
				encounters[guard.id] = encounters.get(guard.id, 0) + 1
	for id in OfficerLoot.ACCESSORIES:
		var enemy = BattleLoadout.from_character(db, id, 1, true)
		var item: int = OfficerLoot.ACCESSORIES[id]
		check(enemy.accessory == item and FieldInventoryRules.equipment_group(item) == 4, enemy.name)
		# 曹操没有实际出场章节，按第八章的魏军配装检查。
		rolls.chapter = 8 if id == 0x70 else db.character(id).chapter
		rolls.enemies = [enemy]
		rolls.value = 0
		check(BattleOfficerLoot.roll_accessories(rolls).is_empty(), "alive")
		enemy.soldiers = 0
		var count := 0
		for i in 1000:
			rolls.value = i
			count += BattleOfficerLoot.roll_accessories(rolls).size()
		var field := EncounterRules.candidate_ids(db, db.character(id).chapter).has(id)
		if field or (db.character(id).recruit_enabled != 0 and encounters.has(id)):
			check(count < 1000, "repeatable accessory must roll " + enemy.name)
		if item == OfficerLoot.WHITE_FEATHER_FAN:
			check(field and count == 50, "Zhou Yu field drop 5%")
		if id != 0x70: # 曹操仅预置配装，现有守军和初始野战表中均不出场。
			check(field or encounters.has(id), "missing " + enemy.name)
		if item == OfficerLoot.TIGER_TALLY:
			check(count == 30, "韩玄攻城以外虎符基础掉率 3% " + enemy.name)
			var base := NostalgicOfficer.army_cap(db.character(id), enemy.level, true)
			check(enemy.max_soldiers == base, "enemy troops")
		if item == OfficerLoot.MENGDE_BOOK:
			check(count == 50, "book drop 5%")
			check(enemy.intelligence == mini(255, db.character(id).intelligence + 20), "enemy intellect")
		print(enemy.name, " ", db.item(item).name, " ", count, " fixed=", encounters.get(id, 0), " field=", field)
		var rate: int = 0 if item == OfficerLoot.JADE_GUI else BattleOfficerLoot.accessory_rate(rolls.chapter, item)
		check(count == rate, "常规饰品掉率 " + enemy.name)
		enemy.has_fled = true
		rolls.value = 0
		check(BattleOfficerLoot.roll_accessories(rolls).is_empty(), "fled")
	var state := GameState.new_game()
	var member = state.party[0]
	member.maximum_soldiers = 1000
	member.soldiers = 500
	member.add_item(OfficerLoot.TIGER_TALLY)
	member.toggle_equipment(OfficerInventory.SPARES + member.equipment_bag.size() - 1)
	member = GameState.PartyMember.from_dict(member.to_dict())
	check(member.maximum_soldiers == 1200 and member.soldiers == 600, "save")
	member.toggle_equipment(OfficerInventory.WORN + 4)
	check(member.maximum_soldiers == 1000 and member.soldiers == 500, "remove")
	member.accessory = OfficerLoot.MENGDE_BOOK
	var a = BattleLoadout.from_party(db, state, member)
	check(a.intelligence == mini(255, db.character(member.id).intelligence + 20), "intellect")
	check(BattleLoadout.intellect(150, member.accessory) == 170, "fixed bonus")
	check(BattleLoadout.intellect(235, member.accessory) == 255, "full intelligence")
	check(BattleLoadout.intellect(245, member.accessory) == 255, "intelligence cap")
	check(BattleLoadout.intellect(150, 0) == 150, "no book")
	for battle_id in [2, 3, 5]:
		var boss = BattleLoadout.from_character(db, 0x0C, 1, true, 0, battle_id)
		var siege := BattleEngine.new([a], [boss])
		siege.fixed_battle_id = battle_id
		siege.is_fixed_battle = true
		if battle_id == 3:
			boss.soldiers = 0
		else:
			siege.effects[1].bound_officers.append(0)
		siege.update_outcome()
		var rewards := BattleOfficerLoot.roll_rewards(siege)
		check(rewards == [[OfficerLoot.TAIPING_ART, boss]], "张角只交出太平要术，缺席的张宝不发剑")
		if battle_id == 2:
			check(state.give_item(rewards[0][0]) and state.has_item(rewards[0][0]), "reward")
		else:
			var guards := GameBattle.build_garrison(setup, db.data.battles[battle_id])
			siege.enemies = guards
			siege.effects[1].bound_officers.clear()
			for enemy in guards:
				enemy.soldiers = 0
			rewards = BattleOfficerLoot.roll_rewards(siege)
			for pair in [[0x0C, OfficerLoot.TAIPING_ART], [0x0D, 0x310]]:
				var personal := rewards.filter(func(row): return row[1].id == pair[0])
				check(personal.size() == 1 and personal[0][0] == pair[1], "复战张角交书、张宝交剑，各限一件")
	var b = BattleLoadout.from_character(db, 0x88, 1, true)
	var fight := BattleEngine.new([a], [b])
	fight.database = db
	var turn := BattleEngine.Turn.new()
	var result := BattleTypes.BattleRoundResult.new()
	check(ItemDetails.gear_power(db.item(OfficerLoot.DUNJIA_BOOK)) == "免疫五计", "天书装备说明")
	check("叛离" in "".join(ItemDetails.effects(OfficerLoot.DUNJIA_BOOK)), "天书详细说明")
	for id in [0x1A, 0x16, 0x17, 0x66, 0x67]:
		var tactic = db.tactic(id)
		check(fight.tactic_target_error(tactic, 0).is_empty(), "选人不提示天书效果 %d" % id)
		turn.command = BattleTypes.BattleCommand.tactic(id, 0)
		fight.resolve_tactic_effect(result, turn, a, tactic)
		var event = result.events.back()
		check(event.failed and event.text == tactic.name + " 未能奏效。", "天书拦截按普通失败显示 %d" % id)
	a.accessory = OfficerLoot.TAIPING_ART
	b.accessory = OfficerLoot.JADE_GUI
	b.max_soldiers = 10000
	b.soldiers = 10000
	fight.apply_tactic_damage(result, turn, db.tactic(1), a, b, 1, 0, 1000)
	check(b.soldiers == 9055, "tactic damage")
	var hits := []
	for item in [0, OfficerLoot.BROCADE_BRACER]:
		# 两次都强制会心，清除上次攻击留下的连击档位。
		a.critical_streak = 0
		b.accessory = item
		b.soldiers = 10000
		fight = BattleEngine.new([a], [b], 123)
		fight.database = db
		turn.command = BattleTypes.BattleCommand.attack(0)
		fight.attack(result, turn, 1, 0, true, false, true)
		hits.append(10000 - b.soldiers)
	check(hits[0] > 0 and hits[1] == roundi(hits[0] * 0.95), str(hits))
	a.accessory = OfficerLoot.QINGLING_BOOK
	b.accessory = OfficerLoot.QINGNANG_BOOK
	fight = BattleEngine.new([a], [b])
	b.soldiers = 0
	fight.update_outcome()
	check(fight.outcome == BattleTypes.BattleOutcome.ONGOING, "pending")
	fight.active_turns = []
	fight.continue_round(result)
	check(a.soldiers == 550 and b.soldiers == ItemDetails.healing_amount(0x30), "round")
	b.soldiers = 0
	fight.update_outcome()
	check(fight.outcome == BattleTypes.BattleOutcome.VICTORY, "once")
	# 最后一员被击溃时，剩余敌人不应攻击已倒下的目标，也不能提前结束战斗。
	for side in 2:
		var healer = BattleLoadout.from_character(db, 0x65, 1, true)
		healer.tactic_ids = []
		healer.soldiers = 1
		healer.max_soldiers = 500
		var attackers := []
		for i in 3:
			var attacker = BattleLoadout.from_character(db, 0xA9, 1)
			attacker.tactic_ids = []
			attacker.attack = 255
			attacker.max_soldiers = 20000
			attacker.soldiers = 20000
			attackers.append(attacker)
		var combat := BattleEngine.new([healer] if side == 0 else attackers, attackers if side == 0 else [healer], 531)
		combat.database = db
		var revivals := 0
		for n in 50:
			var round_result = combat.auto_attack_round()
			for event in round_result.events:
				if "青囊书" in event.text:
					revivals += 1
					check(healer.soldiers == 400 and event.target_side == side and event.target_alive, "revive event")
			if combat.outcome != BattleTypes.BattleOutcome.ONGOING:
				break
		check(revivals == 1 and not healer.is_alive, "revivals %d side %d" % [revivals, side])
	print("ACCESSORIES FAILS=", failures)
	quit(failures)
