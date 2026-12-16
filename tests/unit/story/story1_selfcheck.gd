extends SceneTree

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const GameStateScript := preload("res://game/state/game_state.gd")
const CampaignRuntimeScript := preload("res://game/story/campaign_runtime.gd")
const RomArtScript := preload("res://game/rendering/rom_art.gd")
const RomTextFormatterScript := preload("res://game/ui/rom_text_formatter.gd")
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags
const ProgressionScript := preload("res://game/state/progression.gd")
const LevelUpSequenceScript := preload("res://game/battle/level_up_sequence.gd")
const BohaiBridgeRulesScript := preload("res://game/story/bohai_bridge_rules.gd")
const NpcMotionRulesScript := preload("res://game/world/npc_motion_rules.gd")
const WaitRules := preload("res://game/ui/dialogue_wait_rules.gd")

const LevelUpMod := preload("res://game/battle/game_level_up.gd")
const FloodMod := preload("res://game/story/game_flood_plan.gd")
const NightMod := preload("res://game/story/game_night_ambush.gd")
const LuoGateMod := preload("res://game/story/game_luo_gate.gd")
const BohaiMod := preload("res://game/story/game_bohai_bridge_pass.gd")
const YuanShangStub := preload("res://game/story/yuan_shang_rules.gd")

const StepKind := LevelUpSequenceScript.LevelUpStepKind

var _fails := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  ok  ", label)
	else:
		_fails += 1
		printerr("  FAIL ", label)


class FakeAudio extends RefCounted:
	var effect_calls: Array = []
	var jingle_calls: Array = []
	var current_music: int = 7
	func effect(id: int) -> void:
		effect_calls.append(id)
	func jingle(id: int) -> void:
		jingle_calls.append(id)


class FakeWorldActors extends RefCounted:
	var actor_map := {}
	var actors: Array = []  # RTH gait tick 面（TickSourceNpcIdleGait 遍历）
	var enter_scene_calls: int = 0
	var hide_calls: Array = []
	var retain_calls: Array = []
	func put(place: int, slot: int, actor) -> void:
		actor_map["%d:%d" % [place, slot]] = actor
		if not actor in actors:
			actors.append(actor)
	func get_actor(place: int, slot: int):
		return actor_map.get("%d:%d" % [place, slot])
	func hide_actor(place: int, slot: int) -> bool:
		hide_calls.append([place, slot])
		var k := "%d:%d" % [place, slot]
		if actor_map.has(k):
			actor_map[k].visible = false
		return true
	func enter_scene(_state, _runtime) -> void:
		enter_scene_calls += 1
	func retain_interaction(scene: int, slot: int, dialogue: int) -> void:
		retain_calls.append([scene, slot, dialogue])


class FakeWorldView extends RefCounted:
	var actor_window_bounds = null
	var additional_actor_window_bounds = null
	var third_actor_window_bounds = null
	var actor_screen_offset_y: int = 0


class FakePartyTrail extends RefCounted:
	func advance_visible_gait(_state) -> void:
		pass


class FakeSnapshot extends RefCounted:
	var width: int = 0
	var pixels: Array = []
	var indices: Array = []


