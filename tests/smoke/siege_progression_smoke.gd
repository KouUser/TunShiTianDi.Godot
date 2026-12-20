extends "res://tests/smoke/late_siege_benchmark.gd"
## 先用 campaign_balance_smoke.gd -- --record-sieges --wild=3 --seed=1137
## 记录各关首次出击的队伍，再运行本脚本。--trials 为每关次数，--first 为起始种子编号。
## --opening 只测头两回合，完整模式才会接续太史慈和司马师的下一战。
## --attack-only 不施计，--trace 输出减员战报。--strict 按普通攻城的开局情况判定。

const CampaignSim := preload("res://tests/smoke/campaign_balance_smoke.gd")
const K := BattleTypes.BattleActionKind
var route := CampaignSim.ROUTE_PATH
var trials := 12
var first := 22002
var opening := false
var trace := false
var attack_only := false
var strict := false
var stages := PackedInt32Array()
var stats := {}
var sample_index := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--route="):
			route = arg.trim_prefix("--route=")
		elif arg.begins_with("--trials="):
			trials = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("--first="):
			first = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("--stages="):
			for id in arg.trim_prefix("--stages=").split(","):
				stages.append(int(id))
		elif arg == "--opening":
			opening = true
		elif arg == "--trace":
			trace = true
		elif arg == "--attack-only":
			attack_only = true
		elif arg == "--strict":
			strict = true
	var file := FileAccess.open(route, FileAccess.READ)
	if file == null or trials <= 0 or first < 0:
		printerr("请先记录进攻队伍，指定有效的 --route、--trials 和 --first")
		quit(1)
		return
	var entries: Dictionary = file.get_var()
	file.close()
	database = RomDatabase.load_data()
	art = RomArt.new(database)
	navigation = WorldNavigation.new(database)
	campaign = CampaignRuntime.new(database)
	var total := 0
	var long_fights := 0
	var ordinary := 0
	var failures := 0
	for chapter in CampaignSim.STAGES:
		var encounters: Array = chapter
		# 黄巾复战的剧情入口和地图入口共用进度，只在显式指定时复测另一入口。
		if stages.has(3) and chapter.has(5):
			encounters = chapter + [3]
		for id in encounters:
			if not stages.is_empty() and not stages.has(id):
				continue
			var entry_id: int = 5 if id == 3 else id
			if not entries.has(entry_id):
				printerr("缺少战前队伍 ", id)
				quit(1)
				return
			var checkpoint := GameState.from_dict(entries[entry_id].duplicate(true))
			if checkpoint.level >= Progression.MAIN_STORY_LIMIT:
				printerr("攻城队伍已满级，请减少练级场次，关卡 ", id)
				quit(1)
				return
			var summary := {}
			for n in range(first, first + trials):
				sample_index = n
				state = GameState.from_dict(entries[entry_id].duplicate(true))
				# 只在已学会且能支付时尝试锋箭阵，阵位和消耗都由游戏规则决定。
				state.clear_map_formation()
				if n % 2 and state.sp >= FormationRules.cost(F.ARROW) and state.set_map_formation(F.ARROW):
					state.spent_sp += FormationRules.cost(F.ARROW)
				state.random_seed = (0x131123D + id * 0x104631 + n * 0x9E3779B1) & 0xFFFFFFFF
				battle = null
				battle_controller = null
				stats = {"N": 1}
				run_stage(id, summary)
				if not SERIES.has(id):
					ordinary += 1
					long_fights += stats.get("long_fight", 0)
					if stats.has("dead") or stats.has("focus2") or stats.has("before_action"):
						failures += 1
				for key in stats:
					summary[key] = summary.get(key, 0) + stats[key]
			print("SIEGE ", JSON.stringify([id, summary]))
			total += summary.N
	battle_controller = null
	battle = null
	print("SAMPLES ", total, " LONG_FIGHTS ", long_fights, " ORDINARY ", ordinary, " OPENING_LOSSES ", failures)
	quit(int(total == 0 or (strict and failures > 0)))


