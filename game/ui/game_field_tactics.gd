extends RefCounted
class_name GameFieldTactics

const FIELD_RETREAT_TACTIC: int = 0x1D
const FIELD_TACTIC_LABELS: Array = ["计 策", "阵 型"]

## Tactics, Save, Settings }（本模块仅 Tactics 有值引用；局部声明避免跨模块
enum FieldCommand { GENERALS, TEAM, EQUIPMENT, ITEMS, TACTICS, SAVE, SETTINGS }


static func field_strategist(app):
	if not app.state.is_alive(app.state.member(app.state.strategist_id)):
		return null
	var strategist = app.database.character(app.state.strategist_id)
	var member = app.state.member(app.state.strategist_id)
	if member.accessory == OfficerLoot.MENGDE_BOOK:
		strategist = BattleLoadout.from_party(app.database, app.state, member)
	return strategist if NostalgicOfficer.can_advise(strategist) else null


static func field_tactic_points(app, strategist) -> int:
	return BattleLoadout.strategy_points_after_appointment(
			strategist.intelligence, app.state.maximum_sp, app.state.spent_sp)


static func require_strategist(app) -> bool:
	if field_strategist(app) != null:
		return true
	app.say("请先任命军师。", -1, func(): app.show_field_command_menu(FieldCommand.TACTICS))
	return false


static func show_field_tactics(app) -> void:
	if not require_strategist(app):
		return
	app.show_menu("", [
		MenuEntry.new(FIELD_TACTIC_LABELS[0], func() -> void: show_field_tactic_list(app)),
		MenuEntry.new(FIELD_TACTIC_LABELS[1], func() -> void: app.show_field_formations()),
	], func() -> void: app.show_field_command_menu(FieldCommand.TACTICS))
	app.configure_menu(177, 145, 62, 2)
	app.present_field_popup(FieldCommand.TACTICS)


static func field_tactic_description(tactic, adviser, state) -> String:
	match tactic.id:
		SanguowaiTactics.SMOKE:
			return "减少遇敌%d步　剩余%d步" % [FieldResourceRules.EFFECT_DURATION, state.smoke_steps]
		SanguowaiTactics.DETOX:
			return "防止毒地损兵%d步　剩余%d步" % [SanguowaiTactics.DETOX_DURATION, state.detox_steps]
		FIELD_RETREAT_TACTIC:
			return "从有出口的洞窟撤回地面"
		SanguowaiTactics.REVIVAL:
			return "复活一人，恢复兵力上限的一成（%d至%d）" % [SanguowaiTactics.REVIVAL_MIN, SanguowaiTactics.REVIVAL_MAX]
	return "单人恢复最多%d兵" % SanguowaiTactics.healing(tactic, adviser.strength, adviser.intelligence)


## 杀毒/烟盾/撤退即身确认。
static func show_field_tactic_list(app) -> void:
	if not require_strategist(app):
		return
	var strategist = field_strategist(app)
	var sp := field_tactic_points(app, strategist)
	var learned := SanguowaiTactics.player_tactics(strategist.id, app.state.level, true)
	var entries: Array = []
	var skills: Array = []
	for id in learned:
		var tactic_id: int = id
		var tactic = app.database.tactic(id)
		if (id >= 0x0B and id <= 0x0F) or id == SanguowaiTactics.REVIVAL:
			entries.append(MenuEntry.new(tactic.name, func() -> void:
				show_field_tactic_targets(app, tactic_id, func() -> void: show_field_tactic_list(app))))
		elif id == SanguowaiTactics.DETOX or id == SanguowaiTactics.SMOKE or id == FIELD_RETREAT_TACTIC:
			entries.append(MenuEntry.new(tactic.name, func() -> void: confirm_field_tactic(app,
				tactic_id, -1, func() -> void: show_field_tactic_list(app),
				func() -> void: show_field_tactic_list(app))))
		else:
			continue
		skills.append([tactic.sp_cost, tactic.sp_cost <= sp, field_tactic_description(tactic, strategist, app.state)])
	app.show_menu("", entries, func() -> void: show_field_tactics(app))
	var rows: int = int((entries.size() + 1) / 2)
	app.configure_menu(17, 17, 112, maxi(1, rows))
	app.present_field_skills(skills, "暂无可用计策")


static func show_field_tactic_targets(app, tactic_id: int, back: Callable) -> void:
	var entries: Array = []
	var roster: Array = []
	for member in app.field_members():
		if tactic_id == SanguowaiTactics.REVIVAL and app.state.is_alive(member):
			continue
		var target_id: int = member.id
		var label: String = app.field_name(member) + " " + str(member.soldiers) + \
			"（" + str(member.maximum_soldiers) + "）"
		entries.append(MenuEntry.new(label, func() -> void: confirm_field_tactic(app, tactic_id,
			target_id, func() -> void: show_field_tactic_targets(app, tactic_id, back), back)))
		roster.append(target_id)
	if entries.is_empty():
		app.say("没有败退的武将。", -1, back)
		return
	app.show_menu("", entries, back)
	app.configure_menu(22, 35, 212, maxi(1, entries.size()))
	app.present_field_party_picker(FieldCommand.TACTICS, -1, roster)


