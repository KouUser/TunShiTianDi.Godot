# headless 自检。运行：
#   Godot --headless --path <proj> -s res://tests/unit/world/search_selfcheck.gd
#
# 设计（lead 指令）：
# - 不挂场景树：真实 GameApplication 仅 new()+_ready()（同 rt_core_selfcheck），
#   只取 database（ROM 真表）；被测分部静态函数用鸭子 FakeApp（记录 Say/菜单/
#   过渡调用），配合真 GameState（NewGame false）与真 rules 模块，断言：
#   1) 搜索槽空/满边界：sharedItemSlots 200 槽 + 7×8 武将槽规则（真
#      GameState.TryGiveSharedItem）。
#   2) 宝箱开启掩码判定 2 例（明宝箱 + 隐藏搜索点，HasSearchTile/FlagKey）。
#   3) march foodMarchCounter 推进与粮食扣除（interval/cost 取
#      GameMarch.RecalculateFoodBudget 后的 state 真值）。
#   4) 地震/计策 gating 条件抽样（FreshAB 新按 A/B 位门 + Redraw→Quake 链、
#      所有权作废；计策军师/未学/地理/策略点门）。
#   5) 额外：完整明箱搜索流（002→004→结算/满包 008→拒绝 01D→旗标回滚）。
extends "res://tests/unit/self_check.gd"


# ─── 鸭子替身 ───

class FakeAudio extends RefCounted:
	var log: Array = []
	var current_music: int = 0x27

	func effect(id: int) -> void:
		log.append(id)

	func play_tactic(cue) -> void:
		log.append(cue)


class FakeNav extends RefCounted:
	func category(_place: int) -> int:
		return 0  # 野外（粮耗生效类别）

	func npc_at(_place: int, _x: int, _y: int):
		return null


class FakeWorldView extends RefCounted:
	var actor_window_bounds = null
	var additional_actor_window_bounds = null
	var third_actor_window_bounds = null
	var actor_screen_offset_y: int = 0


class FakeMenu extends RefCounted:
	var title: String = ""
	var entries: Array = []
	var back: Callable = Callable()
	var dialogue_backdrop = null
	var background_draw: Callable = Callable()

	func draw(_target, _painter) -> void:
		pass


class FakeAction extends RefCounted:
	var id: int = 0
	var x: int = 0
	var y: int = 0


