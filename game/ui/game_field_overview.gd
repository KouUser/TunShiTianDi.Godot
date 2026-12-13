class_name GameFieldOverview
extends RefCounted
## 将队伍、物品、计策和资源绑定到野外菜单各区域。

enum FieldCommand { GENERALS, TEAM, EQUIPMENT, ITEMS, TACTICS, SAVE, SETTINGS }

const FIELD_COMMAND_LABELS: Array = ["部将", "队列", "装备", "物品", "谋略", "保存", "设置"]
const TEAM_LABELS: Array = ["队列", "军师"]


static func _rect_center_y(rect: Rect2i) -> float:
	return rect.position.y + 0.5 * rect.size.y


## MenuPanel team = null, bool showParty = true, int rosterSelection = -1,
static func draw_field_overview(app, target, painter: RomArt, selection: int,
		team = null, show_party: bool = true, roster_selection: int = -1, roster = null) -> void:
	var layout := FieldMenuLayout.new(target)
	target.fill(-target.center_offset_x, 0, target.canvas_width, GameDisplay.LOGICAL_HEIGHT, Color8(0, 0, 0, 102))
	if show_party:
		draw_overview_party(app, target, painter, layout, roster_selection,
			roster if roster != null else app.state.formation)
	draw_overview_commands(app, target, layout, layout.commands, FIELD_COMMAND_LABELS, selection)
	draw_overview_resources(app, target, layout)
	if team != null:
		draw_overview_commands(app, target, layout, layout.submenu, TEAM_LABELS, team.selection)


static func draw_overview_commands(app, target, layout: FieldMenuLayout,
		bounds: Rect2i, entries: Array, selection: int, min_rows: int = 0) -> void:
	UiSkin.frame(target, bounds)
	var content := bounds.grow(-layout.pixels(20))
	var capacity := maxi(min_rows, entries.size())
	for i in entries.size():
		var row := FieldMenuLayout.row(content, i, capacity)
		draw_reference_text(app, target, layout, entries[i], row, 42, null, HORIZONTAL_ALIGNMENT_CENTER)
		if i == selection:
			draw_field_cursor(app, target, layout, content.position.x, _rect_center_y(row))


