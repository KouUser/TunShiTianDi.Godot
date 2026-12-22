class_name BattleCasting
extends RefCounted

## 计策选择和施放条件。下令时预留谋略，实际出手时才扣除。
const HALF_CHANCE_CONTROLS := [0x66, 0x67] # 叛离、缚杀


## 下令和结算共用条件。先检查再扣点，防止禁退、封策和地形不符仍消耗策略值。
static func tactic_cast_error(battle: BattleContext, side: int, tactic, points: int) -> String:
	if side == 0 and battle.zuo_ci_stage == ZuoCiTrial.NO_TACTICS:
		return ZuoCiTrial.TACTIC_BAN
	if side == 0 and battle.zuo_ci_stage == ZuoCiTrial.NO_ATTACK and tactic.id == 0x1C:
		return ZuoCiTrial.ATTACK_BAN
	var error = battle.tactic_formation_error(side, tactic.id)
	if error != null:
		return error
	if battle.effects[side].tactic_immunity > 0 and tactic.id != SanguowaiTactics.DISPEL:
		return "计策被封，请先解策。"
	if tactic.id == SanguowaiTactics.GUARD:
		if battle.effects[side].guard:
			return "全军已有击柔计保护。"
		if side == 0 and _buff_queued(battle, tactic.id):
			return "本回合已安排击柔计。"
	if tactic.id == SanguowaiTactics.ESCAPE and not battle.allow_retreat:
		return "此战无法撤退。"
	if tactic.id in [0x69, 0x6A] and not battle.is_fixed_battle:
		return "仅可用于攻城战。"
	if tactic.category == 0 and battle.water_nearby:
		return "水边不能使用火计。"
	if tactic.category == 1 and not battle.water_nearby:
		return "附近无水，无法施计。"
	if wood_stone_blocked(battle, tactic.sanguowai_id, side):
		return "此处无法使用木石计。"
	if tactic.id == SanguowaiTactics.TRAP and not battle.trap_allowed:
		return "这里无法布设陷井。"
	if points < tactic.sp_cost:
		return "策略点不足。"
	return ""


## FC2 的 $3C:B797 按 $BC3A 战役表拦截缚杀。本作战役编号不同，按实际守将身份判定。
## 首位取开战编队，不因主将败退而令下一位副将获得免疫。
static func enemy_bind_immune(battle: BattleContext, unit) -> bool:
	if battle.zuo_ci_stage > 0:
		return false
	if unit.id <= 4 or unit.id == 0xB4:  # 兵士和海贼
		return false
	if battle.is_fixed_battle and (unit == battle.enemies[0] or battle.fixed_battle_id in [
			0x3D, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x4B, 0x4D, 0x4E, 0x4F]):
		return true
	if SanguowaiTactics.assassination_immune(unit.id) or OfficerStatus.is_lu_bu(unit.id):
		return true
	for drop in OfficerLoot.BOSS_DROPS.values():
		if drop[0] == unit.id:
			return true
	# 黄巾兄弟、黄忠魏延、太史慈陆逊、周仓、庞统和马超的剧情身份。
	return OfficerLoot.SIGNATURE_ALIASES.get(unit.id, unit.id) in [
		0x0D, 0x0E, 0x41, 0x42, 0x5D, 0x69, 0x99, 0x9B, 0xB0]


static func _innate_immunity_reason(battle: BattleContext, target, tactic_id: int) -> String:
	if tactic_id == 0x1A and SanguowaiTactics.assassination_immune(target.id):
		return "此将免疫暗杀"
	if tactic_id == 0x67 and target in battle.enemies and enemy_bind_immune(battle, target):
		return "主将或特殊武将免疫缚杀"
	return ""


static func tactic_immune(battle: BattleContext, target, tactic_id: int) -> bool:
	return SanguowaiTactics.dunjia_blocks(target, tactic_id) or not _innate_immunity_reason(battle, target, tactic_id).is_empty()


## 下令时防止多人重复占用计谋值。行动时只看已经生效的状态。
static func _buff_queued(battle: BattleContext, id: int, target: int = -1) -> bool:
	if battle.active_turns != null:
		return false
	for command in battle.pending.values():
		if command.kind == BattleTypes.BattleActionKind.TACTIC and command.data_id == id \
				and (target < 0 or command.target_index == target):
			return true
	return false


static func tactic_target_error(battle: BattleContext, tactic, index: int) -> String:
	if tactic.id == SanguowaiTactics.DOUBLE_STRIKE:
		if index < 0 or index >= battle.allies.size():
			return "请选择一名我方武将。"
		if battle.effects[0].double_strike.has(index):
			return "该武将已有倍击计。"
		if _buff_queued(battle, tactic.id, index):
			return "本回合已为该武将安排倍击计。"
	if tactic.id == SanguowaiTactics.REFLECT and battle.effects[0].tactic_reflections.has(index):
		return "该武将已有策返保护"
	if tactic.cursor_attribute != 128 or index < 0 or index >= battle.enemies.size():
		return ""
	# 天书在出手后判定。即使武将本身也能免疫，选人时仍可下令。
	if SanguowaiTactics.dunjia_blocks(battle.enemies[index], tactic.id):
		return ""
	return _innate_immunity_reason(battle, battle.enemies[index], tactic.id)


## 解策计在这里仅估算驱散对方增益的概率。己方解控不参与智力对抗。
static func tactic_probability(battle: BattleContext, side: int, actor, target, tactic) -> float:
	if tactic_immune(battle, target, tactic.id):
		return 0.0
	if tactic.category == 3 or tactic.recovery_attribute >= 128 or tactic.id == SanguowaiTactics.REFLECT:
		return 1.0
	var chance := mini(16, battle.tactic_threshold(side, actor.intelligence, target.intelligence, tactic.id)) / 16.0
	if tactic.id == 0x1A:
		return chance * 0.5 * mini(actor.intelligence, 256) / 256.0
	if tactic.id in HALF_CHANCE_CONTROLS:
		return chance * 0.5
	return chance


static func siege_stone(battle: BattleContext, source: int, side: int) -> bool:
	return source in [0x0D, 0x0E, 0x0F] and side == 0 and battle.is_fixed_battle \
			and battle.battle_terrain == BattleBackdrop.BackdropTerrain.CITY


static func wood_stone_blocked(battle: BattleContext, source: int, side: int) -> bool:
	return SanguowaiTactics.is_wood(source) and not battle.wood_nearby and not siege_stone(battle, source, side)