# 菜单和对话的回调会引用宿主。由场景树统一释放，避免循环持有整份数据库。
class FakeApp extends Node:
	var state = null
	var database = null
	var navigation = null
	var campaign = null
	var world_actors = null
	var world_view = null
	var audio_player = null
	var art = null
	var clock: float = 0.0
	var dialogue = null
	var menu = null
	var mode: int = 0
	var current_item: int = 0
	var battle = null
	var battle_controller = null
	var battle_menu_active: bool = false
	var battle_defeat_key_wait: bool = false
	var story_queue: Array = []
	var story_actions_completed = null
	var starting_house_music: bool = false
	var moving: bool = false
	var field_overview_menu = null
	var fresh_dialogue_buttons: int = 0
	var visual_stages = null
	var visual_after = null
	var visual_completed = null
	var transition_music_held: bool = false
	var transition_music: int = 0
	var search_transaction = null
	var search_after_delay = null
	var search_delay_accumulator: float = 0
	var search_delay_frames: int = 0
	var search_final_acknowledge: bool = false
	var search_dialogue_ids: Array = []
	var field_quake_phase: int = 0
	var field_quake_owner = null
	var field_quake_campaign = null
	var field_quake_actors = null
	var field_quake_menu = null
	var field_quake_generation: int = 0
	var field_quake_variant: int = 0
	var field_quake_place: int = 0
	var field_quake_silver_key: bool = false
	var field_quake_item_physical: int = 0
	var field_quake_item_index: int = 0
	var field_quake_transition_completed = null
	var march_fourteen_handled: bool = false
	var march_step_behavior: int = -1
	# 记录面
	var say_log: Array = []          # ["SRF", id, wait, automatic]
	var last_say_completed: Callable = Callable()
	var call_log: Array = []         # 方法名序列
	var last_stages: Array = []
	var last_transition_completed: Callable = Callable()
	var last_prepared_completed: Callable = Callable()
	var last_prepared_prepare: Callable = Callable()
	var captured_width: int = 0

	func return_to_world() -> void:
		call_log.append("ReturnToWorld")
		mode = ScreenMode.WORLD

	func say(text, _speaker: int, completed: Callable, _opening := false,
			_automatic := false, _wait: int = 0) -> void:
		say_log.append(["say", text])
		last_say_completed = completed

	func say_reference_field(id: int, _context, _speaker: int, completed: Callable,
			_wait: int = 0, _automatic: bool = false) -> void:
		say_log.append(["SRF", id, _wait, _automatic])
		last_say_completed = completed

	func show_menu(title: String, entries: Array, back: Callable) -> void:
		var panel := FakeMenu.new()
		panel.title = title
		panel.entries = entries
		panel.back = back
		menu = panel
		call_log.append("ShowMenu")

	func configure_menu(_x: int, _y: int, _w: int, _h: int) -> void:
		call_log.append("ConfigureOriginalMenu")

	func configure_confirmation_menu() -> void:
		call_log.append("ConfigureOriginalConfirmationMenu")

	func ui(_key: String, label: String) -> String:
		return label

	func pump_actions() -> void:
		call_log.append("PumpActions")

	func queue_actions(_actions) -> void:
		call_log.append("QueueActions")

	func redraw_source_field(completed: Callable) -> void:
		call_log.append("RedrawSourceField")
		last_prepared_completed = completed

	func redraw_source_field_prepared(completed: Callable, prepare: Callable) -> void:
		call_log.append("RedrawSourceFieldPrepared")
		last_prepared_completed = completed
		last_prepared_prepare = prepare

	func forget_field_talk_windows() -> void:
		call_log.append("ForgetOriginalFieldTalkWindows")

	func tick_source_npc_idle_gait(_window) -> void:
		call_log.append("TickSourceNpcIdleGait")

	func capture_field_background(_content: int):
		call_log.append("CaptureFieldBackground")
		return _fake_snapshot(16)

	func capture_field_actors_with_third(_first, _second, _third, width: int):
		call_log.append("CaptureFieldActorsWithThird")
		captured_width = width
		return _fake_snapshot(width)

	func begin_visual_transition(stages: Array, completed: Callable) -> void:
		call_log.append("BeginVisualTransition")
		last_stages = stages
		last_transition_completed = completed

	func add_screen_fade(_stages: Array, _fading_out: bool, _after: bool, _frames: int) -> void:
		call_log.append("AddScreenFade")

	func capture_transition_destination(_mode: int) -> void:
		call_log.append("CaptureTransitionDestination")

	func start_scene_transition(_change_scene: Callable, _door: bool) -> void:
		call_log.append("StartSceneTransition")

	func reset_world_visuals(_full: bool = false) -> void:
		call_log.append("ResetWorldVisuals")

	func format_rom_text(dialogue, _context) -> String:
		return "fmt"

	func create_rom_dialogue_context(_id: int):
		return RomTextContext.new()

	func _fake_snapshot(width: int):
		var snap := GameTransitions.VisualSnapshot.new()
		snap.width = width
		return snap


func _drive_last_say(app) -> void:
	# 执行最近一次 Say/SayReferenceField 登记的完成回调（模拟按 A 收台词）。
	assert(app.last_say_completed.is_valid())
	app.last_say_completed.call()


func _new_app(database) -> FakeApp:
	var app := FakeApp.new()
	root.add_child(app)
	app.database = database
	app.state = GameState.new_game(false)
	app.navigation = FakeNav.new()
	app.audio_player = FakeAudio.new()
	app.world_view = FakeWorldView.new()
	app.campaign = RefCounted.new()
	app.world_actors = RefCounted.new()
	app.mode = ScreenMode.WORLD
	return app


func _first_chest():
	# 扫描真表返回 [place, chest]（首个非空明宝箱）。
	var data = ChestMapRules.data()
	for place in range(data.places.size()):
		for entry in data.places[place].slots:
			if entry != null:
				return [place, entry]
	return null


