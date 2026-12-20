extends "res://tests/smoke/late_siege_benchmark.gd"

## 用法 -- 风格 每组局数 起始样本 关卡列表 [gear] [jia] [pressure] [focus]
## 0 常规、1 八卦、2 倍击会心、3 击柔伤害、4 免击、5 免策、6 离间、7 叛离、8 暗杀。
## CSV M, 关卡, 风格, 样本, 胜, 回合, 首轮团灭, 我方被秒, 敌方被秒, 效果轮, 重点指令, 命中, 超时
const T = preload("res://game/data/sanguowai_tactics.gd")
var focus := false
var pressure := false
var style := 0
var rounds := 0
var wiped := 0
var burst := [0, 0]
var active := 0
var uses := 0
var landed := 0
const CONTROL_IDS := [0x17, 0x66, 0x1A]

func _initialize():
	database = RomDatabase.load_data()
	art = RomArt.new(database)
	navigation = WorldNavigation.new(database)
	campaign = CampaignRuntime.new(database)
	var args = OS.get_cmdline_user_args()
	if args.is_empty():
		args = PackedStringArray(["0","3","0","70, 71, 81, 82, 83, 84, 90, 91, 92, 93","gear"])
	if args.size()<4 or int(args[0]) not in range(9):
		quit(1)
		return
	focus = args.has("focus")
	style = int(args[0])
	for s in args[3].split(","):
		var stage = int(s)
		for n in range(int(args[2]), int(args[2])+int(args[1])):
			state = sample(n % 3, 7 if stage < 55 or stage == 77 else 8)
			state.random_seed = (0x131123D + stage * 0x104631 + n * 0x9E3779B1) & 0xFFFFFFFF
			if (style == 8 or args.has("jia")) and stage not in [81, 82]:
				state.detach_physical_slot(state.member(172).physical_slot, true)
				state.recruit(26, database)
				state.strategist_id = 26
				recalculate_strategy_capacity()
			if style == 4 and stage not in [81, 82]:
				if not state.formation.has(157):
					state.detach_physical_slot(state.member(172).physical_slot, true)
					state.recruit(157, database)
				state.strategist_id = 157
				recalculate_strategy_capacity()
			if stage in [81, 82]:
				# 禁普攻时选低智武将，镜像无法用解策。军师不上阵。
				var lineup := [215, 65, 66, 170, 176, 213, 169] if stage == 81 else [181, 170, 120, 121, 176, 213, 169]
				for old in state.party.duplicate():
					if old.id not in lineup:
						state.detach_physical_slot(old.physical_slot, true)
				for officer_id in lineup:
					if state.member(officer_id)==null:
						state.recruit(officer_id, database)
				state.formation = lineup
				state.strategist_id = 213
				recalculate_strategy_capacity()
			for member in state.party:
				if member.weapon == 0:
					member.weapon = ARMS[state.chapter-7][WeaponRules.for_officer(member.id)]
					member.armor = 0x63 if state.chapter == 7 else 0x65
					member.helmet = 0x6E if state.chapter == 7 else 0x6F
					member.shield = 0x137
			if stage >= 90:
				state.level = 99
				state.campaign_cleared = true
				NostalgicOfficer.restore_party_caps(state, database)
				state.heal_party()
				recalculate_strategy_capacity()
			if args.size() > 4 and args[4] == "gear":
				var accessories = [OfficerLoot.SPEED_SHOES, OfficerLoot.JADE_GUI, OfficerLoot.TIGER_TALLY, OfficerLoot.WHITE_FEATHER_FAN, OfficerLoot.QINGNANG_BOOK]
				for j in 5:
					var member = state.active_party()[j]
					member.accessory = accessories[j]
					if WeaponRules.for_officer(member.id)==WeaponRules.BOW:
						member.weapon = 0x146
				NostalgicOfficer.restore_party_caps(state, database)
				state.heal_party()
				recalculate_strategy_capacity()
			if stage in [81, 82]:
				NostalgicOfficer.restore_party_caps(state, database)
				state.heal_party()
			if stage == 82:
				# 禁普攻试炼：卸下武器，让镜像的物攻同步下降。
				for m in state.party:
					m.weapon = 0
			for m in state.party:
				m.add_item(SupplementalItems.TACTICS_PILL)
				for j in 3:
					m.add_item(0x35)
					m.add_item(OfficerLoot.FIRE_BOOK)
			battle = null
			battle_controller = null
			rounds = 0
			wiped = 0
			burst = [0, 0]
			active = 0
			uses = 0
			landed = 0
			pressure = args.has("pressure")
			var result = duel(stage)
			print("M,", stage,",", style,",", n,",", int(result == WIN),",", rounds,",", wiped,",", burst[0],",", burst[1],",", active,",", uses,",", landed,",", int(result == 0))
	battle_controller = null
	battle = null
	quit()

