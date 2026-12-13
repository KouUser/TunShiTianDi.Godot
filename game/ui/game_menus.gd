extends RefCounted
class_name GameMenus

const CampaignContractsScript := preload("res://game/story/campaign_contracts.gd")

## 装配批的 int 字段，duck 比较）。
enum ScreenMode { TITLE, WORLD, MENU, DIALOGUE, WAITING, BATTLE, STATISTICS, TRANSITION, ENDING, OPENING }

enum FieldCommand { GENERALS, TEAM, EQUIPMENT, ITEMS, TACTICS, SAVE, SETTINGS }

const FIELD_COMMAND_LABELS: Array = ["部将", "队列", "装备", "物品", "谋略", "保存", "设置"]
const TEAM_LABELS: Array = ["队列", "军师"]

static func _field_item_list_or(app, fallback: Callable) -> Callable:
	var held = app.field_item_list
	if held is Callable and held.is_valid():
		return held
	return fallback

static func show_menu(app, title: String, entries: Array, back: Callable) -> void:
	app.menu = MenuPanel.new(title, entries, back)
	app.mode = ScreenMode.MENU
	app.repeat_at = Time.get_ticks_msec() / 1000.0 + 0.12

static func show_records(app) -> void:
	load("res://game/ui/game_records.gd").enter_original_records(app)

static func ui(app, key: String, fallback: String) -> String:
	return app.database.ui(key, fallback)

static func shows_field_overview(app) -> bool:
	return app.menu != null and app.menu == app.field_overview_menu \
		and (app.mode == ScreenMode.MENU or app.mode == ScreenMode.DIALOGUE and app.menu.retain_during_dialogue)

static func update_original_menu_input(app, delta_time: float) -> bool:
	var current = app.menu
	if app.mode != ScreenMode.MENU or current == null or not current.source_menu:
		app.input_menu = null
		app.menu_pending_buttons = 0
		app.menu_accumulator = 0.0
		return false
	if app.input_menu != current:
		app.input_menu = current
		app.menu_pending_buttons = 0
		app.menu_accumulator = 0.0
		app.menu_repeat_byte = 0
	current.tick_source_cursor(delta_time)
	app.menu_pending_buttons = (app.menu_pending_buttons | app.fresh_dialogue_buttons) & app.held_dialogue_buttons
	app.menu_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
	while app.menu_accumulator >= 1.0 and app.menu == current and app.mode == ScreenMode.MENU:
		app.menu_accumulator -= 1.0
		var fresh: int = app.menu_pending_buttons
		app.menu_pending_buttons = 0
		# CD14 starts5E at0. CD1F reads heldF7, adds10(hex),
		# and moves only when that byte wraps. No direction stores
		# F0, so the next ordinary press moves immediately; a key
		# already held across entry waits its original16 polls.
		var held: int = app.held_dialogue_buttons & 15
		var direction: int = 0
		var across: bool = current.switch_section.is_valid() and (held & 12) == 0 and (held & 3) != 0
		var usable: bool = across or (held & 12) != 0 or current.columns > 1 and (held & 3) != 0
		if not usable:
			app.menu_repeat_byte = 0xF0
		else:
			app.menu_repeat_byte = (app.menu_repeat_byte + 0x10) & 255
			if app.menu_repeat_byte == 0:
				direction = -current.columns if (held & 8) != 0 else current.columns if (held & 4) != 0 else -1 if (held & 2) != 0 else 1
		if current.show_cursor and direction != 0:
			if across:
				current.switch_section.call(0)
			else:
				current.move(direction)
			if app.audio_player != null:
				app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.MENU_MOVE))
			if app.menu != current:
				return true
		if (fresh & 0x80) != 0 and current.entries.size() != 0:
			current.retain_source_cursor()
			if app.audio_player != null:
				app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.CONFIRM))
			current.entries[current.selection].selected.call()
			return true
		if (fresh & 0x40) != 0 and current.back.is_valid():
			current.retain_source_cursor()
			current.back.call()
			return true
	return true

static func field_members(app) -> Array:
	var result: Array = []
	for id in app.state.formation:
		var member = app.state.member(id)
		if member != null:
			result.append(member)
	return result

static func field_name(app, member) -> String:
	if member == null:
		return ""
	var character = app.database.character(member.id)
	return UiSkin.officer_name(character.name if character != null else "", not app.state.is_alive(member))

static func field_names(app, members: Array) -> Array:
	var names: Array = []
	names.resize(members.size())
	for i in members.size():
		names[i] = field_name(app, members[i])
	return names

static func field_slot_names(app, slots: Array) -> Array:
	var names: Array = []
	names.resize(slots.size())
	for i in slots.size():
		var member = app.state.member_at_physical_slot(slots[i])
		names[i] = field_name(app, member)
	return names