func _initialize() -> void:
	_run_in_tree.call_deferred()


func _run_in_tree() -> void:
	# 行军耗粮、断粮演出使用默认规则，不读取本机的免耗粮设置。
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	var real = load("res://game/main/main.tscn").instantiate()
	root.add_child(real)
	real.set_process(false)
	_ok(real.is_ready, "真 app._ready()：database 装载（ROM 真表）")
	var db = real.database

	# ── T1 搜索槽空/满边界（真 GameState.TryGiveSharedItem）──
	print("T1 搜索槽边界")
	var s1 = GameState.new_game(false)
	_ok(s1.shared_item_slots.size() == 0xC8, "sharedItemSlots = 0xC8(200) 槽")
	_ok(s1.shared_item_slots.find(0) >= 0, "空槽存在（初始全 0）")
	_ok(s1.try_give_shared_item(0x10), "空槽发放 0x10 → true")
	_ok(s1.shared_item_slots[0] == 0x10, "落入首个共享槽 [0]==0x10")
	_ok(not s1.try_give_shared_item(0x20), "范围外 id 0x20 → false（0x10..0x16 守卫）")
	# 共享全占 → 7×8 武将槽回退
	var s2 = GameState.new_game(false)
	for i in range(s2.shared_item_slots.size()):
		s2.shared_item_slots[i] = 0x10
	var receiver_bag = null
	for ps in range(7):
		var m = s2.member_at_physical_slot(ps)
		var bag = m.inventory if m != null else \
			(null if s2.vacant_bag_at(ps) == null else s2.vacant_bag_at(ps).inventory)
		if bag != null and (bag.find(0) >= 0 or bag.size() < 8):
			receiver_bag = bag
			break
	_ok(s2.try_give_shared_item(0x11), "共享 200 槽全占 → 落武将槽 → true")
	_ok(receiver_bag != null and receiver_bag.find(0x11) >= 0,
			"首个有空间的物理槽（0..6 序）收纳 0x11")
	# 7×8 全满 → false
	var s3 = GameState.new_game(false)
	for i in range(s3.shared_item_slots.size()):
		s3.shared_item_slots[i] = 0x10
	for physical_slot in range(7):
		var member = s3.member_at_physical_slot(physical_slot)
		var bag = member.inventory if member != null else \
			(null if s3.vacant_bag_at(physical_slot) == null else s3.vacant_bag_at(physical_slot).inventory)
		if bag == null:
			continue
		bag.assign(range(0x28, 0x30))
	_ok(not s3.try_give_shared_item(0x11), "7 物理槽 × 8 格全占 → false（源死循环防御）")

	# ── T2 宝箱开启掩码判定 2 例 ──
	print("T2 宝箱/隐藏搜索点开启掩码")
	var chest_hit: Variant = _first_chest()
	_ok(chest_hit != null, "真表存在明宝箱")
	var app2 = _new_app(db)
	var chest_place: int = chest_hit[0]
	var chest = chest_hit[1]
	app2.state.place = chest_place
	_ok(not app2.state.flag(ChestMapRules.flag_key(chest_place, chest.slot)),
			"FlagKey(%d,slot%d) 初值 false" % [chest_place, chest.slot])
	_ok(GameSearch.has_search_tile(app2, chest.x, chest.y, false), "未开启 → HasSearchTile true")
	app2.state.set_flag(ChestMapRules.flag_key(chest_place, chest.slot), true)
	_ok(not GameSearch.has_search_tile(app2, chest.x, chest.y, false),
			"置位（开启掩码）→ HasSearchTile false")
	var hidden = ChestMapRules.data().hidden_slots[0]
	var app2b = _new_app(db)
	app2b.state.x = hidden.x
	app2b.state.y = hidden.y
	var hidden_is_chest = ChestMapRules.find_at(app2b.state.place, hidden.x, hidden.y) != null
	if not hidden_is_chest:
		_ok(GameSearch.has_search_tile(app2b, hidden.x, hidden.y, true),
				"隐藏点 includeHidden → true")
		_ok(not GameSearch.has_search_tile(app2b, hidden.x, hidden.y, false),
				"隐藏点不含 includeHidden → false")
		app2b.state.set_flag(ChestMapRules.hidden_flag_key(hidden.slot), true)
		_ok(not GameSearch.has_search_tile(app2b, hidden.x, hidden.y, true),
				"隐藏点置位 → false（HiddenFlagKey 生效）")

	# ── T3 march foodMarchCounter / 粮食扣除（真 budget 值）──
	print("T3 行军粮秣节拍")
	var app3 = _new_app(db)
	GameMarch.recalculate_food_budget(app3.state)
	var interval: int = app3.state.food_march_interval
	var cost: int = app3.state.food_march_cost
	print("    budget 真值：interval=%d cost=%d soldiers=%d/%d/%d food=%d" % [
		interval, cost, app3.state.party[0].soldiers, app3.state.party[1].soldiers,
		app3.state.party[2].soldiers, app3.state.food])
	_ok(interval > 0 and cost > 0, "RecalculateFoodBudget → interval/cost 正数")
	app3.state.food = 10  # NewGame 初始余粮为 0，显式给粮避免首拍即断粮
	var food_start: int = app3.state.food
	var ticks := 0
	var charged := false
	var first_tick_ok := true
	while not charged and ticks < interval + 2:
		ticks += 1
		var handled = GameFieldMarch.process_march_at_fourteen_pixels(app3)
		if ticks == 1:
			first_tick_ok = handled == false
		charged = ticks >= interval
	_ok(first_tick_ok, "首个节拍未断粮 → false")
	_ok(ticks == interval, "第 interval(%d) 次节拍触发扣粮" % interval)
	_ok(app3.state.food == food_start - cost, "粮食扣除 = cost(%d)：food %d → %d"
			% [cost, food_start, app3.state.food])
	_ok(app3.state.food_march_counter == 0, "扣粮后 foodMarchCounter 归 0")
	# 断粮 → 扣兵演出转场（BeginVisualTransition 记录，不驱动台词）
	var app3b = _new_app(db)
	GameMarch.recalculate_food_budget(app3b.state)
	app3b.state.food = 0
	var starved = GameFieldMarch.process_march_at_fourteen_pixels(app3b)
	_ok(starved == true and app3b.march_fourteen_handled, "断粮 → true（进入扣兵演出）")
	_ok(app3b.call_log.has("BeginVisualTransition"), "StartOriginalFieldAttrition → BeginVisualTransition")
	_ok(app3b.last_stages.size() == 2 and app3b.last_stages[0].field_backdrop_code == 0x25 \
			and app3b.last_stages[1].field_backdrop_code == 0x0F,
			"E55A BG 闪 25→0F 两段")

	# ── T4 地震 gating + Redraw→Quake 链 ──
	print("T4 地震 gating/链")
	var app4 = _new_app(db)
	var action := FakeAction.new()
	action.id = 3
	GameFieldQuake.start_original_field_quake(app4, action)
	_ok(app4.field_quake_phase == GameFieldQuake.FieldQuakePhase.FRESH_AB, "Start → FreshAB")
	_ok(app4.mode == ScreenMode.WAITING, "Start → mode=Waiting")
	_ok(GameFieldQuake.owns_original_field_quake(app4), "所有权三元组 + place 一致")
	_ok(GameFieldQuake.update_original_field_quake(app4) and \
			app4.field_quake_phase == GameFieldQuake.FieldQuakePhase.FRESH_AB,
			"freshDialogueButtons=0 → 占用且停留 FreshAB")
	app4.fresh_dialogue_buttons = 0xC0
	_ok(GameFieldQuake.update_original_field_quake(app4) and \
			app4.field_quake_phase == GameFieldQuake.FieldQuakePhase.REDRAW,
			"新按 A/B（bit6）→ BeginConfirmedFieldQuake → Redraw")
	# prepare 包装 stage0.enter
	var probe_stage := GameTransitions.VisualStage.new()
	var probe_entered: Array = []
	probe_stage.enter = func() -> void: probe_entered.append("orig")
	app4.last_prepared_prepare.call([probe_stage])
	probe_stage.enter.call()
	_ok(probe_entered.size() == 1 and app4.call_log.has("ForgetOriginalFieldTalkWindows"),
			"prepare 包装 enter：原 enter 保留 + 场地清谈窗口")
	# 收束 Redraw → 变体推进 → Quake
	app4.state.map_variants[3] = 5
	var gold_before: int = app4.state.gold
	app4.last_prepared_completed.call()
	_ok(app4.state.map_variants[3] == 6 and \
			app4.state.flag(CampaignContracts.CampaignFlags.map_variant(3)),
			"mapVariants[3] 5→6 + MapVariant 旗标置位")
	_ok(app4.field_quake_phase == GameFieldQuake.FieldQuakePhase.QUAKE, "→ Quake")
	_ok(app4.last_stages.size() == 32 and app4.last_stages[0].field_backdrop_code == 0x25 \
			and app4.last_stages[1].field_backdrop_code == 0x0F,
			"32 帧地震阶段（25/0F 交替）")
	_ok(app4.audio_player.log.has(0x13) and app4.transition_music_held,
			"Effect(0x13) + 音乐挂起")
	app4.last_stages[0].enter.call()
	_ok(app4.visual_after != null and app4.world_view.actor_screen_offset_y == 0,
			"stage.enter → visualAfter 合成，演员偏移已恢复")
	_ok(app4.call_log.has("CaptureFieldActorsWithThird") and app4.captured_width == 16,
			"演员重捕走 width=16 快照")
	# 所有权作废门
	var app4b = _new_app(db)
	GameFieldQuake.start_original_silver_key(app4b, action)
	_ok(app4b.field_quake_silver_key and app4b.field_quake_item_physical == 0 \
			and app4b.field_quake_item_index == 0, "SilverKey 入口记录道具坐标")
	var gen_before: int = app4b.field_quake_generation
	app4b.state = GameState.new_game(false)  # 换 state → 所有权失效
	_ok(not GameFieldQuake.update_original_field_quake(app4b) and \
			app4b.field_quake_phase == GameFieldQuake.FieldQuakePhase.NONE and \
			app4b.field_quake_generation == gen_before + 1,
			"state 更换 → Update false + 作废（generation+1）")
	# Cancel 比对挂接的完成回调
	var app4c = _new_app(db)
	GameFieldQuake.start_original_field_quake(app4c, action)
	app4c.field_quake_transition_completed = func() -> void: pass
	app4c.visual_completed = app4c.field_quake_transition_completed
	app4c.visual_stages = [GameTransitions.VisualStage.new()]
	app4c.mode = ScreenMode.TRANSITION
	GameFieldQuake.cancel_field_quake(app4c)
	_ok(app4c.visual_stages == null and app4c.visual_completed == null \
			and app4c.mode == ScreenMode.WORLD and not app4c.transition_music_held,
			"Cancel 撤下本文过渡（Transition→World，清 visualStages/Completed）")
	_ok(app4c.field_quake_owner == null and app4c.field_quake_phase == \
			GameFieldQuake.FieldQuakePhase.NONE, "Release 清所有权/相位")

	# ── T5 计策 gating 抽样 ──
	print("T5 计策 gating")
	var app5 = _new_app(db)
	_ok(GameFieldTactics.FieldCommand.TACTICS == 4, "FieldCommand.Tactics == 4（C# 声明序）")
	var check1: Array = GameFieldTactics.check_field_tactic(app5, 0x0B, 0xA8)
	_ok(check1[0] == "军师未任命。" and check1[1] == 0, "无军师 → 军师未任命。")
	_ok(GameFieldTactics.field_strategist(app5) == null, "strategistId=-1 → FieldStrategist null")
	# 任命可 advise 军师
	var strategist_id := -1
	var data = db.data
	for cid in range(1, 0x100):
		var c = db.character(cid)
		if c == null or not NostalgicOfficer.can_advise(c):
			continue
		if app5.state.member(cid) != null:
			strategist_id = cid
			break
		strategist_id = cid
		break
	_ok(strategist_id >= 0, "ROM 表存在 CanAdvise 军师：%02X" % strategist_id)
	if app5.state.member(strategist_id) == null:
		_ok(app5.state.occupy_slot(strategist_id, 3, 100, 100), "军师入队 physicalSlot 3")
	app5.state.strategist_id = strategist_id
	var learned: Array = SanguowaiTactics.player_tactics(strategist_id, app5.state.level, true)
	var check2: Array = GameFieldTactics.check_field_tactic(app5, 0x40, app5.state.formation[0])
	var expected2: String = "此计只能在战斗中使用。" if learned.has(0x40) else "尚未学会。"
	_ok(check2[0] == expected2, "0x40 校验 →「%s」（lv%d learned=%s）"
			% [expected2, app5.state.level, str(learned.has(0x40))])
	var strat = app5.database.character(strategist_id)
	var other_points := 0
	for officer in app5.state.party:
		if officer.id == strategist_id:
			continue
		var unit = BattleLoadout.from_party(db, app5.state, officer)
		other_points += BattleLoadout.restored_strategy_points(unit.intelligence, app5.state.maximum_sp)
	var expected_sp := BattleLoadout.restored_strategy_points(strat.intelligence, app5.state.maximum_sp) \
			+ floori(other_points / 3.0)
	_ok(GameFieldTactics.field_tactic_points(app5, strat) == expected_sp,
			"行军计策使用军师全部谋略和其他智将合计的三分之一")
	var heal_id := -1
	for id in learned:
		if id >= 0x0B and id <= 0x0F:
			heal_id = id
			break
	if heal_id >= 0:
		app5.state.spent_sp = 500
		var check3: Array = GameFieldTactics.check_field_tactic(app5, heal_id, app5.state.formation[0])
		_ok(check3[0] == "策略不足。", "策略点耗尽 →「策略不足。」")
		app5.state.spent_sp = 0
	if learned.has(SanguowaiTactics.SMOKE):
		app5.state.place = 5
		var check4: Array = GameFieldTactics.check_field_tactic(app5, SanguowaiTactics.SMOKE, 0xA8)
		_ok(check4[0] == "此地不能使用。", "城内(place=5) 烟盾 → 此地不能使用。")

	# ── T6 完整明箱搜索流 ──
	print("T6 明箱搜索全流程")
	# 选一个 Currency 明箱做确定结算；同时选一个 CharacterItem 箱做满包链。
	var data6 = ChestMapRules.data()
	var currency_hit: Variant = null
	var char_hit: Variant = null
	for place in range(data6.places.size()):
		for entry in data6.places[place].slots:
			if entry == null:
				continue
			var kind = ChestMapRules.classify_payload(
					GameSearch.chest_reward_item(place, entry), false)
			if currency_hit == null and kind == ChestMapRules.SearchPayloadKind.CURRENCY:
				currency_hit = [place, entry]
			var reward := GameSearch.chest_reward_item(place, entry)
			if char_hit == null and kind == ChestMapRules.SearchPayloadKind.CHARACTER_ITEM \
					and FieldInventoryRules.equipment_group(reward) < 0:
				char_hit = [place, entry]
	_ok(currency_hit != null and char_hit != null, "真表存在 Currency 与 CharacterItem 明箱")
	var app6 = _new_app(db)
	app6.state.place = currency_hit[0]
	var chest6 = currency_hit[1]
	var seed_before: int = app6.state.random_seed
	var gold_before6: int = app6.state.gold
	var food_before6: int = app6.state.food
	GameSearch.search_at(app6, chest6.x, chest6.y)
	_ok(app6.search_transaction != null and app6.say_log.size() == 1 \
			and app6.say_log[0][1] == 0x002, "SearchAt → 事务 + 台词 0x002")
	_drive_last_say(app6)
	_ok(app6.search_delay_frames == 10 and app6.audio_player.log.has(
			SoundRules.effect(SoundRules.SoundCue.CONFIRM)),
			"002 收 → 确认音 + 10 帧锁定")
	var consumed = GameSearch.update_search_delay(app6, 0.1)
	_ok(consumed and app6.search_delay_frames > 0 and app6.say_log.size() == 1,
			"锁定中途：占用帧且未放行")
	while app6.search_delay_frames > 0:
		GameSearch.update_search_delay(app6, 0.1)
	_ok(app6.say_log.size() == 2 and app6.say_log[1][1] == 0x004 and \
			app6.audio_player.log.has(SoundRules.effect(
					SoundRules.SoundCue.TREASURE_OPENED)) and \
			app6.state.flag(ChestMapRules.flag_key(currency_hit[0], chest6.slot)),
			"锁定尽 → 004 + 开箱音 + 6600 先行置位")
	_drive_last_say(app6)
	while app6.search_delay_frames > 0:
		GameSearch.update_search_delay(app6, 0.1)
	# Currency 结算预测（同一真随机纯函数复算）
	var advanced: Array = RandomRules.advance(seed_before)
	var award: Array = ChestMapRules.try_currency_award(
			GameSearch.chest_reward_item(currency_hit[0], chest6), advanced[1])
	_ok(award[0], "Currency 奖励记录有效")
	var delta_gold: int = app6.state.gold - gold_before6
	var delta_food: int = app6.state.food - food_before6
	_ok(delta_gold + delta_food == award[1] and (delta_food > 0) == bool(award[2]) and \
			app6.search_transaction.committed and app6.search_transaction.amount == award[1],
			"入账 %d（%s）+ 事务 committed" % [award[1], "粮" if award[2] else "金"])
	_ok(app6.say_log[app6.say_log.size() - 1][1] == 0x006, "结算台词 0x006")
	_drive_last_say(app6)
	_ok(app6.search_transaction == null and app6.mode == ScreenMode.WORLD \
			and app6.call_log.has("ReturnToWorld"), "006 收 → FinishSearch → World")

	# 满包 → 008 → 拒绝 → 01D + 旗标回滚
	var app7 = _new_app(db)
	app7.state.place = char_hit[0]
	var chest7 = char_hit[1]
	for member in app7.state.party:
		# 同名物品会叠加，装备不占格。填入八种与宝箱不同的道具。
		for item in range(0x28, 0x31):
			if item != GameSearch.chest_reward_item(char_hit[0], chest7):
				member.add_item(item)
			if member.inventory.size() == FieldInventoryRules.SLOT_COUNT:
				break
	GameSearch.search_at(app7, chest7.x, chest7.y)
	_drive_last_say(app7)
	while app7.search_delay_frames > 0:
		GameSearch.update_search_delay(app7, 0.1)
	_drive_last_say(app7)  # 004 → 延迟 → Commit
	while app7.search_delay_frames > 0:
		GameSearch.update_search_delay(app7, 0.1)
	var item7: int = GameSearch.chest_reward_item(char_hit[0], chest7)
	var msg7: int = 0x24E if item7 == 0x50 else 0x006  # 与模块内消息选择同式
	_ok(app7.search_transaction.pending and not app7.search_transaction.committed and \
			app7.say_log[app7.say_log.size() - 1][1] == msg7,
			"武将背包全 8 格 → pending + %03X" % msg7)
	_drive_last_say(app7)  # 006 → 延迟 → ShowSearchFullPrompt
	while app7.search_delay_frames > 0:
		GameSearch.update_search_delay(app7, 0.1)
	_ok(app7.say_log[app7.say_log.size() - 1][1] == 0x008 and app7.menu == null,
			"满包 → 008")
	_drive_last_say(app7)  # 008 → ShowSearchDiscardChoice
	_ok(app7.menu != null and app7.menu.entries.size() == 2 and \
			app7.menu.dialogue_backdrop == null and app7.call_log.has(
					"ConfigureOriginalConfirmationMenu"),
			"是/否 选择菜单（确认版式）")
	app7.menu.back.call()  # 否 → DeclineSearchAward
	_ok(app7.say_log[app7.say_log.size() - 1][1] == 0x01D and \
			not app7.state.flag(ChestMapRules.flag_key(char_hit[0], chest7.slot)) and \
			not app7.search_transaction.pending,
			"拒绝 → 01D + 试探性置位回滚")
	_drive_last_say(app7)
	_ok(app7.search_transaction == null and app7.mode == ScreenMode.WORLD,
			"01D 收 → FinishSearch")

	real.free()
	if _fails == 0:
		print("SMOKE RTF1 OK")
		quit(0)
	else:
		printerr("SMOKE RTF1 FAIL: %d" % _fails)
		quit(1)