static func confirm_field_tactic(app, tactic_id: int, target_id: int, back: Callable, completed: Callable) -> void:
	var check: Array = check_field_tactic(app, tactic_id, target_id)
	if check[0] != null:
		app.say(check[0], -1, back)
		return
	app.show_field_skill_confirmation("使用" + app.database.tactic(tactic_id).name + "？",
		func() -> void: commit_field_tactic(app, tactic_id, target_id, back, completed), back)


static func show_field_skill_confirmation(app, question: String, confirm: Callable, back: Callable) -> void:
	var list = app.menu
	app.show_menu(question, [
		MenuEntry.new("是", confirm),
		MenuEntry.new("否", back),
	], back)
	app.configure_confirmation_menu()
	app.field_overview_menu = app.menu
	var background := func(target, painter) -> void:
		if list != null:
			list.draw(target, painter)
		DialoguePanel.draw_field_frame(target)
		var frame: Rect2i = DialoguePanel.field_frame(target.canvas_width)
		var scale: float = DialoguePanel.field_scale(target.canvas_width)
		var inset: int = roundi(35 * scale)
		UiSkin.text(target, question, frame.position.x + inset, frame.position.y,
			frame.size.x - 2 * inset, frame.size.y, roundi(42 * scale),
			null, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
	app.menu.background_draw = background


## error==null 即通过）。
static func check_field_tactic(app, tactic_id: int, target_id: int) -> Array:
	var healing: int = 0
	var strategist = field_strategist(app)
	if strategist == null:
		return ["军师未任命。", healing]
	var learned: Array = SanguowaiTactics.player_tactics(strategist.id, app.state.level, true)
	if learned.find(tactic_id) < 0:
		return ["尚未学会。", healing]
	if tactic_id == SanguowaiTactics.SMOKE:
		if app.state.place != 0 and app.navigation.category(app.state.place) != 2:
			return ["此地不能使用。", healing]
		var smoke_active: bool = not app.state.march_effects_explicit or (app.state.march_effect_flags & 4) != 0
		if smoke_active and app.state.smoke_steps >= FieldResourceRules.EFFECT_DURATION:
			return ["护身效果尚满。", healing]
	elif tactic_id == SanguowaiTactics.DETOX:
		if app.state.place != 0 and app.navigation.category(app.state.place) != 2:
			return ["此地不能使用。", healing]
		if app.state.detox_steps >= SanguowaiTactics.DETOX_DURATION:
			return ["杀毒效果尚满。", healing]
	elif tactic_id == FIELD_RETREAT_TACTIC:
		if WorldTransitionRules.find_cave_retreat(app.state, app.database) == null:
			return ["此地不能使用。", healing]
	elif tactic_id == SanguowaiTactics.REVIVAL:
		var recipient = app.state.member(target_id)
		if recipient == null or app.state.is_alive(recipient):
			return ["请选择败退的武将。", healing]
		healing = SanguowaiTactics.revival_soldiers(recipient.maximum_soldiers)
	else:
		if tactic_id < 0x0B or tactic_id > 0x0F:
			return ["此计只能在战斗中使用。", healing]
		var recipient = app.state.member(target_id)
		if not app.state.is_alive(recipient):
			return ["此人无法回复兵力。", healing]
		var missing: int = maxi(0, recipient.maximum_soldiers - recipient.soldiers)
		if missing == 0:
			return ["兵力已满。", healing]
		healing = mini(missing, SanguowaiTactics.healing(
			app.database.tactic(tactic_id), strategist.strength, strategist.intelligence))
		if healing <= 0:
			return ["此人无法回复兵力。", healing]
	return ["策略不足。" if field_tactic_points(app, strategist) < app.database.tactic(tactic_id).sp_cost \
		else null, healing]


static func spend_field_tactic_points(app, id: int) -> void:
	app.state.spent_sp = maxi(0, app.state.spent_sp) + app.database.tactic(id).sp_cost
	app.recalculate_strategy_capacity()
	app.audio_player.play_tactic(SequelTacticAudio.field(id))


static func commit_field_tactic(app, tactic_id: int, target_id: int, back: Callable, completed: Callable) -> void:
	var check: Array = check_field_tactic(app, tactic_id, target_id)
	if check[0] != null:
		app.say(check[0], -1, back)
		return
	var healing: int = check[1]

	if tactic_id == FIELD_RETREAT_TACTIC:
		var change_scene := func() -> void:
			if not WorldTransitionRules.try_retreat_cave(app.state, app.database):
				return
			spend_field_tactic_points(app, tactic_id)
			app.starting_house_music = false
			app.reset_world_visuals()
		app.start_scene_transition(change_scene, true)
		return
	if tactic_id == SanguowaiTactics.SMOKE:
		GameMarch.activate_item(app.state, FieldResourceRules.SMOKE_ITEM)
		app.state.smoke_from_tactic = true
		spend_field_tactic_points(app, tactic_id)
		app.say("烟盾计生效。", -1, completed)
		return
	if tactic_id == SanguowaiTactics.DETOX:
		app.state.detox_steps = SanguowaiTactics.DETOX_DURATION
		spend_field_tactic_points(app, tactic_id)
		app.say("杀毒计生效。", -1, completed)
		return

	var recipient = app.state.member(target_id)
	recipient.soldiers += healing
	recipient.zero_soldier_alive = false
	spend_field_tactic_points(app, tactic_id)
	app.say("武将复归，恢复" + str(healing) + "兵。" if tactic_id == SanguowaiTactics.REVIVAL \
		else "恢复" + str(healing) + "兵。", -1, completed)
