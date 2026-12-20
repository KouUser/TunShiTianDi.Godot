class_name GameOfficerSheet
extends RefCounted
## 队伍、编所和战场查看共用一页，敌方的能力按本场实际出战配置显示。

const STAT_LABELS := ["武力", "智力", "速度", "攻击", "防御", "谋略"]
const HEADING := Color8(248, 218, 157)
const TRACK := Color8(78, 75, 75)
const BAR := Color8(231, 162, 74)
const PANEL_WIDTH := 1680
const TOP_HEIGHT := 490
const GAP := 22
const LESSON_ROW := 66
# 三个入口都预留五行，能放下 25 个计策和 10 个阵法。换将只更新内容。
const LESSON_ROWS := 5
const LESSON_HEIGHT := 106 + LESSON_ROWS * LESSON_ROW
const SHEET_HEIGHT := TOP_HEIGHT + GAP + LESSON_HEIGHT


static func show_officer_sheet(app, id: int, reserve: bool, back: Callable) -> void:
	app.statistics_officer = id
	app.statistics_reserve = reserve
	app.statistics_back = back
	app.menu = null
	app.dialogue = null
	app.mode = ScreenMode.STATISTICS


static func update_officer_sheet(app, buttons: int) -> void:
	if (buttons & app.CANCEL_BUTTON) != 0:
		if app.statistics_back != null and app.statistics_back.is_valid():
			app.statistics_back.call()
		return
	var move := int((buttons & FieldInputRules.RIGHT) != 0) - int((buttons & FieldInputRules.LEFT) != 0)
	var list: Array = app.state.reserve if app.statistics_reserve else app.state.formation
	if move != 0 and not list.is_empty():
		app.statistics_officer = list[posmod(list.find(app.statistics_officer) + move, list.size())]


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
	# 超宽屏按高度封顶，上下各留六个逻辑像素。
	layout.scale = minf(layout.scale, (GameDisplay.LOGICAL_HEIGHT - 12.0) / SHEET_HEIGHT)
	var id: int = enemy.id if enemy != null else app.statistics_officer
	var profile = NostalgicOfficer.get_entry(id)
	var member = app.state.member(id) if enemy == null and not app.statistics_reserve else null
	var unit = enemy
	var fallen := false
	if member != null:
		unit = BattleLoadout.from_party(app.database, app.state, member)
		fallen = not app.state.is_alive(member)
	elif enemy == null:
		unit = BattleLoadout.from_character(app.database, id, app.state.level)
		unit.attack = 0
		unit.defense = 0
		fallen = app.state.general_state(id, app.database.character(id)) == RosterRules.DEAD_RESERVE_STATE
	var caption := GameMenus.menu_member_name(app, member) if member != null else UiSkin.officer_name(unit.name, fallen)
	var tactics: Array[String] = []
	var ids: Array = unit.tactic_ids if enemy != null else BattleLoadout.available_field_tactics(id, unit.level)
	for key in ids:
		var tactic = app.database.tactic(key)
		if tactic != null:
			tactics.append(tactic.name)
	var forms := _formations(unit, profile, enemy != null)
	var top := SHEET_HEIGHT * 0.5
	var lower := top - TOP_HEIGHT - GAP
	var left := -PANEL_WIDTH * 0.5
	_draw_identity(app, target, layout, layout.rect(left, top, 504, TOP_HEIGHT),
			unit, profile, caption, fallen, enemy != null)
	_draw_stats(app, target, layout, layout.rect(-314, top, 570, TOP_HEIGHT), unit, enemy != null)
	_draw_gear(app, target, layout, layout.rect(278, top, 562, TOP_HEIGHT), unit)
	_draw_lessons(app, target, layout, layout.rect(left, lower, 1096, LESSON_HEIGHT),
			"习得计策", tactics, 5)
	_draw_lessons(app, target, layout, layout.rect(278, lower, 562, LESSON_HEIGHT),
			"习得阵法", forms, 2)
	var roster: Array = app.battle.enemies if enemy != null else (
			app.state.reserve if app.statistics_reserve else app.state.formation)
	if roster.size() > 1:
		UiSkin.get_left_cursor(target, layout.centered(-862, 0, 18, 32))
		UiSkin.get_right_cursor(target, layout.centered(862, 0, 18, 32))


