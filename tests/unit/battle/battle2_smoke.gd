extends SceneTree

const RomDatabaseScript := preload("res://game/data/rom_database.gd")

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
	# BuildParty 敌军（terrainBehavior=2，同 BuildPartyExcluded 用法）。
	var enemies = EncounterRules.build_party(db, 1, 2, [20261204])
	var allies = EncounterRules.build_party(db, 1, 2, [987654321])
	_check(enemies.size() >= 1 and enemies.size() <= 5, "BuildParty 敌军 1..5 员（实际 %d）" % enemies.size())
	_check(allies.size() >= 1 and allies.size() <= 5, "BuildParty 友军 1..5 员（实际 %d）" % allies.size())
	if enemies.is_empty() or allies.is_empty():
		_finish()
		return
	var nonzero: bool = true
	for u in enemies:
		if u.soldiers <= 0 or u.max_soldiers <= 0 or u.name == "":
			nonzero = false
	_check(nonzero, "敌军成员兵数/名字非零")
	var engine = BattleEngine.new(allies, enemies, 1337)
	_check(engine.allies.size() == allies.size() and engine.enemies.size() == enemies.size(), "双方装载数一致")
	_check(engine.outcome == BattleTypes.BattleOutcome.ONGOING, "胜负位初值 = Ongoing")
	_check(engine.round_number == 0 and engine.chapter == 1 and engine.allow_retreat and engine.enemy_sp == 255, "ctor 初值链（Round/Chapter/AllowRetreat/EnemySp）")
	# 行动序：双方每存活单位各生成一个先手值；长度 == 双方兵数。
	var order_len: int = 0
	var order_ok: bool = true
	for side in range(2):
		var units = engine.units(side)
		for i in range(units.size()):
			var initiative: int = engine.initiative(units[i], side, i)
			if initiative < 0 or initiative > 255:
				order_ok = false
			order_len += 1
	_check(order_ok, "Initiative 全部 ∈ [0,255]（Q8 封顶）")
	_check(order_len == engine.allies.size() + engine.enemies.size(),
		"行动序长度 %d == 双方兵数 %d" % [order_len, engine.allies.size() + engine.enemies.size()])
	# 一步普攻（AutoAttackRound）不崩。
	var alive_before: int = 0
	for side in range(2):
		for u in engine.units(side):
			if u.is_alive:
				alive_before += 1
	var result = engine.auto_attack_round()
	_check(engine.round_number == 1, "AutoAttackRound 后 Round == 1")
	_check(result != null and result.events.size() > 0, "普攻回合产生事件")
	_check(result.outcome >= 0 and result.outcome <= 3, "回合末胜负位合法（%d）" % result.outcome)
	_check(engine.pending_interaction == null, "无悬挂交互")
	print("BT2 smoke: sides=%d+%d alive=%d events=%d logs=%d outcome=%d" % [
		engine.allies.size(), engine.enemies.size(), alive_before,
		result.events.size(), result.logs.size(), result.outcome])
	# ── BT3A：BattleEnemyAi 真身（UseEnhancedEnemyAi=true）20 回合连跑 ──
	_bt3a(db)
	_finish(true)


# ── BT3A ──────────────────────────────────────────────────────────────
# 金样例逐字节对表仍属 BT3 前置批）。同 seedBox 全新装载 + 固定引擎 seed
# 跑 20 回合（AutoAttackRound + PlanEnemyRound 决策），断言：
# ① 敌指令 Kind ∈ 源枚举 {Attack, Defend, Tactic, Formation}（AI 四选一）；
# ② 同 seed 两次运行的决策序列（round/slot/Kind/Target/DataId 全串）全等；
# ③ 不崩不越界：plan 覆盖全敌位无 null、指令/事件索引在界内、兵数非负。
# PlanEnemyRound 只读 engine.randomState 不 Next()（源注释：不推进战斗 RNG），
# 预调用与 AdvanceRound 内部调用同值，不影响确定性。

