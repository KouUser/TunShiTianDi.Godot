# 运行：Godot --headless --path <proj> -s res://tests/unit/ui/menus_selfcheck.gd
#
# 基线：RomDatabase.Load() + GameState.NewGame(false)（party=A8/A9/AA，
#   formation=[A8,A9,AA]，place=5）。duck 假 app = 本文件内联 FakeApp 类
# 断言面：
#   1) ShowCommands 打开队令菜单（7 条目/表数据/原版布局 177,17,62）；
#   2) UpdateOriginalMenuInput FC 节拍（dt=0.25→恰 15 poll、dt=1.0→钳 15、
#      16-poll 重复字节回绕才移动、1 列纵向不可用→repeatByte 恒 0xF0）、
#      光标回绕（0→-1→6/7 条目、WrapSelection）、A(0x80) 确认回调、
#      B(0x40) 返回回调、pending 消费清零；
#   3) 打开物品页/装备页：条目数与 json 道具表核对（原始 game_data.json
#      直证 0x28=神行符；逐条名称对照运行时生效表 database.Item——json 行
#      经翻译覆写，如 0x31「赤仙丹」→「赤心丹」、0x70 属补充表非 json 行），
#      已穿戴装备独立于备用清单，FieldItemIndices 装备/物品分栏；
#      →ReturnToWorld）。
extends "res://tests/unit/self_check.gd"

const GameMenusScript := preload("res://game/ui/game_menus.gd")
const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const GameStateScript := preload("res://game/state/game_state.gd")

# 菜单和对话的回调会引用宿主。由场景树统一释放，避免循环持有整份数据库。
class FakeApp extends Node:
	var database = null
	var state = null
	var campaign = null
	var navigation = null
	var party_trail = null
	var world_actors = null
	var audio_player = null
	var battle = null
	var battle_controller = null
	var dialogue = null
	var menu = null
	var mode: int = 0
	var clock: float = 0.0
	var repeat_at: float = 0.0
	var active_slot: int = 1
	var current_item: int = 0
	var selected_member: int = 0
	var statistics_officer: int = 0
	var text_speed_raw: int = 2
	var fresh_dialogue_buttons: int = 0
	var held_dialogue_buttons: int = 0
	var records_active: bool = false
	var visual_x: float = 0.0
	var visual_y: float = 0.0
	var moving: bool = false
	var starting_house_music: bool = false
	var field_item_list: Callable = Callable()
	var field_item_command: int = 3
	var field_overview_menu = null
	var field_command_cursor := 0
	var field_order = null
	var input_menu = null
	var menu_pending_buttons: int = 0
	var menu_repeat_byte: int = 0
	var menu_accumulator: float = 0.0
	var story_queue: Array = []
	var story_actions_completed = null

	func return_to_world() -> void:
		menu = null
		dialogue = null
		mode = 1  # ScreenMode.World

	func reset_world_visuals(initial_formation: bool = false) -> void:
		pass

var _db = null
var _json_item_names := {}


func _make_app() -> FakeApp:
	var app := FakeApp.new()
	root.add_child(app)
	app.database = _db
	app.state = GameStateScript.new_game(false)
	return app


func _load_json_items() -> void:
	var file := FileAccess.open("res://assets/resources/Rom/game_data.json", FileAccess.READ)
	_ok(file != null, "game_data.json 可读")
	var parsed = JSON.parse_string(file.get_as_text())
	for it in parsed["items"]:
		_json_item_names[int(it["id"])] = str(it["name"])


