extends RefCounted
class_name GameOfficerSheet


static func show_officer_sheet(app, id: int, reserve: bool, back: Callable) -> void:
	app.statistics_officer = id
	app.statistics_reserve = reserve
	app.statistics_lessons = false
	app.statistics_back = back
	app.menu = null
	app.dialogue = null
	app.mode = ScreenMode.STATISTICS


static func update_officer_sheet(app, buttons: int) -> void:
	if (buttons & app.CANCEL_BUTTON) != 0:
		if app.statistics_lessons:
			app.statistics_lessons = false
		else:
			if app.statistics_back != null and app.statistics_back.is_valid():
				app.statistics_back.call()
		return
	if (buttons & app.CONFIRM_BUTTON) != 0:
		app.statistics_lessons = not app.statistics_lessons
	elif (buttons & FieldInputRules.DOWN) != 0:
		app.statistics_lessons = true
	elif (buttons & FieldInputRules.UP) != 0:
		app.statistics_lessons = false
	else:
		var move: int = 1 if (buttons & FieldInputRules.RIGHT) != 0 \
			else (-1 if (buttons & FieldInputRules.LEFT) != 0 else 0)
		var list: Array = app.state.reserve if app.statistics_reserve else app.state.formation
		if move != 0 and list.size() != 0:
			app.statistics_officer = list[(list.find(app.statistics_officer) + move + list.size()) % list.size()]


static func viewing_battle_officer(app) -> bool:
	return app.mode == ScreenMode.BATTLE and app.battle != null \
		and app.battle_controller != null \
		and app.battle_controller.presentation.phase == BattlePhase.STATISTICS


static func draw_selected_enemy(app, target) -> void:
	var slot: int = app.battle_controller.presentation.stats_index
	if slot >= 0 and slot < app.battle.enemies.size():
		draw_officer_sheet(app, target, app.battle.enemies[slot])