static func _formations(unit, profile, enemy: bool) -> Array[String]:
	var forms: Array[String] = []
	var lessons: Array = profile.lessons() if profile != null and not enemy else []
	for form in FormationRules.MENU_ORDER:
		if enemy:
			if form == FormationRules.FormationId.SCATTER or not SanguowaiTactics.enemy_knows_formation(
					unit.id, unit.level, form, unit.intelligence):
				continue
		else:
			var row = SanguowaiTactics.formation(form)
			if not lessons.has(row.sanguowai_id) or not SanguowaiTactics.unlocked(row, unit.level):
				continue
		forms.append(FormationRules.name(form))
	return forms


static func _pair(app, target, layout, rect: Rect2i, label: String, value: String) -> void:
	GameFieldOverview.draw_reference_text(app, target, layout, label, rect, 39, UiSkin.muted)
	GameFieldOverview.draw_reference_text(app, target, layout, value, rect, 40, null, HORIZONTAL_ALIGNMENT_RIGHT)


static func _draw_identity(app, target, layout: FieldMenuLayout, bounds: Rect2i,
		unit, profile, caption: String, fallen: bool, enemy: bool) -> void:
	UiSkin.frame(target, bounds)
	var pad := layout.pixels(32)
	var inner := bounds.grow(-pad)
	var width := layout.pixels(210)
	var portrait := Rect2i(inner.position, Vector2i(width, width))
	UiSkin.scaled_portrait(target, app.art, unit.id, portrait, not enemy)
	var info := Rect2i(portrait.end.x + pad, inner.position.y, inner.size.x - width - pad, width)
	var style: String = profile.style_name if profile != null else ""
	GameFieldOverview.draw_reference_text(app, target, layout, caption, FieldMenuLayout.row(info, 0, 3),
			46, HEADING, HORIZONTAL_ALIGNMENT_CENTER)
	if not style.is_empty():
		GameFieldOverview.draw_reference_text(app, target, layout, style, FieldMenuLayout.row(info, 1, 3),
				40, null, HORIZONTAL_ALIGNMENT_CENTER)
	_pair(app, target, layout, FieldMenuLayout.row(info, 2, 3), "历练", str(unit.level))
	var details := inner.grow_individual(0, -width - layout.pixels(12), 0, 0)
	var troops := "%d/%d" % [0 if fallen else unit.soldiers, unit.max_soldiers]
	_pair(app, target, layout, FieldMenuLayout.row(details, 0, 3), "兵力", troops)
	var family := WeaponRules.officer_label(unit.id, unit.weapon)
	_pair(app, target, layout, FieldMenuLayout.row(details, 1, 3), "武器类型", family)
	var terrain: int = profile.terrain if profile != null else 0
	var terrain_name: String = {2: "平", 4: "山", 6: "林", 8: "水"}.get(terrain, "--")
	var line := FieldMenuLayout.row(details, 2, 3)
	var map := line
	map.size.x = layout.pixels(145)
	_pair(app, target, layout, map, "地形", terrain_name)
	var formation: int = app.battle.formation(1) if enemy else app.state.map_formation_id
	var odds := BattleRules.critical_odds(unit, formation)
	var chance := ("%.2f" % (100.0 * odds.x / odds.y)).trim_suffix(".00") + "%"
	_pair(app, target, layout, line.grow_individual(-layout.pixels(196), 0, 0, 0), "会心", chance)