func duel(stage: int):
	var id = stage
	var enemies: Array = []
	if stage >= 90:
		var index = stage-90
		state.rift_stage = mini(4, index + 1)
		state.place = TimeRiftMap.CAVE if index == 0 else TimeRiftMap.WORLD
		var pos = TimeRiftMap.GATES[state.rift_stage]
		state.x = pos.x
		state.y = pos.y
		id = TimeRiftBattle.FINAL if index == 4 else TimeRiftBattle.GUARD
		enemies = TimeRiftBattle.army(self, index)
	elif stage == 84:
		state.place = CaoCaoTomb.CRYPT
		id = CaoCaoTomb.BATTLE_ID
		enemies = CaoCaoTomb.army(database, state.level)
	elif stage >= 81:
		state.zuo_ci_wins = stage-81
		id = ZuoCiTrial.BATTLE_ID
	else:
		var site = database.data.battles[id]
		if site.has_position:
			state.x = site.x
			state.y = site.y
		enemies = GameBattle.build_garrison(self, site)
	GameBattle.initialize_battle(self, enemies, id)
	if id >= 0 and BattleOpeningRules.forces_enemy_surprise(id):
		battle.advance_enemy_surprise_round()
	while battle.outcome == 0 and battle.round_number < 80:
		if battle.pending_interaction!=null:
			battle.answer_interaction(false)
			continue
		orders()
		var turn = battle.advance_round()
		rounds += 1
		for ev in turn.events:
			if style >= 6 and ev.side == 0 and ev.target_side == 1 and ev.data_id == CONTROL_IDS[style-6] and not ev.failed and ev.has_target_life and ev.kind == BattleTypes.BattleActionKind.TACTIC and (style!=8 or not ev.target_alive):
				landed += 1
			if ev.data_id == 0x1A and ev.kind == BattleTypes.BattleActionKind.TACTIC: continue
			if ev.kind in [BattleTypes.BattleActionKind.ATTACK, BattleTypes.BattleActionKind.TACTIC] and ev.has_target_life and not ev.target_alive and ev.target_index >= 0 and ev.target_index < battle.units(ev.target_side).size():
				if ev.amount >= battle.units(ev.target_side)[ev.target_index].max_soldiers and battle.units(ev.target_side)[ev.target_index].id > 4:
					burst[ev.target_side]=1
		if battle.round_number == 1 and (battle.allies.all(func(u): return not u.is_alive) or battle.enemies.all(func(u): return not u.is_alive)):
			wiped = 1
		var own = battle.effects[0]
		if style in [6, 7]:
			active += int(battle.enemies.any(func(u): return u.is_alive and u.confusion_turns > 0) if style == 6 else not battle.effects[1].defectors.is_empty())
		elif style < 6:
			active += int([false, battle.formation(0)==F.BAGUA, own.double_strike.has(2), own.guard, battle.effects[0].physical_immunity > 0, battle.effects[1].tactic_immunity > 0][style])
		if SERIES.has(stage) or stage == 93:
			GameBattle.commit_battle_state(self, turn)
	if battle.outcome == WIN:
		if SERIES.has(stage):
			state.defeated_battles.append(stage)
			for action in campaign.on_battle_won(stage, state):
				if action.kind == ACT.SET_FLAG: state.set_flag(action.id, action.value!=0)
			return duel(SERIES[stage])
		if stage == 93: return duel(94)
	return battle.outcome

