extends RefCounted
class_name GameProgression

const ProgressionScript := preload("res://game/state/progression.gd")
const NostalgicOfficerScript := preload("res://game/data/nostalgic_officer.gd")


## 否则按智力恢复统御点数（$B851 语义在 BattleLoadout 桩内）。
static func recalculate_strategy_capacity(app) -> void:
	var member = app.state.member(app.state.strategist_id)
	var strategist = app.database.character(app.state.strategist_id)
	if member != null and member.accessory == OfficerLoot.MENGDE_BOOK:
		strategist = BattleLoadout.from_party(app.database, app.state, member)
	if not app.state.is_alive(member) or not NostalgicOfficerScript.can_advise(strategist):
		app.state.strategist_id = -1
		app.state.strategy_capacity = 0
	else:
		app.state.strategy_capacity = BattleLoadout.restored_strategy_points(
				strategist.intelligence, app.state.maximum_sp)
	app.state.sp = maxi(0, app.state.strategy_capacity - app.state.spent_sp)


## 设置总经验后驱动原版升级序列（completed 为升级演出完成回调）。
static func apply_experience_total(app, experience: int, completed: Callable) -> void:
	if app.level_up_sequence != null:
		push_error("A source level-up continuation is already active.")
		return
	app.state.experience = ProgressionScript.clamp_experience(experience)
	app.run_level_ups(completed)
