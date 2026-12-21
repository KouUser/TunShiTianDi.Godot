# 本体按 lead 批注不在本批（后续波次），依 CampaignKeyEvents 先例
# （campaign_key_events.gd 头注契约，lead 已批准该拆分模式）独立成文件：
#
#   计算属性（Round/HasLivingAlliedStrategist/AlliedSp/AlliedSpSpent/
#   CommandStrategyPoints 等）按 GDScript 属性访问（不加括号，game_state.gd 先例）；
#   方法（Units/CanCommandOfficer/Next/EnemyPoints/Log/
#   FirstLiving）按实例方法调用；字段 enemies/pending/effects/formations
#   直接访问（GDScript 无 private）。
#     var EnemyFormationBreakImmune: bool = false
#     var FormationFlatTerrain: bool = true
#   并对每个公开成员加一行转发 `func Formation(side): return BattleFormations.Formation(self, side)`。
#   formations 元素类型 = BattleFormations.FormationState（本文件 inner class）。
#
#    .SlotCount`（gate 为 int，-1=未指定 → uint 化后必 ≥5）→ 等价展开
#    `gate < 0 or gate >= FormationRules.SlotCount`（FormationError L87 /
#    SetInitialFormation L99 / ConfirmActiveBaguaGate L107）。
# 2. FinishFormationRound L155 `current.Turns > 0 && --current.Turns == 0`
#    前置自减+短路（Turns≤0 时不递减）→ 显式两步展开，逐字语义。
# 3. ResolvePhysicalGate L260 `GateCandidates &= ~((1<<slot)|(1<<prior))`：
#    0..AllGates(31) 的非负掩码，低 5 位结果一致，无高位污染（无回绕差异）。
#    FormationError(…, gate, resolving) 同名 → 私有版更名
#    FormationErrorResolving（原形参顺序/语义不变，头注留痕）。
# 6. `formation = (FormationId)turn.Command.DataId` 与 `DataId=(int)current.Id`
#    → int 恒等（enum=int）。FormationId 全部走 FormationRules.FormationId.*。
# 7. Turn/BattleRoundResult/RomTactic：Turn 属未落地的 BattleEngine（鸭子访问，
#    不写类型标注）；BattleRoundResult/BattleEvent 走 BattleTypes inner class；
#    RomTactic 为 data 层类（tactic.id/tactic.name 字段已落地）。
# 8. Math.Abs（int）→ absi；`"…第" + (opponent.Gate + 1) + "位。"` 的
#     const（class_name 全局，data/battle 双向引用已验证可解析）。

extends RefCounted
class_name BattleFormations

const ALL_GATES: int = (1 << FormationRules.SLOT_COUNT) - 1
const POSITIVE_TACTIC_THRESHOLDS: Array = [6, 8, 12, 15]
const NEGATIVE_TACTIC_THRESHOLDS: Array = [5, 4, 3, 2]


class FormationState extends RefCounted:
	var id: int = 0  # FormationId
	var turns: int = 0
	var gate: int = -1
	# The opposing side narrows these candidates based on actual hits.
	var gate_candidates: int = 0
	var changed_this_round: bool = false
	var pending_dispel: bool = false


static func create_formation_states() -> Array:
	return [FormationState.new(), FormationState.new()]


static func formation(engine, side: int) -> int:
	return engine.formations[side].id


static func formation_turns(engine, side: int) -> int:
	return engine.formations[side].turns


static func formation_gate(engine, side: int) -> int:
	return engine.formations[side].gate


static func formation_gate_candidates(engine, observer_side: int) -> int:
	return engine.formations[observer_side ^ 1].gate_candidates


static func formation_gate_known(engine, observer_side: int) -> bool:
	var candidates: int = formation_gate_candidates(engine, observer_side)
	return candidates != 0 and (candidates & (candidates - 1)) == 0


static func _living_unit_count(engine, side: int) -> int:
	var alive: int = 0
	for unit in engine.units(side):
		if unit.is_alive:
			alive += 1
	return alive


