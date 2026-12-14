class_name GameRoster
extends RefCounted
## 选择出战武将以及查看名册时的菜单流程。


# Campaign callback $92BA is routed here through OpenRoster. Returning
# invokes the pending campaign queue rather than abandoning its tail.
static func show_roster_officer(app, completed: Callable) -> void:
	app.roster_completed = completed if completed.is_valid() else app.return_to_world
	var entries: Array = []
	for i in 4:
		var operation: int = i
		var begin := func() -> void: begin_roster_operation(app, operation)
		entries.append(MenuEntry.new(
			_ui(app, roster_key(null, operation), RosterMenuRules.label(operation)), begin))
	var cancel := func() -> void: cancel_roster_officer(app)
	GameMenus.show_menu(app, "", entries, cancel)
	GameMenus.configure_menu(app, 177, 145, 62, 4)
	app.roster_main_menu = app.menu
	configure_roster_list(app, false, false)


static func roster_key(_app, operation: int) -> String:
	if operation == RosterOperation.VIEW:
		return "roster_view"
	if operation == RosterOperation.JOIN:
		return "roster_join"
	if operation == RosterOperation.LEAVE:
		return "roster_leave"
	return "roster_dismiss"


static func complete_roster_officer(app) -> void:
	var completed = app.roster_completed
	app.roster_completed = null
	app.roster_main_menu = null
	app.menu = null
	app.dialogue = null
	if completed != null and completed.is_valid():
		completed.call()


static func cancel_roster_officer(app) -> void:
	say_roster(app, RosterMenuRules.CLOSE_DIALOGUE, -1, app.complete_roster_officer)


static func say_roster(app, dialogue_id: int, member_id: int, completed: Callable) -> void:
	var leader: int = -1 if app.state.formation.size() == 0 else app.state.formation[0]
	var context := RomTextContext.new()
	context.actor_id = member_id
	context.target_id = member_id
	context.secondary_id = leader
	context.speaker_id = app.speaker_id
	if app.menu != null:
		app.menu.retain_during_dialogue = true
		app.menu.retain_source_cursor()
	# 92BA..9501's D10D calls return straight to the next menu or
	# roster operation. They do not insert a D456 before060/061.
	# Normal Talk owns the sole final D442 after the service returns.
	var terminal: bool = completed == app.complete_roster_officer
	var talk_owner := bool(GameFieldTalk.is_original_field_talk_owner(app))
	var wait: int = DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON \
		if (terminal and not talk_owner) \
		else DialogueWaitRules.DialogueWait.AUTOMATIC
	GameDialogue.say_reference_field(app, dialogue_id, context, -1, completed, wait, (not terminal) or talk_owner)


static func begin_roster_operation(app, operation: int) -> void:
	app.roster_operation = operation
	var refusal: int = RosterMenuRules.initial_refusal_dialogue(operation,
		app.state.party.size(), app.state.reserve.size())
	if refusal >= 0:
		say_roster(app, refusal, -1, app.complete_roster_officer)
		return
	var next := func() -> void:
		if operation == RosterOperation.LEAVE:
			show_roster_leave_members(app)
		else:
			show_roster_reserve_page(app, 0, false)
	say_roster(app, RosterMenuRules.prompt_dialogue(operation), -1, next)


static func draw_roster_main(app, target, painter) -> void:
	if app.roster_main_menu != null:
		draw_roster_list(app, target, app.roster_main_menu, false, false, int(app.roster_operation))


static func roster_bounds(_app, width: int, count: int, members: bool) -> Rect2i:
	var scale: float = DialoguePanel.field_scale(width)
	var anchor: Rect2i = DialoguePanel.field_choice_bounds(width)
	var bottom: int = DialoguePanel.field_frame(width).position.y - 2
	var right: int = anchor.end.x - roundi(293.0 * scale) if members else anchor.end.x
	var panel_width: int = roundi(float(360 if members else 272) * scale)
	var height: int = mini(bottom - 4, roundi(float(count * 81 + 26) * scale))
	return Rect2i(right - panel_width, bottom - height, panel_width, height)


static func configure_roster_list(app, members: bool, has_next_page: bool) -> void:
	var owner = app.menu
	owner.uses_wide_canvas = true
	owner.dialogue_backdrop = app.dialogue
	owner.actor_window_override = func(panel: MenuPanel) -> Rect2i:
		return roster_bounds(null, int(app.wide_canvas_width()), panel.entries.size(), members)
	var content := func(target, _painter, panel: MenuPanel) -> void:
		draw_roster_list(app, target, panel, members, has_next_page, panel.visible_selection)
	owner.content_draw = content
	if members:
		var main := func(target, painter) -> void: draw_roster_main(app, target, painter)
		owner.background_draw = main


static func draw_roster_list(_app, target, owner, members: bool, has_next_page: bool, selection: int) -> void:
	var count: int = owner.entries.size()
	if count == 0:
		return
	var scale: float = DialoguePanel.field_scale(target.canvas_width)
	var bounds: Rect2i = roster_bounds(null, target.canvas_width, count, members)
	var pad: int = maxi(2, roundi(13.0 * scale))
	UiSkin.frame(target, bounds)
	for i in count:
		@warning_ignore("integer_division")
		var top: int = bounds.position.y + pad + i * (bounds.size.y - 2 * pad) / count
		@warning_ignore("integer_division")
		var bottom: int = bounds.position.y + pad + (i + 1) * (bounds.size.y - 2 * pad) / count
		var row := Rect2i(bounds.position.x, top, bounds.size.x, bottom - top)
		UiSkin.choice_row(target, owner.entries[i].menu_label, row, roundi(38.0 * scale),
			i == selection, not members, has_next_page and i == count - 1)