func _initialize() -> void:
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	var saved := GameplaySettings.SettingsData.new()
	var loaded := GameplaySettings.SettingsData.new()
	for style in [GameplaySettings.PortraitStyle.FIRST, GameplaySettings.PortraitStyle.SECOND, GameplaySettings.PortraitStyle.DEFAULT]:
		saved.portrait_style = style
		loaded.overwrite(JSON.parse_string(JSON.stringify(saved.to_dict())))
		_ok(loaded.portrait_style == style, "头像设置存取 " + str(style))
	_db = RomDatabaseScript.load_data()
	_ok(_db != null, "RomDatabase.Load() 成功")
	_load_json_items()

	# ---- 1) 队令主菜单（ShowCommands → ShowFieldCommandMenu）----
	var app := _make_app()
	GameMenusScript.show_commands(app)
	_ok(app.mode == 2, "ShowCommands 后 mode==Menu(2)")
	_ok(app.menu != null and app.menu.entries.size() == 8, "行军菜单 8 项")
	var labels: Array = []
	for e in app.menu.entries:
		labels.append(e.menu_label)
	_ok(labels == ["部将", "队列", "装备", "物品", "谋略", "保存", "读取", "设置"],
		"标签逐字节 == FieldCommandLabels（json 无关，源码表）: " + str(labels))
	_ok(app.menu.source_menu and app.menu.fc_layout, "SourceMenu+OriginalLayout")
	_ok(app.menu.x == 177 and app.menu.y == 17 and app.menu.width == 62, "原版布局 177/17/62")
	_ok(app.menu.height == 8 * 16 + 14 and app.menu.row_height == 16 and app.menu.visible_rows == 8 \
		and app.menu.column_width == 48, "单列显示全部八项")
	_ok(app.menu.selection == 0 and app.menu.selection_changed.is_valid() == false, "Selection=0 且未挂 SelectionChanged")
	_ok(app.field_overview_menu == app.menu, "fieldOverviewMenu==menu")
	_ok(GameMenusScript.shows_field_overview(app), "ShowsFieldOverview==true")
	_ok(app.repeat_at == 0.0, "ConfigureOriginalMenu repeatAt=0")
	_ok(GameMenusScript.ui(app, "yes", "是") == _db.ui("yes", "是"), "Ui 透传 database")

	# ---- 2a) 非菜单模式：立即 false + 清零 ----
	app.return_to_world()
	_ok(not GameMenusScript.update_original_menu_input(app, 0.25), "World 模式 Update 返回 false")
	_ok(app.menu_accumulator == 0.0 and app.input_menu == null, "false 分支清零")
	_ok(not GameMenusScript.shows_field_overview(app), "ReturnToWorld 后 ShowsFieldOverview==false")

	# ---- 2b) FC 节拍 + 16-poll 重复回绕（右=bit2 → +Columns）----
	GameMenusScript.show_commands(app)
	app.held_dialogue_buttons = 4
	app.fresh_dialogue_buttons = 0
	_ok(GameMenusScript.update_original_menu_input(app, 0.25) == true, "dt=0.25 → true（接管）")
	_ok(app.menu.selection == 0 and app.menu_accumulator == 0.0 \
		and app.menu_repeat_byte == 0xF0, "15 poll 未回绕：不动、acc 归零、rb=0xF0")
	GameMenusScript.update_original_menu_input(app, 0.25)
	_ok(app.menu.selection == 1, "第 16 poll rb 回绕 0 → 光标 +1（0→1）")
	_ok(app.menu_accumulator == 0.0, "节拍累计器 30 poll 精确归零")

	# ---- 2c) 首行按上回绕到末尾的设置 ----
	GameMenusScript.show_commands(app)
	app.menu.selection = 0
	app.held_dialogue_buttons = 8
	GameMenusScript.update_original_menu_input(app, 0.25)
	GameMenusScript.update_original_menu_input(app, 0.25)
	_ok(app.menu.selection == GameMenusScript.FieldCommand.SETTINGS, "部将向上回绕到设置")

	# ---- 2d) 1 列纵向不可用（held&3 仅多列生效）→ rb 恒 0xF0 不动 ----
	var counters := [0, 0]  # [确认计数, 返回计数]
	GameMenusScript.show_menu(app, "输入台架", [
		MenuEntry.new("甲", func(): counters[0] += 1),
		MenuEntry.new("乙", func(): counters[0] += 1),
		MenuEntry.new("丙", func(): counters[0] += 1),
	], func(): counters[1] += 1)
	app.menu.source_menu = true
	app.input_menu = null  # 触发换面板重置
	app.held_dialogue_buttons = 1
	app.fresh_dialogue_buttons = 0
	for i in range(8):
		GameMenusScript.update_original_menu_input(app, 0.25)  # 120 poll
	_ok(app.menu.selection == 0 and app.menu_repeat_byte == 0xF0, "单列 held&1=1：恒不可用 rb=0xF0，120 poll 不动")

	# ---- 2e) A=0x80 确认回调 + dt 钳位节拍 + pending 清零 ----
	app.held_dialogue_buttons = 0x80
	app.fresh_dialogue_buttons = 0x80
	_ok(GameMenusScript.update_original_menu_input(app, 1.0) == true, "A 按下 → 接管")
	_ok(counters[0] == 1, "Selected() 回调恰 1 次（首 poll 即确认）")
	_ok(app.menu_accumulator == 14.0, "dt=1.0 钳 0.25：acc=15-1=14（节拍钳位证据）")
	_ok(app.menu_pending_buttons == 0, "pending 消费清零")
	_ok(app.menu.source_cursor_retained, "RetainSourceCursor 生效")
	app.fresh_dialogue_buttons = 0
	GameMenusScript.update_original_menu_input(app, 1.0)
	# while acc>=1 逐拍全量消费：14+15=29 整拍跑空 → 0.0；无新键无重复确认
	_ok(counters[0] == 1 and app.menu_accumulator == 0.0,
		"无新键 29 拍跑空 acc=0，无重复确认 [counters=%s acc=%s]" % [str(counters), str(app.menu_accumulator)])

	# ---- 2f) B=0x40 返回回调 ----
	app.held_dialogue_buttons = 0x40
	app.fresh_dialogue_buttons = 0x40
	GameMenusScript.update_original_menu_input(app, 1.0)
	_ok(counters[1] == 1, "Back.call() 恰 1 次")

	# 触屏轻点可能在两次 60 Hz 菜单采样之间按下并抬起。
	var was_touch := GameDisplay.touch_enabled
	GameDisplay.touch_enabled = true
	app.menu_accumulator = 0.0
	for button in [4, 0x80, 0x40]:
		app.held_dialogue_buttons = button
		app.fresh_dialogue_buttons = button
		GameMenusScript.update_original_menu_input(app, 1.0 / 120.0)
		app.held_dialogue_buttons = 0
		app.fresh_dialogue_buttons = 0
		GameMenusScript.update_original_menu_input(app, 1.0 / 120.0)
		GameMenusScript.update_original_menu_input(app, 1.0 / 60.0)
	GameDisplay.touch_enabled = was_touch
	_ok(app.menu.selection == 1 and counters == [2, 2], "触屏短按下移、确认、返回各生效一次")

	# ---- 3) 物品页/装备页 vs json 道具表 ----
	var app2 := _make_app()
	var m0 = app2.state.party[0]
	m0.inventory = [0x28, 0x31, 0x70]
	m0.equipment_bag = [0x41]
	m0.weapon = 0x40
	GameMenusScript.show_inventory(app2)
	_ok(app2.field_item_command == 3, "ShowInventory 置 fieldItemCommand=Items(3)")
	_ok(app2.menu.entries.size() == 3, "选人菜单条目=场上队员数 3")
	var member_names: Array = []
	for e in app2.menu.entries:
		member_names.append(e.menu_label)
	_ok(member_names == GameMenusScript.field_names(app2, GameMenusScript.field_members(app2)) \
		and member_names[0] == GameMenusScript.field_name(app2, m0) and member_names[0] != "",
		"选人标签 == FieldNames/FieldName（非空）: " + str(member_names))
	_ok(app2.menu.x == 17 and app2.menu.width == 78 and app2.menu.height == 62, "选人布局 17/78/高62")
	_ok(app2.selected_member == app2.state.party.find(m0), "选人缺省 selectedMember=队首")
	_ok(app2.menu.selection_changed.is_valid(), "SelectionChanged 已挂")
	var idx_items: Array = GameMenusScript.field_item_indices(app2, m0, false)
	var idx_equip: Array = GameMenusScript.field_item_indices(app2, m0, true)
	_ok(idx_items == [0, 1, 2] and idx_equip == [OfficerInventory.SPARES], "装备列表不计穿戴，道具独立编号")
	GameMenusScript.show_member_inventory(app2)
	_ok(app2.menu.entries.size() == 3, "物品页条目数 3（8 格内非装备）")
	_ok(app2.menu.x == 97 and app2.menu.width == 94 and app2.menu.show_cursor, "物品页布局 97/94/光标开")
	var ok_labels: bool = app2.menu.entries.size() == 3  # 显式 bool：Variant 比较不可 := 推断
	# 名称对照 = 运行时生效道具表 database.Item(id).name（= json items 经
	# 翻译表覆名 + 补充道具表并入：实测 0x31 json「赤仙丹」→ 运行「赤心丹」，
	# 0x70 野营帐属补充表非 json 行）。条目「数」与 json/背包核对见上。
	var got_labels: Array = []
	for i in range(3):
		var raw: int = m0.inventory[idx_items[i]]
		var item = _db.item(raw)
		var want: String = (item.name if item != null else "«无此id»") + ("*" if raw >= 128 and raw < 256 else "")
		got_labels.append(app2.menu.entries[i].menu_label + "|" + want)
		if app2.menu.entries[i].menu_label != want:
			ok_labels = false
	_ok(ok_labels, "物品页标签逐条 == 生效道具表名称（0x28/0x31/0x70） [%s]" % str(got_labels))
	_ok(str(_json_item_names.get(0x28, "")) == "神行符", "json 原始行 0x28=神行符 与运行名一致（无翻译覆写项直证）")
	_ok(app2.menu.entries[0].menu_label == _db.item(0x28).name, "与 database.Item(0x28).name 一致")
	GameplaySettings.settings.input_memory = true
	GameMenusScript.show_equipment_menu(app2)
	_ok(app2.field_item_command == 2, "ShowEquipmentMenu 置 fieldItemCommand=Equipment(2)")
	_ok(app2.menu.entries.size() == 3, "装备选人菜单 3 条目")
	app2.menu.entries[0].selected.call()
	_ok(app2.selected_member == 0 and app2.menu.entries.size() == 7
			and app2.menu.entries[0].menu_label.begins_with("武器")
			and app2.menu.entries[4].menu_label.begins_with("饰品")
			and app2.menu.entries[5].menu_label == "最强装备"
			and app2.menu.entries[6].menu_label == "全部卸下", "装备首页固定五个部位和两个整套操作")
	_ok(app2.field_item_list.is_valid(), "装备返回链已挂")
	app2.held_dialogue_buttons = 8
	app2.fresh_dialogue_buttons = 8
	GameMenusScript.update_original_menu_input(app2, 0.04)
	_ok(app2.menu.selection == 5, "从武器向上进入最强装备")
	app2.held_dialogue_buttons = 1
	app2.fresh_dialogue_buttons = 1
	GameMenusScript.update_original_menu_input(app2, 0.04)
	_ok(app2.menu.selection == 6, "向右移到同一行的全部卸下")
	app2.menu.move(1)
	_ok(app2.menu.selection == 0, "整套操作向下返回武器")
	app2.menu.move(-1, true)
	_ok(app2.menu.selection == 0, "普通部位不响应横向切换")
	app2.held_dialogue_buttons = 0x80
	app2.fresh_dialogue_buttons = 0x80
	GameMenusScript.update_original_menu_input(app2, 0.04)
	_ok(app2.menu.entries.size() == 2 and app2.menu.entries[0].menu_label == "卸下"
			and app2.menu.entries[1].menu_label == _db.item(0x41).name, "确认武器后才列出卸下与可用武器")
	app2.menu.back.call()
	m0.equipment_bag = [0x59, 0x59, 0x40]
	m0.armor = 0
	app2.menu.entries[1].selected.call()
	_ok(app2.menu.entries.size() == 1 and app2.menu.entries[0].menu_label == _db.item(0x59).name + "×2",
			"空护甲位只显示可穿护甲，同款合并且没有卸下")
	app2.menu.back.call()
	_ok(app2.menu.selection == 1, "取消返回原部位")
	app2.menu.entries[0].selected.call()
	_ok(app2.menu.entries.size() == 1 and app2.menu.entries[0].menu_label == "卸下",
			"没有合用的备用武器，仍能卸下已穿戴的武器")
	app2.menu.back.call()
	m0.unequip_all()
	m0.equipment_bag.clear()
	GameMenusScript.show_member_equipment(app2)
	app2.menu.entries[4].selected.call()
	_ok(app2.menu.entries.is_empty() and not app2.menu.show_cursor, "空位且无备用时不提供虚假操作")
	app2.menu.back.call()
	_ok(app2.menu.selection == 4 and app2.menu.entries.size() == 7, "空部位仍可返回饰品行")
	app2.menu.back.call()
	_ok(app2.menu.entries.size() == 3, "空装备页能返回选人")

	for command in [GameMenusScript.FieldCommand.ITEMS, GameMenusScript.FieldCommand.EQUIPMENT]:
		var picker := _make_app()
		var party: Array = picker.state.party
		var focus = party[2]
		GameMenusScript.show_field_command_menu(picker, command)
		picker.menu.entries[command].selected.call()
		picker.menu.move(2)
		picker.menu.entries[2].selected.call()
		picker.state.formation = [party[1].id, focus.id, party[0].id]
		picker.menu.back.call()
		_ok(picker.menu.selection == 1 and picker.selected_member == 2, "返回时按武将找回阵型中的新位置 %d" % command)
		picker.menu.back.call()
		_ok(picker.menu.selection == command, "再返回停在原指令 %d" % command)
		picker.menu.entries[command].selected.call()
		_ok(picker.menu.selection == 1 and picker.selected_member == 2, "重新进入仍选中原持有人 %d" % command)
		picker.menu.entries[1].selected.call()
		picker.state.formation.erase(focus.id)
		picker.menu.back.call()
		_ok(picker.menu.selection == 0 and picker.selected_member == 1, "持有人离队时安全回到当前队首 %d" % command)
		picker.menu.back.call()
		picker.menu.back.call()
		GameMenusScript.show_commands(picker)
		_ok(picker.menu.selection == command, "关闭再打开行军菜单仍选中原指令 %d" % command)

	GameplaySettings.settings.input_memory = false
	for command in [GameMenusScript.FieldCommand.ITEMS, GameMenusScript.FieldCommand.EQUIPMENT]:
		var picker := _make_app()
		picker.field_command_cursor = command
		GameMenusScript.show_commands(picker)
		_ok(picker.menu.selection == 0, "关闭记忆不恢复旧指令 %d" % command)
		picker.menu.move(command)
		picker.menu.entries[command].selected.call()
		picker.menu.move(2)
		picker.menu.entries[2].selected.call()
		if command == GameMenusScript.FieldCommand.EQUIPMENT:
			picker.menu.entries[4].selected.call()
			picker.menu.back.call()
			_ok(picker.menu.selection == 0, "关闭记忆从饰品返回武器行")
		picker.menu.back.call()
		_ok(picker.menu.selection == 0 and picker.selected_member == 0, "关闭记忆返回队首并同步持有人 %d" % command)
		picker.menu.back.call()
		_ok(picker.menu.selection == 0, "关闭记忆返回部将 %d" % command)

	# ---- 4) 队列 → 编队编辑（B 键 ClosedUnchanged → ReturnToWorld）----
	var app3 := _make_app()
	GameMenusScript.show_team_commands(app3)
	_ok(app3.menu.entries.size() == 2 and app3.menu.entries[0].menu_label == "队列" \
		and app3.menu.entries[1].menu_label == "军师", "队列菜单 2 条目（队列/军师）")
	_ok(app3.menu.height == 46, "队列布局高=2*16+14=46")
	app3.held_dialogue_buttons = 0x80
	app3.fresh_dialogue_buttons = 0x80
	GameMenusScript.update_original_menu_input(app3, 0.25)
	_ok(app3.field_order != null and app3.field_order.remaining.size() == 3 \
		and app3.field_order.selected.size() == 0, "确认「队列」→ fieldOrder 3 待选（物理槽 2/0/1）")
	_ok(app3.menu.entries.size() == 3 and app3.menu.show_cursor \
		and app3.field_order.phase == 0, "编队编辑 Choosing：3 行 + 光标开")
	_ok(app3.menu.x == 17 and app3.menu.height == 3 * 16 + 14, "编队布局 17 / 高62")
	app3.menu.back.call()
	_ok(app3.mode == 1 and app3.menu == null, "B 键 ClosedUnchanged → ReturnToWorld（mode=World）")
	_ok(app3.state.formation == [0xA8, 0xA9, 0xAA], "未改序：formation 原样 [A8,A9,AA]")

	if _fails == 0:
		print("SMOKE RTB1 OK")
		quit(0)
	else:
		printerr("SMOKE RTB1 FAILS=", _fails)
		quit(1)