func run_stage(id: int, summary: Dictionary) -> void:
	var site = database.data.battles[id]
	if site.has_position:
		state.x = site.x
		state.y = site.y
	var enemies := GameBattle.build_garrison(self, site)
	GameBattle.initialize_battle(self, enemies, id)
	if not summary.has("name"):
		summary.name = enemies[0].name
		summary.level = state.level
		summary.accessories = battle.allies.filter(func(u): return u.accessory != 0).size()
		summary.defense = battle.allies.map(func(u): return u.defense)
		summary.troops = battle.allies.map(func(u): return u.soldiers)
	var acted := {}
	var hits := {}
	var indirect := {}
	var history := {}
	var initial := battle.allies.map(func(u): return u.soldiers)
	var surprise := BattleOpeningRules.forces_enemy_surprise(id)
	while battle.outcome == 0 and battle.round_number < (2 if opening else 100):
		if battle.pending_interaction != null:
			battle.answer_interaction(false)
			continue
		var turn
		if surprise and battle.round_number == 0:
			turn = battle.advance_enemy_surprise_round()
		elif attack_only:
			turn = battle.advance_round()
		else:
			issue_orders()
			turn = battle.advance_round()
		if battle.round_number <= 2:
			observe(id, turn, acted, hits, indirect, history, initial)
		GameBattle.commit_battle_state(self, turn)
	if opening:
		return
	stats.rounds = stats.get("rounds", 0) + battle.round_number
	if battle.outcome == 0:
		# 100 回合仍未分出胜负，单列记录。只限制测试用时，不改变游戏。
		stats.long_fight = 1
	elif battle.outcome == WIN:
		if SERIES.has(id):
			state.defeated_battles.append(id)
			var next_id := -1
			for action in campaign.on_battle_won(id, state):
				if action.kind == ACT.SET_FLAG:
					state.set_flag(action.id, action.value != 0)
				if action.kind == ACT.START_BATTLE:
					next_id = action.id
			assert(next_id == SERIES[id] and state.sp == battle.allied_sp)
			for unit in battle.allies:
				assert(state.member(unit.id).soldiers == unit.soldiers)
			stats.follow = 1
			run_stage(next_id, summary)
		else:
			stats.win = 1


func observe(id: int, turn, acted: Dictionary, hits: Dictionary, indirect: Dictionary, history: Dictionary, initial: Array) -> void:
	# 按事件顺序记录，同一人双击只算一名攻击者。连战每一波都重新统计。
	for ev in turn.events:
		if ev.side == 0 and ev.kind != K.NOTICE and ev.actor_index >= 0:
			acted[ev.actor_index] = true
		if ev.target_side != 0 or not ev.has_target_life or ev.amount <= 0:
			continue
		var slot: int = ev.target_index
		if ev.side == 0:
			if ev.kind == K.ATTACK:
				# 八卦阵把攻击打回出手者。离间、叛离则会标明迫使友军出手的计策。
				indirect[slot] = "counter" if ev.forced_attack_tactic == 0 else "friendly"
			elif ev.kind == K.TACTIC and SanguowaiTactics.is_damage_tactic(ev.data_id):
				indirect[slot] = "reflected"
			else:
				continue
		if not hits.has(slot):
			hits[slot] = {}
			history[slot] = []
		if trace:
			history[slot].append("第%d回合 %s" % [turn.round_number, ev.text])
		var assassination: bool = ev.kind == K.TACTIC and ev.data_id == 0x1A
		if ev.side == 1 and not assassination:
			hits[slot][ev.actor_index] = true
		if ev.target_alive:
			continue
		var victim = battle.allies[slot]
		var focus: bool = hits[slot].size() >= 2
		var cause: String = "assassination" if assassination else indirect.get(slot, "direct")
		if cause == "direct":
			stats.dead2 = 1
			if focus:
				stats.focus2 = 1
			if not acted.has(slot):
				stats.before_action = 1
			if turn.round_number == 1:
				stats.dead = 1
				if focus:
					stats.focus = 1
				if ev.amount == victim.max_soldiers:
					stats.single = 1
		else:
			stats[cause] = 1
			if ev.side == 1 and not assassination:
				stats.mixed = 1
		if trace:
			print("LOSS ", JSON.stringify([id, sample_index, turn.round_number, victim.name,
					victim.max_soldiers, focus, not acted.has(slot), history[slot], initial[slot], cause]))
		hits[slot].clear()
		history[slot].clear()
		# 复活后是第二条命，兵力可能只有招魂丹的回复量。保留首次阵亡的原因。
		indirect[slot] = "revived"
