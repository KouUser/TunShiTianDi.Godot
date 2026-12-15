extends RefCounted
class_name GameMenus

const CampaignContractsScript := preload("res://game/story/campaign_contracts.gd")

## 装配批的 int 字段，duck 比较）。
enum ScreenMode { TITLE, WORLD, MENU, DIALOGUE, WAITING, BATTLE, STATISTICS, TRANSITION, ENDING, OPENING }

enum FieldCommand { GENERALS, TEAM, EQUIPMENT, ITEMS, TACTICS, SAVE, LOAD, SETTINGS }

const FIELD_COMMAND_LABELS: Array = ["部将", "队列", "装备", "物品", "谋略", "保存", "读取", "设置"]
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
	GameRecords.enter_original_records(app)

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
	# 轻触只保持一个显示帧。下一次菜单采样前若已抬手，仍须消费这次点按一次。
	app.menu_pending_buttons |= app.fresh_dialogue_buttons
	if not GameDisplay.touch_enabled:
		app.menu_pending_buttons &= app.held_dialogue_buttons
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
		if GameDisplay.touch_enabled and held == 0:
			held = fresh & 15
		var direction: int = 0
		var horizontal := (held & 12) == 0 and (held & 3) != 0
		var adjust: bool = horizontal and current.selection >= 0 and current.selection < current.entries.size() \
				and current.entries[current.selection] is FieldSetting
		var usable: bool = adjust or (held & 12) != 0 or horizontal and (current.columns > 1 or current.move_target.is_valid())
		if not usable:
			app.menu_repeat_byte = 0xF0
		else:
			# 换装后立即换方向也要响应第一下，跨页面一直按住的方向仍按原节拍连发。
			if current.move_target.is_valid() and (fresh & held) != 0:
				app.menu_repeat_byte = 0xF0
			app.menu_repeat_byte = (app.menu_repeat_byte + 0x10) & 255
			if app.menu_repeat_byte == 0:
				direction = -current.columns if (held & 8) != 0 else current.columns if (held & 4) != 0 else -1 if (held & 2) != 0 else 1
		if current.show_cursor and direction != 0:
			var moved := true
			if adjust:
				moved = current.entries[current.selection].adjust(direction)
			else:
				var previous: int = current.selection
				current.move(direction, horizontal)
				moved = current.selection != previous
			if moved and app.audio_player != null:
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

## 只在行军菜单标出当前军师，保留对白和存档中的原名。
static func menu_member_name(app, member) -> String:
	var caption := field_name(app, member)
	return caption + "★" if not caption.is_empty() and member.id == app.state.strategist_id else caption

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
		names[i] = menu_member_name(app, member)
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

