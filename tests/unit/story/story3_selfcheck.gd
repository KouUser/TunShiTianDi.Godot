# 运行：Godot --headless --path <proj> -s res://tests/unit/story/story3_selfcheck.gd
#
# 基线：RomDatabase.Load() + GameState.NewGame(false)，duck 假 app = 本文件内联
#   含本批 32 个分部字段 → 同时验证入口守护 `"x" in app` 双面）。
# 渲染面规避（模块头决策注记）：
#   - GuanZhang 全流程含 BeginVisualTransition/RedrawSourceFieldPrepared（真身渲染
#     捕获需 PixelScreen/RomArt 全栈）→ 测试止于 ApplyOriginalGuanZhangState 的
#     纯状态面 + Cancel/Sample/Update 的 gating 面；键完成回调（含转场）不驱动。
#   - YuanShang 的 RedrawBeforeMotion/RedrawFinal/Complete 三信号在测试端以
#     SignalHandler 包装器代答（等价源 RedrawCompleted 续作；Complete 仅记录，
#     真实 CancelYuanShangScene 随后直接调用断言）；Persist/PresentMotion/HideNpc
#     走模块真身 ConsumeYuanShangSignal。
# 有意 push_error（stderr 出现 ERROR 行属预期）：GuanZhang Start 双 guard、
extends "res://tests/unit/self_check.gd"

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const GameStateScript := preload("res://game/state/game_state.gd")
const PartyTrailScript := preload("res://game/state/party_trail.gd")
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags
const NpcMotionRules := preload("res://game/world/npc_motion_rules.gd")
const WaitRules := preload("res://game/ui/dialogue_wait_rules.gd")
const GZ := preload("res://game/story/game_guan_zhang_departure.gd")
const YS := preload("res://game/story/game_yuan_shang17.gd")
const LB := preload("res://game/story/game_lu_bu_departure.gd")
const Rules := preload("res://game/story/yuan_shang_rules.gd")


## 声明本批 32 分部字段 → 入口守护在此恒 false=字段在场，走真实逻辑）。
# 菜单和对话的回调会引用宿主。由场景树统一释放，避免循环持有整份数据库。
class FakeApp extends Node:
	var database = null
	var state = null
	var campaign = null
	var navigation = null
	var world_view = null
	var world_actors = null
	var party_trail = null
	var audio_player = null
	var art = null
	var battle = null
	var battle_controller = null
	var battle_id: int = -1
	var dialogue = null
	var menu = null
	var mode: int = 0
	var clock: float = 0.0
	var visual_x: float = 0.0
	var visual_y: float = 0.0
	var moving: bool = false
	var movement: float = 0.0
	var walk_frame_accumulator: float = 0.0
	var fresh_dialogue_buttons: int = 0
	var held_dialogue_buttons: int = 0
	var field_key_wait_completed = Callable()
	var transition_music_held: bool = false
	var transition_music: int = 0
	var visual_stages = null
	var visual_before = null
	var visual_after = null
	var visual_background = null
	var visual_completed = null
	var field_talk_caller = null
	var field_talk_caller_retained: bool = false
	var source_npc_motion_actor = null
	var source_npc_motion_completed = Callable()
	var guan_zhang_phase: int = 0
	var guan_zhang_owner = null
	var guan_zhang_campaign = null
	var guan_zhang_actors = null
	var guan_zhang_anchor = null
	var guan_zhang_caller = null
	var guan_zhang_question = null
	var guan_zhang_caller_retained: bool = false
	var guan_zhang_question_retained: bool = false
	var guan_zhang_body = null
	var guan_zhang_reporters: Array = []
	var guan_zhang_reporter_before: Array = []
	var guan_zhang_transition_completed = null
	var guan_zhang_key_completed = null
	var guan_zhang_motion_completed = null
	var guan_zhang_generation: int = 0
	var guan_zhang_pending: int = 0
	var yuan_shang_return_requested: bool = false
	var yuan_shang_victory_context: bool = false
	var yuan_shang_speaker_direction: int = 0
	var yuan_shang_version: int = 0
	var yuan_shang_fresh_pending: int = 0
	var yuan_shang_accumulator: float = 0.0
	var yuan_shang_sequence = null
	var yuan_shang_actor = null
	var lu_bu_departure_final_wait: bool = false
	var lu_bu_departure_generation: int = 0
	var lu_bu_departure_owner = null
	var lu_bu_departure_battle = null
	var lu_bu_departure_controller = null
	var lu_bu_departure_completed = null
	# ── 方法面 ──
	var return_to_world_calls: int = 0

	func return_to_world() -> void:
		mode = ScreenMode.WORLD
		return_to_world_calls += 1


