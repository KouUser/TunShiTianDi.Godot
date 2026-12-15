extends SceneTree

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const TICK := 1.0 / 60.0
const MAX_TICKS := 30000

var _fails: int = 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("FAIL: " + what)


func _initialize() -> void:
	var db = RomDatabaseScript.load_data()
	_check(db != null, "RomDatabase.Load() != null")
	if db == null:
		_finish()
		return
	var art = RomArt.new(db)
	_check_total_attack_clock(db, art)
	_check_recovery_numbers(db, art)
	for tactic_id in [0, 0x01, 0x0b]:
		_check_single_advance(db, art, tactic_id)
	var run_a = _run(db, art)
	var run_b = _run(db, art)
	_check(run_a["created"], "①controller 创建无错")
	_check(run_a["completed"] == 1, "②completed 恰一次（实际 %d）" % run_a["completed"])
	var tr: Array = run_a["transitions"]
	_check(tr.size() == 2 and tr[0] == BattleTypes.BattleOutcome.ONGOING \
		and tr[1] != BattleTypes.BattleOutcome.ONGOING,
		"②outcome 单调 Ongoing→%s（链 %s）" % [str(tr), str(tr)])
	_check(run_a["outcomeAfter"] == run_a["outcomeAtComplete"], "②完成后连调 300 Tick 胜负位不变")
	_check(run_a["round"] >= 1 and run_a["round"] <= 20, "②20 回合内判定（Round=%d）" % run_a["round"])
	_check(run_a["completed"] == 1 and run_b["completed"] == 1 \
		and str(run_a["trace"]) == str(run_b["trace"]) \
		and run_a["transitions"] == run_b["transitions"],
		"③同 seed 两次运行事件序列全等（len=%d vs %d, hash=%d/%d）" % [
			run_a["trace"].size(), run_b["trace"].size(),
			str(run_a["trace"]).hash(), str(run_b["trace"]).hash()])
	var r: Dictionary = run_a["rewards"]
	if run_a["outcomeAtComplete"] == BattleTypes.BattleOutcome.VICTORY:
		_check(r.has("exp") and r["exp"] >= 0 and r["gold"] >= 0 and r["food"] >= 0 \
			and r["loot"].size() == 2, "④胜后战利品/经验结算链不崩 %s" % str(r))
	print("BT3B smoke: outcome=%d round=%d events=%d ticks=%d ticksB=%d" % [
		run_a["outcomeAtComplete"], run_a["round"], run_a["trace"].size(), run_a["ticks"], run_b["ticks"]])
	_finish()


func _test_engine(db) -> BattleEngine:
	var allies = EncounterRules.build_party(db, 1, 2, [20261205])
	var enemies = EncounterRules.build_party(db, 1, 2, [77003])
	for u in allies:
		u.soldiers = 2400
		u.max_soldiers = 2400
	var engine = BattleEngine.new(allies, enemies, 1337)
	engine.database = db
	return engine


func _check_total_attack_clock(db, art) -> void:
	var engine := _test_engine(db)
	var controller := BattleController.new(db, art, engine, null, null, null)
	var impacts := []
	var clock := [0]
	controller.on_impact_applied = func(_action): impacts.append(clock[0])
	controller.begin_total_attack()
	# 该种子原速进场 20 帧，第 32 帧首次命中，9 次命中后第 350 帧回到指令。
	while not controller.is_command and clock[0] < 350:
		clock[0] += 1
		controller.tick(TICK, -1, false, clock[0] == 2, false)
		if clock[0] == 1:
			_check(controller.presentation.total_attack_advance_frame == 2, "总攻进场双倍速")
	_check(impacts.size() == 9 and impacts[0] == 16, "总攻命中时机与次数")
	_check(controller.is_command and clock[0] == 175 and engine.round_number == 1,
		"总攻取消后按双倍速完成当前回合和归队")
	_check(BattleAttackAnimation.recoil(14, true) == -2 and BattleAttackAnimation.recoil(16, true) == 2,
		"总攻加速后仍能看到受击左右震动")


