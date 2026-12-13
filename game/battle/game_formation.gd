extends RefCounted
class_name GameFormation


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
		skills.append(skill_row(app, id, deployed))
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
