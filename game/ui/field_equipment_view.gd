class_name FieldEquipmentView
extends RefCounted
## 一次打开装备菜单对应一份快照。光标移动时只试穿选中的一件，不改动队伍或背包。

const ATTRIBUTES := ["兵力", "武力", "智力", "速度", "攻击", "防御", "会心"]
const CRITICAL := 6
const STAT_GROUPS := [[0, 3], [1, 2], [4, 5]]
const GAIN := "↗"
const LOSS := "↘"
const SLOT_LABELS := ["武器", "护甲", "头盔", "盾牌", "饰品"]
const PAGE_SIZE := 5

var current: Array[int]
var projected: Array[int]
var description: String
var blocked := false
var _selection := -2


func _init(app, owner) -> void:
	current = attributes(app, owner)


## 兵力比较上限，会心比较命中后的实际概率。概率使用万分数，避免差值取整丢失。
static func attributes(app, member) -> Array[int]:
	var unit = BattleLoadout.from_party(app.database, app.state, member)
	var odds := BattleRules.critical_odds(unit, app.state.map_formation_id)
	return [unit.max_soldiers, unit.strength, unit.intelligence, unit.agility, unit.attack,
			unit.defense, roundi(10000.0 * odds.x / odds.y)]


func preview(app, owner, index: int) -> void:
	if _selection == index:
		return
	_selection = index
	var id: int = owner.entry_id(index)
	var item = app.database.item(id) if id != 0 else null
	description = ItemDetails.equipment_description(item)
	projected = []
	blocked = false
	if item == null:
		return
	var sample := GameState.PartyMember.new()
	sample.id = owner.id
	sample.physical_slot = owner.physical_slot
	sample.base_soldiers = owner.base_soldiers
	sample.copy_from(owner)
	sample.soldiers = owner.soldiers
	if not sample.toggle_equipment(index):
		blocked = true
		return
	projected = attributes(app, sample)


static func _value(stat: int, value: int) -> String:
	if stat == CRITICAL:
		return ("%.2f" % (value / 100.0)).trim_suffix(".00") + "%"
	return str(value)


func draw(app, target, painter: RomArt, layout: FieldMenuLayout, owner, index: int,
		spares: Array, panel: MenuPanel, actions: bool) -> void:
	preview(app, owner, index)
	var worn: bool = owner.worn_entry(index)
	UiSkin.frame(target, layout.gear_officer)
	_draw_officer(app, target, painter, layout, owner)
	var slot: int = index - OfficerInventory.WORN if worn and panel.show_cursor and not actions else -1
	_draw_worn(app, target, layout, owner, slot)
	if actions:
		# 操作和交给对象直接借用备用栏，始终露出属性表和装备说明。
		_draw_actions(app, target, layout, panel)
	else:
		_draw_spares(app, target, layout, spares, 0 if worn else panel.selection, panel.show_cursor and not worn)
	_draw_table(app, target, layout)
	UiSkin.frame(target, layout.inventory_details)
	var line := layout.inventory_details.grow_individual(-layout.pixels(38), 0, -layout.pixels(38), 0)
	var caption := description
	if blocked:
		GameFieldOverview.draw_reference_text(app, target, layout, "无法装备", line, 38,
				ItemDetails.change_color(-1), HORIZONTAL_ALIGNMENT_RIGHT)
		line.size.x -= maxi(36, layout.pixels(196))
		if line.size.x < 160:
			caption = ItemDetails.equipment_description(app.database.item(owner.entry_id(index)), true)
	elif not projected.is_empty() and current[CRITICAL] != projected[CRITICAL]:
		# 只在几率改变时借用说明右端，六项常规属性始终留在原位。
		var odds := line
		odds.size.x = maxi(76, layout.pixels(407))
		odds.position.x = line.end.x - odds.size.x
		line.end.x = odds.position.x - layout.pixels(30)
		_draw_stat(app, target, layout, odds, CRITICAL)
		if PixelUiFont.SMALL.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x > line.size.x:
			var item = app.database.item(owner.entry_id(index))
			var effect := "会心+80个百分点" if item.id == OfficerLoot.BENHU_TALLY else ItemDetails.gear_power(item)
			caption = item.name + "　" + effect
	GameFieldOverview.draw_reference_text(app, target, layout, caption, line, 39)