# 用结算生成的事件检查双击换目标、群攻中途反弹和群体恢复。
func _check_single_advance(db, art, tactic_id: int) -> void:
	var engine := _test_engine(db)
	var turn := BattleEngine.Turn.new()
	var officer = engine.allies[0]
	officer.weapon_index = 8
	officer.loot_weapon_id = 0
	officer.intelligence = 240
	if tactic_id == 0:
		engine.enemies[0].soldiers = 1
	elif tactic_id == 0x01:
		engine.effects[1].tactic_reflections.append(1)
	else:
		for unit in engine.allies:
			unit.soldiers -= 200
	var controller := BattleController.new(db, art, engine, null, null, null)
	var state: BattleViewState = controller.presentation
	var result := BattleTypes.BattleRoundResult.new()
	var expected := 2
	if tactic_id == 0:
		turn.command = BattleTypes.BattleCommand.attack(0)
		engine.attack(result, turn, 1, 0, true)
		_check(result.events.size() == 2 and result.events[1].target_index == 1, "双击首击击退后换目标")
	else:
		turn.command = BattleTypes.BattleCommand.tactic(tactic_id, BattleTypes.BattleCommand.ALL_TARGETS)
		engine.resolve_tactic_effect(result, turn, officer, db.tactic(tactic_id))
		expected = engine.enemies.size() if tactic_id == 0x01 else engine.allies.size()
	var starts := []
	var effect_ticks := []
	var hit_ticks := []
	var clock := [0]
	var message_count := 0
	var prior_message := false
	controller.action_started = func(action): starts.append(action)
	controller.on_impact_applied = func(_event): hit_ticks.append(clock[0])
	controller.begin_result(result)
	var returns := 0
	var stayed_forward := true
	for tick in 2500:
		clock[0] = tick
		if controller.is_message and not prior_message:
			message_count += 1
		prior_message = controller.is_message
		if controller.is_command:
			break
		if state.attack_return_frame == 0:
			returns += 1
			stayed_forward = stayed_forward and starts.size() == expected
		if state.phase == BattlePhase.ACTION and state.group_cast != null:
			var cast := state.group_cast
			for i in cast.targets.size():
				if not cast.targets[i].failed and cast.target_frame(i) == BattleTacticEffects.APPROACH_TICKS:
					effect_ticks.append(tick)
		if state.phase == BattlePhase.ACTION and starts.size() > 1:
			var frame := BattleAttackAnimation.frame_at(false, state.action_progress, state.attack_weapon_frames) \
				if tactic_id == 0 else BattleTacticEffects.frame_at(state.action_progress,
					BattleTacticEffects.duration(db.tactic(tactic_id), state.action.failed))
			stayed_forward = stayed_forward and frame >= BattleAttackAnimation.STEP_FRAMES
		if controller.is_message and not starts.is_empty():
			stayed_forward = stayed_forward and state.hold_attack_position
		controller.tick(TICK, -1, controller.is_message, false, tactic_id == 0x0b)
	var tag := "双击" if tactic_id == 0 else str(db.tactic(tactic_id).name)
	_check(expected > 1 and starts.size() == expected and stayed_forward and returns == 1
		and controller.is_command, tag + " 全部目标结束后只归位一次")
	_check(state.allied_soldiers == BattleController.counts(engine.allies)
		and state.enemy_soldiers == BattleController.counts(engine.enemies), tag + " 逐次兵力结算一致")
	if tactic_id != 0:
		_check(effect_ticks.size() == starts.filter(func(e): return not e.failed).size(),
			tag + " 每个成功目标只播一次动画")
		for i in range(1, effect_ticks.size()):
			_check(effect_ticks[i] - effect_ticks[i - 1] == 12, tag + " 特效逐人间隔 0.2 秒")
		_check(not effect_ticks.is_empty() and not hit_ticks.is_empty() and hit_ticks[0] >= effect_ticks.back(),
			tag + " 最后一人的动画开始后再同时跳字")
		_check(message_count == 1 and hit_ticks.size() == expected and hit_ticks.count(hit_ticks[0]) == expected,
			tag + " 仅一次对话，同帧结算所有目标")
		_check(clock[0] < 150, tag + " 不串行等待每名武将")
		if tactic_id == 1:
			_check(state.hit_numbers.any(func(n): return n.side == 1 and n.slot == 1 and n.text == "反弹"),
				"策返不打断特效，提示留在反弹者身上")
		else:
			_check(state.hit_numbers.size() == expected and state.hit_numbers.all(
				func(n): return n.text.begins_with("+") and n.color.g > n.color.r), "群体治疗全部显示绿色")