static func configure_menu(app, x: int, y: int, width: int, rows: int) -> void:
	app.menu.fc_layout = true
	app.menu.source_menu = true
	app.menu.x = x
	app.menu.y = y
	app.menu.width = width
	app.menu.height = rows * 16 + 14
	app.menu.row_height = 16
	app.menu.visible_rows = rows
	app.menu.column_width = width - 14
	app.repeat_at = 0.0

static func configure_confirmation_menu(app) -> void:
	configure_menu(app, 177, 145, 62, 2)
	var owner = app.menu
	owner.actor_window_override = func(_panel: MenuPanel) -> Rect2i:
		return DialoguePanel.field_choice_bounds(GameTransitions.wide_canvas_width(app))
	owner.content_draw = func(target, _painter, panel: MenuPanel) -> void:
		draw_reference_confirmation(app, target, panel, panel.visible_selection)

static func draw_reference_confirmation(app, target, owner, selection: int) -> void:
	var popup: Rect2i = DialoguePanel.field_choice_bounds(target.canvas_width)
	var scale: float = DialoguePanel.field_scale(target.canvas_width)
	UiSkin.confirmation(target, popup, scale, owner.entries[0].menu_label, owner.entries[1].menu_label, selection)

static func show_commands(app) -> void:
	show_field_command_menu(app, FieldCommand.GENERALS)

static func show_field_command_menu(app, selected) -> void:
	var labels: Array = FIELD_COMMAND_LABELS
	show_menu(app, "", [
		MenuEntry.new(labels[FieldCommand.GENERALS], func(): show_party(app)),
		MenuEntry.new(labels[FieldCommand.TEAM], func(): show_team_commands(app)),
		MenuEntry.new(labels[FieldCommand.EQUIPMENT], func(): show_equipment_menu(app)),
		MenuEntry.new(labels[FieldCommand.ITEMS], func(): show_inventory(app)),
		MenuEntry.new(labels[FieldCommand.TACTICS], func(): load("res://game/ui/game_field_tactics.gd").show_field_tactics(app)),
		MenuEntry.new(labels[FieldCommand.SAVE], func(): show_field_save(app)),
		MenuEntry.new(labels[FieldCommand.SETTINGS], func(): show_field_settings(app)),
	], func(): app.return_to_world())
	configure_menu(app, FieldMenuRules.MENU_X, FieldMenuRules.MENU_Y,
		FieldMenuRules.MENU_WIDTH, labels.size())
	app.field_overview_menu = app.menu
	var root: MenuPanel = app.menu
	root.selection = selected
	var overview = load("res://game/ui/game_field_overview.gd")
	root.content_draw = func(target, painter, panel: MenuPanel) -> void:
		overview.draw_field_overview(app, target, painter, panel.selection)

static func show_field_save(app) -> void:
	var records = load("res://game/ui/game_records.gd")
	var dialogue = load("res://game/ui/game_dialogue.gd")
	var recovery: Array = records.record_directory(app).try_recover()
	if not recovery[0]:
		dialogue.say(app, str(recovery[1]), -1, func(): show_field_command_menu(app, FieldCommand.SAVE))
		return
	var slots: Array = []
	for slot in range(1, RecordRules.UI_SLOT_COUNT + 1):
		var destination: int = slot
		slots.append(MenuEntry.new("存档 " + str(destination), func(): confirm_field_save(app, destination)))
	show_field_utility_menu(app, "保存", slots, func(): show_field_command_menu(app, FieldCommand.SAVE), FieldCommand.SAVE)
	if app.active_slot >= 1 and app.active_slot <= slots.size():
		app.menu.selection = app.active_slot - 1

static func confirm_field_save(app, slot: int) -> void:
	show_field_utility_menu(app, "保存到存档 " + str(slot) + "？", [
		MenuEntry.new("保存", func(): save_record(app, slot, func(): show_field_command_menu(app, FieldCommand.SAVE))),
		MenuEntry.new("取消", func(): show_field_save(app)),
	], func(): show_field_save(app), FieldCommand.SAVE)
	app.menu.selection = 1

static func _add_field_toggle(app, entries: Array, label: String, enabled: bool, setter: Callable) -> void:
	var index := entries.size()
	var toggle := func() -> void:
		setter.call(not enabled)
		show_field_settings(app, index)
	entries.append(MenuEntry.new(label + "　" + ("开启" if enabled else "关闭"), toggle))