## 部署保持型假 WorldActors：EnterScene 不清场（真实 EnterScene 依 runtime
## 重建部署，假面仅保 GetActor/Actors 身份稳定，供 anchor/reporter 断言）。
class FakeWorldActors extends RefCounted:
	var dict := {}
	var enter_scene_calls: int = 0

	func put(actor) -> void:
		dict[str(actor.place) + ":" + str(actor.slot)] = actor

	func get_actor(place: int, slot: int):
		return dict.get(str(place) + ":" + str(slot), null)

	var actors: Array:
		get:
			return dict.values()

	func enter_scene(_state, _runtime) -> void:
		enter_scene_calls += 1


class FakeWorldView extends RefCounted:
	var actor_window_bounds = null
	var additional_actor_window_bounds = null
	var third_actor_window_bounds = null


class FakeAudio extends RefCounted:
	var current_music: int = 0


class FakeCallback extends RefCounted:
	var kind: int = 0
	var address: int = 0


class FakeDialogue extends RefCounted:
	var id: int = 0
	var callbacks: Array = []


var _db = null


func _make_app() -> FakeApp:
	var app := FakeApp.new()
	root.add_child(app)
	app.database = _db
	app.state = GameStateScript.new_game(false)
	app.audio_player = FakeAudio.new()
	app.world_view = FakeWorldView.new()
	return app


func _party_ids(state) -> Array:
	var ids: Array = []
	for member in state.party:
		ids.append(member.id)
	return ids


func _vacant(state, slot: int):
	for value in state.vacant_slots:
		if value.physical_slot == slot:
			return value
	return null


