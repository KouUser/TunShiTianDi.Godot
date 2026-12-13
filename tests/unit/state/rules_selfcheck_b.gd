## 用法: Godot --headless --path <proj> -s res://tests/unit/state/rules_selfcheck_b.gd
## 交叉验证（RandomRules 链 / Gait 链 / GetPose / AdvanceResponse 链 / Compact 等），
## USER ERROR 行，不影响退出码。失败退出码 1。
extends SceneTree

const BridgeRules := preload("res://game/story/bohai_bridge_rules.gd")
const CourtRules := preload("res://game/story/court_notice_rules.gd")
const DialogueWaitRules := preload("res://game/ui/dialogue_wait_rules.gd")
const FieldInputRules := preload("res://game/world/field_input_rules.gd")
const LuoGateRules := preload("res://game/story/luo_gate_rules.gd")
const OpeningRules := preload("res://game/title/opening_rules.gd")
const NightAmbushRules := preload("res://game/story/night_ambush_rules.gd")
const PartyDeploymentRules := preload("res://game/battle/party_deployment_rules.gd")
const RandomRules := preload("res://game/state/random_rules.gd")
const SimaCounterspell := preload("res://game/battle/sima_battle_rules.gd")
const SurrenderRules := preload("res://game/battle/surrender_rules.gd")
const TextSpeedRules := preload("res://game/ui/text_speed_rules.gd")
const WindowSuppressRules := preload("res://game/ui/window_suppression_rules.gd")
const RandomShim := preload("res://game/state/random_rules.gd")

var _fails := 0


static func _zeros(n: int) -> Array:
	var a := []
	a.resize(n)
	a.fill(0)
	return a


static func _repeat7(v: int) -> Array:
	var a := []
	a.resize(7)
	a.fill(v)
	return a


func _initialize():
	_run()
	if _fails == 0:
		print("SMOKE B OK")
	else:
		print("SMOKE B FAILURES=", _fails)
	quit(1 if _fails > 0 else 0)


func _check(cond: bool, label: String) -> void:
	if not cond:
		_fails += 1
		print("  FAIL: ", label)


class FakeMotionState extends RefCounted:
	var visible := true
	var moving := false
	var scripted_pixel_offset_x := 0
	var direction := 0
	var x := 10
	var y := 20
	var previous_x := 10
	var previous_y := 20
	var flags := 0
	var progress_frames := 0
	var scripted := false
	var scripted_frames := 0
	var animation_counter := 0

	func script_snapshot():
		var s := FakeMotionState.new()
		s.visible = visible
		s.moving = moving
		s.scripted_pixel_offset_x = scripted_pixel_offset_x
		s.direction = direction
		s.x = x
		s.y = y
		s.previous_x = previous_x
		s.previous_y = previous_y
		s.flags = flags
		s.progress_frames = progress_frames
		s.scripted = scripted
		s.scripted_frames = scripted_frames
		s.animation_counter = animation_counter
		return s


## PartyDeploymentRules 测试用的成员替身。
class FakeMember extends RefCounted:
	var soldiers := 0
	var alive := true
	var zero_soldier_alive := false


class FakeVacant extends RefCounted:
	var march_soldiers := 0


## GameState.Flag/SetFlag 的鸭子类型替身。
class FakeFlagState extends RefCounted:
	var party := []
	var vacant_slots := []
	var flags := {}

	func flag(key: int) -> bool:
		return bool(flags.get(key, false))

	func set_flag(key: int, value: bool) -> void:
		flags[key] = value

	func is_alive(member) -> bool:
		return member.alive


