extends RefCounted
class_name GameFormation


## 行军列表会过滤未习得的阵法，说明按阵法编号取，不能按列表位置取。
const FIELD_EFFECTS := {
	FormationRules.FormationId.SCATTER: [
		"解除当前阵法，恢复通常的攻防和速度。", "不消耗计谋值，队伍不足五人也可散阵。"],
	FormationRules.FormationId.CRANE: [
		"全军普攻增强，中军的伤害最高。", "中军受到的普攻伤害也增加约三成。"],
	FormationRules.FormationId.WHITE_HORSE: [
		"全军提速，对冲方阵可连续攻击两次。", "受到的所有计策伤害增加五成。"],
	FormationRules.FormationId.SQUARE: [
		"全军攻防提高，行动变慢。", "第1、3、5位进攻时，敌方城防减伤减半。"],
	FormationRules.FormationId.FISH: [
		"两翼攻弱守强，中间三将普攻增强。", "敌军施计的命中判定减半，解阵计除外。"],
	FormationRules.FormationId.ARROW: [
		"中军普攻大幅增强，两翼攻弱守强。", "我军施计的命中判定提高三档。"],
	FormationRules.FormationId.LINE: [
		"全军速度提高10点，抢先出手。", "平地上普攻增强五成，所受普攻伤害增加四成。"],
	FormationRules.FormationId.BACKWATER: [
		"全军普攻伤害翻倍，持续3至5回合。", "无法撤退，受到的所有计策伤害翻倍。"],
	FormationRules.FormationId.SILENCE: [
		"提高闪避，所受普攻伤害减半。", "持续2至7回合，期间部分计策无法使用。"],
	FormationRules.FormationId.BAGUA: [
		"生门正常受击，下一位反弹普攻。", "其余三门挡住普攻，须五人存活才能维持。"],
}


static func show_field_formations(app) -> void:
	if not GameFieldTactics.require_strategist(app):
		return
	var current: int = app.state.map_formation_id
	var entries: Array = []
	var skills: Array = []
	var selected: int = 0
	for id in FormationRules.MENU_ORDER:
		var deployed: bool = id == current
		if not deployed and not SanguowaiTactics.knows_formation(app.state.strategist_id, app.state.level, id):
			continue
		if deployed:
			selected = entries.size()
		var captured_id: int = id
		var choose := func() -> void: confirm_field_formation(app, captured_id)
		entries.append(MenuEntry.new(FormationRules.name(id), choose))
		var row := skill_row(app, id, deployed)
		var status := "当前阵法" if deployed else ""
		if not row[1]:
			status = field_formation_error(app, id)
		row.append(FIELD_EFFECTS[id])
		row.append(status)
		skills.append(row)
	var back := func() -> void:
		GameFieldTactics.show_field_tactics(app)
	GameMenus.show_menu(app, "", entries, back)
	@warning_ignore("integer_division")
	var rows: int = (entries.size() + 1) / 2
	GameMenus.configure_menu(app, 17, 17, 78, rows)
	app.menu.selection = selected
	GameFieldOverview.present_field_skills(app, skills, "暂无可用阵法")


## 阵法面板一行的呈现数据：[花费, 是否可用]。
static func skill_row(app, id: int, deployed: bool) -> Array:
	return [FormationRules.cost(id), deployed or field_formation_error(app, id) == null]


static func field_formation_error(app, id: int):
	var strategist = GameFieldTactics.field_strategist(app)
	if strategist == null:
		return "须任命军师"
	if app.state.map_formation_id == id:
		return "此阵已生效"
	if not FormationRules.can_carry(id):
		return "只能在战中布阵"
	if id == FormationRules.FormationId.SCATTER:
		return null
	if not SanguowaiTactics.knows_formation(app.state.strategist_id, app.state.level, id):
		return "尚未习得此阵"
	var living: int = 0
	for ignored in app.state.active_party():
		living += 1
	if living != FormationRules.SLOT_COUNT:
		return "需五员存活武将"
	var points: int = int(GameFieldTactics.field_tactic_points(app, strategist))
	return "计谋值不足" if points < FormationRules.cost(id) else null


static func confirm_field_formation(app, id: int) -> void:
	var error = field_formation_error(app, id)
	if error != null:
		var retry := func() -> void: show_field_formations(app)
		GameDialogue.say(app, str(error) + "。", -1, retry)
		return
	var prompt: String = "散开阵势？" if id == FormationRules.FormationId.SCATTER \
		else "布" + FormationRules.name(id) + "？"
	var apply := func() -> void: apply_field_formation(app, id)
	var back := func() -> void: show_field_formations(app)
	GameFieldTactics.show_field_skill_confirmation(app, prompt + "（" + str(FormationRules.cost(id)) + "点计谋）", apply, back)


static func apply_field_formation(app, id: int) -> void:
	var error = field_formation_error(app, id)
	if error != null or not app.state.set_map_formation(id):
		var retry := func() -> void: show_field_formations(app)
		GameDialogue.say(app, str(error if error != null else "此阵无法使用") + "。", -1, retry)
		return
	app.state.spent_sp = maxi(0, app.state.spent_sp) + FormationRules.cost(id)
	app.recalculate_strategy_capacity()
	var done := func() -> void: show_field_formations(app)
	GameDialogue.say(app, "队伍已散开。" if id == FormationRules.FormationId.SCATTER \
			else FormationRules.name(id) + "已布成。", -1, done)
