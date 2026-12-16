extends SceneTree

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const GameStateScript := preload("res://game/state/game_state.gd")
const CampaignRuntimeScript := preload("res://game/story/campaign_runtime.gd")
const RomArtScript := preload("res://game/rendering/rom_art.gd")
const RomTextFormatterScript := preload("res://game/ui/rom_text_formatter.gd")
const PartyTrailScript := preload("res://game/state/party_trail.gd")
const WorldActorsScript := preload("res://game/world/world_actors.gd")
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags
const Kind := Contracts.CampaignActionKind

const KM := preload("res://game/story/game_kong_ming.gd")
const ZC := preload("res://game/story/game_zhou_cang.gd")
const DLG := preload("res://game/ui/game_dialogue.gd")
const FIELD_REDRAW := preload("res://game/world/game_field_redraw.gd")

var _fails: int = 0


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  ok  ", label)
	else:
		_fails += 1
		printerr("  FAIL ", label)


class FakeCallback extends RefCounted:
	var address: int = 0
	func _init(addr: int = 0) -> void:
		address = addr


class FakeDialogue extends RefCounted:  # RomDialogue 形状子集（门只读 id/callbacks）
	var id: int = 0
	var callbacks = null
	var text: String = ""


class FakeAudio extends RefCounted:
	var effect_calls: Array = []
	var current_music: int = 7
	func effect(id: int) -> void:
		effect_calls.append(id)
	func stop_music() -> void:
		current_music = -1


class FakeWorldView extends RefCounted:
	var actor_window_bounds = null
	var additional_actor_window_bounds = null
	var third_actor_window_bounds = null
	var actor_screen_offset_y: int = 0


class FakeGaitActor extends RefCounted:  # S10：注入 worldActors.Actors 验步态推进规则
	var visible: bool = true
	var flags: int = 0
	var animation_counter: int = 0


# 菜单和对话的回调会引用宿主。由场景树统一释放，避免循环持有整份数据库。
class FakeApp extends Node:
	var mode: int = 1  # ScreenMode.World
	var database = null
	var art = null
	var text_formatter = null
	var campaign = null
	var world_actors = null
	var party_trail = null
	var world_view = null
	var audio_player = null
	var state = null
	var menu = null
	var dialogue = null
	var battle = null
	var battle_controller = null
	var speaker_id: int = -1
	var clock: float = 0.0
	var moving: bool = false
	var opening_oath_scene: bool = false
	var text_speed_raw: int = 2
	var current_item: int = 0
	var talking_npc_local_x = null
	var field_overview_menu = null
	var visual_x: float = 0.0
	var visual_y: float = 0.0
	var visual_stages = null
	var visual_completed = null
	var transition_music_held: bool = false
	var transition_music: int = -1
	var field_key_wait_completed = null
	var fresh_dialogue_buttons: int = 0
	var held_dialogue_buttons: int = 0
	var story_queue: Array = []
	var unhandled_callbacks: Dictionary = {}
	var wait_remaining: float = 0.0
	var wait_interrupt: int = 0
	var wait_complete: int = 0
	var story_actions_completed: Callable = Callable()
	var field_dialogue_wait: int = 0
	var field_dialogue_delay_frames: int = 0
	var field_dialogue_delay_accumulator: float = 0.0
	var field_prompt_ticks: int = 0
	var field_prompt_accumulator: float = 0.0
	# ── game_field_talk.gd 读取面（Say / Release / Remember 站点）──
	var field_talk_phase: int = 0
	var field_talk_owner = null
	var field_talk_campaign = null
	var field_talk_actors = null
	var field_talk_actor = null
	var field_talk_caller = null
	var field_talk_last_menu = null
	var field_talk_caller_retained: bool = false
	var field_talk_body = null
	var field_talk_actions = null
	var field_talk_generation: int = 0
	var field_talk_pending: int = 0
	var field_talk_place: int = 0
	var field_talk_key_completed: Callable = Callable()
	var field_talk_redraw_completed: Callable = Callable()
	var field_talk_body_key_completed: Callable = Callable()
	var field_talk_body_key_delay: int = 0
	var field_talk_body_key_accumulator: float = 0.0
	var field_talk_body_wait: int = 0
	var field_talk_body_deadline: int = 0
	var field_talk_body_late_completed: Callable = Callable()
	var field_talk_transferred = null
	#    不触及，一次性声明以免 PumpActions 中途 SCRIPT ERROR 打断驱动，story1 同法）──
	var bohai_bridge_generation: int = 0
	var bohai_bridge_phase: int = 0
	var bohai_bridge_owner = null
	var bohai_bridge_campaign = null
	var bohai_bridge_actors = null
	var bohai_bridge_actor = null
	var bohai_bridge_step = null
	var bohai_bridge_caller = null
	var bohai_bridge_caller_rows = null
	var bohai_bridge_caller_retained: bool = false
	var bohai_bridge_body = null
	var bohai_bridge_owned_actions = null
	var bohai_bridge_owned_continuation = null
	var bohai_bridge_key_completed: Callable = Callable()
	var bohai_bridge_redraw_completed: Callable = Callable()
	var bohai_bridge_source_previous: int = 0
	var bohai_bridge_source_held: int = 0
	var bohai_bridge_pending_fresh: int = 0
	var bohai_bridge_accumulator: float = 0.0
	var visual_before = null
	var visual_after = null
	var repeat_at: int = 0
	var frame_elapsed: float = 0.0
	var active_slot: int = 0
	var selected_member = null
	var field_item_list = null
	var field_item_command: int = 0
	var field_order: int = 0
	var input_menu = null
	var menu_accumulator: float = 0.0
	var menu_pending_buttons: int = 0
	var menu_repeat_byte: int = 0
	var records_active: bool = false
	var navigation = null
	var starting_house_music: int = -1
	var statistics_officer: int = 0
	var kong_ming_phase: int = 0
	var kong_ming_owner = null
	var kong_ming_campaign = null
	var kong_ming_actors = null
	var kong_ming_sleeping = null
	var kong_ming_standing = null
	var kong_ming_generation: int = 0
	var kong_ming_interrupt: int = 0
	var kong_ming_complete: int = 0
	var kong_ming_wait_ticks: int = 0
	var kong_ming_input_polls: int = 0
	var kong_ming_outer_polls: int = 0
	var kong_ming_tick_accumulator: float = 0.0
	var kong_ming_source_held: int = 0
	var kong_ming_source_fresh: int = 0
	var kong_ming_source_previous: int = 0
	var kong_ming_pending_fresh: int = 0
	var kong_ming_owned_actions = null
	var kong_ming_owned_continuation = null
	var kong_ming_ui_active: bool = false
	var kong_ming_question_active: bool = false
	var kong_ming_caller_menu = null
	var kong_ming_question_menu = null
	var kong_ming_caller_rows = null
	var kong_ming_caller_selection: int = 0
	var kong_ming_question_selection: int = 0
	var kong_ming_window_ticks: int = 0
	var kong_ming_window_accumulator: float = 0.0
	var kong_ming_retained_body = null
	var kong_ming_question_repeat_at: int = 0
	var zhou_cang_phase: int = 0
	var zhou_cang_owner = null
	var zhou_cang_campaign = null
	var zhou_cang_actors = null
	var zhou_cang_actor = null
	var zhou_cang_generation: int = 0
	var zhou_cang_held: int = 0
	var zhou_cang_fresh: int = 0
	var zhou_cang_previous: int = 0
	var zhou_cang_pending: int = 0
	var zhou_cang_clock_ticks: int = 0
	var zhou_cang_repeat_at: int = 0
	var zhou_cang_wait_polls: int = 0
	var zhou_cang_accumulator: float = 0.0
	var zhou_cang_clock_accumulator: float = 0.0
	var zhou_cang_ui_active: bool = false
	var zhou_cang_caller = null
	var zhou_cang_question = null
	var zhou_cang_caller_rows = null
	var zhou_cang_caller_selection: int = 0
	var zhou_cang_question_selection: int = 0
	var zhou_cang_body = null
	var zhou_cang_owned_actions = null
	var zhou_cang_owned_continuation = null
	var zhou_cang_stages = null
	# ── app 实例面（模块仅调 ReturnToWorld；计数供撤场断言）──
	var return_to_world_calls: int = 0
	func return_to_world() -> void:
		return_to_world_calls += 1
		mode = ScreenMode.WORLD
	func reset_world_visuals(_initial_formation: bool = false) -> void:
		pass


