extends SceneTree

## 同一批指令在拆分前后应产生完全相同的行动顺序、战报、兵力、谋略与随机数状态。
const Command := BattleTypes.BattleCommand
const EXPECTED := "0617dc6339499f825991ac418e30c9abfac4c155f64e2882829896b68bcb7491"


func _initialize() -> void:
	var database := RomDatabase.load_game()
	if not _check_modules(database):
		quit(1)
		return
	var history := []
	for scenario in range(32):
		var battle := BattleEngine.new(_army(10), _army(30), 739 + scenario * 101)
		battle.database = database
		battle.chapter = 1 + scenario % 8
		battle.use_enhanced_enemy_ai = scenario % 2 == 1
		battle.is_fixed_battle = scenario % 4 >= 2
		battle.allied_sp = 120
		battle.allied_tactic_ids = [1, 2, 3, 4, 5, 6]
		battle.initialize_enemy_tactics()
		battle.allies[2].confusion_turns = scenario % 3
		battle.enemies[3].suspicion_turns = scenario % 2
		battle.effects[0].physical_immunity = scenario % 4
		battle.effects[1].tactic_immunity = scenario % 3
		for step in range(8):
			if battle.outcome != BattleTypes.BattleOutcome.ONGOING:
				break
			battle.queue_command(0, Command.tactic(1 + step % 6, step % 5))
			battle.queue_command(1, Command.defend() if step % 2 == 0 else Command.attack(3))
			if step == 4 and scenario % 5 == 0:
				battle.queue_command(4, Command.retreat())
			var result = battle.advance_round(step == 0 and scenario % 7 == 0)
			var row := [result.round_number, result.outcome, battle.random_state,
				battle.allied_sp, battle.enemy_sp, result.logs]
			for event in result.events:
				row.append([event.kind, event.side, event.actor_index, event.target_side,
					event.target_index, event.data_id, event.amount, event.critical, event.failed])
			for unit in battle.allies + battle.enemies:
				row.append([unit.soldiers, unit.confusion_turns, unit.suspicion_turns, unit.defending])
			history.append(row)
		history.append([battle.experience_reward(), battle.food_reward(), battle.gold_reward()])
	var digest := JSON.stringify(history).sha256_text()
	print("battle history ", history.size(), " ", digest)
	if digest != EXPECTED:
		push_error("战斗结果与拆分前的 5087671 不一致")
		quit(1)
		return
	print("Battle replay FAILS=0")
	quit(0)


func _army(first_id: int) -> Array:
	var army := []
	for slot in range(5):
		var unit := BattleTypes.BattleUnit.new()
		unit.id = first_id + slot
		unit.name = str(unit.id)
		unit.level = 24
		unit.strength = 150 + slot
		unit.intelligence = 190 - slot * 12
		unit.agility = 88 + slot
		unit.attack = 55
		unit.defense = 45
		unit.max_soldiers = 1200
		unit.soldiers = 1200
		unit.tactic_ids = [1, 2, 3, 4, 5, 6]
		army.append(unit)
	return army

## 直接用战斗状态验证规则，不启动控制器、场景或存档系统。
func _check_modules(database: RomDatabase) -> bool:
	var battle := BattleContext.new(_army(10), _army(30), 739)
	var other := BattleContext.new(_army(10), _army(30), 739)
	battle.database = database
	battle.effects[1].physical_immunity = 2
	battle.effects[0].tactic_immunity = 1
	var tactic = database.tactic(1)
	if BattleCasting.tactic_cast_error(battle, 0, tactic, 100).is_empty():
		push_error("封策期间不应允许下令")
		return false
	var result := BattleTypes.BattleRoundResult.new()
	var turn := BattleContext.Turn.new()
	turn.command = Command.attack(0)
	BattlePhysical.attack(battle, result, turn, 1, 0)
	if result.events.size() != 1 or not result.events[0].failed or battle.enemies[0].soldiers != 1200:
		push_error("免击应拦截普通物理攻击")
		return false
	var reward := BattleRewards.gold_reward(battle)
	if reward != BattleRewards.gold_reward(other) or battle.random_state != other.random_state:
		push_error("预览、免击和计算奖励不能推进随机序列")
		return false
	BattlePhysical.attack(battle, result, turn, 1, 0,
			BattlePhysical.Modifier.CRITICAL | BattlePhysical.Modifier.BYPASS_IMMUNITY)
	if battle.enemies[0].soldiers >= 1200 or not result.events.back().critical:
		push_error("强制会心和忽略免击必须可以同时生效")
		return false
	if other.effects[1].physical_immunity != 0 or other.enemies[0].soldiers != 1200:
		push_error("两场战斗共享了临时状态")
		return false
	return true