func _initialize() -> void:
	_db = RomDatabaseScript.load_data()
	_ok(_db != null, "RomDatabase.Load() 成功")

	_ok(Rules.CALLER_TOKEN == 0xA903 and Rules.PLACE == 0x67 and Rules.NPC_SLOT == 4 \
		and Rules.GENERAL_ID == 0x27 and Rules.BATTLE_ID == 0x17 \
		and Rules.HOLD_FRAMES == 32 and Rules.RETURN_BLACK_FRAMES == 22 \
		and Rules.WINDOW_PREPARATION_FRAMES == 6, "Rules 常量表逐值照抄")
	_ok(Rules.is_caller(0x17, 0xA903, 0x67), "IsCaller(17,A903,67)=true")
	_ok(not Rules.is_caller(0x17, 0xA903, 0x66) and not Rules.is_caller(0x18, 0xA903, 0x67),
		"IsCaller 任一分量不符=false")
	_ok(Rules.to_nes_direction(0) == 0 and Rules.to_nes_direction(1) == 3 \
		and Rules.to_nes_direction(2) == 1 and Rules.to_nes_direction(3) == 2,
		"ToNesDirection {0,3,1,2}")
	_ok(Rules.dialogue_wait(null, WaitRules.DialogueWait.AUTOMATIC) == 4,
		"DialogueWait(null,fallback)=fallback")
	var fd := FakeDialogue.new()
	fd.id = 0x17B
	var cb := FakeCallback.new()
	cb.kind = 0xF9
	cb.address = 0xA903
	fd.callbacks = [cb]
	_ok(Rules.dialogue_wait(fd, 0) == WaitRules.DialogueWait.FRESH_AB,
		"DialogueWait(17B,F9/A903)=FreshAB")
	var cb2 := FakeCallback.new()
	cb2.kind = 0xF9
	cb2.address = 0xA904
	fd.callbacks = [cb2]
	_ok(Rules.dialogue_wait(fd, 0) == 0, "DialogueWait 回调地址不匹配=fallback")
	_ok(YS.YuanShangScenePhase == YS.YuanShangSequence.YuanShangScenePhase,
		"Phase 枚举内外逐值一致")
	_ok(YS.YuanShangSceneSignal == YS.YuanShangSequence.YuanShangSceneSignal,
		"Signal 枚举内外逐值一致")

	# ════ 1) GuanZhang：AF77-AFCA 离队状态面 + vacantSlots + 归队回填 ════
	var app := _make_app()
	var state = app.state
	state.place = 0x24
	var base_ids := _party_ids(state)
	_ok(base_ids.size() == 3 and base_ids.has(0xA8) and base_ids.has(0xA9) and base_ids.has(0xAA) \
		and state.formation == [0xA8, 0xA9, 0xAA], "基线 party={A8,A9,AA} formation=[A8,A9,AA]")
	var recruit = state.recruit(0xD5, _db)
	_ok(bool(recruit[0]) and state.member(0xD5) != null, "Recruit(0xD5) 成功入队")
	var kong_ming = state.member(0xD5)
	kong_ming.soldiers = 0
	kong_ming.zero_soldier_alive = false
	state.strategist_id = 0xD5
	var a8 = state.member(0xA8)
	var a8_maximum: int = a8.maximum_soldiers
	_ok(a8_maximum > 5, "A8 maximumSoldiers>5（复生断言前提）")
	a8.soldiers = 5
	var a9 = state.member(0xA9)
	a9.inventory = [0x01]
	a9.add_item(0x01)
	# 全队取得过青龙偃月刀，关羽未穿戴。
	a9.add_item(0x2A9)
	a9.weapon = 0x40
	# AA（slot1）先人工离队 → 篡改空槽 → Apply 内命中 legacy 手动归一分支。
	_ok(state.detach_physical_slot(1, true), "AA 人工离队（slot1 空槽生成）")
	var storage1 = _vacant(state, 1)
	_ok(storage1 != null, "slot1 空槽在场")
	storage1.inventory = []
	var count_before: int = state.equipment_bag.count(0x41)
	state.give_item(0x41)
	storage1.weapon = 0x42
	# 预置将被清除/翻转的旗标。
	state.set_flag(((0x6700 + 0x65) << 8) | 0x80, true)
	state.set_flag(0x6780 + 0x65, true)
	state.set_flag(SiegeRules.ownership_flag(0x28), true)
	var base29: bool = state.flag(SiegeRules.ownership_flag(0x29))  # NewGame 基线动态捕获
	# 假部署：0x24 slot0=anchor、slot1..3=报信兵。
	var actors := FakeWorldActors.new()
	for s in range(4):
		var act = NpcMotionRules.NpcMotionState.new()
		act.place = 0x24
		act.slot = s
		act.x = 400 + s
		act.y = 290
		act.previous_x = act.x
		act.previous_y = act.y
		actors.put(act)
	app.world_actors = actors
	app.party_trail = PartyTrailScript.new()
	app.mode = ScreenMode.WORLD
	GZ.apply_original_guan_zhang_state(app)
	_ok(state.x == 488 and state.y == 295 and state.direction == 0,
		"AF77：x=488 y=295 direction=0")
	_ok(state.flag(CampaignFlags.story_bit(0x12)), "StoryBit(0x12)=true")
	_ok(state.flag(CampaignFlags.place_changed(0x65)) and state.flag(CampaignFlags.place_entered(0x65)),
		"WriteOriginalGuanZhangCity(0x65)：Changed+Entered=true")
	_ok(not state.flag(((0x6700 + 0x65) << 8) | 0x80) and not state.flag(0x6780 + 0x65),
		"WriteOriginalGuanZhangCity(0x65)：位图与 0x6780+65 清除")
	_ok(not state.flag(SiegeRules.ownership_flag(0x28)) \
		and state.flag(SiegeRules.ownership_flag(0x29)) == (not base29),
		"DEC00/DEC01 归属旗标非幂等翻转（28→0、29→!baseline）")
	var after_ids := _party_ids(state)
	_ok(after_ids.size() == 2 and after_ids.has(0xA8) and after_ids.has(0xD5),
		"离队后 party={A8,D5}（A9/AA 走 DetachPhysicalSlot）")
	_ok(not state.formation.has(0xA9) and not state.formation.has(0xAA), "formation 移除 A9/AA")
	var storage0 = _vacant(state, 0)
	_ok(storage0 != null and storage0.inventory == [1] and storage0.quantity(1) == 2 and state.equipment_bag.has(0x40) \
		and storage0.weapon == 0, "A9 离队保留道具数量和卸下的装备")
	_ok(a9.inventory == [] and a9.weapon == 0x40, "A9 背包所有权移交（member 清空、本体装备保留）")
	_ok(storage1.inventory.is_empty() and state.equipment_bag.count(0x41) == count_before + 1 and state.equipment_bag.count(0x42) == 1 \
		and storage1.weapon == 0, "空槽装备回到装备袋")
	_ok(kong_ming.soldiers == kong_ming.maximum_soldiers and not kong_ming.zero_soldier_alive,
		"孔明智未死者复生 soldiers=maximum")
	_ok(state.strategist_id == -1, "军师=0xD5 死亡链 → strategistId=-1")
	_ok(a8.soldiers == a8_maximum, "RestoreLivingPartySoldiers：A8 5→maximum")
	_ok(app.visual_x == float(488 * 16) and not app.moving, "visualX=488*16、moving=false")
	_ok(app.party_trail.owner == state, "partyTrail.Reset(state,true) 挂接")
	_ok(actors.enter_scene_calls == 1, "worldActors.EnterScene 恰 1 次")
	_ok(app.guan_zhang_anchor == actors.get_actor(0x24, 0) and app.guan_zhang_reporters.size() == 3 \
		and app.guan_zhang_reporter_before.size() == 3 and app.guan_zhang_reporter_before[0].x == 401,
		"anchor+3 报信兵快照（before[0].x=401）")
	# 归队回填：OccupySlot 消费 A9 空槽。
	_ok(state.occupy_slot(0xA9, 0, 100, 100), "归队：OccupySlot(A9,slot0) 成功")
	_ok(_vacant(state, 0) == null and _vacant(state, 1) != null, "空槽0消费、空槽1保留")
	var a9_back = state.member(0xA9)
	_ok(a9_back != null and a9_back.inventory == [1] and a9_back.quantity(1) == 2 and a9_back.equipment_bag.has(0x40) \
		and a9_back.equipment_bag.count(0x2A9) == 1 and a9_back.weapon == 0, "归队保留手动换下的青龙偃月刀，普通装备按剧情卸下")
	# Sample/Update/Cancel gating 面（不触渲染）。
	app.guan_zhang_owner = state
	app.guan_zhang_campaign = null
	app.guan_zhang_actors = actors
	app.guan_zhang_anchor = actors.get_actor(0x24, 0)
	app.guan_zhang_phase = GZ.GuanZhangPhase.FINAL_KEY
	app.mode = ScreenMode.WAITING
	app.fresh_dialogue_buttons = 0x40
	app.held_dialogue_buttons = 0x40
	GZ.sample_original_guan_zhang_buttons(app)
	_ok(app.guan_zhang_pending == 0x40, "FinalKey pending=(0|B)&B&CF=0x40")
	app.held_dialogue_buttons = 0
	GZ.sample_original_guan_zhang_buttons(app)
	_ok(app.guan_zhang_pending == 0, "held=0 → pending=0")
	app.held_dialogue_buttons = 0x40
	var body := RefCounted.new()
	var intruder := RefCounted.new()
	app.guan_zhang_body = body
	app.dialogue = intruder  # 非本分部对白 → Sample 触发 Cancel
	GZ.sample_original_guan_zhang_buttons(app)
	_ok(app.guan_zhang_phase == GZ.GuanZhangPhase.NONE and app.guan_zhang_generation == 1,
		"对白劫持 → Sample Cancel（phase=None、generation++）")
	_ok(app.dialogue == intruder, "Cancel：非本分部 dialogue 不清空（ownBody=false）")
	_ok(GZ.update_original_guan_zhang_departure(app, 1.0 / 60.0) == false, "None 相位 Update=false")
	# Start guard（两例，有意 push_error）。
	var app4 := _make_app()
	GZ.start_original_guan_zhang_departure(app4)  # place!=0x24 → push_error
	_ok(app4.guan_zhang_owner == null and app4.guan_zhang_generation == 0,
		"Start guard：place!=0x24 零副作用（stderr ERROR 预期）")
	app4.state.place = 0x24
	app4.battle = RefCounted.new()
	GZ.start_original_guan_zhang_departure(app4)  # battle!=null → push_error
	_ok(app4.guan_zhang_owner == null, "Start guard：battle!=null 零副作用（stderr ERROR 预期）")
	# Cancel 回滚面：报信兵还原 + mode/callable 复位。
	var app5 := _make_app()
	var state5 = app5.state
	state5.place = 0x24
	var actors5 := FakeWorldActors.new()
	for s in range(4):
		var act = NpcMotionRules.NpcMotionState.new()
		act.place = 0x24
		act.slot = s
		act.x = 500 + s
		act.y = 300
		act.previous_x = act.x
		act.previous_y = act.y
		actors5.put(act)
	app5.world_actors = actors5
	app5.guan_zhang_owner = state5
	app5.guan_zhang_actors = actors5
	app5.guan_zhang_anchor = actors5.get_actor(0x24, 0)
	var reporter = actors5.get_actor(0x24, 2)
	var before = reporter.script_snapshot()
	app5.guan_zhang_reporters = [reporter]
	app5.guan_zhang_reporter_before = [before]
	reporter.x = 999
	reporter.screen_position_override = true
	reporter.scripted = true
	var key := func() -> void: pass  # GDScript lambda 即 Callable
	app5.guan_zhang_key_completed = key
	app5.field_key_wait_completed = key
	app5.guan_zhang_phase = GZ.GuanZhangPhase.FINAL_KEY
	app5.mode = ScreenMode.WAITING
	GZ.cancel_guan_zhang_departure(app5)
	_ok(reporter.x == 502 and not reporter.screen_position_override and not reporter.scripted,
		"Cancel：报信兵 from-snapshot 还原")
	_ok(app5.field_key_wait_completed == Callable() and app5.guan_zhang_key_completed == null,
		"Cancel：fieldKeyWaitCompleted→Callable()、keyCompleted→null")
	_ok(app5.mode == ScreenMode.WORLD and app5.guan_zhang_generation == 1 \
		and app5.guan_zhang_phase == GZ.GuanZhangPhase.NONE,
		"Cancel：Waiting→World、generation++、Release")
	_ok(GZ.is_guan_zhang_ui_visible(app5) == false, "Release 后 IsOriginalGuanZhangUiVisible=false")

	# ════ 2) YuanShang：A903 序列三段 flag 变化 + 步行 + Cancel ════
	var app2 := _make_app()
	var st2 = app2.state
	st2.place = 0x67
	app2.world_actors = FakeWorldActors.new()
	app2.party_trail = PartyTrailScript.new()
	app2.yuan_shang_victory_context = true
	app2.dialogue = RefCounted.new()
	YS.start_story_battle(app2, Rules.BATTLE_ID, Rules.CALLER_TOKEN)  # 无部署 speaker → push_error
	_ok(not app2.yuan_shang_return_requested and app2.yuan_shang_version == 0,
		"StartStoryBattle caller 路径缺部署 speaker → guard 零副作用（stderr ERROR 预期）")
	var y_actor = NpcMotionRules.NpcMotionState.new()
	y_actor.place = 0x67
	y_actor.slot = 4
	y_actor.x = st2.x
	y_actor.y = 20
	y_actor.previous_x = y_actor.x
	y_actor.previous_y = y_actor.y
	y_actor.visible = true
	y_actor.direction = 2
	y_actor.animation_counter = 3
	app2.world_actors.put(y_actor)
	st2.set_flag(CampaignFlags.general_available(0x27), true)
	app2.visual_x = float(st2.x * 16)
	app2.yuan_shang_victory_context = true
	YS.start_yuan_shang_departure(app2)
	var seq = app2.yuan_shang_sequence
	_ok(seq != null and app2.yuan_shang_actor == y_actor and app2.mode == ScreenMode.DIALOGUE,
		"StartYuanShangDeparture：序列挂接、mode=Dialogue")
	_ok(y_actor.visibility_override == 1, "缓存 actor visibilityOverride=1 强制显形")
	_ok(seq.motion.screen_x == 128, "起步 screenX=(PixelX-visualX+128)&255=128")
	_ok(seq.motion.screen_y == YS._round(ViewportRules.tile_y_to_pixel_y(20) + 112.0 \
		+ float(WorldVisualRules.SPRITE_Y_OFFSET)) - 1, "起步 screenY 与 _Round 公式一致")
	_ok(seq.phase == YS.YuanShangScenePhase.HOLD and seq.frames == 0, "初相位 Hold frames=0")
	# 信号包装器（见文件头渲染规避说明）。
	var complete_seen := [false]
	seq.signal_handler = func(emitted_signal: int) -> void:
		if emitted_signal == YS.YuanShangSceneSignal.REDRAW_BEFORE_MOTION \
			or emitted_signal == YS.YuanShangSceneSignal.REDRAW_FINAL:
			app2.mode = ScreenMode.WAITING
			app2.yuan_shang_sequence.redraw_completed()
		elif emitted_signal == YS.YuanShangSceneSignal.COMPLETE:
			complete_seen[0] = true
		else:
			YS.consume_yuan_shang_signal(app2, emitted_signal)
	# ① Hold 32 帧 → PersistVictory。
	_ok(YS.update_yuan_shang_scene(app2, 1.0 / 60.0), "Update 接管（sequence!=null）")
	for i in range(30):
		YS.update_yuan_shang_scene(app2, 1.0 / 60.0)
	_ok(seq.phase == YS.YuanShangScenePhase.HOLD, "31 tick 后仍 Hold")
	YS.update_yuan_shang_scene(app2, 1.0 / 60.0)  # 第 32 tick → DepartureKey + Persist
	_ok(seq.phase == YS.YuanShangScenePhase.DEPARTURE_KEY, "Hold 32 帧 → DepartureKey")
	_ok(not st2.flag(CampaignFlags.general_available(0x27)) and st2.flag(0x632700) and st2.flag(0x676704),
		"flag段①PersistVictory：GeneralAvailable(27)清、632700/676704 置位")
	# Hold 期按键沿不得滞留：fresh 在 Hold 采样清零，DepartureKey 无 fresh 不推进。
	app2.fresh_dialogue_buttons = WaitRules.AB_MASK
	YS.update_yuan_shang_scene(app2, 1.0 / 60.0)  # 采样点 phase==DepartureKey → fresh 保留？——
	# 上一行进入时 phase 已是 DepartureKey：freshPending|=0xC0 → 该 tick 消费 → Redraw。
	_ok(seq.phase == YS.YuanShangScenePhase.MOVING and y_actor.screen_position_override \
		and y_actor.screen_x == seq.motion.presented_x and y_actor.screen_y == seq.motion.presented_y + 1 \
		and y_actor.previous_x == y_actor.x and y_actor.visible,
		"DepartureKey ABMask → Redraw→Moving→PresentMotion 真身落位（screenY=PresentedY+1）")
	_ok(app2.mode == ScreenMode.WAITING, "PresentMotion 后 mode=Waiting")
	# 步行：至 FinalKey（HideNpc ②段）。
	var guard := 0
	while seq.phase != YS.YuanShangScenePhase.FINAL_KEY and guard < 400:
		YS.update_yuan_shang_scene(app2, 1.0 / 60.0)
		guard += 1
	_ok(seq.phase == YS.YuanShangScenePhase.FINAL_KEY and seq.motion.complete,
		"步行 %d tick 后 Complete→FinalKey" % (guard + 2))
	_ok(st2.flag(CampaignFlags.npc_consumed(0x67, 4)) and not y_actor.visible \
		and y_actor.visibility_override == 0 and (y_actor.flags & 0x80) == 0,
		"flag段②HideNpc：NpcConsumed(67,4)=true、显隐位清、visibility=0")
	# FinalKey 只认 FieldMask；无 fresh 不推进。
	app2.fresh_dialogue_buttons = 0
	YS.update_yuan_shang_scene(app2, 1.0 / 60.0)
	_ok(seq.phase == YS.YuanShangScenePhase.FINAL_KEY, "FinalKey 无 fresh 不推进")
	YS.update_yuan_shang_scene(app2, 1.0 / 60.0)
	_ok(seq.phase == YS.YuanShangScenePhase.FINAL_KEY, "FinalKey fresh=0 持续等待")
	app2.fresh_dialogue_buttons = WaitRules.FIELD_MASK
	YS.update_yuan_shang_scene(app2, 1.0 / 60.0)  # BeforeFinalRedraw
	YS.update_yuan_shang_scene(app2, 1.0 / 60.0)  # FinalRedraw → 代答 → AfterFinalRedraw
	_ok(seq.phase == YS.YuanShangScenePhase.AFTER_FINAL_REDRAW, "FieldMask → Before→Final(代答)→After")
	YS.update_yuan_shang_scene(app2, 1.0 / 60.0)  # Complete
	_ok(seq.phase == YS.YuanShangScenePhase.COMPLETE and complete_seen[0], "After→Complete 信号发出")
	# ③ Cancel 段：真实 CancelYuanShangScene。
	var version_before: int = app2.yuan_shang_version
	YS.cancel_yuan_shang_scene(app2)
	_ok(app2.yuan_shang_version == version_before + 1 and app2.yuan_shang_sequence == null \
		and app2.yuan_shang_actor == null and not app2.yuan_shang_victory_context,
		"flag段③Cancel：version++、sequence/actor 复位")
	_ok(y_actor.visibility_override == -1 and not y_actor.screen_position_override \
		and not y_actor.scripted and not y_actor.visible,
		"Cancel：actor 还原（NpcConsumed → visible 重导出 false）")
	_ok(not YS.update_yuan_shang_scene(app2, 1.0 / 60.0), "Cancel 后 Update 释放接管=false")
	# accumulator 钳位证据：新序列 dt=100 → 0.25*60=15 tick。
	YS.start_yuan_shang_departure(app2)
	app2.dialogue = RefCounted.new()
	# StartYuanShangDeparture 重入前 Cancel 已清 victoryContext → guard 拒绝。
	_ok(app2.yuan_shang_sequence == null, "Cancel 后 victoryContext=false → 重启 guard 拒绝（stderr ERROR 预期）")
	st2.set_flag(CampaignFlags.npc_consumed(0x67, 4), false)
	y_actor.visible = true
	app2.yuan_shang_victory_context = true
	YS.start_yuan_shang_departure(app2)
	seq = app2.yuan_shang_sequence
	seq.signal_handler = func(emitted_signal: int) -> void: pass
	YS.update_yuan_shang_scene(app2, 100.0)
	_ok(seq.phase == YS.YuanShangScenePhase.HOLD and seq.frames == 15 \
		and app2.yuan_shang_accumulator < 1.0, "dt=100 钳 0.25 → 恰 15 tick（acc<1）")
	YS.cancel_yuan_shang_scene(app2)
	# Motion 单元：滞后一步 + 边界终点。
	var motion := YS.YuanShangMotion.new(50, 10, 3, 4, 2, 9, 50)
	_ok(motion.screen_x == 3 and motion.pixel_steps == 0 and motion.presented_direction == 2,
		"Motion 初始：sx&255、PixelSteps=0、首现保留原朝向")
	motion.tick()
	_ok(motion.presented_direction == 2 and motion.presented_x == 3 and motion.screen_x == 5,
		"Tick1：present 旧值（first）后 +2")
	motion.tick()
	_ok(motion.presented_direction == 3, "Tick2：first 消费后 present=3")
	for i in range(9):
		motion.tick()
	_ok(motion.world_x == 51, "第 9 tick 终点判定通过 → WorldX+1")
	guard = 0
	while not motion.complete and guard < 500:
		motion.tick()
		guard += 1
	_ok(motion.world_x == 59 and motion.complete, "越界 playerX+8 → Complete（WorldX=59）")
	_ok(motion.pixel_steps == motion.completed_pixel_ticks, "Complete 后 PixelSteps 去滞后")

	# ════ 3) LuBu：0EAEFE-AF64 gate ════
	var app3 := _make_app()
	var st3 = app3.state
	var completed_calls := [0]
	var completed := func() -> void: completed_calls[0] += 1
	var general_available_before: bool = st3.flag(CampaignFlags.general_available(0xC0))
	# A：battleId!=0x48。
	app3.battle_id = 0x47
	st3.reserve.append(0xBC)
	_ok(not LB.try_start_original_lu_bu_departure(app3, completed), "gateA：battleId=47 → false")
	_ok(app3.lu_bu_departure_generation == 0 and not st3.flag(0x63C080), "gateA 零副作用")
	# B：battleId=48 但未拥吕布。
	var app6 := _make_app()
	app6.battle_id = 0x48
	_ok(not LB.try_start_original_lu_bu_departure(app6, completed), "gateB：未 OwnsCharacter(BC) → false")
	app3.battle_id = 0x48
	_ok(st3.owns_character(0xBC), "reserve 拥吕布 → OwnsCharacter=true")
	_ok(not LB.try_start_original_lu_bu_departure(app3, completed),
		"gateC：battle 上下文缺 → 决策 3 早退 false（stderr ERROR 预期）")
	_ok(not st3.flag(0x63C080) \
		and st3.flag(CampaignFlags.general_available(0xC0)) == general_available_before \
		and app3.lu_bu_departure_generation == 0, "gateC 状态副作用零发生（guard 先于副作用）")
	# Owns/Update/Cancel 纯逻辑面（不依赖 game_battle）。
	var battle_dummy := RefCounted.new()
	var controller_dummy := RefCounted.new()
	app3.battle = battle_dummy
	app3.battle_controller = controller_dummy
	app3.lu_bu_departure_final_wait = true
	app3.lu_bu_departure_owner = st3
	app3.lu_bu_departure_battle = battle_dummy
	app3.lu_bu_departure_controller = controller_dummy
	app3.lu_bu_departure_completed = completed
	_ok(LB.owns_original_lu_bu_departure(app3), "Owns：state/battle/controller/48 全配")
	_ok(LB.update_original_lu_bu_departure(app3), "finalWait 无 fresh → true（接管不消费）")
	_ok(completed_calls[0] == 0, "无 fresh 不触发 completed")
	app3.fresh_dialogue_buttons = WaitRules.FIELD_MASK
	_ok(LB.update_original_lu_bu_departure(app3), "FieldMask fresh → 消费并 true")
	_ok(completed_calls[0] == 1 and app3.lu_bu_departure_completed == null \
		and not app3.lu_bu_departure_final_wait and app3.lu_bu_departure_generation == 1,
		"消费序：completed 恰 1 次 → Cancel 全复位 → generation++")
	app3.lu_bu_departure_final_wait = true
	app3.lu_bu_departure_owner = RefCounted.new()  # 失配 owner
	app3.lu_bu_departure_battle = app3.lu_bu_departure_owner
	app3.lu_bu_departure_controller = app3.lu_bu_departure_owner
	_ok(not LB.update_original_lu_bu_departure(app3), "失配 → Cancel + false")
	_ok(app3.lu_bu_departure_generation == 2 and app3.lu_bu_departure_owner == null,
		"失配 Cancel：generation++、字段清空")
	# battleId 未声明宿主（真实 GameApplication 现态）：`in app` 守护 → -1 →
	# gateA 自然覆盖（FakeApp.battleId 初值 -1 即同构路径，gateA/B 已证）。

	if _fails == 0:
		print("SMOKE RTG2 OK")
		quit(0)
	else:
		printerr("SMOKE RTG2 FAILS=", _fails)
		quit(1)