static func show_field_command_menu(app, selected, return_member = null) -> void:
	var labels: Array = FIELD_COMMAND_LABELS
	var gear_owner = return_member if selected == FieldCommand.EQUIPMENT else null
	var item_owner = return_member if selected == FieldCommand.ITEMS else null
	show_menu(app, "", [
		MenuEntry.new(labels[FieldCommand.GENERALS], func(): show_party(app)),
		MenuEntry.new(labels[FieldCommand.TEAM], func(): show_team_commands(app)),
		MenuEntry.new(labels[FieldCommand.EQUIPMENT], func(): show_equipment_menu(app, gear_owner)),
		MenuEntry.new(labels[FieldCommand.ITEMS], func(): show_inventory(app, item_owner)),
		MenuEntry.new(labels[FieldCommand.TACTICS], func(): load("res://game/ui/game_field_tactics.gd").show_field_tactics(app)),
		MenuEntry.new(labels[FieldCommand.SAVE], func(): show_field_save(app)),
		MenuEntry.new(labels[FieldCommand.LOAD], func(): GameRecords.show_load(app)),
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
	var back := func(): show_field_command_menu(app, FieldCommand.SAVE)
	GameRecords.open_save(app, back, back)


## 设置行就地更新，键盘、手柄和触屏共用同一套方向键处理。
class FieldSetting extends MenuEntry:
	var caption: String
	var choices: Array
	var index: int
	var apply_value: Callable
	var value_text: String:
		get: return str(choices[index])

	func _init(label: String, options: Array, current: int, setter: Callable) -> void:
		caption = label
		choices = options
		index = current
		apply_value = setter
		super(caption + "　" + value_text, advance)

	# 确认键保留单键轮换，方向键的边界和两侧箭头共用同一判定。
	func advance() -> void:
		_set_choice((index + 1) % choices.size())

	func can_adjust(direction: int) -> bool:
		return index + direction >= 0 and index + direction < choices.size()

	func adjust(direction: int) -> bool:
		if not can_adjust(direction):
			return false
		_set_choice(index + direction)
		return true

	func _set_choice(next: int) -> void:
		index = next
		apply_value.call(index)
		menu_label = caption + "　" + value_text


static func _toggle(label: String, enabled: bool, setter: Callable) -> FieldSetting:
	return FieldSetting.new(label, ["关闭", "开启"], int(enabled),
			func(index: int): setter.call(index == 1))


static func _reward(label: String, value: int, setter: Callable) -> FieldSetting:
	var levels := GameplaySettings.REWARD_MULTIPLIERS.duplicate()
	levels.sort()
	var labels := levels.map(func(n): return str(n) + "倍")
	return FieldSetting.new(label, labels, levels.find(value),
			func(index: int): setter.call(levels[index]))


static func show_field_settings(app, selection: int = 0) -> void:
	var volume := clampi(roundi(_get_master_volume() * 4.0), 0, 4)
	var entries: Array = [
		FieldSetting.new("文字速度", ["正常", "瞬间"], int(GameplaySettings.instant_dialogue()),
				func(i: int): GameplaySettings.set_instant_dialogue(i == 1)),
		FieldSetting.new("音量", ["0%", "25%", "50%", "75%", "100%"], volume,
				func(i: int): _set_master_volume(i * 0.25)),
		_toggle("随机遇敌", not GameplaySettings.skip_random_encounters(),
				func(enabled: bool): GameplaySettings.set_skip_random_encounters(not enabled)),
		_reward("战斗经验", GameplaySettings.experience_multiplier(), GameplaySettings.set_experience_multiplier),
		_reward("战斗金钱", GameplaySettings.gold_multiplier(), GameplaySettings.set_gold_multiplier),
		_toggle("兵粮不消耗", GameplaySettings.no_food_consumption(), GameplaySettings.set_no_food_consumption),
		_toggle("穿墙", GameplaySettings.walk_through_walls(), GameplaySettings.set_walk_through_walls),
		_toggle("像素字体", GameplaySettings.pixel_font(), GameplaySettings.set_pixel_font),
		FieldSetting.new("背景音乐", ["FC版", "新版"], int(not GameplaySettings.fc_bgm()),
				func(i: int): GameplaySettings.set_fc_bgm(i == 0)),
		_toggle("人物描边", GameplaySettings.actor_outline(), GameplaySettings.set_actor_outline),
	]
	if GameDisplay.can_toggle_fullscreen():
		var toggle_screen := func():
			GameDisplay.toggle_fullscreen()
			show_field_command_menu(app, FieldCommand.SETTINGS)
		var fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		entries.append(MenuEntry.new("切换到窗口" if fullscreen else "切换到全屏", toggle_screen))
	entries.append(MenuEntry.new("返回标题界面", func(): GameOpening.return_from_field(app)))
	show_field_utility_menu(app, "设置", entries,
			func(): show_field_command_menu(app, FieldCommand.SETTINGS), FieldCommand.SETTINGS)
	# 每页最多六项，按各平台的实际选项数均分。
	var pages := ceili(entries.size() / 6.0)
	app.menu.visible_rows = ceili(float(entries.size()) / pages)
	app.menu.selection = clampi(selection, 0, entries.size() - 1)


static func _set_master_volume(linear: float) -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(&"Master"), linear_to_db(linear))


static func _get_master_volume() -> float:
	return db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Master")))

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
		entries.append(MenuEntry.new(menu_member_name(app, member), func(): show_member(app, captured)))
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

static func show_strategists(app, selection: int = 0) -> void:
	var entries: Array = []
	for member in field_members(app):
		var character = app.database.character(member.id)
		if character == null:
			continue
		var pick := _select_strategist.bind(app, member, character.intelligence)
		entries.append(MenuEntry.new(menu_member_name(app, member), pick))
	show_menu(app, "", entries, func(): app.return_to_world())
	configure_menu(app, 17, 17, 78, maxi(1, entries.size()))
	app.menu.selection = clampi(selection, 0, maxi(0, entries.size() - 1))
	load("res://game/ui/game_field_overview.gd").present_field_party_picker(app, FieldCommand.TEAM, 1)


static func _select_strategist(app, member, base_intelligence: int) -> void:
	var intelligence := BattleLoadout.intellect(base_intelligence, member.accessory)
	var dialogue_id: int
	var done := show_strategists.bind(app, app.menu.selection)
	if not app.state.is_alive(member):
		dialogue_id = 0x017
	elif app.state.strategist_id == member.id:
		app.state.strategist_id = -1
		GameProgression.recalculate_strategy_capacity(app)
		dialogue_id = 0x016
		done = app.return_to_world
	elif intelligence < NostalgicOfficer.ADVISER_INTELLIGENCE:
		dialogue_id = 0x1D7
	else:
		app.state.strategist_id = member.id
		GameProgression.recalculate_strategy_capacity(app)
		dialogue_id = 0x015
		done = app.return_to_world
	var context := RomTextContext.new()
	context.actor_id = member.id
	context.secondary_id = member.id
	context.target_id = member.id
	_say_menu_message(app, dialogue_id, context, done)


static func show_inventory(app, owner = null) -> void:
	show_field_member_menu(app, false, owner)

static func show_equipment_menu(app, owner = null) -> void:
	show_field_member_menu(app, true, owner)

## 选人时，装备页选择穿戴者，道具页选择持有人。返回时按阵型定位。
static func show_field_member_menu(app, equipment: bool, owner = null) -> void:
	var command := FieldCommand.EQUIPMENT if equipment else FieldCommand.ITEMS
	# 退出个人页面就释放刷新回调。下一次打开时，武将可能已经离队。
	app.field_item_list = Callable()
	app.field_item_command = command
	var members: Array = field_members(app)
	var entries: Array = []
	for member in members:
		var captured = member
		var pick := func():
			app.selected_member = app.state.party.find(captured)
			if equipment:
				show_member_equipment(app)
			else:
				show_member_inventory(app)
		entries.append(MenuEntry.new(menu_member_name(app, member), pick))
	var back := func():
		var focused = members[app.menu.selection] if not members.is_empty() else null
		show_field_command_menu(app, command, focused)
	show_menu(app, "", entries, back)
	configure_menu(app, 17, 17, 78, maxi(1, entries.size()))
	app.menu.selection_changed = func(index): app.selected_member = app.state.party.find(members[index])
	if not members.is_empty():
		app.menu.selection = maxi(0, members.find(owner))
		app.menu.selection_changed.call(app.menu.selection)
	load("res://game/ui/game_field_overview.gd").present_field_inventory(app, null, equipment, true)

static func field_item_indices(app, owner, equipment: bool) -> Array:
	return owner.spare_indices() if equipment else owner.item_indices()


static func field_item_labels(app, database, owner, indices: Array) -> Array:
	var labels := []
	for index in indices:
		labels.append(FieldMenuView.entry_label(database, owner, index))
	return labels


static func _selected_item_owner(app):
	var index: int = app.selected_member
	return app.state.party[index] if index >= 0 and index < app.state.party.size() else null


static func show_member_inventory(app) -> void:
	var owner = _selected_item_owner(app)
	if owner == null:
		show_inventory(app)
		return
	app.field_item_list = func(): show_member_inventory(app)
	show_field_item_list(app, owner, owner.item_indices(), show_inventory.bind(app, owner),
			func(index): show_item_actions(app, index))
	GameFieldOverview.present_field_inventory(app, owner, false)


## 固定五个可选部位，空位也可以打开大背包。换装或取消后光标留在原处。
static func show_member_equipment(app, row: int = 0) -> void:
	var owner = _selected_item_owner(app)
	if owner == null:
		show_equipment_menu(app)
		return
	var entries: Array = []
	var indices: Array = []
	for group in OfficerInventory.SLOTS.size():
		var index := OfficerInventory.WORN + group
		var id: int = owner.entry_id(index)
		var item = app.database.item(id) if id != 0 else null
		var label: String = FieldEquipmentView.SLOT_LABELS[group] + "　" + (item.name if item != null else "无")
		entries.append(MenuEntry.new(label, show_equipment_actions.bind(app, group)))
		indices.append(index)
	for action in FieldEquipmentView.BULK_LABELS:
		entries.append(MenuEntry.new(FieldEquipmentView.BULK_LABELS[action], apply_equipment_set.bind(app, owner, action)))
		indices.append(action)
	app.field_item_list = show_member_equipment.bind(app, row)
	show_menu(app, "", entries, show_equipment_menu.bind(app, owner))
	configure_menu(app, 97, 17, 94, entries.size())
	app.menu.selection = clampi(row, 0, entries.size() - 1)
	app.menu.move_target = equipment_move_target
	GameFieldOverview.present_equipment(app, owner, indices)


## 保留五个部位的固定索引。顶部两项同占一行，纵向进入时先落在最强装备。
static func equipment_move_target(row: int, delta: int, horizontal: bool) -> int:
	var first_action := OfficerInventory.SLOTS.size()
	if horizontal:
		if row < first_action:
			return row
		return first_action + posmod(row - first_action + delta, FieldEquipmentView.BULK_LABELS.size())
	return posmod(mini(row, first_action) + delta, first_action + 1)


static func apply_equipment_set(app, owner, action: int) -> void:
	if app.state.party[app.selected_member] != owner:
		return
	if action == FieldEquipmentView.EQUIP_BEST:
		owner.equip_best(app.database)
	else:
		owner.unequip_all()
	app.recalculate_strategy_capacity()
	show_member_equipment(app, OfficerInventory.SLOTS.size() + FieldEquipmentView.BULK_LABELS.keys().find(action))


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

## 部位菜单的每一行直接对应一件实物，空位没有卸下操作。
static func show_equipment_actions(app, group: int) -> void:
	var owner = app.state.party[app.selected_member]
	var worn := OfficerInventory.WORN + group
	var entries: Array = []
	var indices: Array = []
	if owner.entry_id(worn) != 0:
		entries.append(MenuEntry.new(ui(app, "unequip", "卸下"), equip_item.bind(app, worn)))
		indices.append(worn)
	for index in owner.compatible_spares(group):
		entries.append(MenuEntry.new(FieldMenuView.entry_label(app.database, owner, index), equip_item.bind(app, index)))
		indices.append(index)
	app.field_item_list = show_member_equipment.bind(app, group)
	show_menu(app, "", entries, app.field_item_list)
	configure_menu(app, 97, 17, 94, OfficerInventory.SLOTS.size() + FieldEquipmentView.BULK_LABELS.size())
	app.menu.show_cursor = not entries.is_empty()
	GameFieldOverview.present_equipment(app, owner, indices, group)


static func say_field_item(app, dialogue_id: int, owner, target = null, completed: Callable = Callable(), amount = null) -> void:
	var context := RomTextContext.new()
	context.actor_id = owner.id
	context.secondary_id = owner.id
	context.target_id = owner.id if target == null else target.id
	context.item_id = app.current_item
	context.amount = amount
	var done := completed if completed.is_valid() else _field_item_list_or(app, func(): show_member_inventory(app))
	_say_menu_message(app, dialogue_id, context, done)


static func _say_menu_message(app, dialogue_id: int, context: RomTextContext, done: Callable) -> void:
	if app.menu != null:
		app.menu.retain_during_dialogue = true
		app.menu.retain_source_cursor()
	GameDialogue.say_reference_field(app, dialogue_id, context, -1, done)

static func discard_field_item(app, index: int) -> void:
	var owner = app.state.party[app.selected_member]
	var id: int = owner.entry_id(index)
	if not FieldInventoryRules.can_discard(id):
		say_field_item(app, 0x012, owner)
		return
	owner.take_entry(index)
	app.recalculate_strategy_capacity()
	say_field_item(app, 0x013 if app.state.is_alive(owner) else 0x01C, owner)

static func equip_item(app, index: int) -> void:
	var owner = app.state.party[app.selected_member]
	var equipped: bool = owner.worn_entry(index)
	app.current_item = owner.entry_id(index)
	if not owner.toggle_equipment(index):
		app.say("%s只能装备%s类武器。" % [field_name(app, owner), WeaponRules.officer_label(owner.id)],
				-1, func(): show_member_equipment(app))
		return
	app.recalculate_strategy_capacity()
	# 仅换装成功时刷新穿戴页，其他菜单的对白不能重开上次查看的装备。
	if app.field_item_list is Callable and app.field_item_list.is_valid():
		app.field_item_list.call()
	say_field_item(app, 0x011 if equipped else 0x010, owner)

static func transfer_item(app, index: int) -> void:
	var owner = app.state.party[app.selected_member]
	if index < 0 or index >= OfficerInventory.WORN or owner.entry_id(index) == 0:
		return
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
				app.recalculate_strategy_capacity()
			var message: int
			if captured == owner:
				message = 0x014 if app.state.is_alive(owner) else 0x01B
			elif app.state.is_alive(owner):
				message = 0x00E if app.state.is_alive(captured) else 0x018
			else:
				message = 0x019 if app.state.is_alive(captured) else 0x01A
			say_field_item(app, message, owner, captured)
		entries.append(MenuEntry.new(menu_member_name(app, target), pick))
	show_field_item_targets(app, entries, owner, index)

static func show_field_item_targets(app, entries: Array, owner, item_index: int) -> void:
	show_menu(app, "", entries, _field_item_list_or(app, func(): show_member_inventory(app)))
	configure_menu(app, 161, 17, 78, maxi(1, entries.size()))
	load("res://game/ui/game_field_overview.gd").present_field_inventory(
		app, owner, app.field_item_command == FieldCommand.EQUIPMENT, false, item_index)

## 回复物品和计策共用兵力列表。筛选招魂对象时，光标和回调必须对应同一名武将。
static func show_field_recovery_targets(app, command: int, revival: bool, select: Callable, back: Callable) -> void:
	var entries: Array = []
	var roster: Array[int] = []
	for member in field_members(app):
		if revival and app.state.is_alive(member):
			continue
		roster.append(member.id)
		entries.append(MenuEntry.new(menu_member_name(app, member), select.bind(member)))
	if entries.is_empty():
		app.say("没有败退的武将。", -1, back)
		return
	show_menu(app, "", entries, back)
	configure_menu(app, 22, 35, 212, entries.size())
	GameFieldOverview.present_field_party_picker(app, command, -1, roster)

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
	if FieldInventoryRules.needs_target(FieldInventoryRules.FieldItemAction.USE, id):
		var pick := func(target) -> void:
			if id != 0x30 and not app.state.is_alive(target):
				app.say("此人无法回复兵力。", -1, use_world_item.bind(app, index))
				return
			if id != 0x30 and target.soldiers >= target.maximum_soldiers:
				app.say("兵力已满。", -1, use_world_item.bind(app, index))
				return
			say_field_item(app, 0x00A, owner, target, _apply_field_medicine.bind(app, owner, index, id, target))
		show_field_recovery_targets(app, FieldCommand.ITEMS, id == 0x30, pick,
				_field_item_list_or(app, show_member_inventory.bind(app)))
		return
	say_field_item(app, 0x00A, owner, null, func(): say_field_item(app, 0x023, owner), null)

static func _apply_field_medicine(app, owner, index: int, id: int, target) -> void:
	var healed := mini(ItemDetails.healing_amount(id), maxi(0, target.maximum_soldiers - target.soldiers))
	target.soldiers += healed
	target.zero_soldier_alive = id == 0x30 and target.soldiers == 0
	if OfficerLoot.is_healing_stone(id):
		var roll := RandomRules.advance(app.state.random_seed)
		app.state.random_seed = roll[1]
		if roll[0] % 4 == 0:
			owner.remove_inventory_at(index)
	else:
		owner.remove_inventory_at(index)
	if id == 0x30:
		app.recalculate_strategy_capacity()
		app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.REVIVE))
	say_field_item(app, 0x028 if id == 0x30 else 0x027, owner, target, Callable(), healed)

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
	GameRecords.open_save(app, back, back)