static func knows_formation(engine, side: int, formation, actor_index: int = -1) -> bool:
	if formation == FormationRules.FormationId.SCATTER:
		return true
	if side == 0:
		return engine.has_living_allied_strategist and \
			SanguowaiTactics.knows_formation(engine.allied_strategist_id, engine.formation_level, formation)
	if actor_index >= 0 and actor_index < engine.enemies.size():
		return engine.enemies[actor_index].is_alive and \
			SanguowaiTactics.enemy_knows_formation(engine.enemies[actor_index].id, engine.enemies[actor_index].level, formation, engine.enemies[actor_index].intelligence)
	for enemy in engine.enemies:
		if enemy.is_alive and SanguowaiTactics.enemy_knows_formation(enemy.id, enemy.level, formation, enemy.intelligence):
			return true
	return false


static func _formation_command_queued(engine, actor_index: int) -> bool:
	for entry_key in engine.pending:
		if entry_key != actor_index and engine.pending[entry_key].kind == BattleTypes.BattleActionKind.FORMATION:
			return true
	return false


static func can_form(engine, side: int, formation, actor_index: int = -1) -> bool:
	return formation_error(engine, side, actor_index, formation) == null


static func formation_error(engine, side: int, actor_index: int, formation, gate: int = -1):
	return formation_error_resolving(engine, side, actor_index, formation, gate, false)


static func formation_error_resolving(engine, side: int, actor_index: int, formation, gate: int, resolving: bool):
	var allied: bool = side == 0
	if allied and engine.zuo_ci_stage == ZuoCiTrial.NO_TACTICS:
		return ZuoCiTrial.TACTIC_BAN
	if not FormationRules.is_known(formation):
		return "此阵无法使用。"
	if formation == BattleFormations.formation(engine, side) and not (allied and formation == FormationRules.FormationId.BAGUA):
		return "此阵已生效。"
	if actor_index >= 0:
		if actor_index >= engine.units(side).size() or not engine.can_command_officer(side, actor_index):
			return "该武将无法行动。"
		var actor = engine.units(side)[actor_index]
		if actor.suspicion_turns > 0 or actor.confusion_turns > 0:
			return "该武将无法布阵。"
	if (engine.formations[side].changed_this_round if resolving else allied and _formation_command_queued(engine, actor_index)):
		return "本回合已选过换阵。"
	if formation == FormationRules.FormationId.SCATTER:
		return null
	if _living_unit_count(engine, side) != FormationRules.SLOT_COUNT:
		return "布阵需要五名存活武将。"
	if allied and not engine.has_living_allied_strategist:
		return "需要有效的军师。"
	if engine.effects[side].tactic_immunity != 0:
		return "封策时无法布阵。"
	if not knows_formation(engine, side, formation, actor_index):
		return "尚未习得此阵。"
	if formation == FormationRules.FormationId.BAGUA and (resolving or gate >= 0) and \
			(gate < 0 or gate >= FormationRules.SLOT_COUNT):
		return "请选择生门。"
	var available: int = (engine.allied_sp if resolving else engine.command_strategy_points) if allied else engine.enemy_points(actor_index)
	return "计谋值不足。" if available < FormationRules.cost(formation) else null


## Load a previously paid or script-provided formation before the opening.
static func set_initial_formation(engine, side: int, formation, gate: int = -1) -> bool:
	if engine.round_number != 0 or not FormationRules.can_maintain(formation, _living_unit_count(engine, side)):
		return false
	if formation != FormationRules.FormationId.SCATTER and engine.units(side).size() != FormationRules.SLOT_COUNT:
		return false
	if formation == FormationRules.FormationId.BAGUA and gate == -1:
		gate = engine.next(FormationRules.SLOT_COUNT)
	if formation == FormationRules.FormationId.BAGUA and (gate < 0 or gate >= FormationRules.SLOT_COUNT):
		return false
	_set_formation(engine, side, formation, gate)
	return true