func _make_app(db, place: int) -> FakeApp:
	var app := FakeApp.new()
	root.add_child(app)
	app.database = db
	app.state = GameStateScript.new_game(true)
	app.state.place = place
	app.campaign = CampaignRuntimeScript.new(db)
	app.art = RomArtScript.new(db)
	app.text_formatter = RomTextFormatterScript.new(db)
	app.audio_player = FakeAudio.new()
	app.world_view = FakeWorldView.new()
	app.party_trail = PartyTrailScript.new()
	app.party_trail.reset(app.state, false)
	app.world_actors = WorldActorsScript.new(db, app.party_trail)
	app.world_actors.enter_scene(app.state, app.campaign)
	return app


func _tick_panel_to_completion(app, guard: int = 20000) -> void:
	var i := 0
	while app.dialogue != null and not app.dialogue.completed and i < guard:
		var panel = app.dialogue
		panel.tick(1.0 / 60.0)
		if app.dialogue == panel and not panel.is_typing and not panel.completed:
			panel.continue_page()  # AB 翻页驱动（dialogue_panel L191-212：末页 completed+回调）
		i += 1


func _squash(s: String) -> String:
	return s.replace("\r", "").replace("\n", "").replace(" ", "").replace("\f", "")


# 用 FormatRomText + ReferenceDialogueRaw 版式重建该 id 的文本，与面板首页比前缀。
func _panel_matches(app, panel, id: int) -> bool:
	if panel == null:
		return false
	var source = app.database.dialogue(id)
	if source == null:
		return false
	var visible: String = DLG.format_rom_text(app, source, DLG.create_rom_dialogue_context(app, id))
	var layout = app.database.reference_field_layout(id, visible)
	var expect: String = visible if layout == null else layout.text
	var got: String = _squash(String(panel.current))
	return got.length() > 0 and _squash(expect).begins_with(got)


func _fake_entry(id: int, addrs: Array) -> FakeDialogue:
	var d := FakeDialogue.new()
	d.id = id
	d.callbacks = []
	for a in addrs:
		d.callbacks.append(FakeCallback.new(a))
	return d


# 0x309 自述 → A8D7 放行 → FreshAB；随后按「渲染面规避」跳过 Redraw/Encounter/Reload/
# 打完自动挂 ShowOriginalZhouCangQuestion → 询问态。
func _zc_at_question(db) -> FakeApp:
	var app := _make_app(db, 0x17)
	ZC.try_show_original_zhou_cang_intro(app, db.dialogue(0x309))
	_tick_panel_to_completion(app)
	ZC.show_original_zhou_cang_body(app)
	_tick_panel_to_completion(app)
	return app


func _gait_expect(counter: int) -> int:
	var next: int = counter + 1
	if (next & 0x7F) >= 32:
		next = (next ^ 0x80) & 0x80
	return next


func _check_silver_key(db) -> void:
	var app := _make_app(db, 0x6A)
	var state = app.state
	state.gold = 12000
	var merchant = app.world_actors.definition(app.world_actors.get_actor(0x6A, 7))
	var spoken := CampaignFlags.npc_spoken(0x6A, 7)
	for member in state.party:
		for item in range(0x28, 0x30):
			member.add_item(item)
	for i in 2:
		var offer = app.world_actors.interaction(merchant, state)
		_check(offer.back().id == 0x2AC, "满包未成交时商人仍提供银钥匙")
		state.set_flag(spoken, true)
		DLG.queue_actions(app, app.campaign.resolve_callback(CampaignRuntime.YES_KEY_PURCHASE, state))
		_tick_panel_to_completion(app)
		app.dialogue = null
		if i == 0:
			_check(state.gold == 12000 and not state.has_item(0x18) and not state.flag(spoken),
				"全队行囊已满不扣钱，保留购买资格")
			state.party[0].remove_inventory_at(0)
	_check(state.gold == 8000 and state.party[0].quantity(0x18) == 1, "银钥匙成功入包才扣四千金")
	var repeat = app.world_actors.interaction(merchant, state).back()
	_check(repeat.id == 0x2AD and db.dialogue(repeat.id).callbacks.is_empty(), "成交后再次交谈不再出售")