static func show_field_settings(app, selection: int = 0) -> void:
	var entries: Array = [
		MenuEntry.new("文字速度", func(): show_field_text_speed(app)),
		MenuEntry.new("音量", func(): show_field_volume(app)),
	]
	_add_field_toggle(app, entries, "随机遇敌", not GameplaySettings.skip_random_encounters(),
			func(enabled: bool): GameplaySettings.set_skip_random_encounters(not enabled))
	var experience: int = entries.size()
	entries.append(MenuEntry.new("战斗经验　" + str(GameplaySettings.experience_multiplier()) + "倍",
		func(): show_field_reward_multiplier(app, "战斗经验", GameplaySettings.experience_multiplier(),
			func(m): GameplaySettings.set_experience_multiplier(m), experience)))
	var gold: int = entries.size()
	entries.append(MenuEntry.new("战斗金钱　" + str(GameplaySettings.gold_multiplier()) + "倍",
		func(): show_field_reward_multiplier(app, "战斗金钱", GameplaySettings.gold_multiplier(),
			func(m): GameplaySettings.set_gold_multiplier(m), gold)))
	_add_field_toggle(app, entries, "兵粮不消耗", GameplaySettings.no_food_consumption(),
			GameplaySettings.set_no_food_consumption)
	_add_field_toggle(app, entries, "穿墙", GameplaySettings.walk_through_walls(),
			GameplaySettings.set_walk_through_walls)
	if GameDisplay.can_toggle_fullscreen():
		var toggle_screen := func():
			GameDisplay.toggle_fullscreen()
			show_field_command_menu(app, FieldCommand.SETTINGS)
		entries.append(MenuEntry.new("切换到窗口" if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN else "切换到全屏", toggle_screen))
	show_field_utility_menu(app, "设置", entries, func(): show_field_command_menu(app, FieldCommand.SETTINGS), FieldCommand.SETTINGS)
	app.menu.selection = selection

static func show_field_reward_multiplier(app, title: String, current: int, set_multiplier: Callable, return_selection: int) -> void:
	var entries: Array = []
	var back := func(): show_field_settings(app, return_selection)
	for multiplier in GameplaySettings.REWARD_MULTIPLIERS:
		var label: String = "原倍率（1倍）" if multiplier == 1 else str(multiplier) + "倍"
		var pick := func():
			set_multiplier.call(multiplier)
			back.call()
		entries.append(MenuEntry.new(label, pick))
	show_field_utility_menu(app, title, entries, back, FieldCommand.SETTINGS)
	app.menu.selection = GameplaySettings.REWARD_MULTIPLIERS.find(current)

static func show_field_text_speed(app) -> void:
	var entries: Array = []
	var labels: Array = ["快", "中", "慢"]
	for i in labels.size():
		var speed: int = RecordRules.raw_text_speed(i)
		var pick := func():
			app.set_text_speed(speed)
			show_field_settings(app)
		entries.append(MenuEntry.new(str(labels[i]), pick))
	show_field_utility_menu(app, "文字速度", entries, func(): show_field_settings(app), FieldCommand.SETTINGS)
	@warning_ignore("integer_division")
	app.menu.selection = app.text_speed_raw / 2

static func _set_master_volume(linear: float) -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(&"Master"), linear_to_db(linear))

static func _get_master_volume() -> float:
	return db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Master")))

static func show_field_volume(app) -> void:
	var entries: Array = []
	var step := 25
	for percent in range(100, -step, -step):  # 100,75,50,25,0
		var level: int = percent
		var pick := func():
			_set_master_volume(level / 100.0)
			show_field_settings(app)
		entries.append(MenuEntry.new(str(level) + "%", pick))
	show_field_utility_menu(app, "音量", entries, func(): show_field_settings(app), FieldCommand.SETTINGS)
	app.menu.selection = clampi(roundi((1.0 - _get_master_volume()) * 4.0), 0, entries.size() - 1)

static func show_field_utility_menu(app, title: String, entries: Array, back: Callable, command) -> void:
	show_menu(app, title, entries, back)
	app.menu.source_menu = true
	app.menu.x = 16
	app.menu.y = 17
	app.menu.width = 150
	app.menu.height = 44 + entries.size() * app.menu.row_height
	app.menu.visible_rows = entries.size()
	load("res://game/ui/game_field_overview.gd").present_field_list(app, command)

static func show_team_commands(app) -> void:
	show_menu(app, "", [
		MenuEntry.new(TEAM_LABELS[0], func(): show_formation(app)),
		MenuEntry.new(TEAM_LABELS[1], func(): show_strategists(app)),
	], func(): show_field_command_menu(app, FieldCommand.TEAM))
	configure_menu(app, 177, 145, 62, 2)
	app.field_overview_menu = app.menu  # 同上，链式赋值拆两步
	var team: MenuPanel = app.menu
	var overview = load("res://game/ui/game_field_overview.gd")
	team.content_draw = func(target, painter, panel: MenuPanel) -> void:
		overview.draw_field_overview(app, target, painter, FieldCommand.TEAM, panel)

