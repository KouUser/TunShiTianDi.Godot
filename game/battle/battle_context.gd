class_name BattleContext
extends RefCounted

## 单场对战共享状态。负责队伍、指令、阵法、目标、随机数与战报，不推进回合。
const _UINT32_MASK: int = 0xFFFFFFFF

var allies: Array = []
var enemies: Array = []
var pending: Dictionary = {}
var random_state: int = 1
var effects: Array[BattleTeamEffects] = []
var initial_enemy_ability: int = 0
var initial_enemy_food_ability: int = 0
var active_turns = null
# 每战只给入场时存活的持书人一次机会，独立于角色存档。
var revival_available := {}
var next_turn: int = 0
var forfeit_allied_actions: bool = false
var _allied_strategist_lost: bool = false
var round_allied_tactic_ids = null
var interaction_turn: Turn
var recruited_character_ids: Array = []

var formations: Array = []
var formation_level: int = 1
var enemy_formation_break_immune: bool = false
var formation_flat_terrain: bool = true
# 默认逐将选招，启用协同策略后敌军统一规划。
var use_enhanced_enemy_ai: bool = false

var database = null
var outcome: int = 0
var round_number: int = 0
var zuo_ci_stage := 0
var unlimited_enemy_sp: bool:
	get: return zuo_ci_stage > 0
# 只记录已经出手的敌方行动，预览选招不写状态。
var last_enemy_control_round := -10
var last_enemy_heal_round := -10
var last_enemy_assassination_round := -10
var enemy_control_targets := {}
var allied_sp: int = 0
var enemy_sp: int = 0
var enemy_officer_sp = null


## 敌将的个人谋略只用于判定可用计策和阵法，施放不扣点。
func initialize_enemy_tactics() -> void:
	if unlimited_enemy_sp:
		# 幻影沿用我军装备后的属性，各自按敌将规则习得计策，费用判定始终按满点。
		enemy_sp = 255
		enemy_officer_sp = null
		for unit in enemies:
			unit.tactic_ids = SanguowaiTactics.enemy_tactics(unit.id, unit.level, unit.intelligence, unit.strength)
		return
	enemy_sp = 0
	enemy_officer_sp = []
	for i in range(enemies.size()):
		var officer = enemies[i]
		var points := SanguowaiTactics.enemy_strategy_points(officer.id, officer.level, officer.intelligence)
		enemy_officer_sp.append(points)
		enemy_sp += points


func enemy_points(slot: int) -> int:
	if enemy_officer_sp != null and slot >= 0 and slot < enemy_officer_sp.size():
		return enemy_officer_sp[slot]
	return enemy_sp


var allied_tactic_ids: Array = []
# 军师可以在五名出战武将之外。-1 表示没有指定军师。
var allied_strategist_id: int = -1
var allied_sp_spent: int = 0
var allied_starting_sp_spent: int = 0
var allied_strategy_capacity: int = 0
var allied_sp_restored: int = 0
var allied_strategy_spent: int:
	get:
		return maxi(0, allied_starting_sp_spent + allied_sp_spent - allied_sp_restored)
var allied_strategist_lost: bool:
	get:
		refresh_allied_strategist()
		return _allied_strategist_lost
var has_living_allied_strategist: bool:
	get:
		refresh_allied_strategist()
		return allied_strategist_id >= 0 and not _allied_strategist_lost
var water_nearby: bool = false
var wood_nearby: bool = true
var battle_terrain: int = BattleBackdrop.BackdropTerrain.NONE
var trap_allowed: bool = true
var chapter: int = 0
var fixed_battle_id: int = 0
var is_fixed_battle: bool = false
var previous_wave_loot: Array = [0, null]
var allow_retreat: bool = false
var last_tactic_id: int = 0
var pending_interaction: BattleTypes.BattleInteraction
var command_strategy_points: int:
	get:
		# 选指令时只预留点数，实际执行才扣费。
		var available: int = allied_sp
		for entry_key in pending:
			var command = pending[entry_key]
			if command.kind == BattleTypes.BattleActionKind.TACTIC:
				var tactic = null if database == null else database.tactic(command.data_id)
				available -= 0 if tactic == null else tactic.sp_cost
			elif command.kind == BattleTypes.BattleActionKind.FORMATION:
				available -= FormationRules.cost(command.data_id)
		return maxi(0, available)


