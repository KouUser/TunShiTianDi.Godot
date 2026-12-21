## 先用 campaign_balance_smoke.gd -- --record-sieges --seed=1137 保存战前队伍。
## 使用相同队伍与种子对比下令、总攻，--seed=1137 --trials=20。
extends "res://tests/smoke/campaign_balance_smoke.gd"

func _initialize():
	var trials := 20
	var seed_id := 1137
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			seed_id = int(arg.get_slice("=", 1))
		elif arg.begins_with("--trials="):
			trials = int(arg.get_slice("=", 1))
	var file := FileAccess.open(ROUTE_PATH, FileAccess.READ)
	if file == null or trials < 1:
		printerr("需要主线战前快照及正数试验次数")
		quit(1)
		return
	var snapshots: Dictionary = file.get_var()
	file.close()
	database = RomDatabase.load_data()
	campaign = CampaignRuntime.new(database)
	use_sites = true
	record_sieges = true
	coordinate_party = true
	for id in [0, 2, 3, 5, 6, 7, 10, 11, 13, 14, 20, 30, 32, 40, 55, 75, 79]:
		var entries := [id]
		if id == 3:
			entries = [5]
		elif id == 75:
			entries = [30, 31, 27, 29, 28]
		elif id == 79:
			entries = [39]
		for entry in entries:
			if not snapshots.has(entry):
				printerr("缺少队伍 ", entry)
				quit(1)
				return
			for rush in [false, true]:
				for trial in trials:
					state = GameState.from_dict(snapshots[entry].duplicate(true))
					seed_value = seed_id * 37 + trial * 123457
					battle = null
					var success := simulate_battle(id, rush)
					var hp := 0
					var cap := 0
					for u in battle.allies:
						hp += u.soldiers
						cap += u.max_soldiers
					var foe = battle.enemies[0]
					print("DATA,", seed_id, ",", id, ",", entry, ",", foe.name, ",", int(rush), ",",
						state.level, ",", int(success), ",", battle.round_number, ",", roundi(100.0 * hp / cap),
						",", foe.max_soldiers, ",", foe.attack, ",", foe.defense, ",", foe.id, ",", foe.level)
	quit()