static func confirm_active_bagua_gate(engine, gate: int) -> bool:
	var current = engine.formations[0]
	if current.id != FormationRules.FormationId.BAGUA or (gate < 0 or gate >= FormationRules.SLOT_COUNT):
		return false
	# The source commits the new gate at selection. Backing up to
	# this officer releases the queued cast, but keeps the chosen gate.
	if current.gate != gate:
		current.gate = gate
		current.gate_candidates = ALL_GATES
	return true


static func _set_formation(engine, side: int, formation, gate) -> void:
	var current = engine.formations[side]
	current.id = formation
	current.turns = \
		FormationRules.timed_rounds(formation, engine.next(3)) if formation == FormationRules.FormationId.BACKWATER else \
		(FormationRules.timed_rounds(formation, engine.next(16)) if formation == FormationRules.FormationId.SILENCE else 0)
	current.gate = gate if formation == FormationRules.FormationId.BAGUA else -1
	current.gate_candidates = ALL_GATES if formation == FormationRules.FormationId.BAGUA else 0


static func _start_formation_round(engine) -> void:
	for formation in engine.formations:
		formation.changed_this_round = false


static func _apply_formation(engine, result, turn) -> void:
	var formation: int = turn.command.data_id
	var error = formation_error_resolving(engine, turn.side, turn.index, formation, turn.command.target_index, true)
	if error != null:
		engine.log_message(result, turn, error, true)
		return
	if turn.side == 0:
		var cost: int = FormationRules.cost(formation)
		engine.allied_sp -= cost
		engine.allied_sp_spent += cost
	_set_formation(engine, turn.side, formation, turn.command.target_index)
	engine.formations[turn.side].changed_this_round = true
	var unit_name: String = engine.units(turn.side)[turn.index].name
	var message: String = (unit_name + " 令全军散开。") if formation == FormationRules.FormationId.SCATTER else \
		unit_name + " 布下" + FormationRules.name(formation) + "。"
	_record_formation_change(engine, result, turn.side, turn.index, message)


static func _finish_formation_round(engine, result) -> void:
	for side in range(engine.formations.size()):
		var current = engine.formations[side]
		if current.id == FormationRules.FormationId.SCATTER:
			current.pending_dispel = false
			continue
		var expired: bool = false
		if current.turns > 0:
			current.turns -= 1
			expired = current.turns == 0
		var formation_name: String = FormationRules.name(current.id)
		var prefix: String = "我方" if side == 0 else "敌方"
		var message: String = (prefix + formation_name + "时限已到，队伍散开。") if expired else \
			(prefix + formation_name + "已被解除。") if current.pending_dispel else \
			("" if FormationRules.can_maintain(current.id, _living_unit_count(engine, side)) else prefix + formation_name + "人数不足，队伍散开。")
		current.pending_dispel = false
		if message == "":
			continue
		_set_formation(engine, side, FormationRules.FormationId.SCATTER, -1)
		_record_formation_change(engine, result, side, -1, message)


static func _record_formation_change(engine, result, side: int, actor_index: int, message: String) -> void:
	var current = engine.formations[side]
	result.logs.append(message)
	var ev = BattleTypes.BattleEvent.new()
	ev.kind = BattleTypes.BattleActionKind.NOTICE if actor_index < 0 else BattleTypes.BattleActionKind.FORMATION
	ev.side = side
	ev.actor_index = actor_index
	ev.target_side = side
	ev.target_index = -1
	ev.data_id = current.id
	ev.has_formation_change = true
	ev.formation_side = side
	ev.active_formation = current.id
	ev.formation_turns = current.turns
	ev.formation_gate = current.gate
	ev.text = message
	result.events.append(ev)