static func _draw_stats(app, target, layout: FieldMenuLayout, bounds: Rect2i, unit, enemy: bool) -> void:
	UiSkin.frame(target, bounds)
	var strategy: int = app.battle.enemy_points(app.battle.enemies.find(unit)) if enemy \
		else BattleLoadout.restored_strategy_points(unit.intelligence, app.state.maximum_sp)
	var unlimited: bool = enemy and app.battle.unlimited_enemy_sp
	var values := [unit.strength, unit.intelligence, unit.agility, unit.attack, unit.defense, strategy]
	var inner := bounds.grow(-layout.pixels(30))
	# 只对整条的宽高取整一次，六行使用同一把尺。超出量表的数值仍原样显示。
	var x := inner.position.x + layout.pixels(218)
	var width := inner.end.x - x
	var height := layout.pixels(24)
	for i in values.size():
		var line := FieldMenuLayout.row(inner, i, values.size())
		var label := line
		label.size.x = layout.pixels(186)
		var value := "无限" if unlimited and i == values.size() - 1 else str(values[i])
		_pair(app, target, layout, label, STAT_LABELS[i], value)
		var y := line.get_center().y - (height >> 1)
		target.fill(x, y, width, height, TRACK)
		var filled := roundi(width * clampf(values[i] / 255.0, 0.0, 1.0))
		if filled > 0:
			target.fill(x, y, filled, height, BAR)


static func _draw_gear(app, target, layout: FieldMenuLayout, bounds: Rect2i, unit) -> void:
	UiSkin.frame(target, bounds)
	var inner := bounds.grow(-layout.pixels(30))
	GameFieldOverview.draw_reference_text(app, target, layout, "当前装备", FieldMenuLayout.row(inner, 0, 6),
			42, HEADING, HORIZONTAL_ALIGNMENT_CENTER)
	for i in OfficerInventory.SLOTS.size():
		var item_id: int = unit.get(OfficerInventory.SLOTS[i])
		var piece = app.database.item(item_id) if item_id > 0 else null
		var line := FieldMenuLayout.row(inner, i + 1, 6)
		GameFieldOverview.draw_reference_text(app, target, layout, FieldEquipmentView.SLOT_LABELS[i], line, 38, UiSkin.muted)
		var name_box := line.grow_individual(-layout.pixels(110), 0, -layout.pixels(193), 0)
		GameFieldOverview.draw_reference_text(app, target, layout, piece.name if piece != null else "无", name_box, 40)
		var effect := line.grow_individual(-layout.pixels(318), 0, 0, 0)
		GameFieldOverview.draw_reference_text(app, target, layout, ItemDetails.gear_power(piece), effect,
				36, UiSkin.muted, HORIZONTAL_ALIGNMENT_RIGHT)


static func _draw_lessons(app, target, layout: FieldMenuLayout, bounds: Rect2i,
		title: String, names: Array[String], columns: int) -> void:
	UiSkin.frame(target, bounds)
	var pad := layout.pixels(24)
	var inner := bounds.grow(-pad)
	var heading := inner
	heading.size.y = layout.pixels(58)
	GameFieldOverview.draw_reference_text(app, target, layout, title, heading, 42, HEADING, HORIZONTAL_ALIGNMENT_CENTER)
	var grid := inner.grow_individual(0, -heading.size.y, 0, 0)
	if names.is_empty():
		GameFieldOverview.draw_reference_text(app, target, layout, "暂未习得", grid, 38, UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)
		return
	# 单行时整组居中，多行时共用固定列距。
	var rows := maxi(LESSON_ROWS, ceili(float(names.size()) / columns))
	if names.size() <= columns:
		grid = FieldMenuLayout.row(grid, 0, 1, layout.pixels(LESSON_ROW))
		var width := mini(grid.size.x, layout.pixels(220) * names.size())
		grid.position.x += (grid.size.x - width) >> 1
		grid.size.x = width
		columns = names.size()
		rows = 1
	var step := float(grid.size.x) / columns
	for i in names.size():
		var cell := FieldMenuLayout.row(grid, floori(float(i) / columns), rows)
		cell.position.x += roundi(i % columns * step)
		cell.size.x = floori(step)
		GameFieldOverview.draw_reference_text(app, target, layout, names[i], cell, 40, null, HORIZONTAL_ALIGNMENT_CENTER)