class Turn extends RefCounted:
	var side: int = 0
	var index: int = 0
	var initiative: int = 0
	var resolved_target_side: int = 0
	var resolved_target_index: int = 0
	var confused_action: bool = false
	var tactic_command_present: bool = false
	var command: BattleTypes.BattleCommand


func _init(allied_units, enemy_units, seed: int = 1) -> void:
	if allied_units == null or enemy_units == null:
		push_error("ArgumentNullException: units")
		return
	for u in allied_units:
		allies.append(u)
	for u in enemy_units:
		enemies.append(u)
	if allies.size() == 0 or allies.size() > 5 or enemies.size() == 0 or enemies.size() > 5:
		push_error("ArgumentException: An original battle has one to five deployed units per side.")
		return
	random_state = (1 if seed == 0 else seed) & _UINT32_MASK
	chapter = 1
	allow_retreat = true
	enemy_sp = 255
	allied_tactic_ids = []
	for unit in allies + enemies:
		if unit.is_alive and unit.accessory == OfficerLoot.QINGNANG_BOOK:
			revival_available[unit] = true
	for u in enemies:
		initial_enemy_ability += maxi(u.strength, u.intelligence)
		initial_enemy_food_ability += mini(u.strength, u.intelligence)
	effects = [BattleTeamEffects.new(), BattleTeamEffects.new()]
	formations = BattleFormations.create_formation_states()
	update_outcome()


func queue_command(allied_index: int, command) -> void:
	if allied_index < 0 or allied_index >= allies.size():
		push_error("ArgumentOutOfRangeException: alliedIndex")
		return
	if command == null:
		push_error("ArgumentNullException: command")
		return
	pending[allied_index] = command


## 吕布离队后从后排补位，保留已经生成的敌军、谋略和随机数状态。
func replace_allies_before_opening(replacement) -> void:
	if replacement == null:
		push_error("ArgumentNullException: replacement")
		return
	if round_number != 0 or active_turns != null or pending_interaction != null or pending.size() != 0:
		push_error("InvalidOperationException: Allies may only be projected before the opening round.")
		return
	# 最后一名武将离队也允许生成空队，交由正常败北流程处理。
	if replacement.size() > 5:
		push_error("ArgumentException: An original battle deploys at most five allied units. (replacement)")
		return
	var projected: Array = []
	for unit in replacement:
		if unit == null:
			push_error("ArgumentException: An allied slot cannot be null. (replacement)")
			return
		projected.append(unit)
	if formation(0) != FormationRules.FormationId.SCATTER:
		var changed: bool = allies.size() != projected.size()
		var index: int = 0
		while not changed and index < allies.size():
			changed = allies[index].id != projected[index].id
			index += 1
		if changed:
			set_formation(0, FormationRules.FormationId.SCATTER, -1)
	allies.clear()
	for unit in projected:
		allies.append(unit)
	# 等到下一次选指令时再处理军师离队导致的谋略损失。
	refresh_allied_strategist(false)


func clear_queued_command(allied_index: int) -> void:
	if allied_index < 0 or allied_index >= allies.size():
		push_error("ArgumentOutOfRangeException: alliedIndex")
		return
	# 重新选择或返回时释放预留谋略。
	pending.erase(allied_index)


func rom_dialogue(id: int, fallback: String) -> String:
	var dialogue = null if database == null else database.dialogue(id)
	return fallback if dialogue == null else dialogue.text


func status_expired(actor, tactic_id: int) -> String:
	var tactic = null if database == null else database.tactic(tactic_id)
	var tactic_name = null if tactic == null else tactic.name
	return rom_dialogue(0x33f, "<F5>被施加的\n<F8:65D5>过期了") \
		.replace("<F5>", actor.name) \
		.replace("<F8:65D5>", tactic_name if tactic_name != null else ("疑心计" if tactic_id == 0x16 else "离间计"))


func immunity_expired(result, dialogue_id: int) -> void:
	var text: String = rom_dialogue(dialogue_id, "军队失去了计谋的效果").replace("<F5>", enemies[0].name)
	# 双方保护到期共用同一条消息模板。
	source_notice(result, 1, dialogue_id, text)


