# 先用 campaign_balance_smoke.gd -- --record-sieges --seed=N 记录路线，再以同一 user:// 运行本脚本 -- N。
# 同一首攻快照分别模拟常规下令、总攻、只集火、保留计策但不主动布阵、战前先布阵。
# 前四章主线额外比较同装备升两级、四级后满状态总攻。
extends "res://tests/smoke/campaign_balance_smoke.gd"

func _initialize():
	var file := FileAccess.open(ROUTE_PATH, FileAccess.READ)
	if file == null or OS.get_cmdline_user_args().is_empty():
		push_error("需要先记录战役并传入路线种子")
		quit(1)
		return
	var snapshots: Dictionary = file.get_var()
	database = RomDatabase.load_data()
	campaign = CampaignRuntime.new(database)
	use_sites = true
	record_sieges = true
	coordinate_party = true
	var key = int(OS.get_cmdline_user_args()[0])
	var entries = snapshots.keys()
	for extra in [3,4,73,74,75,76,79,54,71]:
		if not entries.has(extra): entries.append(extra)
	for id in entries:
		var slot = {3:5,4:2,73:20,74:30,75:30,76:45,79:39,54:77,71:70}.get(id,id)
		if not snapshots.has(slot): continue
		for n in 10:
			for mode in 7:
				state = GameState.from_dict(snapshots[slot].duplicate(true))
				if mode >= 2 and state.chapter >= 7:
					continue
				if mode >= 5:
					if id > 26 or id in [3, 4]:
						continue
					var levels := 2 if mode == 5 else 4
					state.experience = Progression.next_level_experience(state.level + levels - 1)
					var seq = LevelUpSequence.new(database, state)
					while not seq.finished:
						seq.next()
					state.heal_party()
					state.spent_sp = 0
				seed_value = key*37 + n*123457
				battle = null
				focus_only = mode == 2
				skip_formation = mode == 3
				if mode == 4:
					for form in [FormationRules.FormationId.FISH, FormationRules.FormationId.CRANE]:
						if GameFormation.field_formation_error(self, form) == null and state.set_map_formation(form):
							state.spent_sp += FormationRules.cost(form)
							GameProgression.recalculate_strategy_capacity(self)
							break
				var rush := mode in [1, 5, 6]
				var won_first = simulate_battle(id, rush)
				var line=[id,n,mode,state.level,int(won_first),battle.round_number,battle.enemies.map(func(u):return [u.name,u.max_soldiers,u.level]),BattleEngine.castle_factor(id),-1]
				if FOLLOW_UP.has(id) and won_first:
					GameBattle.commit_battle_state(self,null)
					state.defeated_battles.append(id)
					for action in campaign.on_battle_won(id,state):
						if action.kind==CampaignContracts.CampaignActionKind.SET_FLAG: state.set_flag(action.id,action.value!=0)
					line[8]=int(simulate_battle(FOLLOW_UP[id],rush))
				print("A",JSON.stringify(line))
	quit()

var skip_formation := false
var focus_only := false

func choose(i: int):
	if not focus_only:
		var command = super.choose(i)
		if not skip_formation or command.kind != BattleTypes.BattleActionKind.FORMATION:
			return command
	var best := -1
	var target := 0
	for j in battle.enemies.size():
		var u = battle.enemies[j]
		var score: int = u.intelligence + u.attack * 2 + u.strength - u.soldiers / 30
		if u.is_alive and score > best:
			target = j
			best = score
	return C.attack(target)