static func show_party(app) -> void:
	var entries: Array = []
	for member in field_members(app):
		var captured = member
		entries.append(MenuEntry.new(field_name(app, member), func(): show_member(app, captured)))
	show_menu(app, "", entries, func(): show_field_command_menu(app, FieldCommand.GENERALS))
	configure_menu(app, 17, 17, 78, maxi(1, entries.size()))
	load("res://game/ui/game_field_overview.gd").present_field_party_picker(app, FieldCommand.GENERALS)

static func show_member(app, member) -> void:
	var back := func():
		show_party(app)
		app.menu.selection = maxi(0, app.state.formation.find(app.statistics_officer))
	load("res://game/ui/game_officer_sheet.gd").show_officer_sheet(app, member.id, false, back)

static func show_formation(app) -> void:
	var slots: Array = []
	for member in field_members(app):
		slots.append(member.physical_slot)
	app.field_order = FieldOrderState.new(slots)
	show_formation_editor(app)

static func show_formation_editor(app) -> void:
	var entries: Array = []
	var remaining_names: Array = field_slot_names(app, app.field_order.remaining)
	var selected_names: Array = field_slot_names(app, app.field_order.selected)
	var rows: int = app.field_order.remaining.size() + app.field_order.selected.size()
	if app.field_order.phase == FieldOrderState.FieldOrderPhase.AWAITING_ACKNOWLEDGEMENT:
		for i in app.field_order.selected.size():
			if app.state.formation[i] == app.state.member_at_physical_slot(app.field_order.selected[i]).id:
				continue
			app.state.clear_map_formation()
			break
		app.state.formation.clear()
		for slot in app.field_order.selected:
			app.state.formation.append(app.state.member_at_physical_slot(slot).id)
		entries.append(MenuEntry.new("", func(): finish_formation(app)))
	else:
		for i in remaining_names.size():
			var index: int = i
			var pick := func():
				while app.field_order.cursor != index:
					app.field_order.move(1)
				app.field_order.confirm()
				show_formation_editor(app)
			entries.append(MenuEntry.new(remaining_names[i], pick))
	var go_back := func():
		app.field_order.back()
		if app.field_order.phase == FieldOrderState.FieldOrderPhase.CLOSED_UNCHANGED:
			app.return_to_world()
		elif app.field_order.phase == FieldOrderState.FieldOrderPhase.CLOSED_CHANGED:
			finish_formation(app)
		else:
			show_formation_editor(app)
	show_menu(app, "", entries, go_back)
	configure_menu(app, 17, 17, 78, rows)
	app.menu.show_cursor = app.field_order.phase == FieldOrderState.FieldOrderPhase.CHOOSING
	load("res://game/ui/game_field_overview.gd").present_field_list(app, FieldCommand.TEAM, 0, selected_names)

static func finish_formation(app) -> void:
	if app.field_order.phase == FieldOrderState.FieldOrderPhase.AWAITING_ACKNOWLEDGEMENT:
		app.field_order.confirm()
	app.party_trail.reset(app.state)
	app.return_to_world()

static func show_strategists(app) -> void:
	var entries: Array = []
	for member in field_members(app):
		var character = app.database.character(member.id)
		if character == null:
			continue
		var id: int = member.id
		var pick := func():  # 捕获 member/id/character
			if not app.state.is_alive(member):
				say_field_item(app, 0x017, member, null, func(): app.return_to_world())
				return
			if app.state.strategist_id == id:
				app.state.strategist_id = -1
				app.state.strategy_capacity = 0
				app.state.sp = 0
				say_field_item(app, 0x016, member, null, func(): app.return_to_world())
				return
			var intelligence := BattleLoadout.intellect(character.intelligence, member.accessory)
			if intelligence < NostalgicOfficer.ADVISER_INTELLIGENCE:
				say_field_item(app, 0x1D7, member, null, func(): app.return_to_world())
				return
			app.state.strategist_id = id
			app.state.strategy_capacity = BattleLoadout.restored_strategy_points(intelligence, app.state.maximum_sp)
			app.state.sp = maxi(0, app.state.strategy_capacity - app.state.spent_sp)
			say_field_item(app, 0x015, member, null, func(): app.return_to_world())
		entries.append(MenuEntry.new(field_name(app, member), pick))
	show_menu(app, "", entries, func(): app.return_to_world())
	configure_menu(app, 17, 17, 78, maxi(1, entries.size()))
	load("res://game/ui/game_field_overview.gd").present_field_party_picker(app, FieldCommand.TEAM, 1)

static func show_inventory(app) -> void:
	app.field_item_command = FieldCommand.ITEMS
	show_field_member_menu(app, func(): show_field_command_menu(app, FieldCommand.ITEMS), func(): show_member_inventory(app), false)