static func source_notice(result, side: int, dialogue_id: int, text: String) -> void:
	result.logs.append(text)
	var ev = BattleTypes.BattleEvent.new()
	ev.kind = BattleTypes.BattleActionKind.NOTICE
	ev.side = side
	ev.actor_index = -1
	ev.target_index = -1
	ev.source_dialogue_id = dialogue_id
	ev.source_hold_frames = 0x4b
	ev.text = text
	result.events.append(ev)


func tactic_ids_for(side: int, actor_index: int) -> Array:
	if side == 0:
		refresh_allied_strategist()
		return [] if _allied_strategist_lost else ([] if allied_tactic_ids == null else allied_tactic_ids)
	if actor_index >= 0 and actor_index < enemies.size():
		return [] if enemies[actor_index].tactic_ids == null else enemies[actor_index].tactic_ids
	return []


func available_tactic_ids(side: int, actor_index: int) -> Array:
	return tactic_ids_for(side, actor_index)


func refresh_allied_strategist(apply_loss: bool = true) -> void:
	if not _allied_strategist_lost and allied_strategist_id >= 0:
		for unit in allies:
			if unit.id == allied_strategist_id and not unit.is_alive:
				_allied_strategist_lost = true
				break
	if apply_loss and _allied_strategist_lost and active_turns == null:
		# 军师阵亡后在下轮清空可用谋略，失去的点数不算施计消耗。复活不会恢复任命。
		allied_sp = 0
		allied_tactic_ids = []


const TARGET_WEIGHTS: Array = [
	[0], [0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 0, 0, 0],
	[0, 1, 2, 0, 1, 2, 0, 1, 2, 0, 1, 0, 1, 0, 0, 0],
	[0, 1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 0, 1, 2, 0, 0],
	[0, 1, 2, 3, 4, 0, 1, 2, 3, 4, 0, 1, 2, 0, 1, 0]
]


func select_target(targets) -> int:
	var live: Array = []
	for i in range(targets.size()):
		if targets[i].is_alive:
			live.append(i)
	if live.size() == 0:
		return -1
	var weights = TARGET_WEIGHTS[live.size() - 1]
	return live[weights[next(weights.size())]]


func valid_target(targets, requested: int) -> int:
	# 原目标阵亡后按槽位顺延，不重新抽取目标。
	if requested < 0 or requested >= 5:
		return select_target(targets)
	for offset in range(5):
		var index: int = (requested + offset) % 5
		if index < targets.size() and targets[index].is_alive:
			return index
	return -1


func first_living(targets) -> int:
	for index in range(targets.size()):
		if targets[index].is_alive:
			return index
	return -1


func next(maximum: int) -> int:
	random_state ^= (random_state << 13) & _UINT32_MASK
	random_state ^= random_state >> 17
	random_state ^= (random_state << 5) & _UINT32_MASK
	return int(random_state % maxi(1, maximum))


func units(side: int) -> Array:
	return allies if side == 0 else enemies


func can_command_officer(side: int, index: int) -> bool:
	var unit = units(side)[index]
	return unit.is_alive and not effects[side].defectors.has(index) and not effects[side].bound_officers.has(index)


func pending_revival(unit) -> bool:
	return revival_available.has(unit) and not unit.is_alive and not unit.has_fled \
		and unit.accessory == OfficerLoot.QINGNANG_BOOK


func has_combatant(side: int) -> bool:
	for index in range(units(side).size()):
		if can_command_officer(side, index) or pending_revival(units(side)[index]):
			return true
	return false


func update_outcome() -> void:
	if not has_combatant(0):
		outcome = BattleTypes.BattleOutcome.DEFEAT
	elif not has_combatant(1):
		outcome = BattleTypes.BattleOutcome.VICTORY


func log_message(result, turn, message: String, failed: bool = false,
		source_dialogue_id: int = -1) -> void:
	result.logs.append(message)
	var ev = BattleTypes.BattleEvent.new()
	ev.side = turn.side
	ev.actor_index = turn.index
	ev.kind = turn.command.kind
	ev.data_id = turn.command.data_id
	ev.failed = failed
	if failed and ev.kind == BattleTypes.BattleActionKind.TACTIC:
		ev.target_index = -1
		if turn.tactic_command_present and database.tactic(ev.data_id).cursor_attribute != 0:
			ev.target_side = turn.resolved_target_side
			ev.target_index = turn.resolved_target_index
	ev.source_dialogue_id = source_dialogue_id
	ev.text = message
	result.events.append(ev)