func _check_zhao_yun(db) -> void:
	# 读档后直接交信、上次在别处见过赵云、上次和其他武将说话。
	for previous in [null, [0x0D, 0], [0x7F, 3]]:
		var app := _make_app(db, 0x28 if previous == null else previous[0])
		if previous != null:
			var actor = app.world_actors.get_actor(previous[0], previous[1])
			app.world_actors.interaction(app.world_actors.definition(actor), app.state)
		var state = app.state
		state.place = 0x28
		state.x = 135
		state.y = 521
		state.direction = 0
		app.world_actors.enter_scene(state, app.campaign)
		var holder = state.member(0xA9)
		holder.add_item(0x22)
		_check(app.world_actors.npc_at(0x28, 135, 520) != null, "交信前赵云在广宗原位")
		var actions = app.campaign.resolve_field_item(
			0x22, state, holder.physical_slot, holder.inventory.find(0x22))
		var line = db.dialogue(actions[0].id)
		var question = app.campaign.resolve_callback(line.callbacks[0].address, state)
		_check(question.size() == 1 and question[0].kind == Kind.PROMPT_YES_NO,
			"广宗交信弹出招募确认，之前的对话为 %s" % str(previous))
		if question.is_empty() or question[0].kind != Kind.PROMPT_YES_NO:
			continue
		var join = app.campaign.resolve_callback(question[0].id, state).back()
		_check(join.kind == Kind.TRY_JOIN_PARTY and join.id == 0xD7 and join.place == 0x28
			and join.x == 0, "招募目标是广宗的赵云")
		DLG.try_original_story_recruit(app, join)
		_check(state.has_character(0xD7) and not state.has_item(0x22)
			and app.world_actors.npc_at(0x28, 135, 520) == null, "赵云入队后收信并立即离开原位")
		_tick_panel_to_completion(app)
		app.dialogue = null
		app.world_actors.enter_scene(state, app.campaign)
		_check(app.world_actors.npc_at(0x28, 135, 520) == null, "重新进入广宗后赵云不再出现")
		holder.add_item(0x22)
		var repeat = app.campaign.resolve_field_item(0x22, state)
		_check(repeat.size() == 1 and repeat[0].id == 0x00A, "即使额外持有信函也不能再次招募赵云")