static func show_equipment_menu(app) -> void:
	app.field_item_command = FieldCommand.EQUIPMENT
	show_field_member_menu(app, func(): show_field_command_menu(app, FieldCommand.EQUIPMENT), func(): show_member_equipment(app), true)

# Both categories use the same member picker and preview only their own items.
static func show_field_member_menu(app, back: Callable, select: Callable, equipment: bool) -> void:
	var members: Array = field_members(app)
	var entries: Array = []
	for member in members:
		var captured = member
		var pick := func():
			app.selected_member = app.state.party.find(captured)
			select.call()
		entries.append(MenuEntry.new(field_name(app, member), pick))
	show_menu(app, "", entries, back)
	configure_menu(app, 17, 17, 78, maxi(1, entries.size()))
	app.menu.selection_changed = func(index): app.selected_member = app.state.party.find(members[index])
	if members.size() > 0:
		app.selected_member = app.state.party.find(members[0])
	load("res://game/ui/game_field_overview.gd").present_field_inventory(app, null, equipment, true)

static func field_item_indices(app, owner, equipment: bool) -> Array:
	return owner.spare_indices() if equipment else owner.item_indices()


static func field_item_labels(app, database, owner, indices: Array) -> Array:
	var labels := []
	for index in indices:
		labels.append(FieldMenuView.entry_label(database, owner, index))
	return labels


static func show_member_inventory(app) -> void:
	app.field_item_list = func(): show_member_inventory(app)
	var owner = app.state.party[app.selected_member]
	show_field_item_list(app, owner, owner.item_indices(), func(): show_inventory(app),
			func(index): show_item_actions(app, index))
	GameFieldOverview.present_field_inventory(app, owner, false)


static func show_member_equipment(app, worn: bool = false, row: int = 0) -> void:
	var owner = app.state.party[app.selected_member]
	var spares: Array = owner.spare_indices()
	var equipped: Array = owner.worn_indices()
	# 光标只在有实物的部位停留。最后一件移走后，自动回到仍有内容的栏。
	worn = not equipped.is_empty() and (worn or spares.is_empty())
	var indices := equipped if worn else spares
	app.field_item_list = show_member_equipment.bind(app, worn, row)
	show_field_item_list(app, owner, indices, func(): show_equipment_menu(app),
			func(index): show_equipment_actions(app, index))
	app.menu.selection = clampi(row, 0, maxi(0, indices.size() - 1))
	if not spares.is_empty() and not equipped.is_empty():
		var last := (spares.size() if worn else equipped.size()) - 1
		app.menu.switch_section = func(direction: int):
			show_member_equipment(app, not worn, last if direction < 0 else 0)
	GameFieldOverview.present_field_inventory(app, owner, true, false, -1, null, worn)


static func show_field_item_list(app, owner, indices: Array, back: Callable, select: Callable) -> void:
	var entries: Array = []
	for index in indices:
		var label := FieldMenuView.entry_label(app.database, owner, index)
		entries.append(MenuEntry.new(label, select.bind(index)))
	show_menu(app, "", entries, back)
	configure_menu(app, 97, 17, 94, maxi(1, entries.size()))
	app.menu.show_cursor = not entries.is_empty()


static func show_item_actions(app, index: int) -> void:
	var owner = app.state.party[app.selected_member]
	if owner.entry_id(index) == 0:
		show_member_inventory(app)
		return
	app.current_item = owner.entry_id(index)
	show_menu(app, "", [
		MenuEntry.new(ui(app, "use", "使用"), func(): use_world_item(app, index)),
		MenuEntry.new(ui(app, "give", "交给"), func(): transfer_item(app, index)),
		MenuEntry.new(ui(app, "discard", "丢弃"), func(): discard_field_item(app, index)),
	], _field_item_list_or(app, func(): show_member_inventory(app)))
	configure_menu(app, 177, 169, 62, 3)
	load("res://game/ui/game_field_overview.gd").present_field_inventory(app, owner, false, false, index)

static func show_equipment_actions(app, index: int) -> void:
	var owner = app.state.party[app.selected_member]
	if owner.entry_id(index) == 0:
		show_member_equipment(app)
		return
	app.current_item = owner.entry_id(index)
	app.field_item_list = show_member_equipment.bind(app, owner.worn_entry(index), app.menu.selection)
	show_menu(app, "", [
		MenuEntry.new(field_equipment_toggle_label(app, owner, index), func(): equip_item(app, index)),
		MenuEntry.new(ui(app, "give", "交给"), func(): transfer_item(app, index)),
		MenuEntry.new(ui(app, "discard", "丢弃"), func(): discard_field_item(app, index)),
	], _field_item_list_or(app, func(): show_member_equipment(app)))
	configure_menu(app, 177, 169, 62, 3)
	load("res://game/ui/game_field_overview.gd").present_field_inventory(app, owner, true, false, index)