func _run() -> void:
	print("== TunShiTianDi core-B rules self-check ==")

	# ————————— RandomRules（RNG 命脉，期望=Python 逐行转写链）—————————
	var state := 0
	var expects := [
		[5, 218826501], [135, -1819243897], [72, 1448332360], [41, -1204523735],
		[25, 1772469529], [17, -1042422511], [13, -302384883], [11, 50791179],
		[10, -1903261686], [138, 1414679434],
	]
	for pair in expects:
		var r := RandomRules.advance(state)
		state = r[1]
		_check(r[0] == pair[0] and state == pair[1],
				"Advance seed0 链 ret=%d state=%d" % [r[0], state])
	_check(state & 255 == 138, "packed 低字节 == 本轮 AC(a)")
	state = -1
	for pair in [[132, 201983620], [199, 319818439], [104, 370379880]]:
		var r2 := RandomRules.advance(state)
		state = r2[1]
		_check(r2[0] == pair[0] and state == pair[1],
				"Advance seed-1 链 ret=%d state=%d" % [r2[0], state])
	state = 0x7ACD9F21
	var chain := []
	for i in range(8):
		var r3 := RandomRules.advance(state)
		state = r3[1]
		chain.append(r3[0])
	_check(chain == [149, 207, 108, 59, 34, 22, 144, 77] and state == -911794867,
			"Advance seed0x7ACD9F21 前8项+终态")
	_check(RandomShim.advance(0) == RandomRules.advance(0), "转发壳 == 真实 Advance")

	var legacy: int = DialogueWaitRules.DialogueWait.LEGACY
	var ffb: int = DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON
	var fab: int = DialogueWaitRules.DialogueWait.FRESH_AB
	var had: int = DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY
	var auto: int = DialogueWaitRules.DialogueWait.AUTOMATIC
	_check(DialogueWaitRules.FIELD_MASK == 0xCF and DialogueWaitRules.AB_MASK == 0xC0
			and DialogueWaitRules.CONFIRMATION_FRAMES == 10
			and DialogueWaitRules.CONFIRMATION_EFFECT == 0x0A, "DialogueWait 常量 0xCF/0xC0/10/0x0A")
	_check(DialogueWaitRules.accepts(legacy, true, 0x40, 0x00)
			and DialogueWaitRules.accepts(legacy, false, 0xC0, 0x00), "Accepts Legacy 用 held")
	_check(not DialogueWaitRules.accepts(legacy, true, 0x30, 0xC0), "Accepts Legacy held 无 A/B 位")
	_check(DialogueWaitRules.accepts(ffb, true, 0x00, 0x0F) and not DialogueWaitRules.accepts(ffb, true, 0x00, 0x10),
			"Accepts FFB 方向位通过 / Start(0x10) 被 0xCF 掩掉")
	_check(not DialogueWaitRules.accepts(ffb, true, 0x00, 0x30), "Accepts FFB fresh0x30 被 0xCF 掩掉")
	_check(DialogueWaitRules.accepts(ffb, false, 0x80, 0x00) and not DialogueWaitRules.accepts(ffb, false, 0x00, 0xFF),
			"Accepts FFB 非末页用 held")
	_check(DialogueWaitRules.accepts(fab, true, 0x00, 0x40) and not DialogueWaitRules.accepts(fab, true, 0x00, 0x30),
			"Accepts FAB 末页 fresh&0xC0")
	_check(not DialogueWaitRules.accepts(had, true, 0x00, 0xC0) and DialogueWaitRules.accepts(had, true, 0x40, 0x00),
			"Accepts HeldABWithDelay 恒用 held")
	_check(not DialogueWaitRules.accepts(auto, true, 0x00, 0xFF) and not DialogueWaitRules.accepts(auto, false, 0x00, 0xFF),
			"Accepts Automatic 恒 false")
	_check(not DialogueWaitRules.delays(legacy, false) and not DialogueWaitRules.delays(legacy, true),
			"Delays Legacy 恒 false")
	_check(DialogueWaitRules.delays(ffb, false) and not DialogueWaitRules.delays(ffb, true)
			and DialogueWaitRules.delays(auto, false) and not DialogueWaitRules.delays(auto, true),
			"Delays 非末页 true / 末页 false")
	_check(DialogueWaitRules.delays(had, true) and DialogueWaitRules.delays(had, false),
			"Delays HeldABWithDelay 恒 true")

	# ————————— FieldInputRules（FC 掩码 + E5E4 表）—————————
	_check(FieldInputRules.RIGHT == 1 and FieldInputRules.LEFT == 2
			and FieldInputRules.DOWN == 4 and FieldInputRules.UP == 8,
			"FC 掩码 Right=1 Left=2 Down=4 Up=8")
	var table := [-1, 1, 3, -1, 2, 2, 2, -1, 0, 0, 0, -1, -1, -1, -1, -1]
	var table_ok := true
	for h in range(16):
		if FieldInputRules.direction(h) != table[h]:
			table_ok = false
	_check(table_ok, "Direction E5E4 全 16 项")
	_check(FieldInputRules.direction(0xF8) == 0 and FieldInputRules.direction(16) == -1,
			"Direction 高4位忽略 / 无键=-1")
	_check(FieldInputRules.new_buttons(0b0101, 0b0111) == 2
			and FieldInputRules.new_buttons(0xF, 0xF) == 0
			and FieldInputRules.new_buttons(0, 0xF) == 0xF
			and FieldInputRules.new_buttons(0, 0xF0) == 0,
			"NewButtons 边沿&15")

	# ————————— CourtNoticeRules —————————
	_check(CourtRules.town_for_room(0x03) == 0x7E and CourtRules.town_for_room(0x0A) == 0x6F
			and CourtRules.town_for_room(0x0C) == 0x6A and CourtRules.town_for_room(0x15) == 0x66
			and CourtRules.town_for_room(0x1D) == 0x64 and CourtRules.town_for_room(0x24) == 0x5D
			and CourtRules.town_for_room(0x27) == 0x57 and CourtRules.town_for_room(0x35) == 0x51
			and CourtRules.town_for_room(0x04) == -1, "TownForRoom 8 项+未映射-1")
	_check(CourtRules.is_court_town(0x7E) and CourtRules.is_court_town(0x51) and not CourtRules.is_court_town(0x05),
			"IsCourtTown")
	var p_a = CourtRules.project(2, 0x64, 0x64, 0x64, 0, false, false, 0x55, true)
	_check(p_a.visible and p_a.dialogue_id == 0x55 and p_a.one_time_line and p_a.name_table_index == -1
			and p_a.current_town_after_load == 0x64, "Project pending==parent 早退保留原值")
	var p_b = CourtRules.project(2, 0x64, 0x64, 0, 0, false, false, 0x55, true)
	_check(p_b.visible and p_b.dialogue_id == 0x289 and not p_b.one_time_line
			and p_b.name_table_index == -1 and p_b.current_town_after_load == 0x64,
			"Project 章节表 phase2+caoPi0 → 0x289")
	var p_c = CourtRules.project(2, 0x64, 0x64, 0x6F, 0, false, false, 0x55, true)
	_check(p_c.dialogue_id == 0x0CF and p_c.name_table_index == 0x6F and p_c.current_town_after_load == 0x6F
			and not p_c.one_time_line, "Project pending≠0 → 0x0CF/改名表")
	_check(CourtRules.project(4, 0x64, 0x64, 0, 1, true, false, 0, false).dialogue_id == 0x2A2
			and CourtRules.project(4, 0x64, 0x64, 0, 1, false, true, 0, false).dialogue_id == 0x2A4
			and CourtRules.project(4, 0x64, 0x64, 0, 1, false, false, 0, false).dialogue_id == 0x28A,
			"Project phase4 剧情4/5/章节表[4]")
	_check(CourtRules.project(0, 0x64, 0x64, 0, 0, false, false, 0, false).dialogue_id == 0x288,
			"Project 章节表 index=1 → 0x288")
	var p_g = CourtRules.project(1, 0x64, 0x64, 0, 0, false, false, 0x55, true)
	_check(not p_g.visible and p_g.dialogue_id == 0x55 and p_g.one_time_line, "Project phase1 不可见原样")
	var c_a = CourtRules.project_call(1, 0x64, 0x64, 0, true)
	_check(c_a.first_dialogue == 0x078 and c_a.current_town_after_call == 0x64 and c_a.name_table_index == -1
			and not c_a.requires_arrival_fade, "ProjectCall phase1 0x078")
	_check(CourtRules.project_call(2, 0x64, 0x64, 0, true).first_dialogue == 0x319
			and CourtRules.project_call(2, 0x64, 0x64, 0, false).first_dialogue == 0x079,
			"ProjectCall story12 0x319 / 同城 0x079")
	var c_d = CourtRules.project_call(2, 0x64, 0x66, 0x5D, false)
	_check(c_d.first_dialogue == 0x0CE and c_d.current_town_after_call == 0x5D and c_d.name_table_index == 0x5D
			and not c_d.requires_arrival_fade, "ProjectCall pending 改城 0x0CE")
	var c_e = CourtRules.project_call(2, 0x51, 0x66, 0, false)
	_check(c_e.first_dialogue == 0x075 and c_e.current_town_after_call == 0x51 and c_e.requires_arrival_fade,
			"ProjectCall 朝廷城 0x075+fade")
	_check(CourtRules.project_call(2, 0x05, 0x64, 0, false).first_dialogue == 0x07A,
			"ProjectCall 其余 0x07A")

	# ————————— BohaiBridgeRules —————————
	_check(BridgeRules.PLACE == 0x69 and BridgeRules.ACTOR_SLOT == 6
			and BridgeRules.SOURCE_ACTOR == 9 and BridgeRules.MOVEMENT_FRAMES == 32,
			"Bohai 常量 0x69/6/9/32")
	_check(BridgeRules.horizontal_delta(6, 0, 0) == 0 and BridgeRules.horizontal_delta(8, 6, 6) == 0
			and BridgeRules.horizontal_delta(5, 6, 0) == 1 and BridgeRules.horizontal_delta(5, 0, 6) == 1
			and BridgeRules.horizontal_delta(5, 0, 0) == -1,
			"HorizontalDelta 6/8→0, 邻6→1, 否则-1")
	var actor = FakeMotionState.new()
	var step_r = BridgeRules.BohaiBridgeStep.new(actor, 1)
	_check(actor.direction == 1 and step_r.delta == 1, "Step ctor direction=+1→1")
	step_r.tick()
	_check(actor.scripted_pixel_offset_x == 1 and actor.x == 10, "Step tick1 offset=1")
	step_r.tick()
	_check(actor.scripted_pixel_offset_x == 1, "Step tick2 offset=(3/2)=1")
	for i in range(29):
		step_r.tick()
	_check(step_r.ticks == 31 and actor.scripted_pixel_offset_x == 16 and not step_r.complete,
			"Step tick31 offset=16 未完")
	step_r.tick()
	_check(step_r.complete and step_r.ticks == 32 and actor.x == 11 and actor.previous_x == 11
			and actor.scripted_pixel_offset_x == 0 and actor.direction == 2,
			"Step tick32 提交 x+1 dir=2 offset=0")
	step_r.tick()
	_check(step_r.ticks == 32, "Step 完成后 Tick 空转")
	var actor2 = FakeMotionState.new()
	var step_l = BridgeRules.BohaiBridgeStep.new(actor2, -1)
	_check(actor2.direction == 3, "Step ctor direction=-1→3")
	for i in range(5):
		step_l.tick()
	step_l.cancel()
	_check(actor2.x == 10 and actor2.previous_x == 10 and actor2.scripted_pixel_offset_x == 0
			and actor2.direction == 0 and not step_l.complete,
			"Step Cancel 还原快照（含 before.direction=0）")
	for i in range(32):
		step_l.tick()
	_check(actor2.x == 9 and actor2.direction == 2 and step_l.complete, "Step -1 提交 x-1")

	# ————————— LuoGateRules —————————
	_check(LuoGateRules.DOOR_X == 196 and LuoGateRules.DOOR_Y == 710
			and LuoGateRules.REQUIRED_PUSHES == 6 and LuoGateRules.UP_BUTTON == 8,
			"LuoGate 常量 196/710/6/8")
	var pc := 0
	var mv := 0
	var opened_at := -1
	for press in range(6):
		var st = LuoGateRules.step(pc, false, 196, 710, 8, mv)
		pc = st.push_count
		mv = st.map_variant9
		if st.opened:
			opened_at = press + 1
	_check(opened_at == 6 and pc == 0 and mv == 1, "LuoGate 6 次 Up → 开门清计数 variant+1")
	_check(not LuoGateRules.step(255, false, 196, 710, 8, 7).opened and LuoGateRules.step(255, false, 196, 710, 8, 7).push_count == 0
			, "LuoGate 255+1 回绕 0 不开门")
	_check(LuoGateRules.step(5, true, 196, 710, 8, 0).push_count == 5
			and LuoGateRules.step(5, false, 195, 710, 8, 0).push_count == 5
			and LuoGateRules.step(5, false, 196, 710, 2, 0).push_count == 5,
			"LuoGate 已开/错位/非Up 不计数")
	_check(LuoGateRules.on_guard_deployment(5, true) == 5 and LuoGateRules.on_guard_deployment(5, false) == 0
			and LuoGateRules.on_guard_deployment(300, true) == 44,
			"OnGuardDeployment 保留/清零/收口")

	# ————————— OpeningRules —————————
	_check(OpeningRules.MOVEMENT_TICKS == 162 and OpeningRules.FIRST_HERO_FRAME == 5
			and OpeningRules.HERO_END_FRAME == 216 and OpeningRules.FIRST_OATH_FRAME == 221
			and OpeningRules.TOTAL_FRAMES == 226,
			"Opening 帧常量 162/5/216/221/226")
	_check(OpeningRules.phase_at(0) == OpeningRules.OpeningPhase.BLACK
			and OpeningRules.phase_at(4) == OpeningRules.OpeningPhase.BLACK
			and OpeningRules.phase_at(5) == OpeningRules.OpeningPhase.HEROES
			and OpeningRules.phase_at(215) == OpeningRules.OpeningPhase.HEROES
			and OpeningRules.phase_at(216) == OpeningRules.OpeningPhase.BLACK
			and OpeningRules.phase_at(220) == OpeningRules.OpeningPhase.BLACK
			and OpeningRules.phase_at(221) == OpeningRules.OpeningPhase.OATH
			and OpeningRules.phase_at(226) == OpeningRules.OpeningPhase.OATH,
			"PhaseAt 边界 5/216/221")
	var gaits := []
	for b in range(13):
		gaits.append(OpeningRules.gait_after_oam_build(b))
	_check(gaits == [5, 6, 11, 12, 17, 18, 23, 24, 29, 30, 128, 129, 134],
			"Gait build0..12（Python 参考链）")
	_check(OpeningRules.gait_after_oam_build(-1) == 0
			and OpeningRules.gait_after_oam_build(161) == 147
			and OpeningRules.gait_after_oam_build(200) == 147,
			"Gait 负→0 / 钳制 161")
	_check(OpeningRules.get_pose(5, 0) == [true, 128, 50, 2, 0, false]
			and OpeningRules.get_pose(6, 1) == [true, 33, 145, 1, 0, false]
			and OpeningRules.get_pose(6, 2) == [true, 223, 145, 3, 0, true]
			and OpeningRules.get_pose(7, 1) == [true, 34, 145, 1, 0, false]
			and OpeningRules.get_pose(10, 0) == [true, 128, 52, 2, 0, false]
			and OpeningRules.get_pose(15, 2) == [true, 218, 145, 3, 1, true]
			and OpeningRules.get_pose(215, 0) == [true, 128, 130, 2, 1, false],
			"GetPose 采样7点（step=build/2+1, y=49+step, anim=gait>>7）")
	_check(OpeningRules.get_pose(0, 0) == [false, 0, 0, 0, 0, false]
			and OpeningRules.get_pose(216, 0) == [false, 0, 0, 0, 0, false],
			"GetPose 非 Heroes 期失败数组")

	# ————————— NightAmbushRules —————————
	_check(NightAmbushRules.PLACE == 0x1D and NightAmbushRules.NPC_SLOT == 5
			and NightAmbushRules.BATTLE == 0x1B and NightAmbushRules.VICTORY_DIALOGUE == 0x1A3
			and NightAmbushRules.MAP_REDRAW_FRAMES == 31 and NightAmbushRules.FADE_STEP_FRAMES == 5
			and NightAmbushRules.FIRST_BLACK_WAIT == 255 and NightAmbushRules.SECOND_BLACK_WAIT == 45
			and NightAmbushRules.EFFECT == 2 and NightAmbushRules.EFFECT_REPEATS == 3
			and NightAmbushRules.EFFECT_WAIT == 20 and NightAmbushRules.WINDOW_PREPARATION_FRAMES == 6
			and NightAmbushRules.SCRIPTED_STEP_FRAMES == 32,
			"NightAmbush 常量（含 MapRedrawFrames 经 stub=31）")
	_check(NightAmbushRules.quarter_soldiers(8) == 2 and NightAmbushRules.quarter_soldiers(3) == 0
			and NightAmbushRules.quarter_soldiers(0) == 0
			and NightAmbushRules.quarter_soldiers(-4) == 1073741823
			and NightAmbushRules.quarter_soldiers(256) == 64,
			"QuarterSoldiers uint32>>2（-4→0x3FFFFFFF）")
	var ambush_state = FakeFlagState.new()
	var m1 = FakeMember.new()
	m1.soldiers = 7
	var m2 = FakeMember.new()
	m2.soldiers = 1
	m2.alive = false
	var m3 = FakeMember.new()
	m3.soldiers = 3
	ambush_state.party = [m1, m2, m3]
	var v1 = FakeVacant.new()
	v1.march_soldiers = 9
	ambush_state.vacant_slots = [v1]
	NightAmbushRules.quarter_physical_slots(ambush_state)
	_check(m1.soldiers == 1 and m2.soldiers == 0 and not m2.zero_soldier_alive
			and m3.soldiers == 0 and m3.zero_soldier_alive and v1.march_soldiers == 2,
			"QuarterPhysicalSlots 1/4+zeroSoldierAlive（死兵置0不算存活0）")
	var city = FakeFlagState.new()
	NightAmbushRules.increment_city_byte(city, 0x1D)
	_check(city.flag(0x671D) and not city.flag((0x671D << 8) | 2), "CityByte 0→1（bit0）")
	NightAmbushRules.increment_city_byte(city, 0x1D)
	_check(not city.flag(0x671D) and city.flag((0x671D << 8) | 2), "CityByte 1→2（bit1）")
	NightAmbushRules.increment_city_byte(city, 0x1D)
	_check(city.flag(0x671D) and city.flag((0x671D << 8) | 2), "CityByte 2→3（bit0|bit1）")
	var city_ff = FakeFlagState.new()
	city_ff.flags[0x671D] = true
	var bit := 2
	while bit <= 0x80:
		city_ff.flags[(0x671D << 8) | bit] = true
		bit <<= 1
	NightAmbushRules.increment_city_byte(city_ff, 0x1D)
	var all_cleared := not city_ff.flag(0x671D)
	bit = 2
	while bit <= 0x80:
		all_cleared = all_cleared and not city_ff.flag((0x671D << 8) | bit)
		bit <<= 1
	_check(all_cleared, "CityByte 0xFF+1 回绕全清")

	# ————————— PartyDeploymentRules —————————
	_check(PartyDeploymentRules.PARTY_SLOTS == 7 and PartyDeploymentRules.BATTLE_SLOTS == 5
			and PartyDeploymentRules.MAP_ACTORS == 3
			and PartyDeploymentRules.NORMAL_ALIVE_STATUS == 0x80
			and PartyDeploymentRules.STRATEGIST_ALIVE_STATUS == 0xC0,
			"PartyDeployment 常量 7/5/3/0x80/0xC0")
	_check(PartyDeploymentRules.battle_physical_slots([0, 1, 2, 3, 4, 5, 6], _repeat7(0x80)) == [0, 1, 2, 3, 4],
			"BattlePhysicalSlots 全存活取前5")
	_check(PartyDeploymentRules.battle_physical_slots([6, -1, -1, -1, -1, -1, -1],
			[0, 0, 0, 0, 0, 0, 0xC0]) == [6], "BattlePhysicalSlots 军师回退（6..0 找 C0）")
	_check(PartyDeploymentRules.battle_physical_slots([0, 1, 2, 3, 4, 5, 6],
			[0x80, 0x80, 0x80, 0x80, 0x80, 0xC0, 0x80]) == [0, 1, 2, 3, 4],
			"BattlePhysicalSlots 满5时不加军师")
	_check(PartyDeploymentRules.battle_physical_slots([1, -1, -1, -1, -1, -1, 3],
			[0, 0x80, 0, 0, 0, 0, 0xC0]) == [1, 6], "BattlePhysicalSlots 普通1+军师6")
	_check(PartyDeploymentRules.map_physical_slots([0, 1, 2, 3, 4, 5, 6], _repeat7(0x80)) == [0, 1, 2],
			"MapPhysicalSlots 前三存活")
	_check(PartyDeploymentRules.map_physical_slots([0, 0x80, 1, 2, 3, 4, 5], _repeat7(0x80)) == [0],
			"MapPhysicalSlots slot≥0x80 break")
	_check(PartyDeploymentRules.map_physical_slots([0, 1, 2, 3, 4, 5, 6],
			[0x80, 0x00, 0x80, 0x80, 0x80, 0, 0]) == [0, 2, 3],
			"MapPhysicalSlots 死者跳过不 break")
	_check(PartyDeploymentRules.map_physical_slots([7, 0, 1, 2, 3, 4, 5], _repeat7(0x80)) == [0, 1, 2],
			"MapPhysicalSlots slot≥7(<0x80) 跳过继续")

	# ————————— SimaCounterspell —————————
	var sima = SimaCounterspell.new()
	var seq := [8, 8, 4, 4, 2, 1, 8, 4]
	var waiting: int = SimaCounterspell.SimaInputResult.WAITING
	var succeeded: int = SimaCounterspell.SimaInputResult.SUCCEEDED
	var timed_out: int = SimaCounterspell.SimaInputResult.TIMED_OUT
	var last_result := waiting
	for key in seq:
		last_result = sima.tick(key)
	_check(sima.matched == 8 and sima.frames == 8 and last_result == waiting,
			"Sima 完整8键后本帧仍 Waiting（完成判定在下帧前）")
	_check(sima.tick(0) == succeeded and sima.tick(4) == succeeded,
			"Sima 下一帧判 Succeeded 且粘滞")
	var sima2 = SimaCounterspell.new()
	for key in seq.slice(0, 7):
		sima2.tick(key)
	for i in range(247):
		sima2.tick(0)
	_check(sima2.frames == 254 and sima2.tick(4) == waiting, "Sima 第8键于帧255输入 → Waiting")
	_check(sima2.tick(0) == succeeded and sima2.frames == 256, "Sima 帧256 先判完成 → Succeeded")
	var sima3 = SimaCounterspell.new()
	for key in seq.slice(0, 7):
		sima3.tick(key)
	for i in range(248):
		sima3.tick(0)
	_check(sima3.frames == 255 and sima3.tick(4) == timed_out, "Sima 第8键迟至帧256 → TimedOut")
	var sima4 = SimaCounterspell.new()
	_check(sima4.tick(8) == waiting and sima4.tick(2) == waiting and sima4.matched == 0
			and sima4.tick(8) == waiting and sima4.matched == 1,
			"Sima 错键 Matched 归0 重配")
	var sima5 = SimaCounterspell.new()
	var t := waiting
	for i in range(255):
		t = sima5.tick(0)
	_check(t == waiting and sima5.tick(0) == timed_out and sima5.frames == 256,
			"Sima 256 帧空按 → TimedOut")

	# ————————— SurrenderRules —————————
	_check(SurrenderRules.CANDIDATE_SLOTS == 5 and SurrenderRules.PHYSICAL_SLOTS == 7
			and SurrenderRules.ITEMS_PER_PHYSICAL_SLOT == 8 and SurrenderRules.PHYSICAL_INVENTORY_BYTES == 56
			and SurrenderRules.FIRST_INVENTORY_ADDRESS == 0x6100 and SurrenderRules.LAST_INVENTORY_ADDRESS == 0x6137
			and SurrenderRules.HORSE_ITEM == 0x2C and SurrenderRules.RELEASED_STATE == 0x90
			and SurrenderRules.MAXIMUM24_BIT_VALUE == 0xFFFFFF, "Surrender 物理常量")
	_check(SurrenderRules.CAPTURED_DIALOGUE == 0x068 and SurrenderRules.FREE_DIALOGUE == 0x2A0
			and SurrenderRules.NOT_ENOUGH_GOLD_DIALOGUE == 0x06F and SurrenderRules.NO_HORSE_DIALOGUE == 0x070,
			"Surrender 对话常量")
	_check(SurrenderRules.has_surrender_phase(0x85) and not SurrenderRules.has_surrender_phase(0x05),
			"HasSurrenderPhase bit7")
	_check(SurrenderRules.receive_choice(0, false) and not SurrenderRules.receive_choice(0, true)
			and not SurrenderRules.receive_choice(1, false), "ReceiveChoice id0+进位清")
	_check(SurrenderRules.eligible(8, 0x90) and not SurrenderRules.eligible(8, 0x98)
			and not SurrenderRules.eligible(7, 0x00), "Eligible ≥8 且 ≠0x98")
	var states256 := _zeros(256)
	_check(SurrenderRules.next_candidate_index([1, 7, 8, 0, 0], states256, 0) == 2
			and SurrenderRules.next_candidate_index([1, 7, 8, 0, 0], states256, 2) == 2
			and SurrenderRules.next_candidate_index([1, 7, 8, 0, 0], states256, 3) == -1
			and SurrenderRules.next_candidate_index([1, 7, 8, 0, 0], states256, 5) == -1,
			"NextCandidateIndex 命中/起点/无候选")
	states256[8] = 0x98
	_check(SurrenderRules.next_candidate_index([1, 7, 8, 0, 0], states256, 0) == -1,
			"NextCandidateIndex 0x98 不可募")
	states256[8] = 0
	states256[7] = 0x90
	_check(SurrenderRules.next_candidate_index([1, 7, 8, 0, 0], states256, 1) == 2
			and SurrenderRules.next_candidate_index([1, 7, 8, 0, 0], states256, 2) == 2,
			"NextCandidateIndex id<8 恒不合格（起点1跳到2）")
	_check(SurrenderRules.advance_accumulator(200, 100) == 44 and SurrenderRules.advance_accumulator(255, 1) == 0,
			"AdvanceAccumulator (a+b)&255")
	var ac_state := 0x11223344
	var ac_expects := [[2, 287454054], [2, 287454088], [2, 287454122],
		[3, 287454156], [3, 287454190], [0, 287453968]]
	for pair in ac_expects:
		var rr := SurrenderRules.advance_response(ac_state)
		ac_state = rr[1]
		_check(rr[0] == pair[0] and ac_state == pair[1],
				"AdvanceResponse 链 demand=%d state=%d" % [rr[0], ac_state])
	_check(SurrenderRules.advance_response(-16777216) == [0, -16777216],
			"AdvanceResponse 高位符号态 AC=0 保持")
	var refuses: int = SurrenderRules.SurrenderDemand.REFUSES
	var free: int = SurrenderRules.SurrenderDemand.FREE
	var gold: int = SurrenderRules.SurrenderDemand.GOLD
	var horse: int = SurrenderRules.SurrenderDemand.HORSE
	_check(SurrenderRules.classify_demand(0x00) == refuses and SurrenderRules.classify_demand(0x02) == refuses
			and SurrenderRules.classify_demand(0x03) == free and SurrenderRules.classify_demand(0x05) == free
			and SurrenderRules.classify_demand(0x06) == gold and SurrenderRules.classify_demand(0x0B) == gold
			and SurrenderRules.classify_demand(0x0C) == horse and SurrenderRules.classify_demand(0xFF) == horse,
			"ClassifyDemand 阈值 3/6/12")
	_check(SurrenderRules.demand_dialogue(refuses) == 0x06C and SurrenderRules.demand_dialogue(free) == 0x2A0
			and SurrenderRules.demand_dialogue(gold) == 0x06A and SurrenderRules.demand_dialogue(horse) == 0x06B,
			"DemandDialogue 映射")
	_check(SurrenderRules.gold_demand(3, 200, 150) == 1800 and SurrenderRules.gold_demand(2, 10, 20) == 80
			and SurrenderRules.gold_demand(0, 255, 255) == 0, "GoldDemand ch^2*max(stat)")
	_check(SurrenderRules.try_pay_gold(100, 120) == [false, 100]
			and SurrenderRules.try_pay_gold(120, 100) == [true, 20]
			and SurrenderRules.try_pay_gold(0, 0) == [true, 0], "TryPayGold [ok,remaining]")
	var inv := _zeros(56)
	inv[55] = 0x2C
	_check(SurrenderRules.find_horse_offset(inv) == 55, "FindHorseOffset 命中55")
	inv[55] = 0
	inv[0] = 0x2C
	_check(SurrenderRules.find_horse_offset(inv) == 0, "FindHorseOffset 命中0")
	_check(SurrenderRules.find_horse_offset(_zeros(56)) == -1, "FindHorseOffset 无→-1")
	var inv2 := _zeros(56)
	inv2[3] = 0x2C
	inv2[40] = 0x2C
	_check(SurrenderRules.find_horse_offset(inv2) == 40, "FindHorseOffset 降序取最后")
	var bag_a := [0, 1, 2, 0, 3, 0, 0, 0] + _zeros(48)
	SurrenderRules.compact_physical_inventory56(bag_a)
	_check(bag_a.slice(0, 8) == [1, 2, 3, 0, 0, 0, 0, 0], "Compact 单袋压实")
	var bag_b := [5, 0, 4, 0, 0, 7, 0, 0] + _zeros(48)
	SurrenderRules.compact_physical_inventory56(bag_b)
	_check(bag_b.slice(0, 8) == [5, 4, 0, 7, 0, 0, 0, 0], "Compact 非稳定：单趟留洞")
	var bag_c := [1, 2, 3, 4, 5, 6, 7, 8, 0, 9, 10, 11, 12, 13, 14, 15] + _zeros(40)
	SurrenderRules.compact_physical_inventory56(bag_c)
	_check(bag_c.slice(0, 16) == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0],
			"Compact 袋间独立")

	# ————————— TextSpeedRules —————————
	_check(TextSpeedRules.DEFAULT_RAW == 2 and TextSpeedRules.RECORD_QUESTION_FB_EXTRA_FRAMES == 3,
			"TextSpeed 常量 2/3")
	_check(TextSpeedRules.validate_raw(0) == 0 and TextSpeedRules.validate_raw(2) == 2
			and TextSpeedRules.validate_raw(4) == 4, "ValidateRaw 0/2/4 原样")
	_check(TextSpeedRules.from_selection(0) == 0 and TextSpeedRules.from_selection(1) == 2
			and TextSpeedRules.from_selection(2) == 4, "FromSelection sel*2")
	_check(TextSpeedRules.glyph_frames(0, 8) == 1 and TextSpeedRules.glyph_frames(2, 8) == 3
			and TextSpeedRules.glyph_frames(4, 8) == 5 and TextSpeedRules.glyph_frames(0, 8, true) == 3
			and TextSpeedRules.glyph_frames(2, 12) == 6 and TextSpeedRules.glyph_frames(4, 16, true) == 14,
			"GlyphFrames tiles=(px+7)/8 再 *(raw+1+blank*2)")

	# ————————— WindowSuppressionRules —————————
	_check(WindowSuppressRules.suppresses(0, 2, 0, 2, 16, 16, 0)
			and not WindowSuppressRules.suppresses(0, 2, 0, 2, 16, 16, 1)
			and not WindowSuppressRules.suppresses(1, 2, 0, 2, 16, 16, 0)
			and not WindowSuppressRules.suppresses(16, 2, 0, 2, 16, 16, 0)
			and WindowSuppressRules.suppresses(16, 2, 0, 2, 32, 16, 0)
			and WindowSuppressRules.suppresses(0, 17, 0, 2, 16, 32, 1)
			and WindowSuppressRules.suppresses(0, 1, 0, 2, 16, 16, 1)
			and not WindowSuppressRules.suppresses(-1, 2, 0, 2, 16, 16, 0)
			and not WindowSuppressRules.suppresses(0, 18, 0, 2, 16, 32, 1)
			and WindowSuppressRules.suppresses(256, 2, 0, 2, 16, 16, 0),
			"Suppresses 网格/place 奇偶/越界/&255 回绕")

	_check(TextSpeedRules.validate_raw(3) == -1 and TextSpeedRules.from_selection(3) == -1
			and TextSpeedRules.glyph_frames(1, 8) == 0 and TextSpeedRules.glyph_frames(2, 0) == 0,
			"TextSpeed 非法输入哨兵")
	_check(SurrenderRules.demand_dialogue(99) == -1, "DemandDialogue 非法 demand 哨兵")
	_check(SurrenderRules.next_candidate_index([1, 2], _zeros(256), 0) == -1
			and SurrenderRules.next_candidate_index([1, 2, 3, 4, 5], _zeros(8), 0) == -1
			and SurrenderRules.next_candidate_index([1, 2, 3, 4, 5], _zeros(256), 6) == -1
			and SurrenderRules.next_candidate_index([1, 2, 300, 4, 5], _zeros(256), 0) == -1,
			"Surrender 校验失败哨兵")
	_check(PartyDeploymentRules.battle_physical_slots([0, 1], _repeat7(0x80)) == []
			and PartyDeploymentRules.map_physical_slots(null, _repeat7(0x80)) == [],
			"PartyDeployment 表不足/空 哨兵")

	print("== core-B self-check done ==")