# 菜单和对话的回调会引用宿主。由场景树统一释放，避免循环持有整份数据库。
class FakeApp extends Node:
	var mode: int = 1  # ScreenMode.World
	var database = null
	var art = null
	var text_formatter = null
	var campaign = null
	var world_actors = null
	var party_trail = null  # _make_app 注入 FakePartyTrail（gait 面）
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
	func recalculate_strategy_capacity() -> void:
		pass
	func return_to_world() -> void:
		pass
	func reset_world_visuals(_initial_formation: bool = false) -> void:
		pass
	# ── 转场/地震假面（BeginVisualTransition 记录器；RTD 同口径重路径不进）──
	var visual_transition_starts: int = 0
	func capture_field_background(_content: int):
		return FakeSnapshot.new()
	func capture_field_actors_with_third(_first, _second, _third, _width: int):
		return FakeSnapshot.new()
	func tick_source_npc_idle_gait(_moving_actor) -> void:
		pass
	func begin_visual_transition(stages: Array, completed) -> void:
		visual_transition_starts += 1
		visual_stages = stages
		visual_completed = completed
		mode = ScreenMode.TRANSITION
	var held_field_buttons: int = 0
	var held_dialogue_buttons: int = 0
	var fresh_dialogue_buttons: int = 0
	var bohai_bridge_body = null
	var field_key_wait_completed = null
	var transition_music_held: bool = false
	var transition_music: int = -1
	# ── RTD 登记字段面（stubs_RTC.md §C）──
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
	var field_talk_key_completed: Callable = Callable()
	var field_talk_redraw_completed: Callable = Callable()
	var field_talk_generation: int = 0
	var field_talk_pending: int = 0
	var field_talk_place: int = 0
	var field_talk_body_key_completed: Callable = Callable()
	var field_talk_body_key_delay: int = 0
	var field_talk_body_key_accumulator: float = 0.0
	var field_talk_body_wait: int = 0
	var field_talk_body_deadline: int = 0
	var field_talk_body_late_completed: Callable = Callable()
	var field_talk_transferred = null
	# ── RTG1 kong_ming/zhou_cang 采样面（game_luo_gate.SampleFieldButtons 现调
	var kong_ming_source_previous: int = 0
	var kong_ming_source_held: int = 0
	var kong_ming_source_fresh: int = 0
	var kong_ming_pending_fresh: int = 0
	var kong_ming_phase: int = 0
	var zhou_cang_owner = null
	var zhou_cang_generation: int = 0
	var zhou_cang_previous: int = 0
	var zhou_cang_held: int = 0
	var zhou_cang_fresh: int = 0
	var zhou_cang_pending: int = 0
	var zhou_cang_pending_fresh: int = 0
	var zhou_cang_phase: int = 0
	var surrender_generation: int = 0
	var source_aftermath_message: bool = false
	var source_aftermath_page_delay: int = 0
	var source_aftermath_page_accumulator: float = 0.0
	var visual_stages = null
	var visual_completed = null
	var source_npc_motion = null
	var source_npc_motion_owner = null
	var source_npc_motion_actors = null
	var source_npc_motion_actor = null
	var source_npc_motion_completed: Callable = Callable()
	var source_npc_motion_redraw_completed: Callable = Callable()
	var source_npc_motion_generation: int = 0
	var source_npc_motion_pending: int = 0
	var source_npc_motion_accumulator: float = 0.0
	var source_npc_motion_phase: int = 0
	# game_luo_gate
	var previous_field_buttons: int = 0
	var pending_field_buttons: int = 0
	var validation_field_buttons: int = -1
	var previous_dialogue_buttons: int = 0
	var validation_dialogue_buttons: int = -1
	# game_level_up
	var level_up_sequence = null
	var level_up_step = null
	var level_up_owner_state = null
	var level_up_owner_battle = null
	var level_up_completed: Callable = Callable()
	var level_up_generation: int = 0
	var level_up_wait_frames: int = 0
	var level_up_prompt_ticks: int = 0
	var level_up_wait_accumulator: float = 0.0
	var level_up_prompt_accumulator: float = 0.0
	var level_up_wait_accepted: bool = false
	var level_up_message: bool = false
	var level_up_messages: int = 0
	# game_flood_plan
	var flood_phase: int = 0
	var flood_owner = null
	var flood_campaign = null
	var flood_actors = null
	var flood_actor = null
	var flood_generation: int = 0
	var flood_frames: int = 0
	var flood_accumulator: float = 0.0
	var flood_transition_completed: Callable = Callable()
	# game_bohai_bridge_pass
	var bohai_bridge_phase: int = 0
	var bohai_bridge_owner = null
	var bohai_bridge_campaign = null
	var bohai_bridge_actors = null
	var bohai_bridge_actor = null
	var bohai_bridge_step = null
	var bohai_bridge_caller = null
	var bohai_bridge_caller_rows = null
	var bohai_bridge_caller_retained: bool = false
	var bohai_bridge_owned_actions = null
	var bohai_bridge_owned_continuation: Callable = Callable()
	var bohai_bridge_key_completed: Callable = Callable()
	var bohai_bridge_redraw_completed: Callable = Callable()
	var bohai_bridge_generation: int = 0
	var bohai_bridge_source_previous: int = 0
	var bohai_bridge_source_held: int = 0
	var bohai_bridge_pending_fresh: int = 0
	var bohai_bridge_accumulator: float = 0.0