static func field_equipment_toggle_label(app, owner, index: int) -> String:
	if not owner.worn_entry(index) and not owner.can_equip(owner.entry_id(index)):
		return "不可装备"
	return ui(app, "unequip", "卸下") if owner.worn_entry(index) else ui(app, "equip", "装备")

##        Action completed = null, int? amount = null) ----
static func say_field_item(app, dialogue_id: int, owner, target = null, completed: Callable = Callable(), amount = null) -> void:
	var context := RomTextContext.new()
	context.actor_id = owner.id
	context.secondary_id = owner.id
	context.target_id = owner.id if target == null else target.id
	context.item_id = app.current_item
	context.amount = amount
	# 装备已经移位，提示期间也要显示新的备用数量与穿戴状态。
	if app.field_item_command == FieldCommand.EQUIPMENT and app.field_item_list is Callable and app.field_item_list.is_valid():
		app.field_item_list.call()
	if app.menu != null:
		app.menu.retain_during_dialogue = true
		app.menu.retain_source_cursor()
	var done := completed if completed.is_valid() else _field_item_list_or(app, func(): show_member_inventory(app))
	load("res://game/ui/game_dialogue.gd").say_reference_field(app, dialogue_id, context, -1, done)

static func discard_field_item(app, index: int) -> void:
	var owner = app.state.party[app.selected_member]
	var id: int = owner.entry_id(index)
	if not FieldInventoryRules.can_discard(id):
		say_field_item(app, 0x012, owner)
		return
	owner.take_entry(index)
	if owner.id == app.state.strategist_id:
		app.recalculate_strategy_capacity()
	say_field_item(app, 0x013 if app.state.is_alive(owner) else 0x01C, owner)

static func equip_item(app, index: int) -> void:
	var owner = app.state.party[app.selected_member]
	var equipped: bool = owner.worn_entry(index)
	if not owner.toggle_equipment(index):
		app.say("%s只能装备%s类武器。" % [field_name(app, owner), WeaponRules.officer_label(owner.id)],
				-1, func(): show_member_equipment(app))
		return
	if owner.id == app.state.strategist_id:
		app.recalculate_strategy_capacity()
	say_field_item(app, 0x011 if equipped else 0x010, owner)

static func transfer_item(app, index: int) -> void:
	var owner = app.state.party[app.selected_member]
	var entries: Array = []
	for target in field_members(app):
		var captured = target
		var pick := func():
			if captured != owner:
				var id: int = owner.entry_id(index)
				if not captured.add_item(id):
					say_field_item(app, 0x00D, owner, captured)
					return
				owner.take_entry(index)
				if owner.id == app.state.strategist_id:
					app.recalculate_strategy_capacity()
			var message: int
			if captured == owner:
				message = 0x014 if app.state.is_alive(owner) else 0x01B
			elif app.state.is_alive(owner):
				message = 0x00E if app.state.is_alive(captured) else 0x018
			else:
				message = 0x019 if app.state.is_alive(captured) else 0x01A
			say_field_item(app, message, owner, captured)
		entries.append(MenuEntry.new(field_name(app, target), pick))
	show_field_item_targets(app, entries, owner, index)

static func show_field_item_targets(app, entries: Array, owner, item_index: int) -> void:
	show_menu(app, "", entries, _field_item_list_or(app, func(): show_member_inventory(app)))
	configure_menu(app, 161, 17, 78, maxi(1, entries.size()))
	load("res://game/ui/game_field_overview.gd").present_field_inventory(
		app, owner, app.field_item_command == FieldCommand.EQUIPMENT, false, item_index)