static func _draw_officer(app, target, painter: RomArt, layout: FieldMenuLayout, owner) -> void:
	var face := layout.gear_face
	UiSkin.scaled_portrait(target, painter, owner.id, face, true)
	var pad := face.position.x - layout.gear_officer.position.x
	var right := layout.worn_gear.position.x
	var width := mini(right - face.end.x - pad, maxi(44, layout.pixels(214)))
	var info := Rect2i(face.end.x + pad, face.position.y, width, face.size.y)
	var name := GameMenus.menu_member_name(app, owner)
	var family := WeaponRules.officer_label(owner.id, owner.weapon) + "类"
	var troops := "%d/%d" % [owner.soldiers, owner.maximum_soldiers]
	var bar_height := layout.pixels(18)
	var bar := Rect2i(info.position.x, info.end.y - bar_height, info.size.x, bar_height)
	var count := info
	if face.size.x < 38:
		# 窄窗口的姓名和五位数兵力各占一整行。
		GameFieldOverview.draw_reference_text(app, target, layout, family, info, 36, UiSkin.muted)
		bar = Rect2i(face.position.x, layout.gear_officer.end.y - pad - bar_height,
				right - face.position.x, bar_height)
		var lines := Rect2i(face.position.x, face.end.y, bar.size.x, bar.position.y - face.end.y)
		GameFieldOverview.draw_reference_text(app, target, layout, name,
				FieldMenuLayout.row(lines, 0, 2), 40, null, HORIZONTAL_ALIGNMENT_CENTER)
		count = FieldMenuLayout.row(lines, 1, 2)
	else:
		var profile = NostalgicOfficer.get_entry(owner.id)
		var style: String = profile.style_name if profile != null else ""
		var rows := 3 if style.is_empty() else 4
		info.end.y = bar.position.y - 1
		GameFieldOverview.draw_reference_text(app, target, layout, name, FieldMenuLayout.row(info, 0, rows), 44)
		if not style.is_empty():
			_draw_profile_line(app, target, layout, FieldMenuLayout.row(info, 1, rows), "表字", style)
		_draw_profile_line(app, target, layout, FieldMenuLayout.row(info, rows - 2, rows), "擅长", family)
		count = FieldMenuLayout.row(info, rows - 1, rows)
	GameFieldOverview.draw_reference_text(app, target, layout, troops, count, 38, null, HORIZONTAL_ALIGNMENT_CENTER)
	target.fill(bar.position.x, bar.position.y, bar.size.x, bar.size.y, Color8(82, 81, 84))
	UiSkin.battle_hp(target, bar.position.x, bar.position.y, owner.soldiers, owner.maximum_soldiers,
			false, bar.size.x, bar.size.y)


static func _draw_profile_line(app, target, layout: FieldMenuLayout, line: Rect2i, key: String, value: String) -> void:
	GameFieldOverview.draw_reference_text(app, target, layout, key, line, 38, UiSkin.muted)
	GameFieldOverview.draw_reference_text(app, target, layout, value, line, 39, null, HORIZONTAL_ALIGNMENT_RIGHT)


## 三列两行，首列给五位兵力多留两个数字的位置。
func _draw_table(app, target, layout: FieldMenuLayout) -> void:
	UiSkin.frame(target, layout.gear_stats)
	var content := layout.gear_stats.grow(-layout.pixels(24))
	var pad := clampi(floori((content.size.x - 166) / 10.0), 1, layout.pixels(44))
	var side := floori((content.size.x - 16) / 3.0)
	var left := content.position.x
	for col in STAT_GROUPS.size():
		var group: Array = STAT_GROUPS[col]
		var right := content.end.x - (2 - col) * side
		if col > 0 and pad >= 3:
			target.fill(left, content.position.y + 2, 1, content.size.y - 4, Color8(87, 86, 89))
		var column := Rect2i(left + pad, content.position.y, right - left - pad * 2, content.size.y)
		for i in group.size():
			var row := FieldMenuLayout.row(column, i, group.size(), layout.pixels(82))
			_draw_stat(app, target, layout, row, group[i])
		left = right


func _draw_stat(app, target, layout: FieldMenuLayout, row: Rect2i, stat: int) -> void:
	GameFieldOverview.draw_reference_text(app, target, layout, ATTRIBUTES[stat], row, 38, UiSkin.muted)
	var values := row.grow_individual(-maxi(18, layout.pixels(94)), 0, 0, 0)
	var center := values.get_center().x
	var gap := maxi(8, layout.pixels(60))
	var before := values
	before.end.x = center - (gap >> 1)
	GameFieldOverview.draw_reference_text(app, target, layout, _value(stat, current[stat]),
			before, 39, null, HORIZONTAL_ALIGNMENT_RIGHT)
	if projected.is_empty():
		return
	var delta := projected[stat] - current[stat]
	var color := ItemDetails.change_color(delta)
	var arrow := Rect2i(before.end.x, row.position.y, gap, row.size.y)
	if delta != 0:
		GameFieldOverview.draw_reference_text(app, target, layout, GAIN if delta > 0 else LOSS,
				arrow, 39, color, HORIZONTAL_ALIGNMENT_CENTER)
	var after := values.grow_individual(values.position.x - arrow.end.x, 0, 0, 0)
	GameFieldOverview.draw_reference_text(app, target, layout, _value(stat, projected[stat]), after, 39, color)


