extends RefCounted
class_name GameProgression

const ProgressionScript := preload("res://game/state/progression.gd")
const NostalgicOfficerScript := preload("res://game/data/nostalgic_officer.gd")


## 军师决定可选计策和阵法，孟德新书也参与任职判定。
static func strategist(app):
	var member = app.state.member(app.state.strategist_id)
	if not app.state.is_alive(member) or not app.state.formation.has(member.id):
		return null
	var officer = app.database.character(member.id)
	if member.accessory == OfficerLoot.MENGDE_BOOK:
		officer = BattleLoadout.from_party(app.database, app.state, member)
	return officer if NostalgicOfficerScript.can_advise(officer) else null


static func recalculate_strategy_capacity(app) -> void:
	if strategist(app) == null:
		app.state.strategist_id = -1
		app.state.strategy_capacity = 0
	else:
		app.state.strategy_capacity = BattleLoadout.party_strategy_capacity(app.database, app.state)
	app.state.sp = BattleLoadout.available_strategy_points(app.state.strategy_capacity, app.state.spent_sp)


## 设置总经验后驱动原版升级序列（completed 为升级演出完成回调）。
static func apply_experience_total(app, experience: int, completed: Callable) -> void:
	if app.level_up_sequence != null:
		push_error("A source level-up continuation is already active.")
		return
	app.state.experience = ProgressionScript.clamp_experience(experience)
	app.run_level_ups(completed)


## 主线结局到通关存档之间没有战斗窗口，直接结算积存的经验。
static func unlock_postgame(app) -> void:
	app.state.campaign_cleared = true
	var sequence := LevelUpSequence.new(app.database, app.state)
	while not sequence.finished:
		if sequence.next() == null:
			return
	recalculate_strategy_capacity(app)