static func use_world_item(app, index: int) -> void:
	var owner = app.state.party[app.selected_member]
	var id: int = owner.inventory[index]
	var refusal: int = FieldInventoryRules.use_refusal_dialogue(id, app.state.is_alive(owner))
	if refusal >= 0:
		say_field_item(app, refusal, owner)
		return
	if id == 0x28:
		show_travel_charm_cities(app, owner, index)
		return
	if id == SupplementalItems.CAMPING_TENT:
		use_camping_tent(app, owner, index)
		return
	if id == SupplementalItems.TACTICS_PILL:
		use_field_tactics_pill(app, owner, index)
		return
	var field_actions = app.campaign.resolve_field_item(id, app.state, owner.physical_slot, index)
	if field_actions != null:
		if app.menu != null:
			app.menu.retain_during_dialogue = true
			app.menu.retain_source_cursor()
			var items: Array = field_item_labels(app, app.database, owner, field_item_indices(app, owner, false))
			load("res://game/ui/game_field_overview.gd").present_field_inventory(app, owner, false, false, index, items)
		app.current_item = id
		load("res://game/ui/game_dialogue.gd").queue_actions(app, field_actions)
		return
	if id == 0x2A or id == 0x2B:
		GameMarch.activate_item(app.state, id)
		owner.remove_inventory_at(index)
		say_field_item(app, 0x00B, owner)
		return
	if (id >= 0x31 and id <= 0x34) or id == 0x30 or OfficerLoot.is_healing_stone(id):
		var entries: Array = []
		for target in field_members(app):
			var captured = target
			var pick := func():
				if (app.state.is_alive(captured) if id == 0x30 else not app.state.is_alive(captured)):
					say_field_item(app, 0x023, owner, captured)
					return
				var heal := func():
					var amount := ItemDetails.healing_amount(id)
					var healed: int = mini(amount, maxi(0, captured.maximum_soldiers - captured.soldiers))
					captured.soldiers += healed
					captured.zero_soldier_alive = id == 0x30 and captured.soldiers == 0
					# 非灵石不调 RNG，灵石必调且用返回值）
					if not OfficerLoot.is_healing_stone(id):
						owner.remove_inventory_at(index)
					else:
						var roll := RandomRules.advance(app.state.random_seed)
						app.state.random_seed = roll[1]
						if roll[0] % 4 == 0:
							owner.remove_inventory_at(index)
					if id == 0x30:
						app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.REVIVE))
					say_field_item(app, 0x028 if id == 0x30 else 0x00B, owner, captured, Callable(), healed)
				say_field_item(app, 0x00A, owner, captured, heal)
			entries.append(MenuEntry.new(field_name(app, target), pick))
		show_field_item_targets(app, entries, owner, index)
		return
	say_field_item(app, 0x00A, owner, null, func(): say_field_item(app, 0x023, owner), null)

static func use_camping_tent(app, owner, index: int) -> void:
	var dialogue = load("res://game/ui/game_dialogue.gd")
	if app.state.place != 0 or app.state.returns.size() != 0 or not app.navigation.can_enter(app.state, app.state.x, app.state.y):
		dialogue.say(app, "此处无法扎营。", -1, _field_item_list_or(app, func(): show_member_inventory(app)))
		return
	var any_need_rest := false
	for member in app.state.party:
		if app.state.is_alive(member) and member.soldiers < member.maximum_soldiers:
			any_need_rest = true
			break
	if app.state.spent_sp <= 0 and not any_need_rest:
		dialogue.say(app, "队伍无需休整。", -1, _field_item_list_or(app, func(): show_member_inventory(app)))
		return
	var transitions = load("res://game/rendering/game_transitions.gd")
	var recover := func():
		owner.remove_inventory_at(index)
		transitions.restore_rest_resources(app)
	var completed := func(): dialogue.say(app, "全军休整完毕。", -1, func(): app.return_to_world())
	transitions.start_rest_transition(app, recover, completed)

static func show_travel_charm_cities(app, owner, index: int) -> void:
	var entries: Array = []
	for city in WorldTransitionRules.TRAVEL_CHARM_CITIES:
		if not app.state.flag(CampaignContractsScript.CampaignFlags.place_entered(city[0])):
			continue
		var name_table = app.database.name_table_value(city[0])
		var city_name: String = name_table if name_table != null else app.database.place(city[0]).name
		var travel := func():
			var change_scene := func():
				owner.remove_inventory_at(index)
				WorldTransitionRules.travel_to_city(app.state, city[1], city[2])
				app.starting_house_music = false
				app.reset_world_visuals()
			app.start_scene_transition(change_scene, false)
		entries.append(MenuEntry.new(city_name, travel))
	if entries.size() == 0:
		load("res://game/ui/game_dialogue.gd").say(app, "还没有到过可以传送的城池。", -1,
			_field_item_list_or(app, func(): show_member_inventory(app)))
		return
	show_field_utility_menu(app, "前往哪座城？", entries, func(): show_item_actions(app, index), FieldCommand.ITEMS)

static func use_field_tactics_pill(app, owner, index: int) -> void:
	var dialogue = load("res://game/ui/game_dialogue.gd")
	if not app.state.is_alive(app.state.member(app.state.strategist_id)):
		dialogue.say(app, "军师不在，无法使用。", -1, _field_item_list_or(app, func(): show_member_inventory(app)))
		return
	if app.state.spent_sp <= 0:
		dialogue.say(app, "策略尚满。", -1, _field_item_list_or(app, func(): show_member_inventory(app)))
		return
	var previous_sp: int = app.state.sp
	app.state.spent_sp -= mini(app.state.spent_sp, SupplementalItems.STRATEGY_RESTORE_LIMIT)
	load("res://game/state/game_progression.gd").recalculate_strategy_capacity(app)
	owner.remove_inventory_at(index)
	var recovered: int = app.state.sp - previous_sp
	dialogue.say(app, "恢复" + str(recovered) + "点策略。" if recovered > 0 else "已使用智复丹。", -1,
		_field_item_list_or(app, func(): show_member_inventory(app)))