static func show_roster_reserve_page(app, page: int, select_arrow: bool) -> void:
	var count: int = app.state.reserve.size()
	var members: int = RosterMenuRules.member_rows(count, page)
	var rows: int = RosterMenuRules.rows(count, page)
	var entries: Array = []
	for row in members:
		var reserve_index: int = page * 8 + row
		var id: int = app.state.reserve[reserve_index]
		var dead: bool = app.state.general_state(id, app.database.character(id)) == RosterRules.DEAD_RESERVE_STATE
		var ch = app.database.character(id)
		var choose := func() -> void: select_roster_reserve(app, reserve_index)
		entries.append(MenuEntry.new(
			UiSkin.officer_name(ch.name if ch != null else "", dead), choose))
	if RosterMenuRules.has_page_arrow(count):
		var flip := func() -> void:
			show_roster_reserve_page(app, RosterMenuRules.next_page(app.state.reserve.size(), page), true)
		entries.append(MenuEntry.new("", flip))
	var cancel := func() -> void: cancel_roster_officer(app)
	GameMenus.show_menu(app, "", entries, cancel)
	GameMenus.configure_menu(app, 161, 17, 78, rows)
	app.menu.selection = rows - 1 if select_arrow else 0
	configure_roster_list(app, true, RosterMenuRules.has_page_arrow(count))


static func select_roster_reserve(app, reserve_index: int) -> void:
	var id: int = app.state.reserve[reserve_index]
	if app.roster_operation == RosterOperation.VIEW:
		show_roster_statistics(app, id)
		return
	if app.roster_operation == RosterOperation.JOIN:
		var join := func() -> void:
			var maximum: int = maxi(1, NostalgicOfficer.army_cap(app.database.character(id), app.state.level))
			if not app.state.withdraw_member(reserve_index, maximum, app.database):
				say_roster(app, 0x05A, id, app.complete_roster_officer)
				return
			app.recalculate_strategy_capacity()
			app.party_trail.reset(app.state)
			say_roster(app, 0x061, id, app.complete_roster_officer)
		say_roster(app, 0x060, id, join)
		return
	var protected_dialogue: int = RosterRules.dismiss_refusal_dialogue(id)
	if protected_dialogue >= 0:
		say_roster(app, protected_dialogue, id, app.complete_roster_officer)
		return
	var confirm := func() -> void: show_roster_dismiss_confirmation(app, reserve_index, id)
	say_roster(app, 0x05E, id, confirm)


static func show_roster_dismiss_confirmation(app, reserve_index: int, id: int) -> void:
	var previous = app.dialogue
	var yes := func() -> void:
		var do_dismiss := func() -> void:
			var dismissed: Array = app.state.dismiss_reserve(reserve_index)
			if not dismissed[0]:
				say_roster(app, int(dismissed[1]), id, app.complete_roster_officer)
				return
			say_roster(app, 0x063, id, app.complete_roster_officer)
		say_roster(app, 0x060, id, do_dismiss)
	var cancel := func() -> void: cancel_roster_officer(app)
	GameMenus.show_menu(app, "", [MenuEntry.new(_ui(app, "yes", "是"), yes), MenuEntry.new("否", cancel)], cancel)
	GameMenus.configure_confirmation_menu(app)
	app.menu.retain_during_dialogue = true
	app.menu.dialogue_backdrop = previous
	var backdrop := func(target, painter) -> void:
		if app.mode == ScreenMode.MENU and previous != null:
			previous.draw(target, painter, app.clock)
	app.menu.background_draw = backdrop


static func show_roster_leave_members(app) -> void:
	var entries: Array = []
	for member in GameMenus.field_members(app):
		var captured = member
		var leave := func() -> void:
			var alive: int = 0
			for deployed in app.state.party:
				if app.state.is_alive(deployed):
					alive += 1
			var refusal: int = RosterRules.store_refusal_dialogue(captured.id, alive,
				app.state.reserve.size() >= RosterRules.RESERVE_CAPACITY)
			if refusal >= 0:
				say_roster(app, refusal, captured.id, app.complete_roster_officer)
				return
			var do_store := func() -> void:
				var stored: Array = app.state.store_member(captured.id)
				if not stored[0]:
					say_roster(app, int(stored[1]), captured.id, app.complete_roster_officer)
					return
				app.recalculate_strategy_capacity()
				app.party_trail.reset(app.state)
				say_roster(app, 0x062, captured.id, app.complete_roster_officer)
			say_roster(app, 0x060, captured.id, do_store)
		entries.append(MenuEntry.new(str(GameMenus.field_name(app, member)), leave))
	var cancel := func() -> void: cancel_roster_officer(app)
	GameMenus.show_menu(app, "", entries, cancel)
	GameMenus.configure_menu(app, 17, 17, 78, maxi(1, entries.size()))
	configure_roster_list(app, true, false)


static func show_roster_statistics(app, id: int) -> void:
	# 9386 discards the roster caller and jumps to the statistics
	# routine. Its own dismissal must not revive a previous Talk wait.
	GameFieldTalk.release_field_talk(app)
	var back := func() -> void:
		var index: int = maxi(0, app.state.reserve.find(app.statistics_officer))
		@warning_ignore("integer_division")
		show_roster_reserve_page(app, index / 8, false)
		app.menu.selection = index % 8
	GameOfficerSheet.show_officer_sheet(app, id, true, back)


static func _ui(app, key: String, fallback: String) -> String:
	return str(GameMenus.ui(app, key, fallback))
