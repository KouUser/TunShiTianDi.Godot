## 战场底栏只显示战斗用法。按战斗编号查询，避免木石计与回复计的习得表行号混淆。
class_name BattleTacticText
extends RefCounted

const T := preload("res://game/data/sanguowai_tactics.gd")
const F := FormationRules.FormationId
const EFFECTS := {
	T.GUARD: "我军全体受到的物理伤害减半。",
	0x13: "封住敌军计策和布阵，解策计除外。",
	0x14: "暂时为我军全体挡住敌军普攻。",
	0x16: "敌将无法行动，每轮有37.5%几率清醒。",
	0x17: "敌将攻击同袍，每轮有37.5%几率清醒。",
	T.DISPEL: "解除我军异常，再尝试驱散敌军增益。",
	0x1A: "使一名敌将直接败退，部分主将免疫。",
	T.DOUBLE_STRIKE: "友将物理伤害翻倍，可叠加奋战和双击。",
	T.ESCAPE: "率全军突围，禁退的战斗中无法使用。",
	0x5F: "敌军水火、木石和陷井计伤害减半。",
	0x66: "解策前持续攻击同袍，主将也可中计。",
	0x67: "解策前无法行动，主将和特殊武将免疫。",
	T.TAUNT: "引一名守将出城，破除城防和击柔。",
	T.FEIGNED_RETREAT: "诱敌全军出城，破除城防和击柔。",
	T.REFLECT: "保护一名友将，反弹下次袭来的敌计。",
	T.TRAP: "削去敌将当前三成兵力，基础上限%d。" % T.TRAP_CAP,
	T.DISPEL_FORMATION: "使敌军阵型在本回合结束时散开。",
	T.IDENTIFY_FORMATION: "识破敌军八卦阵，找出生门。",
	T.SMOKE: "烟幕掩护全军，更易闪避敌军普攻。",
	T.REVIVAL: "复活一名败退武将，恢复一成兵力。",
}

const FORMATIONS := {
	F.SCATTER: "解除当前阵型，全军恢复常态。",
	F.CRANE: "全军攻击提高，中军攻势最强。",
	F.WHITE_HORSE: "全军行动加快，所受计策伤害增加五成。",
	F.SQUARE: "攻守兼备，前排利于攻城，行动较慢。",
	F.FISH: "中间三将主攻，两翼坚守，善防敌计。",
	F.ARROW: "中军主攻，两翼坚守，利于施计。",
	F.LINE: "全军提速，攻击增强，防御减弱。",
	F.BACKWATER: "全军强攻，无法撤退，所受计伤翻倍。",
	F.SILENCE: "隐蔽阵势，利于闪避，部分计策不可用。",
	F.BAGUA: "设生门迷惑敌军，敌军攻错可能遭反击。",
}


static func description(tactic, caster, choosing_target: bool, can_group: bool, group_size: int) -> String:
	if not T.group_selectable(tactic.sanguowai_id):
		return EFFECTS.get(tactic.id, "")
	var scope := "可选单人或全体"
	if choosing_target:
		scope = "全体，左右切换" if group_size > 0 else "单人，左右切换"
		if not can_group:
			scope = "仅一名目标"
	var effect: String
	match tactic.category:
		0:
			effect = "火攻，林地威力提高"
		1:
			effect = "水攻，须在水边施放"
		2:
			effect = "落木伤敌，须有林木" if tactic.sanguowai_id < 0x0D else "飞石伤敌，攻城更强"
		_:
			var amount := T.battle_healing(tactic, caster, T.group_divisor(group_size))
			effect = ("每人最多恢复%d兵" if group_size > 0 else "最多恢复%d兵") % amount
	return effect + "　" + scope


## 同一次施计只报一次。反弹后的损兵归实际受击方，回复量取扣除溢出后的值。
static func group_result(cast: BattleTacticEffects.GroupCast, healing: bool) -> String:
	var losses := [0, 0]
	var missed := 0
	var restored := 0
	var healed := 0
	for event in cast.targets:
		if event.failed:
			missed += 1
		elif event.amount < 0:
			restored -= event.amount
			healed += 1
		else:
			losses[event.target_side] += event.amount
	if healing:
		return "%d人共恢复%d兵。" % [healed, restored] if restored else "全军兵力已满。"
	var parts := PackedStringArray()
	for side in 2:
		if losses[side] > 0:
			parts.append("%s损兵%d" % [army(side), losses[side]])
	if missed == cast.targets.size():
		return "对所有目标均未奏效。"
	if missed > 0:
		parts.append("对%d人无效" % missed)
	return "，".join(parts) + "。" if not parts.is_empty() else "无人损兵。"


static func army(side: int) -> String:
	return "我军" if side == 0 else "敌军"