static func tactic_formation_error(engine, side: int, tactic_id: int):
	if FormationRules.blocks_tactic(formation(engine, side), formation(engine, side ^ 1), tactic_id):
		return "当前阵势无法使用此计。"
	if (tactic_id == FormationRules.BREAK_TACTIC_ID or tactic_id == FormationRules.IDENTIFY_TACTIC_ID) and \
			engine.effects[side].tactic_immunity != 0:
		return "封策时无法使用此计。"
	var defender = engine.formations[side ^ 1]
	if tactic_id == FormationRules.BREAK_TACTIC_ID:
		if defender.id == FormationRules.FormationId.SCATTER:
			return "对方没有阵势可解。"
		if side == 0 and engine.enemy_formation_break_immune:
			return "此阵势暂时无法解除。"
		if defender.pending_dispel:
			return "对方阵势即将解除。"
	if tactic_id == FormationRules.IDENTIFY_TACTIC_ID:
		if defender.id != FormationRules.FormationId.BAGUA:
			return "对方没有可识别的阵门。"
		if formation_gate_known(engine, side):
			return "已经识得对方的生门。"
	return null


static func tactic_threshold(engine, side: int, intelligence: int, target_intelligence: int, tactic_id: int) -> int:
	var own: int = formation(engine, side)
	var opponent: int = formation(engine, side ^ 1)
	var difference: int = intelligence - target_intelligence
	var magnitude: int = absi(difference)
	var bucket: int = 3 if magnitude >= 100 else (2 if magnitude >= 50 else (1 if magnitude >= 10 else 0))
	var threshold: int = POSITIVE_TACTIC_THRESHOLDS[bucket] if difference >= 0 else NEGATIVE_TACTIC_THRESHOLDS[bucket]
	# 解阵仍比智力，但不受待解除阵势的抗计惩罚。
	if tactic_id == FormationRules.BREAK_TACTIC_ID and opponent in [FormationRules.FormationId.FISH, FormationRules.FormationId.BAGUA]:
		opponent = FormationRules.FormationId.SCATTER
	threshold = FormationRules.hit_threshold(own, opponent, threshold)
	if tactic_id == SanguowaiTactics.ESCAPE:
		return maxi(12, threshold) if engine.is_fixed_battle else 16
	return threshold


static func tactic_power_multiplier(engine, side: int, tactic_id: int) -> int:
	if not SanguowaiTactics.is_damage_tactic(tactic_id):
		return 256
	return FormationRules.incoming_tactic_multiplier(formation(engine, side ^ 1))


static func _tactic_succeeds(engine, turn, intelligence: int, target_intelligence: int, tactic_id: int) -> bool:
	return engine.next(16) < tactic_threshold(engine, turn.side, intelligence, target_intelligence, tactic_id)


static func _apply_formation_tactic(engine, result, turn, tactic, actor) -> void:
	var opponent_side: int = turn.side ^ 1
	var opponent = engine.formations[opponent_side]
	if tactic.id == FormationRules.BREAK_TACTIC_ID:
		var target: int = engine.first_living(engine.units(opponent_side))
		if target < 0 or not _tactic_succeeds(engine, turn, actor.intelligence, engine.units(opponent_side)[target].intelligence, tactic.id):
			engine.log_message(result, turn, tactic.name + " 未能奏效。", true)
			return
		opponent.pending_dispel = true
		engine.log_message(result, turn, "%s使用%s。\n%s的%s将在回合末散开。" % [
			actor.name, tactic.name, BattleTacticText.army(opponent_side), FormationRules.name(opponent.id)])
	else:
		opponent.gate_candidates = 1 << opponent.gate
		engine.log_message(result, turn, "%s使用%s。\n识破八卦阵，生门在第%d位。" % [
			actor.name, tactic.name, opponent.gate + 1])


# A physical reflection rewrites the recipient once. Both the
# strategy UI and AI may use observed feedback without peeking at gates.
static func _resolve_physical_gate(engine, attacking_side: int, target_side: int, slot: int) -> int:
	var target = engine.formations[target_side]
	if target_side == attacking_side or target.id != FormationRules.FormationId.BAGUA:
		return 0
	if slot == target.gate:
		target.gate_candidates = 1 << slot
		return 0
	var prior: int = (slot + FormationRules.SLOT_COUNT - 1) % FormationRules.SLOT_COUNT
	if slot == FormationRules.reflection_gate(target.gate):
		target.gate_candidates = 1 << prior
		return 1
	target.gate_candidates &= ~((1 << slot) | (1 << prior))
	return -1