func _initialize() -> void:
	var db = RomDatabaseScript.load_data()
	_check(db != null and db.data != null, "RomDatabase.Load()")
	_check_silver_key(db)
	_check_zhao_yun(db)

	print("── S0 常量与 ROM 回调面")
	var kp: Dictionary = KM.KongMingPhase
	_check(kp["NONE"] == 0 and kp["ENTRY_SAMPLE"] == 1 and kp["WAITING"] == 2 \
			and kp["THANKS"] == 3 and kp["RETURN_KEY"] == 4 and kp["REDRAW"] == 5,
			"KongMingPhase 值序 0..5 与 C# 声明序一致")
	var zp: Dictionary = ZC.ZhouCangPhase
	_check(zp["NONE"] == 0 and zp["INTRO"] == 1 and zp["FRESH_AB"] == 2 and zp["REDRAW"] == 3 \
			and zp["ENCOUNTER"] == 4 and zp["RELOAD"] == 5 and zp["WINDOW"] == 6 \
			and zp["BODY"] == 7 and zp["QUESTION"] == 8 and zp["REPLY"] == 9 \
			and zp["RETURN_KEY"] == 10 and zp["RETURN_REDRAW"] == 11,
			"ZhouCangPhase 值序 0..11 与 C# 声明序一致")
	var d1b9 = db.dialogue(0x1B9)
	var d309 = db.dialogue(0x309)
	_check(d1b9 != null and d1b9.callbacks.size() == 1 and d1b9.callbacks[0].address == 0xAA39,
			"ROM：0x1B9 唯一回调 $AA39（三顾茅庐入口门）")
	_check(d309 != null and d309.callbacks.size() == 1 and d309.callbacks[0].address == 0xA8D7,
			"ROM：0x309 唯一回调 $A8D7（周仓入庄门）")
	var ids_ok := true
	for id in [0x1BA, 0x1BB, 0x1BD, 0x1BE, 0x1BF, 0x30A, 0x08E, 0x026, 0x08F]:
		if db.dialogue(id) == null or db.get_reference_dialogue_raw(id) == null:
			ids_ok = false
	_check(ids_ok, "ROM：1BA/1BB/1BD/1BE/1BF/30A/08E/026/08F 正文与参考版式全在")
	var plain = GameStateScript.new_game(true)
	var entry = CampaignRuntimeScript.new(db).resolve_callback(0xAA39, plain)
	_check(entry.size() == 2 and entry[0].kind == Kind.SHOW_DIALOGUE and entry[0].id == 0x1BA \
			and entry[1].kind == Kind.PROMPT_YES_NO and entry[1].id == 0x110007 \
			and entry[1].value == 0x110006,
			"AA39 未唤醒 → [ShowDialogue 0x1BA, PromptYesNo(110007,110006)]")
	var visited = GameStateScript.new_game(true)
	visited.set_flag(CampaignFlags.story_bit(0x10), true)
	var again = CampaignRuntimeScript.new(db).resolve_callback(0xAA39, visited)
	_check(again.size() == 2 and again[0].kind == Kind.SHOW_DIALOGUE and again[0].id == 0x1BF \
			and again[1].kind == Kind.KONG_MING_RETURN_WAIT,
			"AA39 已入队 → KongMingReply(0x1BF)=[ShowDialogue 0x1BF, KongMingReturnWait]")
	var patient = (CampaignRuntimeScript.new(db).resolve_callback(0x110006, plain) as Array)
	_check(patient.size() == 1 and patient[0].kind == Kind.KONG_MING_PATIENT_WAIT \
			and patient[0].id == 0x11000E and patient[0].value == 400 \
			and patient[0].complete_callback == 0x11000D,
			"110006 → KongMingPatientWait(id=11000E, 400 帧, complete=11000D)")
	var interrupted = CampaignRuntimeScript.new(db).resolve_callback(0x11000E, plain)
	_check(interrupted.size() == 2 and interrupted[0].kind == Kind.SHOW_DIALOGUE \
			and interrupted[0].id == 0x1BD and interrupted[1].kind == Kind.KONG_MING_RETURN_WAIT,
			"11000E 打断 → [ShowDialogue 0x1BD, KongMingReturnWait]")
	var wake = CampaignRuntimeScript.new(db).resolve_callback(0x11000D, plain)
	_check(wake[0].kind == Kind.KONG_MING_WAKE and wake[0].id == 0x1BE, "11000D[0] → KongMingWake 0x1BE")
	_check(wake[1].kind == Kind.SET_FLAG and wake[1].id == CampaignFlags.story_bit(0x10) \
			and wake[1].value == 1 and wake[2].kind == Kind.SET_FLAG \
			and wake[2].id == 0x671D08 and wake[2].value == 0,
			"11000D[1..2] → SetFlag StoryBit(0x10)=1 / SetFlag $671D08=0")
	_check(wake[3].kind == Kind.INCREMENT_CITY_BYTE and wake[3].id == 0x1D \
			and wake[wake.size() - 1].kind == Kind.KONG_MING_RETURN_WAIT,
			"11000D[3] → IncrementCityByte(0x1D)，尾项 KongMingReturnWait")
	var zc_passage = CampaignRuntimeScript.new(db).resolve_callback(0xA8D7, plain)
	_check(zc_passage.size() == 1 and zc_passage[0].kind == Kind.ZHOU_CANG_PASSAGE,
			"A8D7 → [ZhouCangPassage]（周仓放行唯一动作）")
	var bare := FakeApp.new()
	root.add_child(bare)
	_check(KM.is_original_kong_ming_question(bare, 0x110007, 0x110006) \
			and not KM.is_original_kong_ming_question(bare, 0x110006, 0x110007) \
			and not KM.is_original_kong_ming_question(bare, 0x110007, 0x110007),
			"IsOriginalKongMingQuestion 仅认 (110007,110006) 反序对（决策 3 带 app 首参）")

	# ═══ S1 三顾茅庐入口门（零副作用）═══
	print("── S1 三顾茅庐入口门")
	var g1 := _make_app(db, 0x05)
	_check(not KM.try_start_original_kong_ming_entry(g1, null), "门1 source=null → false")
	_check(not KM.try_start_original_kong_ming_entry(g1, db.dialogue(0x1BA)), "门2 id=0x1BA（无回调）→ false")
	_check(not KM.try_start_original_kong_ming_entry(g1, _fake_entry(0x1B9, [0xAA38])),
			"门3 回调地址 $AA38 → false")
	_check(not KM.try_start_original_kong_ming_entry(g1, _fake_entry(0x1B9, [0xAA39, 0xAA39])),
			"门4 回调数≠1 → false")
	_check(g1.kong_ming_owner == null and g1.kong_ming_generation == 0 and not g1.kong_ming_ui_active \
			and g1.story_queue.is_empty() and g1.mode == ScreenMode.WORLD and g1.dialogue == null,
			"四次被拒全程零副作用（owner/gen/uiActive/队列/mode/dialogue 未动）")
	var g2 := _make_app(db, 0x05)
	KM.try_start_original_kong_ming_entry(g2, db.dialogue(0x1B9))
	_check(g2.kong_ming_owner == null and not KM.is_original_kong_ming_owner(g2, g2.kong_ming_generation),
			"place≠0x19 → 所有权不成立（预期 ERROR：卧/立演员场景门）")

	# ═══ S2 入口 → 0x1BA → 询问（光标/连打/确认）→ 0x1BB → ReturnKey ═══
	print("── S2 入口链与询问输入")
	var a := _make_app(db, 0x19)
	_check(KM.try_start_original_kong_ming_entry(a, db.dialogue(0x1B9)), "0x1B9/$AA39 → 入口接管 true")
	_check(a.kong_ming_owner == a.state and a.kong_ming_generation == 1 and a.kong_ming_ui_active \
			and a.kong_ming_campaign == a.campaign and a.kong_ming_actors == a.world_actors,
			"own：owner=state / gen=1 / uiActive / campaign+actors 身份登记")
	_check(a.kong_ming_sleeping == a.world_actors.get_actor(0x19, 1) \
			and a.kong_ming_standing == a.world_actors.get_actor(0x19, 3),
			"卧=19:1 / 立=19:3 演员快照")
	_check(a.kong_ming_owned_actions != null and a.kong_ming_owned_actions.size() == 2,
			"ownedActions 身份集收录 0x1BA + PromptYesNo 两动作")
	_check(a.mode == ScreenMode.DIALOGUE and _panel_matches(a, a.dialogue, 0x1BA),
			"PumpActions → 0x1BA 正文（文本指纹核对）")
	_check(a.dialogue.source_record_window and a.kong_ming_retained_body == a.dialogue,
			"正文 SourceRecordWindow + retainedBody 承接")
	_check(KM.is_original_kong_ming_ui_owner(a) and KM.is_kong_ming_ui_visible(a),
			"IsOriginalKongMingUiOwner / UiVisible 在 Dialogue 态为真")
	_tick_panel_to_completion(a)
	_check(a.mode == ScreenMode.MENU and a.menu != null and a.menu.entries.size() == 2 \
			and a.menu == a.kong_ming_question_menu and a.kong_ming_question_active,
			"PromptYesNo(110007,110006) → 是/否菜单 + questionActive + questionMenu 挂接")
	_check(a.kong_ming_window_ticks == 0 and a.kong_ming_window_accumulator == 0.0 \
			and a.kong_ming_question_repeat_at == 0 and a.kong_ming_question_selection == 0,
			"ConfigureOriginalKongMingQuestion 复位窗钟/连打/选择")
	for i in range(8):
		KM.update_original_kong_ming_menu(a, 0.25)  # 0.25×60=15 帧/次（二进制精确）
	_check(a.kong_ming_window_ticks == 120, "UpdateOriginalKongMingMenu → 窗钟 120 帧（光标 1Hz 闪烁源）")
	_check(KM.update_original_kong_ming_question_input(a), "守卫通过即接管 → true（无沿也消费帧）")
	_check(a.kong_ming_question_repeat_at == a.kong_ming_window_ticks,
			"无方向键（direction=-1）→ repeatAt 跟随窗钟（非垂直分支）")
	KM.sample_original_kong_ming_source_buttons(a, 0x08)  # Up
	_check(a.kong_ming_source_fresh == 0x08, "Up 沿入 SourceFresh（询问读 held/fresh 非 pending）")
	_check(KM.update_original_kong_ming_question_input(a), "Up 沿 → 光标移动轮 true")
	_check(a.kong_ming_question_menu.selection == 1 and a.kong_ming_question_repeat_at == 136,
			"Up（E5E4 方向 0）→ Move(-1) 回卷到 1 + repeatAt=窗钟+16")
	_check(a.audio_player.effect_calls.count(
			SoundRules.effect(SoundRules.SoundCue.MENU_MOVE)) == 1,
			"光标移动音效恰一次 MenuMove（audioPlayer?.Effect 决策 10）")
	KM.sample_original_kong_ming_source_buttons(a, 0x04)  # Left → 源方向 2
	_check(KM.update_original_kong_ming_question_input(a) and a.kong_ming_question_menu.selection == 0,
			"Left（源方向 2）→ Move(+1) 回 0（FC 方向表原样）")
	KM.sample_original_kong_ming_source_buttons(a, 0x80)  # A（松开方向键）
	_check(a.kong_ming_source_fresh == 0x80 and a.kong_ming_pending_fresh == 0,
			"A 沿入 SourceFresh；非等待相位 pending 不累积（询问读 held/fresh）")
	_check(KM.update_original_kong_ming_question_input(a), "确认沿 → Entries[0].Selected → true")
	_check(not a.kong_ming_question_active, "RetainOriginalKongMingAnswer → questionActive 清")
	_check(a.mode == ScreenMode.DIALOGUE and _panel_matches(a, a.dialogue, 0x1BB),
			"110007（不唤醒）→ 0x1BB 正文（文本指纹核对）")
	var body1bb = a.dialogue
	_tick_panel_to_completion(a)
	_check(a.kong_ming_phase == kp["RETURN_KEY"] and a.mode == ScreenMode.WAITING \
			and a.kong_ming_ui_active and a.story_queue.is_empty(),
			"KongMingReturnWait → ReturnKey + Waiting + 队列排空")
	_check(a.kong_ming_retained_body == body1bb and not body1bb.source_held_confirmation,
			"StartReturnWait：retainedBody 换成 0x1BB 面板且 SourceHeldConfirmation=false")
	_check(a.menu == a.kong_ming_question_menu and a.kong_ming_question_menu != null,
			"询问面板保留（C# 同形：收束前不清 menu，由重绘 stage 清理）")
	KM.sample_original_kong_ming_source_buttons(a, 0x08)  # Up（方向键）
	_check(a.kong_ming_pending_fresh == 0x08,
			"ReturnKey 相位方向键沿入 pending（0xCF = A/B + 方向四键）")
	KM.sample_original_kong_ming_source_buttons(a, 0x10)  # Start：0xCF 不含 bit4
	_check(a.kong_ming_pending_fresh == 0,
			"ReturnKey 仍掩 Start(bit4)，且已释放方向键被 held 收口 → pending 0")
	a.story_queue.append(-1)  # 无关占位项：验证 Cancel 只剔本场景动作
	KM.cancel_original_kong_ming(a)
	_check(a.kong_ming_owner == null and a.kong_ming_phase == kp["NONE"] and not a.kong_ming_ui_active \
			and a.kong_ming_generation == 2 and a.kong_ming_owned_actions == null \
			and a.kong_ming_owned_continuation == Callable() \
			and a.kong_ming_caller_menu == null and a.kong_ming_question_menu == null \
			and a.kong_ming_retained_body == null and a.kong_ming_window_ticks == 0,
			"CancelOriginalKongMing：owner 清 / gen++ / UI 面全清 / continuation 复位 Callable()")
	_check(a.story_queue.size() == 1, "Cancel 只剔本场景动作，无关项保留（保序重建 §2.6）")

	# ═══ S3 三顾茅庐 400 帧耐心等 → 0x1BE 唤醒（flag 断言）═══
	print("── S3 400 帧耐心等与唤醒链")
	var k := _make_app(db, 0x19)
	var sleeping = k.world_actors.get_actor(0x19, 1)
	var standing = k.world_actors.get_actor(0x19, 3)
	var wait_action = (k.campaign.resolve_callback(0x110006, k.state) as Array)[0]
	KM.start_original_kong_ming_wait(k, wait_action)
	_check(k.kong_ming_phase == kp["ENTRY_SAMPLE"] and k.mode == ScreenMode.WAITING \
			and k.kong_ming_ui_active and k.kong_ming_interrupt == 0x11000E \
			and k.kong_ming_complete == 0x11000D \
			and k.kong_ming_owned_actions != null and k.kong_ming_owned_actions.is_empty() \
			and k.kong_ming_owned_continuation == Callable(),
			"StartWait → EntrySample + Waiting + interrupt/complete + 空快照（队列已排空）")
	for i in range(26):
		KM.update_original_kong_ming_wait(k, 1.0)  # dt 钳到 0.25 → 每次 15 帧
	_check(k.kong_ming_wait_ticks == 389 and k.kong_ming_input_polls == 390 \
			and k.kong_ming_phase == kp["WAITING"],
			"26×15=390 轮：首帧 EntrySample→Waiting，waitTicks=389 / polls=390")
	_check(KM.update_original_kong_ming_wait(k, 1.0), "第 27 次调用在第 401 轮收束 → true")
	_check(k.kong_ming_wait_ticks == 400 and k.kong_ming_input_polls == 401,
			"400 帧耐心等收束（waitTicks=400 / polls=401；第 401 轮不再查新键）")
	_check(k.kong_ming_interrupt == 0 and k.kong_ming_complete == 0,
			"FinishOriginalKongMingWait(true) 清 interrupt/complete")
	_check(k.kong_ming_phase == kp["THANKS"] and k.mode == ScreenMode.DIALOGUE \
			and _panel_matches(k, k.dialogue, 0x1BE),
			"KongMingWake → Thanks + 0x1BE 正文（文本指纹核对）")
	_check(k.kong_ming_owned_actions.size() == wake.size(),
			"唤醒链 %d 项动作全数登记 ownedActions（Cancel 定点删除依据）" % wake.size())
	_check(k.world_actors.owns_kong_ming_wake(k.state) and standing.visible \
			and standing.flags == 0x88 and not sleeping.visible and sleeping.flags == 0,
			"BeginKongMingWake：立者 flags=0x88 可见、卧者隐（首个字形前换演员）")
	_tick_panel_to_completion(k)
	_check(not k.world_actors.owns_kong_ming_wake(k.state) and standing.visible,
			"CommitKongMingWake：清 wake 记忆、立者留本场景（真 EnterScene 重建才移除）")
	_check(k.state.flag(CampaignFlags.story_bit(0x10)) and not k.state.flag(0x671D08),
			"承诺 flag：StoryBit(0x10)=1 且 $671D08=0")
	_check(k.state.flag(CampaignFlags.place_changed(0x1D)),
			"IncrementCityByte(0x1D) → PlaceChanged(0x1D) 置位")
	_check(k.kong_ming_phase == kp["RETURN_KEY"] and k.mode == ScreenMode.WAITING \
			and k.story_queue.is_empty() and k.kong_ming_outer_polls == 0,
			"收束 → ReturnKey + Waiting + 队列排空（outerPolls 尚未开始）")
	for i in range(4):
		KM.update_original_kong_ming_wait(k, 1.0)
	_check(k.kong_ming_outer_polls == 60 and k.kong_ming_wait_ticks == 400 \
			and k.kong_ming_phase == kp["RETURN_KEY"],
			"ReturnKey 计 outerPolls（4×15=60），waitTicks 不再前进")

	# ═══ S4 耐心等打断（0x1BD）与 stale owner 撤场 ═══
	print("── S4 打断链与 stale owner 撤场")
	var i4 := _make_app(db, 0x19)
	KM.start_original_kong_ming_wait(i4, (i4.campaign.resolve_callback(0x110006, i4.state) as Array)[0])
	KM.sample_original_kong_ming_source_buttons(i4, 0x40)
	_check(i4.kong_ming_pending_fresh == 0x40, "EntrySample 相位 B 沿入 pending（0xC0 掩码含 B）")
	_check(KM.update_original_kong_ming_wait(i4, 1.0), "EntrySample 首帧有沿 → Finish(false) → true")
	_check(i4.kong_ming_wait_ticks == 0 and i4.kong_ming_input_polls == 1,
			"打断发生在首帧（waitTicks=0 / polls=1，不计入 400）")
	_check(i4.kong_ming_phase == kp["NONE"] and i4.mode == ScreenMode.DIALOGUE \
			and _panel_matches(i4, i4.dialogue, 0x1BD),
			"11000E → 0x1BD 正文（未经 Thanks，相位交回 ShowBody）")
	_tick_panel_to_completion(i4)
	_check(i4.kong_ming_phase == kp["RETURN_KEY"] and i4.mode == ScreenMode.WAITING,
			"打断链尾项 → ReturnKey + Waiting")
	i4.state.place = 0x05  # 换场景：owner 身份失效
	_check(KM.update_original_kong_ming_wait(i4, 1.0) and i4.kong_ming_owner == null \
			and i4.kong_ming_phase == kp["NONE"] and i4.return_to_world_calls == 1,
			"stale owner：Update 内 Cancel + ReturnToWorld（mode=World），返回 true")

	# ═══ S5 采样掩码（ReturnKey 0xCF vs 其余 0xC0）═══
	print("── S5 采样掩码语义")
	var m := _make_app(db, 0x19)
	KM.start_original_kong_ming_wait(m, (m.campaign.resolve_callback(0x110006, m.state) as Array)[0])
	KM.sample_original_kong_ming_source_buttons(m, 0x10)
	_check(m.kong_ming_pending_fresh == 0, "EntrySample/Waiting：Start(0x10) 被 0xC0 掩掉")
	m.kong_ming_phase = kp["RETURN_KEY"]  # 手置相位：只验采样掩码，不驱动重绘
	KM.sample_original_kong_ming_source_buttons(m, 0x1F)
	_check(m.kong_ming_pending_fresh == 0x0F,
			"ReturnKey：held=0x1F → pending=(0x1F)&held&0xCF=0x0F（方向键放行）")
	KM.sample_original_kong_ming_source_buttons(m, 0x10)
	_check(m.kong_ming_pending_fresh == 0,
			"ReturnKey：0xCF 不含 bit4 → Start 沿与已释放方向位一并收口为 0")

	print("── S6 周仓门 A/B")
	var z1 := _make_app(db, 0x05)
	_check(not ZC.try_show_original_zhou_cang_intro(z1, null), "门A1 source=null → false")
	_check(not ZC.try_show_original_zhou_cang_intro(z1, db.dialogue(0x30A)), "门A2 id=0x30A（无回调）→ false")
	_check(not ZC.try_show_original_zhou_cang_intro(z1, _fake_entry(0x309, [0xA8D6])),
			"门A3 回调地址 $A8D6 → false")
	_check(not ZC.try_show_original_zhou_cang_intro(z1, db.dialogue(0x309)),
			"门A4 place≠0x17（洞窟外）→ false")
	_check(z1.zhou_cang_owner == null and z1.zhou_cang_generation == 0 and not z1.zhou_cang_ui_active \
			and z1.zhou_cang_phase == zp["NONE"] and z1.mode == ScreenMode.WORLD \
			and z1.dialogue == null and z1.zhou_cang_actor == null,
			"门A 四例零副作用（owner/gen/uiActive/phase/mode/dialogue/actor 全未动）")
	var z2 := _make_app(db, 0x17)
	var actor17 = z2.world_actors.get_actor(0x17, 1)
	_check(actor17 != null and actor17.visible and actor17.place == 0x17 and actor17.slot == 1,
			"17:1 周仓演员在场且可见（部署面；place/slot 身份）")
	ZC.start_original_zhou_cang_passage(z2)
	_check(z2.zhou_cang_owner == null and z2.zhou_cang_phase == zp["NONE"] \
			and z2.mode == ScreenMode.WORLD and z2.zhou_cang_wait_polls == 0,
			"门B1 无 owner → Passage 被拒（零副作用，预期 ERROR）")
	var z3 := _make_app(db, 0x17)
	ZC.try_show_original_zhou_cang_intro(z3, db.dialogue(0x309))
	_tick_panel_to_completion(z3)  # → FreshAB
	ZC.start_original_zhou_cang_passage(z3)
	_check(z3.zhou_cang_phase == zp["FRESH_AB"] and z3.mode == ScreenMode.WAITING \
			and z3.zhou_cang_wait_polls == 0 and z3.zhou_cang_pending == 0,
			"门B2 相位=FreshAB → Passage 被拒（相位/mode/计数不动，预期 ERROR）")
	var z4 := _make_app(db, 0x17)
	ZC.answer_original_zhou_cang(z4, 0, true)
	_check(z4.zhou_cang_phase == zp["NONE"] and z4.dialogue == null \
			and not z4.state.flag(CampaignFlags.npc_consumed(0x17, 1)),
			"Answer 三守卫（相位/owner/menu）：相位 None 时静默返回（零副作用）")

	# ═══ S7 周仓入口链（0x309 → A8D7 → ZhouCangPassage → FreshAB）+ Cancel ═══
	print("── S7 周仓入口链与 Cancel 语义")
	var z := _make_app(db, 0x17)
	var z_actor = z.world_actors.get_actor(0x17, 1)
	_check(ZC.try_show_original_zhou_cang_intro(z, db.dialogue(0x309)), "0x309/$A8D7 → 入庄自述接管 true")
	_check(z.zhou_cang_phase == zp["INTRO"] and z.zhou_cang_owner == z.state \
			and z.zhou_cang_generation == 1 and z.zhou_cang_actor == z_actor \
			and z.zhou_cang_ui_active and z.zhou_cang_caller == null \
			and z.zhou_cang_caller_rows == null,
			"own：Intro + owner=state + gen=1 + actor=17:1 + caller 非源几何 → null")
	_check(z.mode == ScreenMode.DIALOGUE and _panel_matches(z, z.dialogue, 0x309) \
			and z.dialogue.source_record_window and z.zhou_cang_body == z.dialogue,
			"0x309 正文（文本指纹核对）+ SourceRecordWindow + body 挂接")
	_check(ZC.is_original_zhou_cang_owner(z, 1) and ZC.is_zhou_cang_ui_visible(z),
			"IsOriginalZhouCangOwner(1) / UiVisible 在 Dialogue 态为真")
	_tick_panel_to_completion(z)
	_check(z.zhou_cang_phase == zp["FRESH_AB"] and z.mode == ScreenMode.WAITING \
			and z.zhou_cang_wait_polls == 0 and z.story_queue.is_empty() \
			and z.zhou_cang_owned_actions.size() == 1,
			"A8D7 ZhouCangPassage → FreshAB + Waiting + 放行动作入 ownedActions")
	_check(ZC.update_original_zhou_cang(z, 1.0), "FreshAB 空转 Update → true（本批接管）")
	_check(z.zhou_cang_wait_polls == 15 and z.zhou_cang_clock_ticks == 15,
			"dt=1.0 → 钳 0.25 → 15 轮 C0D5 轮询（TickScripted 同轮驱动）")
	_check(z.zhou_cang_phase == zp["FRESH_AB"], "无 fresh 不进 Redraw（重转场面按渲染面规避）")
	ZC.sample_original_zhou_cang_source_buttons(z, 0x80)
	_check(z.zhou_cang_pending == 0x80 and z.zhou_cang_fresh == 0x80 \
			and z.zhou_cang_held == 0x80 and z.zhou_cang_previous == 0x80,
			"采样：fresh/held/previous/pending(0xC0 掩码) 四件套")
	ZC.sample_original_zhou_cang_source_buttons(z, 0x00)
	_check(z.zhou_cang_pending == 0 and z.zhou_cang_held == 0, "释放 → pending 清零（不重放）")
	var z_body = z.zhou_cang_body
	ZC.cancel_original_zhou_cang(z)
	_check(z.zhou_cang_owner == null and z.zhou_cang_phase == zp["NONE"] \
			and z.zhou_cang_generation == 2 and not z.zhou_cang_ui_active \
			and z.zhou_cang_body == null and z.zhou_cang_owned_actions == null \
			and z.zhou_cang_owned_continuation == Callable() and z.zhou_cang_stages == null,
			"Cancel：owner 清 / gen++ / body+动作集清 / continuation 复位 Callable()")
	_check(z.dialogue == null and z.mode == ScreenMode.WORLD,
			"Cancel：ownBody → dialogue 清 + mode=World（C# && > || 优先级链 §2.7）")
	_check(z_actor.visible and z.world_actors.get_actor(0x17, 1) == z_actor \
			and not z.state.flag(CampaignFlags.npc_consumed(0x17, 1)) and z_body != null,
			"Cancel 不改部署/flag（17:1 仍在场），仅清字段")

	# ═══ S8 周仓询问三相回复（0x08E / 0x026 / 0x08F）═══
	print("── S8 周仓询问与回复 id")
	var q := _zc_at_question(db)
	_check(q.mode == ScreenMode.MENU and q.zhou_cang_phase == zp["QUESTION"] \
			and q.menu == q.zhou_cang_question and q.zhou_cang_question.selection == 0,
			"0x30A 正文完 → 是/否询问（phase=Question + 光标 0）")
	_check(q.menu.entries.size() == 2 \
			and String(q.menu.entries[0].menu_label) == String(q.database.ui("yes", "是")) \
			and String(q.menu.entries[1].menu_label) == "否" \
			and q.menu.entries[0].selected.is_valid() and q.menu.back.is_valid(),
			"条目：Ui(yes)/否 + Selected 与 Back 均绑 AnswerOriginalZhouCang")
	_check(q.menu.x == 177 and q.menu.y == 145 and q.menu.width == 62 and q.menu.height == 46 \
			and q.menu.row_height == 16 and q.menu.visible_rows == 2 \
			and q.menu.fc_layout and q.menu.source_menu and q.repeat_at == 0.0,
			"ConfigureOriginalMenu(177,145,62,rows2) → H=2*16+14=46 + 源菜单标记")
	_check(q.state.member(0x99) == null and not q.state.flag(CampaignFlags.npc_consumed(0x17, 1)),
			"询问前未入队、未置 NpcConsumed（回复面基线）")
	q.zhou_cang_held = 8  # Up
	q.zhou_cang_fresh = 8
	ZC.update_original_zhou_cang(q, 0.25)
	_check(q.zhou_cang_clock_ticks == 15, "Update 内含 TickOriginalZhouCangClock（dt=0.25 → 15 帧）")
	_check(q.zhou_cang_question.selection == 1 and q.zhou_cang_repeat_at == 31,
			"Up（E5E4 方向 0）→ Move(-1) 回卷到 1 + repeatAt=clock+16")
	q.zhou_cang_fresh = 0
	ZC.update_original_zhou_cang(q, 0.0)
	_check(q.zhou_cang_question.selection == 1, "无新沿且未到期 → 不重复移动")
	ZC.tick_original_zhou_cang_clock(q, 0.25)
	ZC.update_original_zhou_cang(q, 0.0)
	_check(q.zhou_cang_question.selection == 1, "held 未到期（30<31）→ 仍不移动")
	ZC.tick_original_zhou_cang_clock(q, 0.25)
	ZC.update_original_zhou_cang(q, 0.0)
	_check(q.zhou_cang_question.selection == 0 and q.zhou_cang_repeat_at == 61,
			"held 到期（45>=31）→ 再移一位回 0 + repeatAt 后移 16")
	q.zhou_cang_held = 1  # Right
	q.zhou_cang_fresh = 0
	ZC.update_original_zhou_cang(q, 0.0)
	_check(q.zhou_cang_repeat_at == q.zhou_cang_clock_ticks, "非垂直方向 → repeatAt 跟随 clock")
	q.zhou_cang_held = 0x80
	q.zhou_cang_fresh = 0x80
	ZC.update_original_zhou_cang(q, 0.0)
	_check(q.zhou_cang_phase == zp["REPLY"] and q.zhou_cang_question_selection == 0 \
			and not q.zhou_cang_question.show_cursor and _panel_matches(q, q.dialogue, 0x08E),
			"A 确认（是）→ 0x08E 回复 + 光标冻结（ShowCursor=false）")
	_check(q.state.flag(CampaignFlags.npc_consumed(0x17, 1)) and q.state.member(0x99) != null \
			and q.zhou_cang_actor != null and not q.zhou_cang_actor.visible \
			and q.zhou_cang_actor.flags == 0,
			"接受：NpcConsumed(0x17,1) + Recruit(0x99) 入队 + 演员隐 flags=0")
	_tick_panel_to_completion(q)
	_check(q.zhou_cang_phase == zp["RETURN_KEY"] and q.mode == ScreenMode.WAITING \
			and q.zhou_cang_body == q.dialogue and not q.dialogue.source_held_confirmation \
			and q.zhou_cang_question_selection == 0,
			"接受链尾 → ReturnKey + Waiting + body 换成回复面板 + 选择保持 0")
	var d2 := _zc_at_question(db)
	d2.zhou_cang_held = 0x40  # B
	d2.zhou_cang_fresh = 0x40
	ZC.update_original_zhou_cang(d2, 0.0)
	_check(d2.zhou_cang_phase == zp["REPLY"] and _panel_matches(d2, d2.dialogue, 0x08F),
			"B（menu.Back）→ 拒绝 → 0x08F 回复")
	_check(not d2.state.flag(CampaignFlags.npc_consumed(0x17, 1)) \
			and d2.zhou_cang_actor.visible and d2.state.member(0x99) == null,
			"拒绝：不入队、不置 NpcConsumed、演员在场")
	_tick_panel_to_completion(d2)
	_check(d2.zhou_cang_question_selection == 1 and d2.zhou_cang_phase == zp["RETURN_KEY"],
			"9D00 语义：0x08F 打完后才把选择记为 1")
	var d3 := _zc_at_question(db)
	d3.state.vacant_slots.clear()  # 满编：OccupySlot 无处安置 → Recruit 失败
	_check(not d3.state.recruit(0x99, d3.database)[0], "满编前置：Recruit(0x99) → [false,·]")
	d3.zhou_cang_held = 0x80
	d3.zhou_cang_fresh = 0x80
	ZC.update_original_zhou_cang(d3, 0.0)
	_check(d3.zhou_cang_phase == zp["REPLY"] and _panel_matches(d3, d3.dialogue, 0x026),
			"满编 → 0x026（队伍满）回复文本")
	_check(not d3.state.flag(CampaignFlags.npc_consumed(0x17, 1)) and d3.zhou_cang_actor.visible,
			"满编不置 NpcConsumed、演员保持在场")

	# ═══ S9 重转场 stage 结构面（不 invoke enter）═══
	print("── S9 重转场 stage 结构面")
	var s := _make_app(db, 0x19)
	var ks: Array = KM.original_kong_ming_redraw_stages(s)
	_check(ks.size() == 18 and ks[0].frames == 1 and not ks[0].after \
			and ks[17].frames == 1 and ks[17].after,
			"KongMingRedrawStages = 1 + 16 + 1（尾项 after=true）")
	_check(ks[1].field_redraw_bottom_rows == 0 and ks[1].enter.is_valid() \
			and ks[2].frames == 2 and ks[16].field_redraw_bottom_rows == 15,
			"内层 16 行：row0 单帧带 enter，其余 2 帧")
	var zr0: Array = ZC.original_zhou_cang_redraw_stages(s, false)
	_check(zr0.size() == 16 and zr0[0].enter.is_valid() and zr0[0].frames == 1 \
			and zr0[15].frames == 2 and zr0[15].field_redraw_bottom_rows == 15,
			"ZhouCangRedrawStages(false) = 16 行，row0 enter 已包装（本批隐 UI）")
	var zr1: Array = ZC.original_zhou_cang_redraw_stages(s, true)
	_check(zr1.size() == 18 and zr1[0].frames == 1 and not zr1[0].after \
			and zr1[1].enter.is_valid() and zr1[16].frames == 1 and zr1[17].after,
			"ZhouCangRedrawStages(true) = 1 + 16 + 1，尾行帧削回 1（$7FFD 上下文）")
	var enc: Array = ZC.original_zhou_cang_encounter_stages(s)
	_check(enc.size() == TransitionRules.ENCOUNTER_FRAMES and enc[0].encounter_frame == 0 \
			and enc[enc.size() - 1].encounter_frame == enc.size() - 1 \
			and enc[0].source_chr_wipe,
			"EncounterStages = EncounterFrames 帧，逐帧 encounterFrame + sourceChrWipe")
	var rel: Array = ZC.original_zhou_cang_reload_stages(s)
	_check(rel.size() == 14 and rel[0].black and rel[0].frames == 21,
			"ReloadStages = 黑 21 帧 + 12 段渐变 + 尾 1 帧（共 14）")
	_check(rel[1].frames == 1 and rel[1].after and rel[1].enter.is_valid() \
			and rel[1].source_palette_offset == 48 and rel[4].source_palette_offset == 32 \
			and rel[7].source_palette_offset == 16 and rel[12].source_palette_offset == 0,
			"12 段淡入：updateEveryFrame → 每段 1 帧 + paletteOffset 48/32/16/0 + 逐段 enter")
	_check(rel[13].frames == 1 and rel[13].after and rel[13].enter.is_valid(),
			"Reload 尾项：1 帧 after + enter（最后一次 C0D5 步态采集）")
	var win: Array = ZC.original_zhou_cang_window_stages(s)
	_check(win.size() == 5 and win[0].source_field_window_rows == 1 \
			and win[4].source_field_window_rows == 5 and win[0].frames == 1,
			"WindowStages = 行 1..5 各 1 帧")
	_check(win[0].enter.is_valid() and not win[1].enter.is_valid(),
			"WindowStages 仅首段 enter（背景采集一次）")
	var shared: Array = []
	FIELD_REDRAW.add_source_field_redraw_stages(s, shared)
	_check(shared.size() == 16 and shared[0].enter.is_valid() and shared[15].frames == 2,
			"共用重绘表 AddSourceFieldRedrawStages（孔/周同源）")

	# ═══ S10 步态推进面（core 真身 partyTrail + 注入演员）═══
	print("── S10 步行帧推进")
	var w := _make_app(db, 0x17)
	var gait_a := FakeGaitActor.new()
	gait_a.flags = 0x81
	gait_a.animation_counter = 5
	var gait_b := FakeGaitActor.new()
	gait_b.flags = 0x80
	gait_b.animation_counter = 31
	var gait_c := FakeGaitActor.new()
	gait_c.flags = 0x84  # 位 4：跳过
	gait_c.animation_counter = 5
	var gait_d := FakeGaitActor.new()
	gait_d.visible = false
	gait_d.flags = 0x80
	gait_d.animation_counter = 5
	w.world_actors.actors.append(gait_a)
	w.world_actors.actors.append(gait_b)
	w.world_actors.actors.append(gait_c)
	w.world_actors.actors.append(gait_d)
	ZC.advance_original_zhou_cang_gait(w)
	_check(gait_a.animation_counter == _gait_expect(5), "可见 +0x80 且无位 4 → animationCounter+1")
	_check(gait_b.animation_counter == _gait_expect(31) and gait_b.animation_counter == 0x80,
			"(counter&0x7F)>=32 → 折叠 (counter^0x80)&0x80（31→0x80）")
	_check(gait_c.animation_counter == 5 and gait_d.animation_counter == 5,
			"位 4 置位或不可见者不推进（过滤条件照抄 C#）")

	print("── 完成")
	if _fails == 0:
		print("SMOKE RTG1 OK")
		quit(0)
	else:
		printerr("SMOKE RTG1 FAILS=", _fails)
		quit(1)