static func _draw_actions(app, target, layout: FieldMenuLayout, panel: MenuPanel) -> void:
	UiSkin.frame(target, layout.spare_gear)
	var content := layout.spare_gear.grow(-layout.pixels(20))
	var rows := mini(panel.entries.size(), maxi(1, floori(content.size.y / 9.0)))
	if rows == 0:
		return
	var first := panel.selection - panel.selection % rows
	for i in range(first, mini(first + rows, panel.entries.size())):
		var row := FieldMenuLayout.row(content, i - first, rows, layout.pixels(86))
		GameFieldOverview.draw_reference_text(app, target, layout, panel.entries[i].menu_label,
				row, 39, null, HORIZONTAL_ALIGNMENT_CENTER)
		if panel.show_cursor and i == panel.selection:
			GameFieldOverview.draw_field_cursor(app, target, layout, row.position.x, row.get_center().y)


static func _draw_spares(app, target, layout: FieldMenuLayout, items: Array, selected: int, focus: bool) -> void:
	UiSkin.frame(target, layout.spare_gear)
	var content := layout.spare_gear.grow(-layout.pixels(20))
	var header := FieldMenuLayout.row(content, 0, PAGE_SIZE + 1)
	var page := floori(float(maxi(0, selected)) / PAGE_SIZE)
	var pages := ceili(float(items.size()) / PAGE_SIZE)
	var title := "备用" if pages >= 10 else "备用装备"
	GameFieldOverview.draw_reference_text(app, target, layout, title, header, 39, UiSkin.muted,
			HORIZONTAL_ALIGNMENT_CENTER if pages <= 1 else HORIZONTAL_ALIGNMENT_LEFT)
	if pages > 1:
		GameFieldOverview.draw_reference_text(app, target, layout, "%d/%d" % [page + 1, pages],
				header, 33, UiSkin.muted, HORIZONTAL_ALIGNMENT_RIGHT)
	if items.is_empty():
		GameFieldOverview.draw_reference_text(app, target, layout, "暂无备用装备",
				FieldMenuLayout.row(content, 1, PAGE_SIZE + 1), 36, UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)
	for i in range(page * PAGE_SIZE, mini((page + 1) * PAGE_SIZE, items.size())):
		var row := FieldMenuLayout.row(content, 1 + i % PAGE_SIZE, PAGE_SIZE + 1)
		var inset := maxi(0, ((row.size.x - maxi(40, layout.pixels(184))) >> 1) - layout.pixels(24))
		row = row.grow_individual(-inset, 0, 0, 0)
		if focus and i == selected:
			GameFieldOverview.draw_field_cursor(app, target, layout, row.position.x, row.get_center().y)
		row = row.grow_individual(-layout.pixels(24), 0, 0, 0)
		GameFieldOverview.draw_reference_text(app, target, layout, items[i], row, 38)


static func _draw_worn(app, target, layout: FieldMenuLayout, owner, slot: int) -> void:
	var content := layout.worn_gear.grow(-layout.pixels(20))
	var header := FieldMenuLayout.row(content, 0, SLOT_LABELS.size() + 1)
	GameFieldOverview.draw_reference_text(app, target, layout, "当前装备", header, 39, UiSkin.muted,
			HORIZONTAL_ALIGNMENT_CENTER)
	for i in SLOT_LABELS.size():
		var row := FieldMenuLayout.row(content, i + 1, SLOT_LABELS.size() + 1)
		var inset := maxi(0, ((row.size.x - maxi(48, layout.pixels(222))) >> 1) - layout.pixels(24))
		row = row.grow_individual(-inset, 0, 0, 0)
		var id: int = owner.get(OfficerInventory.SLOTS[i])
		var item = app.database.item(id) if id != 0 else null
		if i == slot:
			GameFieldOverview.draw_field_cursor(app, target, layout, row.position.x, row.get_center().y)
		row = row.grow_individual(-layout.pixels(24), 0, 0, 0)
		GameFieldOverview.draw_reference_text(app, target, layout, SLOT_LABELS[i], row, 34, UiSkin.muted)
		var name := row.grow_individual(-maxi(18, layout.pixels(86)), 0, 0, 0)
		GameFieldOverview.draw_reference_text(app, target, layout, item.name if item != null else "无", name, 37)