func _make_app(db) -> FakeApp:
	var app := FakeApp.new()
	root.add_child(app)
	app.database = db
	app.state = GameStateScript.new_game(true)
	app.campaign = CampaignRuntimeScript.new(db)
	app.art = RomArtScript.new(db)
	app.text_formatter = RomTextFormatterScript.new(db)
	app.audio_player = FakeAudio.new()
	app.world_actors = FakeWorldActors.new()
	app.world_view = FakeWorldView.new()
	app.party_trail = FakePartyTrail.new()
	return app


func _tick_panel_to_completion(app, guard: int = 20000) -> void:
	var i := 0
	while app.dialogue != null and not app.dialogue.completed and i < guard:
		var panel = app.dialogue
		panel.tick(1.0 / 60.0)
		if app.dialogue == panel and not panel.is_typing and not panel.completed:
			panel.continue_page()  # AB 翻页驱动（dialogue_panel L191-210：末页 completed+回调）
		i += 1


func _initialize() -> void:
	var db = RomDatabaseScript.load_data()
	_check(db != null and db.data != null, "RomDatabase.Load()")

	# ===== S1 升级：core 序列对 NewGame 经验值升档断言 + runtime 壳 =====
	var state_a = GameStateScript.new_game(true)
	_check(state_a.experience == 0 and state_a.level == 1, "NewGame 基线 exp=0 level=1")
	var seq_a = LevelUpSequenceScript.new(db, state_a)
	var step_a = seq_a.next()
	_check(step_a.kind == StepKind.COMPLETE and seq_a.finished and state_a.level == 1,
			"NewGame exp=0 → 首步即 Complete 不升档（CanAdvance 门）")
	var threshold: int = ProgressionScript.next_level_experience(1)
	var state_b = GameStateScript.new_game(true)
	state_b.experience = threshold
	var seq_b = LevelUpSequenceScript.new(db, state_b)
	var kinds: Array = []
	var musics: Array = []
	var msgs: Array = []
	var steps: Array = []
	for i in range(64):
		var s = seq_b.next()
		steps.append(s)
		kinds.append(s.kind)
		if s.kind == StepKind.MUSIC:
			musics.append(s.music_id)
		if s.kind == StepKind.MESSAGE:
			msgs.append(s.dialogue_id)
		if s.kind == StepKind.COMPLETE:
			break
	_check(kinds.size() > 3 and kinds[0] == StepKind.HELD_AB_WAIT and state_b.level == 2,
			"exp=%d（升档阈值）→ 首步 HeldABWait 且 level 1→2（B582 边界）" % threshold)
	_check(kinds[1] == StepKind.MUSIC and musics == [0x32], "第二拍 Music(0x32)（B5C5）")
	_check(kinds[2] == StepKind.MESSAGE and steps[2].dialogue_id == 0x02A,
			"第三拍 Message(0x02A)（B5CA）")
	_check(kinds.back() == StepKind.COMPLETE and seq_b.completed_levels == 1 and seq_b.finished,
			"序列收敛 Complete（CompletedLevels=1）")
	var msg_ids_ok := true
	for m in msgs:
		if not (m in [0x02A, 0x02B, 0x02C, 0x07D]):
			msg_ids_ok = false
	_check(msg_ids_ok and msgs.size() >= 2, "Message 对话 id 全在 {02A,02B,02C,07D}（共 %d 条）" % msgs.size())

	# runtime 壳：RunOriginalLevelUps → HeldAB 等待 → AB 确认 → Music+Message
	var app_l := _make_app(db)
	var completed_calls := [0]
	app_l.state.experience = threshold
	var completed := func() -> void: completed_calls[0] += 1
	LevelUpMod.run_level_ups(app_l, completed)
	_check(app_l.level_up_sequence != null and LevelUpMod.owns_original_level_up(app_l),
			"RunOriginalLevelUps → 序列激活且 Owns")
	_check(app_l.mode == ScreenMode.DIALOGUE and app_l.dialogue != null \
			and app_l.dialogue.source_record_window and app_l.dialogue.source_held_confirmation,
			"HeldABWait → Dialogue + SourceRecordWindow + AB 提示")
	app_l.held_dialogue_buttons = WaitRules.AB_MASK
	var accepted := LevelUpMod.update_original_level_ups(app_l, 1.0 / 60.0)
	_check(accepted and app_l.level_up_wait_accepted and app_l.level_up_wait_frames == WaitRules.CONFIRMATION_FRAMES,
			"AB(0xC0) 接受 → D456 锁定 %d 帧" % WaitRules.CONFIRMATION_FRAMES)
	_check(app_l.audio_player.effect_calls == [WaitRules.CONFIRMATION_EFFECT] and not app_l.dialogue.source_held_confirmation,
			"接受音效 ConfirmationEffect(0x0A) + 提示熄灭（D35D 复位5D）")
	for i in range(11):
		LevelUpMod.update_original_level_ups(app_l, 1.0 / 60.0)
	_check(app_l.audio_player.jingle_calls == [0x32], "等待期满 → Advance → Jingle(0x32)")
	_check(app_l.level_up_step != null and app_l.level_up_step.kind == StepKind.MESSAGE \
			and app_l.level_up_message and app_l.mode == ScreenMode.DIALOGUE,
			"Message(0x02A) 打印 → originalLevelUpMessage=true（Say Automatic）")
	_check(not LevelUpMod.update_original_level_ups(app_l, 1.0 / 60.0),
			"非 HeldABWait 相位 Update 返回 false")
	LevelUpMod.cancel_original_level_ups(app_l)
	_check(app_l.level_up_sequence == null and not app_l.level_up_message \
			and completed_calls[0] == 0 and app_l.level_up_generation >= 2,
			"Cancel → 序列/标记清空 + generation++（completed 未消费）")
	_check(LevelUpMod.revealed_level_up_suffix("a\nb\nc\nd") == "b\nc\nd" \
			and LevelUpMod.revealed_level_up_suffix("x") == "x" \
			and LevelUpMod.revealed_level_up_suffix("") == "",
			"RevealedLevelUpSuffix 尾3行切片（B601 保留面）")

	# ===== S2 夜袭：触发条件（规则常量 + flags）+ StartNightVictoryStep =====
	var r = NightAmbushRules
	_check(r.PLACE == 0x1D and r.NPC_SLOT == 5 and r.BATTLE == 0x1B and r.VICTORY_DIALOGUE == 0x1A3,
			"夜袭规则 场景0x1D/旗slot5/战0x1B/对白0x1A3")
	_check(r.FADE_STEP_FRAMES == 5 and r.FIRST_BLACK_WAIT == 255 and r.SECOND_BLACK_WAIT == 45 \
			and r.EFFECT == 2 and r.EFFECT_REPEATS == 3 and r.EFFECT_WAIT == 20 \
			and r.WINDOW_PREPARATION_FRAMES == 6 and r.SCRIPTED_STEP_FRAMES == 32,
			"夜袭节拍常量 5/255/45/2×3/20/6/32 照抄")
	var state_q = GameStateScript.new_game(true)
	var expected_quarter: Array = []
	for m in state_q.party:
		expected_quarter.append((m.soldiers & 0xFFFFFFFF) >> 2)  # QuarterSoldiers 同式
	NightAmbushRules.quarter_physical_slots(state_q)
	var q_ok: bool = not state_q.party.is_empty()
	for i in range(state_q.party.size()):
		if state_q.party[i].soldiers != expected_quarter[i]:
			q_ok = false
	_check(q_ok, "AAF-quarter：每个 party 成员 soldiers == 原值>>2（uint>>2，%d 成员）"
			% state_q.party.size())
	var state_c = GameStateScript.new_game(true)
	NightAmbushRules.increment_city_byte(state_c, 0x1D)
	_check(state_c.flag(CampaignFlags.place_changed(0x1D)) and not state_c.flag(((0x6700 + 0x1D) << 8) | 2),
			"城市字节 +1：0→1（PlaceChanged 位=1，高键位不动）")
	NightAmbushRules.increment_city_byte(state_c, 0x1D)
	_check(not state_c.flag(CampaignFlags.place_changed(0x1D)) and state_c.flag(((0x6700 + 0x1D) << 8) | 2),
			"城市字节 +1：1→2（bit1 置位，bit0 清）")
	var app_n := _make_app(db)
	var zhao_fan = NpcMotionRulesScript.NpcMotionState.new()
	zhao_fan.place = 0x1D
	zhao_fan.slot = 5
	app_n.world_actors.put(0x1D, 5, zhao_fan)
	NightMod.start_night_victory_step(app_n)
	_check(app_n.world_actors.retain_calls == [[0x1D, 5, 0x1A3]],
			"VictoryStep → RetainInteraction(0x1D,5,0x1A3)")
	_check(zhao_fan.flags & 0x20 != 0 and zhao_fan.scripted \
			and is_equal_approx(app_n.wait_remaining, 32.0 / 60.0) \
			and app_n.wait_interrupt == 0 and app_n.wait_complete == 0 and app_n.mode == ScreenMode.WAITING,
			"BeginScriptedHorizontal(1) 上旗 + 等待 32/60s（E495→9DC6）")
	var app_n2 := _make_app(db)
	NightMod.start_night_victory_step(app_n2)
	_check(app_n2.mode == ScreenMode.WORLD and app_n2.wait_remaining == 0.0,
			"旗缺失 → push_error（预期 ERROR）+ 状态不推进")

	# ===== S3 洛 gate：采样/消费 + PollOriginalLuoGate（CM F2EE 同点位）=====
	_check(LuoGateMod.CONFIRM_BUTTON == 0x80 and LuoGateMod.CANCEL_BUTTON == 0x40 \
			and LuoGateMod.START_BUTTON == 0x10,
			"位掩码 3 常量由 game_luo_gate.gd 模块级 const 提供（源 L7 权威位）")
	var app_g := _make_app(db)
	LuoGateMod.validation_field_buttons(app_g, 0x8F)  # 15 收口 → 0x0F
	LuoGateMod.validation_dialogue_buttons(app_g, 0x180)  # 255 收口 → 0x80
	_check(app_g.validation_field_buttons == 0x0F and app_g.validation_dialogue_buttons == 0x80,
			"validation 覆盖 &15/&255 收口")
	var sampled: int = LuoGateMod.sample_field_buttons(app_g)
	_check(sampled == 0x80 and app_g.held_field_buttons == 0x0F \
			and app_g.held_dialogue_buttons == 0x80 and app_g.fresh_dialogue_buttons == 0x80,
			"SampleFieldButtons：source=0x80，field fresh=Up 沿入 pending")
	_check(LuoGateMod.consume_field_new_buttons(app_g) == 0x0F \
			and LuoGateMod.consume_field_new_buttons(app_g) == 0,
			"ConsumeFieldNewButtons 一次性消费（validation 注入 0x0F → 8|…=0x0F → 0）")
	LuoGateMod.sample_field_buttons(app_g)
	_check(app_g.fresh_dialogue_buttons == 0 and app_g.pending_field_buttons == 0,
			"电平不变 → fresh 清零（非重复沿）")
	var app_p := _make_app(db)
	app_p.state.x = LuoGateRules.DOOR_X
	app_p.state.y = LuoGateRules.DOOR_Y
	var variant_before: int = app_p.state.map_variants[9]
	var up: int = FieldInputRules.UP
	var opened_at := -1
	for i in range(1, 7):
		LuoGateMod.poll_original_luo_gate(app_p, up)
		if app_p.state.flag(CampaignFlags.story_bit(0x15)):
			opened_at = i
			break
	_check(opened_at == 6 and app_p.world_actors.enter_scene_calls == 1,
			"门前 6 次 fresh Up → 开门 + CDDF EnterScene 一次（F2EE）")
	_check(app_p.state.map_variants[9] == ((variant_before + 1) & 255) and app_p.state.direction == 0 \
			and app_p.campaign.luo_gate_push_count == 0 \
			and LuoGateMod.validation_luo_gate_push_count(app_p) == 0,
			"开门收尾：variant9+1 / direction=0 / push 归零")
	var app_p2 := _make_app(db)
	app_p2.state.x = LuoGateRules.DOOR_X
	app_p2.state.y = LuoGateRules.DOOR_Y
	app_p2.mode = ScreenMode.MENU
	LuoGateMod.poll_original_luo_gate(app_p2, up)
	_check(app_p2.campaign.luo_gate_push_count == 0 and app_p2.world_actors.enter_scene_calls == 0,
			"非 World 相位 → PollLuoGate 不消费（门控短路）")
	app_p2.mode = ScreenMode.WORLD
	app_p2.moving = true
	LuoGateMod.poll_original_luo_gate(app_p2, up)
	_check(app_p2.campaign.luo_gate_push_count == 0 and app_p2.world_actors.enter_scene_calls == 0,
			"moving=true → PollLuoGate 不消费")

	# ===== S4 渤海桥：判定抽样 + gate + FinalKey 消费 =====
	var br = BohaiBridgeRules
	_check(br.horizontal_delta(6, 4, 4) == 0 and br.horizontal_delta(8, 4, 4) == 0 \
			and br.horizontal_delta(7, 6, 4) == 1 and br.horizontal_delta(7, 4, 6) == 1 \
			and br.horizontal_delta(7, 4, 4) == -1,
			"HorizontalDelta 抽样：guard∈{6,8}→0 / trail 含6→+1 / 否则-1（A83F）")
	var bridge_actor = NpcMotionRulesScript.NpcMotionState.new()
	bridge_actor.x = 100
	var bridge_step = BohaiBridgeRulesScript.BohaiBridgeStep.new(bridge_actor, 1)
	_check(bridge_actor.direction == 1, "Step 构造 → direction=1（右移）")
	for i in range(31):
		bridge_step.tick()
	_check(not bridge_step.complete and bridge_actor.x == 100, "31 tick 未 commit（9DC6 32tick）")
	bridge_step.tick()
	_check(bridge_step.complete and bridge_actor.x == 101 and bridge_actor.scripted_pixel_offset_x == 0 \
			and bridge_actor.direction == 2, "32 tick → x+1 commit + direction=2")
	var app_b := _make_app(db)
	_check(not BohaiMod.prepare_original_bohai_bridge_talk(app_b, 0x16E), "gate：错 dialogue id → false")
	_check(not BohaiMod.prepare_original_bohai_bridge_talk(app_b, 0x16F), "gate：place=5 非 0x69 → false")
	app_b.state.place = 0x69
	app_b.speaker_id = 0xE6
	_check(not BohaiMod.prepare_original_bohai_bridge_talk(app_b, 0x16F),
			"gate：旗缺失 → push_error（预期 ERROR）+ false")
	var girl = NpcMotionRulesScript.NpcMotionState.new()
	girl.place = 0x69
	girl.slot = br.ACTOR_SLOT
	girl.x = 200  # 200&15=8 → delta=0 分支
	app_b.world_actors.put(0x69, br.ACTOR_SLOT, girl)
	_check(BohaiMod.prepare_original_bohai_bridge_talk(app_b, 0x16F) \
			and app_b.bohai_bridge_phase == BohaiMod.BohaiBridgePhase.BODY \
			and app_b.bohai_bridge_generation == 1,
			"gate：0x16F+0x69+0xE6+visible 旗 → Body（gen 0→1）")
	_check(BohaiMod.is_original_bohai_bridge_owner(app_b, 1) and not BohaiMod.is_original_bohai_bridge_owner(app_b, 2),
			"IsOriginalBohaiBridgeOwner：gen=1 真 / gen=2 假")
	_check(not BohaiMod.prepare_original_bohai_bridge_talk(app_b, 0x16F),
			"重复 Prepare → 已占场景 push_error（预期 ERROR）+ false（状态原地 Body/gen=1）")
	app_b.bohai_bridge_phase = BohaiMod.BohaiBridgePhase.BODY
	app_b.bohai_bridge_body = RefCounted.new()
	var trail: Array = []
	for tx in [40, 41, 42]:
		var tp = GameStateScript.WorldTrailPoint.new()
		tp.x = tx
		trail.append(tp)
	app_b.state.world_trail = trail
	BohaiMod.start_original_bohai_bridge_pass(app_b)
	_check(app_b.state.flag(CampaignFlags.story_bit(8)) \
			and app_b.bohai_bridge_phase == BohaiMod.BohaiBridgePhase.FINAL_KEY \
			and app_b.mode == ScreenMode.WAITING \
			and app_b.bohai_bridge_key_completed.is_valid() and app_b.field_key_wait_completed.is_valid(),
			"A83F delta=0（guard fine-x=8）→ StoryBit8 + FinalKey + 源 D456 挂接")
	var key_calls := [0]
	var key := func() -> void: key_calls[0] += 1
	app_b.bohai_bridge_key_completed = key
	app_b.field_key_wait_completed = key
	BohaiMod.sample_original_bohai_bridge_source_buttons(app_b, 0x80)
	_check(app_b.bohai_bridge_pending_fresh == 0x80, "FinalKey：J(0x80) 新沿 ∈ FieldMask → pending 存档")
	var consumed := BohaiMod.update_original_bohai_bridge_pass(app_b, 1.0 / 60.0)
	_check(consumed and key_calls[0] == 1 and app_b.bohai_bridge_pending_fresh == 0 \
			and not app_b.field_key_wait_completed.is_valid(),
			"tick → pending&held&FieldMask 命中 → keyCompleted() + 源 D456 释放")
	_check(not BohaiMod.update_original_bohai_bridge_pass(app_b, 1.0 / 60.0) \
			or app_b.bohai_bridge_phase != BohaiMod.BohaiBridgePhase.NONE,
			"消费后 Update 不误清场（phase 非 None 或返回 false）")
	BohaiMod.sample_original_bohai_bridge_buttons(app_b, 0)
	_check(app_b.bohai_bridge_phase == BohaiMod.BohaiBridgePhase.NONE and app_b.bohai_bridge_owner == null \
			and app_b.bohai_bridge_generation >= 2,
			"Sample：body≠dialogue 失联 → Cancel（phase None/owner 清/gen++）")

	# ===== S5 水淹（附加流程壳覆盖：throw 门/Body/守卫相位机/取消）=====
	_check(YuanShangStub.to_nes_direction(0) == 0 and YuanShangStub.to_nes_direction(1) == 3 \
			and YuanShangStub.to_nes_direction(2) == 1 and YuanShangStub.to_nes_direction(3) == 2,
			"YuanShang 桩 ToNesDirection 1→3/2→1/3→2/0→0（GameYuanShang17 L12 照抄）")
	var app_f := _make_app(db)
	FloodMod.start_original_flood_plan(app_f)  # place=5 → 预期 push_error
	_check(app_f.flood_phase == FloodMod.FloodPhase.NONE, "水淹：非 0x5C → push_error（预期 ERROR）+ 不启动")
	app_f.state.place = 0x5C
	var flood_actor = NpcMotionRulesScript.NpcMotionState.new()
	app_f.world_actors.put(0x5C, 2, flood_actor)
	FloodMod.start_original_flood_plan(app_f)
	_check(app_f.flood_phase == FloodMod.FloodPhase.BODY and app_f.dialogue != null \
			and app_f.flood_owner == app_f.state,
			"水淹：0x5C+旗 → Body + 0x238 对白面板")
	_tick_panel_to_completion(app_f)
	_check(app_f.flood_phase == FloodMod.FloodPhase.DEPARTING and app_f.world_actors.hide_calls.is_empty() \
			and app_f.source_npc_motion_phase != 0 and app_f.mode == ScreenMode.WAITING,
			"0x238 完成 → Departing → BeginSourceNpcMotion 真身接管（FreshAB 相位）")
	FloodMod.set_original_flood_wait(app_f, FloodMod.FloodPhase.HIDDEN_WAIT, 2)
	FloodMod.update_original_flood_plan(app_f, 2.5 / 60.0)
	_check(app_f.flood_phase == FloodMod.FloodPhase.BODY and app_f.dialogue != null,
			"HiddenWait 2帧 → 0x239 Body")
	_tick_panel_to_completion(app_f)
	_check(app_f.flood_phase == FloodMod.FloodPhase.QUAKE \
			and app_f.audio_player.effect_calls.has(0x13) and app_f.visual_transition_starts == 1 \
			and app_f.transition_music_held,
			"0x239 完成 → Quake → BeginOriginalFieldEarthquake 真身（32 阶段假转场记录=1）")
	var app_h := _make_app(db)
	app_h.state.place = 0x5C
	var flood_actor2 = NpcMotionRulesScript.NpcMotionState.new()
	app_h.world_actors.put(0x5C, 2, flood_actor2)
	app_h.flood_owner = app_h.state
	app_h.flood_campaign = app_h.campaign
	app_h.flood_actors = app_h.world_actors
	app_h.flood_actor = flood_actor2
	app_h.flood_phase = FloodMod.FloodPhase.HELD_AB
	app_h.held_dialogue_buttons = 0xC0
	var updated := FloodMod.update_original_flood_plan(app_h, 1.0 / 60.0)
	_check(updated and app_h.audio_player.effect_calls == [WaitRules.CONFIRMATION_EFFECT] \
			and app_h.flood_phase == FloodMod.FloodPhase.HELD_DELAY and app_h.flood_frames == 10,
			"HeldAB+AB → Effect(0x0A) + HeldDelay 10帧")
	FloodMod.cancel_flood_plan(app_h)
	_check(app_h.flood_phase == FloodMod.FloodPhase.NONE and app_h.flood_owner == null,
			"CancelOriginalFloodPlan → Release（sourceNpcMotionActor in-守护无崩溃）")

	if _fails == 0:
		print("SMOKE RTF2 OK")
		quit(0)
	else:
		printerr("SMOKE RTF2 FAIL (%d)" % _fails)
		quit(1)