static func draw_overview_party(app, target, painter: RomArt, layout: FieldMenuLayout,
		roster_selection: int, roster) -> void:
	UiSkin.frame(target, layout.overview)
	var leader: int = -1 if app.state.formation.size() == 0 else app.state.formation[0]
	UiSkin.scaled_portrait(target, painter, leader, layout.rect(-690.0, 376.0, 200.0, 200.0), true)
	draw_reference_text(app, target, layout, "大将", layout.centered(-387.0, 326.0, 150.0, 100.0), 44, UiSkin.muted)
	draw_reference_text(app, target, layout,
		"无" if leader < 0 else app.field_name(app.state.member(leader)),
		layout.rect(-462.0, 276.0, 250.0, 100.0), 44)

	if not roster.is_empty():
		UiSkin.frame(target, layout.roster)
	var count := mini(roster.size(), 7)
	for slot in count:
		var member = app.state.member(roster[slot])
		if member == null:
			continue
		var top: float = 105.0 - slot * 70.0
		var name: Rect2i = layout.rect(-611.0, top, 294.0, 70.0)
		var troops: Rect2i = layout.rect(-308.0, top, 367.0, 70.0)
		draw_reference_text(app, target, layout, app.field_name(member), name, 42)
		draw_reference_text(app, target, layout,
			str(member.soldiers) + " / " + str(member.maximum_soldiers), troops,
			42, null, HORIZONTAL_ALIGNMENT_RIGHT)
		if slot == roster_selection:
			draw_field_cursor(app, target, layout, layout.roster.position.x + layout.pixels(34), _rect_center_y(name))

	draw_reference_text(app, target, layout, "军师", layout.centered(248.0, 101.0, 180.0, 100.0),
		44, UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)
	if app.state.strategist_id >= 0:
		UiSkin.scaled_portrait(target, painter, app.state.strategist_id,
			layout.rect(184.0, 46.0, 200.0, 200.0), true)
		draw_reference_text(app, target, layout, app.field_name(app.state.member(app.state.strategist_id)),
			layout.rect(132.0, -149.0, 250.0, 82.0), 42)
	draw_reference_text(app, target, layout, "谋", layout.centered(199.0, -271.0, 150.0, 100.0), 42, UiSkin.muted)
	draw_reference_text(app, target, layout, str(app.state.sp) + "/" + str(app.state.strategy_capacity),
		layout.centered(355.0, -271.0, 150.0, 100.0), 42, null, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_reference_text(app, target, layout, FormationRules.name(app.state.map_formation_id),
		layout.centered(367.0, -352.0, 158.0, 100.0), 42, null, HORIZONTAL_ALIGNMENT_RIGHT)


static func draw_overview_resources(app, target, layout: FieldMenuLayout) -> void:
	var frame := layout.resources
	UiSkin.frame(target, frame)
	var content := frame.grow(-layout.pixels(20))
	draw_overview_value(app, target, layout, FieldMenuLayout.row(content, 0, 4), "历练", app.state.level)
	draw_overview_value(app, target, layout, FieldMenuLayout.row(content, 1, 4), "经验", app.state.experience)
	draw_overview_value(app, target, layout, FieldMenuLayout.row(content, 2, 4), app.ui("gold", "金"), app.state.gold)
	draw_overview_value(app, target, layout, FieldMenuLayout.row(content, 3, 4), "兵粮", app.state.food)


static func draw_overview_value(app, target, layout: FieldMenuLayout,
		bounds: Rect2i, label: String, value: int) -> void:
	var label_width: int = layout.pixels(85)
	var name := Rect2i(bounds.position.x, bounds.position.y, label_width, bounds.size.y)
	var number := Rect2i(name.end.x, bounds.position.y, bounds.end.x - name.end.x, bounds.size.y)
	draw_reference_text(app, target, layout, label, name, 39, UiSkin.muted)
	draw_reference_text(app, target, layout, str(value), number, 39, null, HORIZONTAL_ALIGNMENT_RIGHT)


static func draw_reference_text(app, target, layout: FieldMenuLayout, text,
		bounds: Rect2i, point_size: int, color = null, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	if text == null or String(text) == "" or bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	var advance: float = 0.0
	for i in text.length():
		advance += 0.59 if text.unicode_at(i) < 128 else 1.0
	var size: int = mini(layout.pixels(point_size),
		maxi(1, floori(float(bounds.size.x) / advance)))
	UiSkin.text(target, text, bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y, size, color, alignment, VERTICAL_ALIGNMENT_CENTER)


static func draw_field_cursor(app, target, layout: FieldMenuLayout, x: int, center_y: float) -> void:
	var width: int = layout.pixels(16)
	var height: int = layout.pixels(26)
	UiSkin.get_right_cursor(target, Rect2i(x, roundi(center_y - float(height) / 2.0), width, height))


static func present_field_party_picker(app, command, team_page: int = -1, roster = null) -> void:
	app.field_overview_menu = app.menu
	var panel = app.field_overview_menu
	panel.content_draw = func(target, painter, current: MenuPanel) -> void:
		var layout := FieldMenuLayout.new(target)
		draw_field_overview(app, target, painter, int(command), null, true, current.selection, roster)
		if team_page >= 0:
			draw_overview_commands(app, target, layout, layout.submenu, TEAM_LABELS, team_page)


static func present_field_popup(app, command) -> void:
	app.field_overview_menu = app.menu
	var panel = app.field_overview_menu
	var entries: Array = []
	for entry in panel.entries:
		entries.append(entry.menu_label)
	panel.content_draw = func(target, painter, current: MenuPanel) -> void:
		var layout := FieldMenuLayout.new(target)
		draw_field_overview(app, target, painter, int(command), null, true, -1, null)
		draw_overview_commands(app, target, layout, layout.submenu, entries, current.selection)


static func present_field_skills(app, skills: Array, empty: String) -> void:
	app.field_overview_menu = app.menu
	var panel = app.field_overview_menu
	panel.columns = 2
	panel.wrap_selection = false
	panel.content_draw = func(target, painter, current: MenuPanel) -> void:
		var layout := FieldMenuLayout.new(target)
		draw_field_overview(app, target, painter, int(FieldCommand.TACTICS), null, false)
		UiSkin.frame(target, layout.overview)
		if skills.size() == 0:
			draw_reference_text(app, target, layout, empty, layout.rect(-660, 430, 1000, 86), 38, UiSkin.muted)
			return
		var page_size: int = 20
		@warning_ignore("integer_division")
		var first: int = current.selection / page_size * page_size
		var last := mini(first + page_size, skills.size())
		if current.selection >= 0 and current.selection < skills.size() and skills[current.selection].size() >= 3:
			var info: Array = skills[current.selection]
			draw_reference_text(app, target, layout, str(info[2]) if info[1] else "策略点不足",
				layout.rect(-695, 64, 1090, 86), 40, UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)
		for i in range(first, last):
			var index: int = i - first
			var left: int = -760 + index % 2 * 600
			var top: int = 430 - (index >> 1) * 86
			var style: Array = skills[i]  # 消耗、能否使用及可选的行军说明
			var color: Color = UiSkin.white if style[1] else Color8(128, 128, 128, 255)
			draw_reference_text(app, target, layout, current.entries[i].menu_label,
				layout.rect(float(left) + 102.84, float(top), 338.97, 86.0), 38, color)
			draw_reference_text(app, target, layout, str(style[0]),
				layout.rect(float(left) + 456.36, float(top), 104.22, 86.0), 38, color, HORIZONTAL_ALIGNMENT_RIGHT)
			if i == current.selection:
				var row: Rect2i = layout.rect(float(left), float(top), 600.0, 86.0)
				draw_field_cursor(app, target, layout, row.position.x + layout.pixels(50), _rect_center_y(row))


static func present_field_list(app, command, team_page: int = -1, ordered_names = null, empty = null) -> void:
	app.field_overview_menu = app.menu
	var panel = app.field_overview_menu
	panel.content_draw = func(target, painter, current: MenuPanel) -> void:
		var layout := FieldMenuLayout.new(target)
		var replace_overview: bool = command == FieldCommand.SAVE or command == FieldCommand.SETTINGS
		draw_field_overview(app, target, painter, int(command), null, not replace_overview,
				-1, [] if ordered_names != null else null)
		if command == FieldCommand.SETTINGS:
			draw_settings(app, target, layout, current)
			return
		if command == FieldCommand.SAVE:
			draw_field_list(app, target, layout.overview, current, empty, layout.pixels(86))
			return
		if team_page >= 0:
			draw_overview_commands(app, target, layout, layout.submenu, TEAM_LABELS, team_page)
		if ordered_names != null:
			# 调整队列时用原名单区域显示两列，右侧指令和资源仍然可见。
			var left := layout.roster
			left.size.x = floori((left.size.x - layout.pixels(FieldMenuLayout.COLUMN_GAP)) * 0.5)
			var right := Rect2i(layout.roster.end.x - left.size.x, left.position.y, left.size.x, left.size.y)
			var names: Array = []
			for entry in current.entries:
				names.append(entry.menu_label)
			draw_overview_commands(app, target, layout, left, names, current.selection if current.show_cursor else -1, 7)
			draw_overview_commands(app, target, layout, right, ordered_names, -1, 7)
			return

		var title_height: int = 0 if String(current.title) == "" else 74
		var raw_height: int = mini(860, maxi(200, 72 + title_height + current.entries.size() * 74))
		draw_field_list(app, target, layout.rect(-690.0, 358.0, 720.0, float(raw_height)), current, empty,
			layout.pixels(74.0))


static func draw_settings(app, target, layout: FieldMenuLayout, panel: MenuPanel) -> void:
	var count := panel.entries.size() + 1
	var frame := layout.centered(-160, 0, 1300, mini(900, 30 + count * 108))
	UiSkin.frame(target, frame)
	var margin := layout.pixels(8)
	var content := frame.grow_individual(-layout.pixels(48), -margin, -layout.pixels(25), -margin)
	draw_reference_text(app, target, layout, panel.title, FieldMenuLayout.row(content, 0, count), 39, UiSkin.muted)
	for i in panel.entries.size():
		var row := FieldMenuLayout.row(content, i + 1, count)
		draw_reference_text(app, target, layout, panel.entries[i].menu_label, row, 39)
		if panel.show_cursor and i == panel.selection:
			draw_field_cursor(app, target, layout, frame.position.x + layout.pixels(25), _rect_center_y(row))


static func draw_field_list(app, target, bounds: Rect2i, panel, empty = null, row_height: int = 0,
		frozen = null, frozen_selection: int = 0, gear = null) -> void:
	UiSkin.frame(target, bounds)
	var layout := FieldMenuLayout.new(target)
	var padding: int = layout.pixels(25)
	var cursor_space: int = layout.pixels(48)
	var line: int = row_height if row_height > 0 else layout.pixels(74)
	var title: String = "备用装备" if gear != null else (panel.title if frozen == null else "")
	var heading := int(title != "")
	var count: int = panel.entries.size() if frozen == null else frozen.size()
	var content := bounds.grow_individual(-cursor_space, -padding, -padding, -padding)
	# 大面板按整页预留行，只有内容自适应的小弹窗按实际条目排版。
	var fixed := bounds == layout.inventory or bounds == layout.overview or gear != null
	@warning_ignore("integer_division")
	var capacity := maxi(heading + 1, content.size.y / line) if fixed else heading + maxi(1, count)
	var visible := capacity - heading
	var selection: int = panel.selection if frozen == null else frozen_selection
	@warning_ignore("integer_division")
	var first: int = clampi(selection, 0, maxi(0, count - 1)) / visible * visible
	if heading > 0:
		var header := FieldMenuLayout.row(content, 0, capacity)
		draw_reference_text(app, target, layout, title, header, 39, UiSkin.muted)
		if gear != null and count > visible:
			var page := "%d / %d" % [1 + floori(float(first) / visible), ceili(float(count) / visible)]
			draw_reference_text(app, target, layout, page, header, 35, UiSkin.muted, HORIZONTAL_ALIGNMENT_RIGHT)
	if count == 0:
		draw_reference_text(app, target, layout, empty, FieldMenuLayout.row(content, heading, capacity), 38, UiSkin.muted)
		return
	for i in range(first, mini(count, first + visible)):
		var row := FieldMenuLayout.row(content, heading + i - first, capacity)
		var label = panel.entries[i].menu_label if frozen == null else frozen[i]
		if gear != null and i < gear.size():
			var width := layout.pixels(207)
			draw_reference_text(app, target, layout, gear[i], row, 35, UiSkin.muted, HORIZONTAL_ALIGNMENT_RIGHT)
			row.size.x -= width
		draw_reference_text(app, target, layout, label, row, 39)
		if frozen == null and panel.show_cursor and i == panel.selection:
			draw_field_cursor(app, target, layout, bounds.position.x + padding, _rect_center_y(row))


static func present_field_inventory(app, owner, equipment: bool, picking_officer: bool = false,
		item_index: int = -1, frozen_items = null, worn_focus: bool = false) -> void:
	app.field_overview_menu = app.menu
	var panel = app.field_overview_menu
	var command: int = FieldCommand.EQUIPMENT if equipment else FieldCommand.ITEMS
	var indices: Array = GameMenus.field_item_indices(app, owner, equipment) if owner != null else []
	# 上栏始终按备用品分页，下栏用实际穿戴部位定位，跳过空部位。
	var active: Array = owner.worn_indices() if worn_focus else indices
	var gear = null
	if equipment:
		gear = []
		for index in indices:
			gear.append(ItemDetails.gear_power(app.database.item(owner.entry_id(index))))
	var selected := indices.find(item_index)
	var labels = frozen_items
	if (item_index >= 0 or worn_focus) and labels == null and owner != null:
		labels = GameMenus.field_item_labels(app, app.database, owner, indices)
	# 物品操作弹出后，目标编号不能随背包前移而改变。
	var selected_id: int = owner.entry_id(item_index) if item_index >= 0 else 0
	panel.content_draw = func(target, painter, current: MenuPanel) -> void:
		var layout := FieldMenuLayout.new(target)
		if picking_officer:
			draw_field_overview(app, target, painter, int(command), null, true, current.selection, null)
			return

		draw_field_overview(app, target, painter, int(command), null, false)
		UiSkin.frame(target, layout.equipment)
		if owner == null:
			return
		var index: int = item_index
		if index < 0 and current.selection < active.size():
			index = active[current.selection]
		var id: int = selected_id if item_index >= 0 else owner.entry_id(index)
		var item = app.database.item(id) if id != 0 else null
		draw_inventory_officer(app, target, painter, layout, owner, equipment, item)
		if equipment:
			var worn: bool = owner.worn_entry(index)
			var slot: int = index - OfficerInventory.WORN if worn_focus and current.show_cursor else -1
			draw_current_equipment(app, target, layout, owner, slot, current.switch_section.is_valid())
			draw_comparison(app, target, layout, owner, item, worn)
			draw_field_list(app, target, layout.rect(-160, 450, 650, 536), current, "暂无备用装备",
					layout.pixels(60), labels, selected, gear)
		else:
			draw_field_list(app, target, layout.inventory, current, "暂无物品", 0, labels, selected)
		if item_index < 0:
			return
		var popup_height: int = maxi(170, current.entries.size() * 74 + 50)
		draw_field_list(app, target, layout.rect(120.0, maxf(170.0, popup_height - 110.0), 330.0, float(popup_height)), current, null, 0)


static func draw_inventory_officer(app, target, painter: RomArt, layout: FieldMenuLayout,
		owner, equipment: bool, selected_item = null) -> void:
	UiSkin.scaled_portrait(target, painter, owner.id, layout.rect(-744.0, 388.0, 200.0, 200.0), true)
	draw_reference_text(app, target, layout, app.field_name(owner),
		layout.centered(-644.0, 144.0, 300.0, 100.0), 42, null, HORIZONTAL_ALIGNMENT_CENTER)
	var unit = BattleLoadout.from_party(app.database, app.state, owner)
	draw_inventory_value(app, target, layout, "兵力", str(owner.soldiers) + "/" + str(owner.maximum_soldiers), 335)
	draw_inventory_value(app, target, layout, "武力", str(unit.strength), 266)
	draw_inventory_value(app, target, layout, "智力", str(unit.intelligence), 197)
	draw_inventory_value(app, target, layout, "速度", str(unit.agility), 128)
	if equipment:
		draw_inventory_value(app, target, layout, "武器", WeaponRules.officer_label(owner.id) + "类", 59)

	var top := -22
	if not equipment:
		var slots := FieldInventoryRules.SLOT_COUNT
		var used: int = owner.inventory.size()
		var effects: Array = ItemDetails.effects(selected_item.id) if selected_item != null else []
		UiSkin.frame(target, layout.rect(-778, -4, 574, 100 if effects.is_empty() else 184 + 64 * effects.size()))
		draw_reference_text(app, target, layout, "物品　%d / %d" % [used, slots],
			layout.rect(-730, top, 230, 64), 39, UiSkin.muted)
		for i in slots:
			var slot := layout.rect(-473 + i * 28, top - 18, 20, 28)
			target.fill(slot.position.x, slot.position.y, slot.size.x, slot.size.y,
				UiSkin.white if i < used else Color8(82, 82, 82, 255))
		if selected_item != null:
			draw_reference_text(app, target, layout, selected_item.name + owner.quantity_suffix(selected_item.id),
				layout.rect(-730, top - 84, 480, 64), 40)
			for i in effects.size():
				draw_reference_text(app, target, layout, effects[i], layout.rect(-730, top - 148 - i * 64, 480, 64), 36, UiSkin.muted)


static func draw_current_equipment(app, target, layout: FieldMenuLayout, owner, slot: int, can_switch: bool) -> void:
	var frame := layout.rect(-160, -104, 650, 346)
	UiSkin.frame(target, frame)
	var margin := layout.pixels(16)
	var content := frame.grow_individual(-layout.pixels(48), -margin, -layout.pixels(25), -margin)
	var labels := ["武器", "护甲", "头盔", "盾牌", "饰品"]
	var rows := labels.size() + 1
	var header := FieldMenuLayout.row(content, 0, rows)
	draw_reference_text(app, target, layout, "当前装备", header, 39, UiSkin.muted)
	if can_switch:
		draw_reference_text(app, target, layout, "左右切换", header, 32, UiSkin.muted, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in labels.size():
		var row := FieldMenuLayout.row(content, i + 1, rows)
		var id: int = owner.get(OfficerInventory.SLOTS[i])
		var item = app.database.item(id) if id != 0 else null
		if i == slot:
			draw_field_cursor(app, target, layout, frame.position.x + layout.pixels(25), _rect_center_y(row))
		draw_reference_text(app, target, layout, labels[i], row, 36, UiSkin.muted)
		var name_rect := row.grow_individual(-layout.pixels(118), 0, -layout.pixels(195), 0)
		draw_reference_text(app, target, layout, item.name if item != null else "无", name_rect, 37)
		if item != null:
			draw_reference_text(app, target, layout, ItemDetails.gear_power(item), row,
					35, UiSkin.muted, HORIZONTAL_ALIGNMENT_RIGHT)


static func draw_comparison(app, target, layout: FieldMenuLayout, owner, item, worn: bool) -> void:
	var group := FieldInventoryRules.equipment_group(item.id) if item != null else -1
	var current := BattleLoadout.equipment_totals(app.database, owner)
	var blocked: bool = group == 0 and not worn and not owner.can_equip(item.id)
	var after := current if blocked else BattleLoadout.equipment_totals(app.database, owner, group, 0 if worn or item == null else item.id)
	var labels := ["攻击", "防御"]
	var values := [current.x, current.y]
	var next := [after.x, after.y]
	if group == 4:
		var source = app.database.character(owner.id)
		var speed := BattleLoadout.initial_speed(app.database, app.state, owner.id, owner.physical_slot)
		var accessory: int = 0 if worn else item.id
		labels = ["武力", "速度"]
		values = [BattleLoadout.accessory_stat(source.strength, owner.accessory, OfficerLoot.XIANG_YU_GLOVES),
				BattleLoadout.accessory_stat(speed, owner.accessory, OfficerLoot.SPEED_SHOES)]
		next = [BattleLoadout.accessory_stat(source.strength, accessory, OfficerLoot.XIANG_YU_GLOVES),
				BattleLoadout.accessory_stat(speed, accessory, OfficerLoot.SPEED_SHOES)]
		if OfficerLoot.TIGER_TALLY in [owner.accessory, accessory] or OfficerLoot.MENGDE_BOOK in [owner.accessory, accessory]:
			labels = ["兵力", "智力"]
			values = [owner.maximum_soldiers, BattleLoadout.intellect(source.intelligence, owner.accessory)]
			next = [BattleLoadout.troop_limit(owner.base_soldiers, accessory), BattleLoadout.intellect(source.intelligence, accessory)]
	var frame := layout.rect(-772, -4, 574, 356)
	UiSkin.frame(target, frame)
	var content := frame.grow(-layout.pixels(24))
	var special := ItemDetails.weapon_effect(item)
	if group == 4 and item != null and OfficerLoot.ACCESSORY_INFO.has(item.id):
		special = ItemDetails.gear_power(item)
	if group == 0:
		var category := WeaponRules.item_label(item.id) + "类"
		special = category + "　无法装备" if blocked else (category + "　" + special).strip_edges()
	var rows := 4 if special != "" else 3
	var columns := ["属性", "当前", "变化", "卸下后" if worn else "装备后"]
	if item == null or blocked:
		columns.resize(2)
	for col in columns.size():
		var align := HORIZONTAL_ALIGNMENT_LEFT if col == 0 else HORIZONTAL_ALIGNMENT_RIGHT
		var column := content
		var width := float(content.size.x) / columns.size()
		column.position.x += roundi(width * col)
		column.size.x = roundi(width * (col + 1)) - roundi(width * col)
		draw_reference_text(app, target, layout, columns[col], FieldMenuLayout.row(column, 0, rows), 35, UiSkin.muted, align)
		for i in 2:
			var diff: int = next[i] - values[i]
			var row := [labels[i], str(values[i]), ItemDetails.change_label(diff), str(next[i])]
			draw_reference_text(app, target, layout, row[col], FieldMenuLayout.row(column, i + 1, rows),
				38, ItemDetails.change_color(diff) if col == 2 else null, align)
	if special != "":
		draw_reference_text(app, target, layout, special, FieldMenuLayout.row(content, 3, rows),
				34, ItemDetails.change_color(-1) if blocked else UiSkin.muted)


static func draw_inventory_value(app, target, layout: FieldMenuLayout,
		label: String, value: String, y: int) -> void:
	draw_reference_text(app, target, layout, label, layout.rect(-522.0, float(y), 90.0, 64.0), 35, UiSkin.muted)
	draw_reference_text(app, target, layout, value, layout.rect(-430.0, float(y), 235.0, 64.0), 35,
		null, HORIZONTAL_ALIGNMENT_RIGHT)