func record_effect(result, turn, target_side: int, target_index: int, id: int, amount: int,
		message: String, target_left_battle: bool = false) -> void:
	var targets = units(target_side)
	var has_target: bool = target_index >= 0 and target_index < targets.size()
	var ev = BattleTypes.BattleEvent.new()
	if turn.command.kind == BattleTypes.BattleActionKind.TACTIC and turn.index >= 0:
		ev.tactic_result = message
		message = "%s使用%s。\n%s" % [units(turn.side)[turn.index].name, database.tactic(id).name, message]
	result.logs.append(message)
	ev.side = turn.side
	ev.actor_index = turn.index
	ev.target_side = target_side
	ev.target_index = target_index
	ev.kind = turn.command.kind
	ev.data_id = id
	ev.amount = amount
	ev.target_left_battle = target_left_battle
	ev.has_target_life = has_target
	ev.target_alive = has_target and targets[target_index].is_alive
	ev.text = message
	result.events.append(ev)


func clear_damage_death_status(acting_side: int, target_index: int, target) -> void:
	# 按行动方和槽位清除我方疑心、混乱。敌方误伤同伴也沿用此规则。
	if acting_side != 1 or target.is_alive or target_index < 0 or target_index >= allies.size():
		return
	allies[target_index].suspicion_turns = 0
	allies[target_index].confusion_turns = 0


func formation(side: int) -> int:
	return BattleFormations.formation(self, side)


func formation_turns(side: int) -> int:
	return BattleFormations.formation_turns(self, side)


func formation_gate(side: int) -> int:
	return BattleFormations.formation_gate(self, side)


func formation_gate_candidates(observer_side: int) -> int:
	return BattleFormations.formation_gate_candidates(self, observer_side)


func formation_gate_known(observer_side: int) -> bool:
	return BattleFormations.formation_gate_known(self, observer_side)


func living_unit_count(side: int) -> int:
	return BattleFormations._living_unit_count(self, side)


func knows_formation(side: int, formation, actor_index: int = -1) -> bool:
	return BattleFormations.knows_formation(self, side, formation, actor_index)


func formation_command_queued(actor_index: int) -> bool:
	return BattleFormations._formation_command_queued(self, actor_index)


func can_form(side: int, formation, actor_index: int = -1) -> bool:
	return BattleFormations.can_form(self, side, formation, actor_index)


func formation_error(side: int, actor_index: int, formation, gate: int = -1):
	return BattleFormations.formation_error(self, side, actor_index, formation, gate)


func set_initial_formation(side: int, formation, gate: int = -1) -> bool:
	return BattleFormations.set_initial_formation(self, side, formation, gate)


func confirm_active_bagua_gate(gate: int) -> bool:
	return BattleFormations.confirm_active_bagua_gate(self, gate)


func set_formation(side, formation, gate) -> void:
	BattleFormations._set_formation(self, side, formation, gate)


func start_formation_round() -> void:
	BattleFormations._start_formation_round(self)


func apply_formation(result, turn) -> void:
	BattleFormations._apply_formation(self, result, turn)


func finish_formation_round(result) -> void:
	BattleFormations._finish_formation_round(self, result)


func record_formation_change(result, side: int, actor_index: int, message: String) -> void:
	BattleFormations._record_formation_change(self, result, side, actor_index, message)


func tactic_formation_error(side: int, tactic_id: int):
	return BattleFormations.tactic_formation_error(self, side, tactic_id)


func tactic_threshold(side: int, intelligence: int, target_intelligence: int, tactic_id: int) -> int:
	return BattleFormations.tactic_threshold(self, side, intelligence, target_intelligence, tactic_id)


func tactic_power_multiplier(side: int, tactic_id: int) -> int:
	return BattleFormations.tactic_power_multiplier(self, side, tactic_id)


func tactic_succeeds(turn, intelligence: int, target_intelligence: int, tactic_id: int) -> bool:
	return BattleFormations._tactic_succeeds(self, turn, intelligence, target_intelligence, tactic_id)


func apply_formation_tactic(result, turn, tactic, actor) -> void:
	BattleFormations._apply_formation_tactic(self, result, turn, tactic, actor)


func resolve_physical_gate(attacking_side: int, target_side: int, slot: int) -> int:
	return BattleFormations._resolve_physical_gate(self, attacking_side, target_side, slot)