func _check_recovery_numbers(db, art) -> void:
	for source in ["单体治疗", "药品", "饰品", "复活", "满兵"]:
		var engine := _test_engine(db)
		var ally = engine.allies[1]
		var expected := 17
		if source == "复活":
			expected = 400
			ally.soldiers = 0
		elif source == "满兵":
			expected = 0
		else:
			ally.soldiers -= expected
		var controller := BattleController.new(db, art, engine, null, null, null)
		var result := BattleTypes.BattleRoundResult.new()
		var turn := BattleEngine.Turn.new()
		if source == "单体治疗":
			turn.command = BattleTypes.BattleCommand.tactic(0x0e, 1)
			engine.resolve_tactic_effect(result, turn, engine.allies[0], db.tactic(0x0e))
		elif source == "饰品":
			ally.accessory = OfficerLoot.QINGLING_BOOK
			engine.recover_accessories(result)
		else:
			var item := 0x30 if source == "复活" else 0x31
			engine.allies[0].add_item(item)
			turn.command = BattleTypes.BattleCommand.item(item, 1)
			engine.use_item(result, turn)
		var before: int = controller.presentation.allied_soldiers[1]
		controller.begin_result(result)
		var numbers: Array = controller.presentation.hit_numbers
		for tick in 120:
			if not numbers.is_empty() or controller.is_command:
				break
			controller.tick(TICK, -1, controller.is_message, false, false)
		_check(controller.presentation.allied_soldiers[1] == before + expected, source + " 实际兵力")
		if expected == 0:
			_check(numbers.is_empty(), "满兵不显示 +0")
		else:
			_check(numbers.size() == 1 and numbers[0].slot == 1 and numbers[0].text == "+" + str(expected)
				and numbers[0].color.g > numbers[0].color.r, source + " 只显示实际增加的兵力")
			for tick in 45:
				controller.tick(TICK, -1, false, false, false)
			_check(numbers.is_empty(), source + " 及时清除")


func _run(db, art) -> Dictionary:
	var engine := _test_engine(db)
	var trace: Array = []
	var transitions: Array = [engine.outcome]
	var box := {"completed": 0, "outcomeAtComplete": -1, "outcomeAfter": -1,
		"rewards": {}, "created": false}
	var resolved = func(result):
		trace.append("R%d>%d" % [result.round_number, result.outcome])
		for ev in result.events:
			trace.append("E%d|%d|%d|%d|%d|%d|%d|%d|%s" % [ev.kind, ev.side, ev.actor_index,
				ev.target_side, ev.target_index, ev.data_id, ev.amount, ev.source_dialogue_id, ev.text])
	var completed = func(o):
		box["completed"] += 1
		box["outcomeAtComplete"] = o
		if o == BattleTypes.BattleOutcome.VICTORY:
			box["rewards"] = {"exp": engine.experience_reward(), "gold": engine.gold_reward(),
				"food": engine.food_reward(), "loot": engine.roll_officer_loot()}
		elif o == BattleTypes.BattleOutcome.DEFEAT:
			BattleAftermath.apply_defeat_recovery(engine.allies)
	var controller = BattleController.new(db, art, engine, resolved, completed,
		func(): return true)
	box["created"] = controller != null and controller.engine == engine
	var ticks: int = 0
	while ticks < MAX_TICKS:
		if controller.is_command:
			controller.begin_total_attack()
		controller.tick(TICK, -1, false, false, false)
		if controller.is_message:
			controller.continue_message()
		if engine.outcome != transitions[transitions.size() - 1]:
			transitions.append(engine.outcome)
		ticks += 1
		if box["completed"] > 0:
			break
	if box["completed"] > 0:
		for i in 300:
			controller.tick(TICK, -1, false, false, false)
	box["outcomeAfter"] = engine.outcome
	box["transitions"] = transitions
	return {"created": box["created"], "completed": box["completed"],
		"outcomeAtComplete": box["outcomeAtComplete"], "outcomeAfter": box["outcomeAfter"],
		"transitions": transitions, "trace": trace, "round": engine.round_number,
		"rewards": box["rewards"], "ticks": ticks}


func _finish() -> void:
	if _fails == 0:
		print("SMOKE BT3B OK")
	quit(0 if _fails == 0 else 1)