static func load_record(app, slot: int) -> void:
	# 选档后文件仍可能失效。成功读回前保留当前队伍、地图和档位。
	var result: Array = GameRecords.record_directory(app).try_load(slot)
	if not result[0]:
		GameRecords.record_storage_error(app, result[2], func(): GameRecords.show_load(app, slot))
		return
	# 只在玩家确认并读档成功时换种子，浏览、复制和存档校验都沿用文件原值。
	var restored: GameState = result[1]
	restored.random_seed = RandomRules.seed_after_load(restored.random_seed,
			app.state.random_seed if app.state != null else 0)
	GameSpecialBattles.cancel_special_battle(app)
	GameEnding.cancel_ending(app)
	app.cancel_search()
	app.field_item_list = Callable()
	app.field_overview_menu = null
	app.selected_member = 0
	app.current_item = 0
	app.state = restored
	for member in app.state.party:
		app.state.equip_signature_weapon(member, true)
	NostalgicOfficer.restore_party_caps(app.state, app.database)
	GameProgression.recalculate_strategy_capacity(app)
	app.active_slot = slot
	app.campaign = CampaignRuntime.new(app.database)
	app.starting_house_music = false
	if not app.state.has_saved_position:
		GameRecords.apply_original_record_resume_location(app)
	app.party_trail.attach(app.state)
	app.navigation.restore_bank_position(app.state, app.party_trail)
	app.walk_frame_accumulator = 0.0
	app.visual_x = app.state.x * 16
	app.visual_y = ViewportRules.tile_y_to_pixel_y(app.state.y)
	app.moving = false
	app.world_actors.enter_scene(app.state, app.campaign)
	app.story_queue.clear()
	app.story_actions_completed = Callable()
	app.return_to_world()
	GameRecords.start_original_record_resume_transition(app)