func _bt3a_run(db) -> Dictionary:
	var allies = EncounterRules.build_party(db, 1, 2, [20261204])
	var enemies = EncounterRules.build_party(db, 1, 2, [987654321])
	if allies.is_empty() or enemies.is_empty():
		return {}
	# 固定 seed 下 BuildParty 结果确定；若本局无敌将自带计表（纯兵士局），
	# 挂确定性计表 + 高 INT 让 Tactic 决策/结算分支可被冒烟覆盖
	# （两次运行完全一致；兵士低 INT 时法术得分低于普攻，属源规则正确行为）。
	var has_tactics: bool = false
	for u in enemies:
		if u.tactic_ids != null and u.tactic_ids.size() > 0:
			has_tactics = true
	if not has_tactics:
		for u in enemies:
			u.tactic_ids = [0x01, 0x06, 0x0B, 0x10, 0x16]
			u.intelligence = 200
	# 确定性耐久加固：兵士局默认血量 2~3 回合即分胜负，抬高双方兵数让
	# 20 回合窗口内 Attack/Defend/Tactic 决策与 ReserveEnemyAction 预测链
	# 都能真实跑满（两次运行完全一致）。
	for u in enemies:
		u.soldiers = 5000
		u.max_soldiers = 5000
	for a in allies:
		a.soldiers = 2500
		a.max_soldiers = 2500
	var engine = BattleEngine.new(allies, enemies, 20260315)
	engine.database = db
	engine.use_enhanced_enemy_ai = true
	engine.allied_tactic_ids = [0x13]
	engine.allied_sp = 60
	var seq: Array = []
	var kinds: Dictionary = {}
	var kind_enum = BattleTypes.BattleActionKind
	for r in range(20):
		if engine.outcome != BattleTypes.BattleOutcome.ONGOING:
			break
		var plan = engine.plan_enemy_round()
		if typeof(plan) != TYPE_ARRAY or plan.size() != engine.enemies.size():
			_check(false, "BT3A plan 数组覆盖全敌位（round %d）" % r)
			break
		for i in range(plan.size()):
			var cmd = plan[i]
			if cmd == null:
				_check(false, "BT3A plan[%d] 非 null（round %d）" % [i, r])
				continue
			var kind_ok: bool = cmd.kind == kind_enum.ATTACK or cmd.kind == kind_enum.DEFEND \
				or cmd.kind == kind_enum.TACTIC or cmd.kind == kind_enum.FORMATION
			_check(kind_ok, "BT3A 动作码 ∈ 源枚举（round %d slot %d Kind=%d）" % [r, i, cmd.kind])
			if cmd.kind == kind_enum.ATTACK:
				_check(cmd.target_index >= 0 and cmd.target_index < engine.allies.size(),
					"BT3A Attack 目标界内（round %d slot %d T=%d）" % [r, i, cmd.target_index])
			elif cmd.kind == kind_enum.DEFEND:
				_check(cmd.target_index == 0 and cmd.data_id == 0, "BT3A Defend 零参（round %d slot %d）" % [r, i])
			elif cmd.kind == kind_enum.TACTIC:
				_check(cmd.data_id > 0 and cmd.target_index >= -1 and cmd.target_index <= 4,
					"BT3A Tactic id/目标界内（round %d slot %d id=%X T=%d）" % [r, i, cmd.data_id, cmd.target_index])
			elif cmd.kind == kind_enum.FORMATION:
				_check(cmd.data_id >= 0 and cmd.data_id <= FormationRules.FormationId.BAGUA
					and cmd.target_index >= -1 and cmd.target_index <= 4,
					"BT3A Formation 阵/门界内（round %d slot %d F=%d gate=%d）" % [r, i, cmd.data_id, cmd.target_index])
			kinds[cmd.kind] = int(kinds.get(cmd.kind, 0)) + 1
			seq.append("%d:%d:%d:%d:%d" % [r, i, cmd.kind, cmd.target_index, cmd.data_id])
		var result = engine.auto_attack_round()
		if result == null:
			_check(false, "BT3A AutoAttackRound 非 null（round %d）" % r)
			break
		_check(result.round_number == r + 1, "BT3A 回合号推进（round %d → %d）" % [r, result.round_number])
		_check(result.outcome >= 0 and result.outcome <= 3, "BT3A 胜负位合法（%d）" % result.outcome)
		for ev in result.events:
			_check(ev.side == 0 or ev.side == 1, "BT3A 事件 Side 合法")
			_check(ev.actor_index == -1 or (ev.actor_index >= 0 and ev.actor_index < engine.units(ev.side).size()),
				"BT3A 事件 ActorIndex 界内（%d）" % ev.actor_index)
			_check(ev.target_index >= -1 and ev.target_index <= 4,
				"BT3A 事件 TargetIndex 界内（%d）" % ev.target_index)
		for side in range(2):
			for u in engine.units(side):
				_check(u.soldiers >= 0, "BT3A 兵数非负")
	seq.append("END:%d:%d" % [engine.round_number, engine.outcome])
	return {"seq": seq, "round": engine.round_number, "outcome": engine.outcome, "kinds": kinds}


func _bt3a(db) -> void:
	if db == null:
		return
	var run_a = _bt3a_run(db)
	var run_b = _bt3a_run(db)
	if run_a.is_empty() or run_b.is_empty():
		_check(false, "BT3A 双方装载成功")
		return
	# 确定性断言证据：决策序列全等（全 string 深比较）。
	_check(run_a["seq"] == run_b["seq"], "BT3A 同 seed 两次运行决策序列全等")
	_check(run_a["round"] == run_b["round"] and run_a["outcome"] == run_b["outcome"],
		"BT3A 同 seed 两次运行回合/胜负全等（%d/%d vs %d/%d）" % [run_a["round"], run_a["outcome"], run_b["round"], run_b["outcome"]])
	var kind_enum = BattleTypes.BattleActionKind
	var k_a: Dictionary = run_a["kinds"]
	var names := {kind_enum.ATTACK: "Attack", kind_enum.DEFEND: "Defend", kind_enum.TACTIC: "Tactic", kind_enum.FORMATION: "Formation"}
	var hist := ""
	for kk in names:
		hist += "%s=%d " % [names[kk], int(k_a.get(kk, 0))]
	print("BT3A smoke: decisions=%d rounds=%d outcome=%d kinds[%s] seqHash=%d" % [
		run_a["seq"].size(), run_a["round"], run_a["outcome"], hist, str(run_a["seq"]).hash()])


func _finish(bt3a_done: bool = false) -> void:
	if _fails == 0:
		print("SMOKE BT2 OK")
		if bt3a_done:
			print("SMOKE BT3A OK")
	quit(0 if _fails == 0 else 1)