static func show_shop(app, id: int, supplies: int) -> void:
	if id == -2:
		show_food_shop(app)
	else:
		load("res://game/ui/game_shops.gd").open_shop(app, id, supplies != 0)

static func sell_items(app, shop_id: int) -> void:
	load("res://game/ui/game_shops.gd").open_shop_sale(app, shop_id)

static func show_food_shop(app) -> void:
	load("res://game/ui/game_shops.gd").open_food_shop(app)

static func show_inn(app, cost: int) -> void:
	var dialogue = load("res://game/ui/game_dialogue.gd")
	if cost < 0:
		cost = app.campaign.inn_cost(app.state)
	if cost < 0:
		push_warning("Unknown inn parent " + str(app.state.parent_place))
		dialogue.pump_actions(app)
		return
	var fee: int = cost
	var previous = app.dialogue
	var wait_fresh: int = DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON
	var wait_auto: int = DialogueWaitRules.DialogueWait.AUTOMATIC
	var pump := func(): dialogue.pump_actions(app)
	var say_back := func():
		dialogue.say_reference_field(app, 0x041, RomTextContext.new(), -1, pump, wait_fresh)
	var yes := func():
		if app.state.gold < fee:
			dialogue.say_reference_field(app, 0x042, RomTextContext.new(), -1, pump, wait_fresh)
			return
		app.state.gold -= fee
		var transitions = load("res://game/rendering/game_transitions.gd")
		dialogue.say_reference_field(app, 0x043, RomTextContext.new(), -1,
			func(): transitions.start_inn_transition(app), wait_auto, true)
	show_menu(app, "住宿 " + str(fee) + " 两", [
		MenuEntry.new(ui(app, "yes", "是"), yes),
		MenuEntry.new("否", say_back),
	], say_back)
	configure_confirmation_menu(app)
	app.menu.retain_during_dialogue = true
	app.menu.dialogue_backdrop = previous
	var background := func(target, painter):
		if app.mode == ScreenMode.MENU and previous != null:
			previous.draw(target, painter, app.clock)
	app.menu.background_draw = background

static func show_save_slots(app, back: Callable) -> void:
	var entries: Array = []
	for i in range(1, 4):
		var slot: int = i
		entries.append(MenuEntry.new("记录 " + str(slot), func(): save_record(app, slot, back)))
	show_menu(app, "登录", entries, back)

static func save_record(app, slot: int, completed: Callable = Callable()) -> void:
	var dialogue = load("res://game/ui/game_dialogue.gd")
	var done := completed if completed.is_valid() else func(): app.return_to_world()
	var result: Array = load("res://game/ui/game_records.gd").record_directory(app).try_save(app.state, slot)
	if not result[0]:
		push_error(str(result[1]))
		dialogue.say(app, "保存失败。", -1, done)
		return
	app.active_slot = slot
	app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.RECORD_SAVED))
	dialogue.say(app, "已保存。", -1, done)

static func load_record(app, slot: int) -> void:
	var records = load("res://game/ui/game_records.gd")
	var source_title_resume: bool = app.records_active
	var result: Array = records.record_directory(app).try_load(slot)
	if not result[0]:
		var error := str(result[2])
		if source_title_resume:
			records.record_storage_error(app, error, func(): records.show_original_records_main(app))
		else:
			load("res://game/ui/game_dialogue.gd").say(app, error, -1, func(): show_records(app))
		return
	records.cancel_records(app)
	load("res://game/battle/game_special_battles.gd").cancel_special_battle(app)
	load("res://game/ending/game_ending.gd").cancel_ending(app)
	app.state = result[1]
	for member in app.state.party:
		app.state.equip_signature_weapon(member, true)
	NostalgicOfficer.restore_party_caps(app.state, app.database)
	load("res://game/state/game_progression.gd").recalculate_strategy_capacity(app)
	app.active_slot = slot
	app.campaign = CampaignRuntime.new(app.database)
	app.starting_house_music = false
	if source_title_resume:
		records.apply_original_record_resume_location(app)
	app.visual_x = app.state.x * 16
	app.visual_y = ViewportRules.tile_y_to_pixel_y(app.state.y)
	app.moving = false
	app.party_trail.attach(app.state)
	app.world_actors.enter_scene(app.state, app.campaign)
	app.story_queue.clear()
	app.story_actions_completed = Callable()
	app.return_to_world()
	if source_title_resume:
		records.start_original_record_resume_transition(app)