static func draw_officer_sheet(app, target, enemy = null) -> void:
	var layout := FieldMenuLayout.new(target)
	var id: int = enemy.id if enemy != null else app.statistics_officer
	var officer = app.database.character(id)
	var profile = NostalgicOfficer.get_entry(id)
	var member = null if (enemy != null or app.statistics_reserve) else app.state.member(id)
	var unit = enemy if enemy != null else (
		BattleLoadout.from_character(app.database, id, app.state.level) if member == null
		else BattleLoadout.from_party(app.database, app.state, member))
	var mark_fallen: bool = enemy == null and (
		app.state.general_state(id, officer) == RosterRules.DEAD_RESERVE_STATE
		if member == null else not app.state.is_alive(member))
	if enemy == null and member == null:
		unit.attack = 0
		unit.defense = 0
	var text := func(value, tx: float, ty: float, twidth: float, tsize: int = 44,
			talign: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
		GameFieldOverview.draw_reference_text(app, target, layout, value, layout.centered(tx, ty, twidth, 64), tsize, null, talign)
	UiSkin.frame(target, Rect2i(-target.center_offset_x, 0, target.canvas_width, GameDisplay.LOGICAL_HEIGHT))
	var dx: float = 0.0 if enemy == null else 47.0
	var dy: float = 0.0 if enemy == null else 26.0
	UiSkin.scaled_portrait(target, app.art, id, layout.centered(-562 + dx, 326 + dy, 200, 200), enemy == null)
	var caption := GameMenus.menu_member_name(app, member) if member != null else UiSkin.officer_name(unit.name, mark_fallen)
	text.call(caption, -559 + dx, 182 + dy, 310, 46, HORIZONTAL_ALIGNMENT_CENTER)
	text.call(profile.style_name if profile != null else null, -559 + dx, 125 + dy, 300, 39, HORIZONTAL_ALIGNMENT_CENTER)
	text.call("兵", -560 + dx, 55 + dy, 150)
	text.call(str(unit.max_soldiers), -558 + dx, dy, 155)
	text.call("等级 " + str(unit.level), -560 + dx, -80 + dy, 245, 38)

	if enemy == null and app.statistics_lessons:
		var skills: Array = []
		for tactic in SanguowaiTactics.player_tactics(officer.id, app.state.level, true):
			skills.append(app.database.tactic(tactic).name)
		var forms: Array = []
		var lessons: Array = profile.lessons() if profile != null else []
		for tactic in SanguowaiTactics.rows():
			if tactic != null and tactic.category == 4 and lessons.has(tactic.sanguowai_id) \
					and tactic.learned_at_levels.size() > 0 and tactic.learned_at_levels[0] <= app.state.level:
				forms.append(tactic.name)
		var grid := func(texts: Array, top: float, height: float, rows: int, empty: String) -> void:
			UiSkin.frame(target, layout.rect(-423, top, 1200, height))
			var used := (texts.size() + 3) >> 2
			var step := (height - 50.0) / maxi(rows, used)
			var first := top - 25.0 - step * 0.5
			if texts.is_empty():
				text.call(empty, -104, first, 540, 39)
			for i in texts.size():
				var y := first - (i >> 2) * step
				text.call(texts[i], -265 + (i % 4) * 291, y,
					260, 42, HORIZONTAL_ALIGNMENT_CENTER)
		grid.call(skills, 490, 630, 6, "暂无计策")
		grid.call(forms, -158, 332, 3, "暂无阵型")
	else:
		var values: Array = [unit.strength, unit.intelligence, unit.agility, unit.attack, unit.defense,
			int(BattleLoadout.restored_strategy_points(unit.intelligence, app.state.maximum_sp)) if enemy == null
			else app.battle.enemy_points(app.battle.enemies.find(enemy))]
		var labels := "武智速攻防谋"
		for i in values.size():
			var y: float = 413 - i * 62.5 if enemy == null else 451 - i * 56.0
			var shift: float = 0.0 if enemy == null else 24.0
			text.call(labels[i], -350 + shift, y, 150)
			text.call(str(values[i]), -200 + shift, y, 150)
			@warning_ignore("integer_division")
			var bars: int = clampi((values[i] + 6) / 7, 0, 36)
			for j in bars:
				var box: Rect2i = layout.rect(-118 + shift + j * 20, y + 9, 15, 30)
				target.fill(box.position.x, box.position.y, box.size.x, box.size.y,
					Color8(255, 255, 255, 255) if j < 2 else Color8(192, 112, 0, 255))
		text.call("武器类型", -318, 16, 214, 40)
		text.call(WeaponRules.officer_label(id, unit.weapon), -126, 16, 108)
		text.call("地 形", -350, -46, 150)
		var terrain: int = profile.terrain if profile != null else 0
		var terrain_label: String = "平" if terrain == 2 else "山" if terrain == 4 else \
			"水" if terrain == 8 else "--"
		text.call(terrain_label, -192, -46, 160)
		if enemy != null:
			UiSkin.frame(target, layout.rect(420, -105, 410, 380))
			var gear := ["武器", "护甲", "头盔", "盾牌", "饰品"]
			for i in gear.size():
				var item_id: int = unit.get(OfficerInventory.SLOTS[i])
				var piece = app.database.item(item_id) if item_id > 0 else null
				var y := -159 - 68 * i
				text.call(gear[i], 484, y, 84, 33)
				text.call(piece.name if piece != null else "无", 600, y, 141, 33)
				text.call(ItemDetails.gear_power(piece), 742, y, 144, 30, HORIZONTAL_ALIGNMENT_RIGHT)
			var known: Array = []
			for tactic in unit.tactic_ids:
				var t = app.database.tactic(tactic)
				known.append(t.name if t != null else null)
			for form in FormationRules.MENU_ORDER:
				if form != FormationRules.FormationId.SCATTER \
						and SanguowaiTactics.enemy_knows_formation(id, unit.level, form, unit.intelligence):
					known.append(FormationRules.name(form))
			UiSkin.frame(target, layout.rect(-400, -105, 800, 380))
			# 最多 14 种计策和 9 种阵，按完整行容量从上排起。
			var columns := 4 if known.size() > 9 else 3
			var cell := 760.0 / columns
			var step := 350.0 / (6 if columns == 4 else 3)
			if known.is_empty():
				text.call("暂无计策和阵型", -110, -120.0 - step * 0.5, 540, 39)
			for i in known.size():
				var y := -120.0 - (floori(float(i) / columns) + 0.5) * step
				text.call(known[i], -380 + (i % columns + 0.5) * cell, y, cell - 6,
						36 if columns == 4 else 42, HORIZONTAL_ALIGNMENT_CENTER)
			return
		var equipment := func(lbl: String, item: int, ex: int, ey: int) -> void:
			text.call(lbl, ex, ey, 90, 42)
			var it = app.database.item(item) if item > 0 else null
			text.call(it.name if it != null else "--", ex + 134, ey, 168, 38)
			text.call(ItemDetails.gear_power(it), ex + 304, ey, 168, 34, HORIZONTAL_ALIGNMENT_RIGHT)
		UiSkin.frame(target, layout.rect(-390, -157, 1000, 323))
		equipment.call("武", member.weapon if member != null else 0, -290, -220)
		equipment.call("头", member.helmet if member != null else 0, 160, -220)
		equipment.call("盾", member.shield if member != null else 0, -290, -320)
		equipment.call("身", member.armor if member != null else 0, 160, -320)
		equipment.call("饰", member.accessory if member != null else 0, -290, -420)

	var arrow := func(ax: float, ay: float, adx: int, ady: int) -> void:
		for i in 5:
			var half: int = (5 - i) * 5
			var rect: Rect2i = layout.centered(ax + adx * i * 5, ay + ady * i * 5,
				float(half * 2) if adx == 0 else 6.0, float(half * 2) if ady == 0 else 6.0)
			target.fill(rect.position.x, rect.position.y, rect.size.x, rect.size.y, UiSkin.white)
	var multiple: bool = (app.state.reserve if app.statistics_reserve else app.state.formation).size() > 1
	if multiple:
		arrow.call(-846, 0, -1, 0)
		arrow.call(846, 0, 1, 0)
	arrow.call(0, 505 if app.statistics_lessons else -505, 0, 1 if app.statistics_lessons else -1)