func orders():
	var bagua: bool = battle.formation(1) == F.BAGUA
	var mask: int = battle.formation_gate_candidates(0) if bagua else 31
	var targets := []
	for j in battle.enemies.size():
		if battle.enemies[j].is_alive and not battle.effects[1].defectors.has(j) and mask & (1 << j):
			targets.append(j)
	if targets.is_empty():
		for j in battle.enemies.size():
			if battle.enemies[j].is_alive:
				targets.append(j)
	if targets.is_empty():
		return
	var target: int = targets[0]
	var hurt := []
	var dead := []
	var ready := []
	for i in battle.allies.size():
		var u = battle.allies[i]
		if battle.can_command_officer(0, i):
			ready.append(i)
		if not u.is_alive:
			dead.append(i)
		elif u.soldiers * 100 < u.max_soldiers * 52:
			hurt.append(i)
	hurt.sort_custom(func(i, j): return battle.allies[i].soldiers < battle.allies[j].soldiers)
	ready.sort_custom(func(i, j): return battle.allies[i].intelligence > battle.allies[j].intelligence)
	var own = battle.effects[0]
	var foe = battle.effects[1]
	var clear: bool = own.tactic_immunity > 0 or not own.defectors.is_empty() or not own.bound_officers.is_empty() \
		or foe.physical_immunity > 0 or foe.guard or foe.smoke_shield \
		or battle.allies.any(func(u): return u.is_alive and u.confusion_turns > 0)
	var solve := bagua and not battle.formation_gate_known(0)
	var probe := solve
	var guard: bool = not own.guard
	var buff: bool = battle.allies.size() > 2 and battle.allies[2].is_alive and not own.double_strike.has(2)
	var seal: bool = not foe.tactic_immunity and style in [0, 5]
	var attempt := true
	var control_targets := range(battle.enemies.size()).filter(func(j): return battle.can_command_officer(1, j))
	if not focus: control_targets.sort_custom(func(a, b): return battle.enemies[a].strength-battle.enemies[a].intelligence > battle.enemies[b].strength-battle.enemies[b].intelligence)
	for i in ready:
		var u = battle.allies[i]
		var cmd = null
		var spell := -1
		for skill_id in [79, 5, 10]:
			if castable(i, skill_id, target):
				spell = skill_id
				break
		if battle.zuo_ci_stage == 2 and not control_targets.is_empty():
			control_targets.sort_custom(func(a, b): return battle.enemies[a].intelligence > battle.enemies[b].intelligence)
			var j = control_targets[i % control_targets.size()]
			if castable(i, 0x67, j):
				battle.queue_command(i, C.tactic(0x67, j))
				continue
		if style >= 6 and battle.zuo_ci_stage!=2 and (pressure or (attempt and rounds % 2 == 0)) and u.intelligence >= 190 and battle.zuo_ci_stage!=1 and battle.command_strategy_points > 45:
			var skill: int = CONTROL_IDS[style-6]
			for j in control_targets:
				if battle.enemies[j].confusion_turns == 0 and castable(i, skill, j):
					cmd = C.tactic(skill, j)
					attempt = false
					uses += 1
					break
		if cmd!=null:
			battle.queue_command(i, cmd)
			continue
		if battle.zuo_ci_stage == 1:
			var weak = targets[0]
			for j in targets:
				if battle.enemies[j].soldiers < battle.enemies[weak].soldiers: weak = j
			cmd = C.item(0x35, weak) if u.inventory.has(0x35) else C.attack(weak)
		elif battle.zuo_ci_stage == 2 and not control_targets.is_empty() and castable(i, 0x67, control_targets[0]) and not foe.bound_officers.has(control_targets[0]):
			cmd = C.tactic(0x67, control_targets.pop_front())
		elif battle.zuo_ci_stage == 2 and not own.guard and guard and castable(i, T.GUARD, 0):
			cmd = C.tactic(T.GUARD, 0)
			guard = false
		elif battle.command_strategy_points < 35 and i!=2 and u.inventory.has(SupplementalItems.TACTICS_PILL) and attempt:
			cmd = C.item(SupplementalItems.TACTICS_PILL, i)
			attempt = false
		elif clear and castable(i, T.DISPEL, 0):
			cmd = C.tactic(T.DISPEL, 0)
			clear = false
		elif solve and castable(i, T.IDENTIFY_FORMATION, target):
			cmd = C.tactic(T.IDENTIFY_FORMATION, target)
			solve = false
		elif solve and castable(i, T.DISPEL_FORMATION, target):
			cmd = C.tactic(T.DISPEL_FORMATION, target)
			solve = false
		elif not dead.is_empty() and castable(i, T.REVIVAL, dead[0]):
			cmd = C.tactic(T.REVIVAL, dead.pop_front())
		elif not hurt.is_empty() and castable(i, 14, hurt[0]):
			cmd = C.tactic(14, hurt.pop_front())
		elif style == 1 and attempt and battle.formation_error(0, i, F.BAGUA,(rounds + 1)%5)==null:
			cmd = C.change_formation(F.BAGUA,(rounds + 1)%5)
			attempt = false
			uses += 1
		elif style == 4 and attempt and u.intelligence >= 190 and not own.physical_immunity and castable(i, 20, 0):
			cmd = C.tactic(20, 0)
			attempt = false
			uses += 1
		elif style == 5 and seal and u.intelligence >= 195 and castable(i, 19, 0):
			cmd = C.tactic(19, 0)
			seal = false
			uses += 1
		elif style == 3 and guard and castable(i, T.GUARD, 0):
			cmd = C.tactic(T.GUARD, 0)
			guard = false
			uses += 1
		elif (battle.zuo_ci_stage == 2 or (style == 3 and u.intelligence >= 205 and battle.command_strategy_points >= 45)) and spell >= 0:
			cmd = C.tactic(spell, target)
			uses += 1
		elif style == 2 and i == 2 and u.inventory.has(0x35) and own.double_strike.has(2):
			cmd = C.item(0x35, target)
			uses += 1
		elif battle.zuo_ci_stage!=2 and i != 2 and buff and (not bagua or battle.formation_gate_known(0)) and castable(i, T.DOUBLE_STRIKE, 2):
			cmd = C.tactic(T.DOUBLE_STRIKE, 2)
			buff = false
		elif seal and u.intelligence >= 210 and castable(i, 19, 0):
			cmd = C.tactic(19, 0)
			seal = false
			uses += 1
		elif guard and i != 2 and castable(i, T.GUARD, 0):
			cmd = C.tactic(T.GUARD, 0)
			guard = false
		elif bagua and not battle.formation_gate_known(0):
			if probe and i != 2:
				probe = false
				cmd = C.attack(target)
			else:
				cmd = C.defend()
		elif u.strength < 160 and castable(i, 79, target):
			cmd = C.tactic(79, target)
		else:
			cmd = C.attack(target)
		if battle.zuo_ci_stage == 2 and cmd.kind == BattleTypes.BattleActionKind.ATTACK:
			cmd = C.item(OfficerLoot.FIRE_BOOK, target) if u.inventory.has(OfficerLoot.FIRE_BOOK) else C.defend()
		battle.queue_command(i, cmd)
