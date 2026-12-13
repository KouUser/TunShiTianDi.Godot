extends SceneTree

const TRANSITIONS := preload("res://game/rendering/game_transitions.gd")
const OPENING := preload("res://game/title/game_opening.gd")
const ENDING := preload("res://game/ending/game_ending.gd")
const FIELD_REDRAW := preload("res://game/world/game_field_redraw.gd")
const RECOVERY := preload("res://game/story/game_special_recovery.gd")

var failures: int = 0
var checks: int = 0


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("  FAIL: " + label)


func _check_eq(actual, expected, label: String) -> void:
	checks += 1
	if actual != expected:
		failures += 1
		print("  FAIL: " + label + " (expected " + str(expected) + ", got " + str(actual) + ")")


func _check_approx(actual: float, expected: float, label: String) -> void:
	checks += 1
	if not is_equal_approx(actual, expected):
		failures += 1
		print("  FAIL: " + label + " (expected " + str(expected) + ", got " + str(actual) + ")")


# ============ 假 app（鸭子面，字段/方法与 GameApplication.gd 转发面对齐） ============

class FakeUi extends RefCounted:
	var last_window_appearance: Callable = Callable()


class FakeAudio extends RefCounted:
	var current_music: int = 0x22
	var tracks: Array = []
	var stops: int = 0
	var effects: Array = []
	var restarts: Array = []
	func track(id: int) -> void: tracks.append(id)
	func stop_music() -> void: stops += 1
	func effect(id: int) -> void: effects.append(id)
	func restart_track(id: int) -> void: restarts.append(id)


class FakeDb extends RefCounted:
	var has_reference_ending_tail: bool = true
	var translation_sha256: String = ""
	func character(_id: int): return null
	func dialogue(_id: int) -> int: return 0


class FakeWorldView extends RefCounted:
	var actor_window_bounds = null
	var additional_actor_window_bounds = null
	var third_actor_window_bounds = null
	var field_dialogue_window_bounds = null
	var field_dialogue_portrait_bounds = null
	var draw_calls: int = 0
	func draw(_screen, _state, _vx: float, _vy: float, _clock: float, _step: float,
			_moving: bool = false, _actors: bool = true, _map: bool = true,
			_fill: bool = false) -> void:
		draw_calls += 1


class FakeTitleWindow extends RefCounted:
	var kind: int = 0
	var start_frame: int = 0
	var end_frame: int = 0


class FakeTitleRequest extends RefCounted:
	var frame: int = 0
	var id: int = 0


class FakeTitleData extends RefCounted:
	var loop_start_frame: int = 100
	var loop_end_frame: int = 200
	var title_wait_start_frame: int = 150
	var input_windows: Array = []
	var music_requests: Array = []


class FakeTitleView extends RefCounted:
	var data = null


class Counter extends RefCounted:
	var n: int = 0


class FakeApp extends RefCounted:
	# —— 核心回路字段 ——
	var mode: int = 1  # ScreenMode.World
	var state = null
	var database = null
	var art = null
	var audio_player: FakeAudio = FakeAudio.new()
	var menu = null
	var dialogue = null
	var transition_scene: TransitionScene
	var world_view: FakeWorldView = FakeWorldView.new()
	var visual_x: float = 0.0
	var visual_y: float = 0.0
	var clock: float = 0.0
	var movement: float = 0.0
	var moving: bool = false
	var fresh_dialogue_buttons: int = 0
	# —— 转场缓冲 ——
	var capture_world_background_only: bool = false
	var visual_stages = null
	var visual_before = null
	var visual_after = null
	var visual_background = null
	var visual_stage_index: int = 0
	var visual_stage_frame: int = 0
	var visual_frame_accumulator: float = 0.0
	var visual_completed: Callable = Callable()
	var displayed_fade_snapshot = null
	var displayed_black_snapshot = null
	var transition_music_held: bool = false
	var transition_music: int = -1
	var transition_camera_x: int = 0
	var transition_camera_y: int = 0
	var redraw_before_background = null
	var redraw_after_background = null
	var redraw_before_actors = null
	var redraw_after_actors = null
	# —— 开场/标题 ——
	var title_view = null
	var title_clock = null
	var title_accumulator: float = 0.0
	var title_start_pressed: bool = false
	var title_music: int = -1
	var new_game_opening_frame: int = 0
	var new_game_opening_accumulator: float = 0.0
	var opening_oath_scene: bool = false
	# —— 结局 ——
	var ending_active: bool = false
	var ending_data = null
	var ending_frame: int = 0
	var ending_stage_index: int = 0
	var ending_stage_frame: int = 0
	var ending_scene_index: int = -1
	var ending_music: int = 0
	var ending_accumulator: float = 0.0
	var ending_render_state = null
	var ending_prelude_dialogue = null
	var ending_prelude_menu = null
	var ending_logo_card = null
	var ending_poses = null
	var ending_uses_tilemap: bool = false
	var ending_actors: Array = []
	var ending_stage_entries: Array = []
	var statistics_back: Callable = Callable()
	var battle = null
	var battle_controller = null
	var battle_menu_active: bool = false
	var story_queue: Array = []
	var story_actions_completed: Callable = Callable()
	var ui_overlay_start: int = 0
	# —— 场键等待 ——
	var field_key_wait_completed: Callable = Callable()
	# —— 计数/记录 ——
	var render_calls: int = 0
	var return_to_world_calls: int = 0
	var show_records_calls: int = 0
	var pump_calls: int = 0
	var queued: Array = []
	var recalc_calls: int = 0
	var reset_visuals_args: Array = []
	var cancel_search_calls: int = 0
	var cancel_flags: Dictionary = {}
	var completed_calls: int = 0

	func begin_visual_transition(stages: Array, completed: Callable) -> void:
		visual_stages = stages
		visual_completed = completed
		mode = ScreenMode.TRANSITION
	func uses_battle_backdrop() -> bool: return false
	var shows_field_overview: bool = false
	func uses_extended_world() -> bool: return false
	func presented_field_dialogue(): return null
	func return_to_world() -> void:
		return_to_world_calls += 1
		mode = 1
	func show_records() -> void:
		show_records_calls += 1
		mode = 2
	func pump_actions() -> void: pump_calls += 1
	func queue_actions(actions: Array) -> void:
		queued.append(actions)
		mode = 1
	func recalculate_strategy_capacity() -> void: recalc_calls += 1
	func reset_world_visuals(full: bool) -> void: reset_visuals_args.append(full)
	func cancel_search() -> void: cancel_search_calls += 1
	func on_completed() -> void: completed_calls += 1
	func on_key_done() -> void: completed_calls += 1
	func cancel_field_talk() -> void: cancel_flags["fieldTalk"] = true
	func cancel_source_npc_motion() -> void: cancel_flags["npcMotion"] = true
	func cancel_flood_plan() -> void: cancel_flags["flood"] = true
	func cancel_field_quake() -> void: cancel_flags["quake"] = true
	func cancel_guan_zhang_departure() -> void: cancel_flags["guanZhang"] = true
	func cancel_lu_bu_departure() -> void: cancel_flags["luBu"] = true
	func cancel_records() -> void: cancel_flags["records"] = true
	func cancel_bohai_bridge_pass() -> void: cancel_flags["bohai"] = true
	func is_kong_ming_ui_visible() -> bool: return false
	func is_zhou_cang_ui_visible() -> bool: return false
	func is_guan_zhang_ui_visible() -> bool: return false
	func is_shop_ui_visible() -> bool: return false
	func is_field_talk_ui_visible() -> bool: return false
	func is_flood_ui_visible() -> bool: return false
	func is_field_quake_ui_visible() -> bool: return false
	var source_npc_motion_keeps_windows: bool = false
	func apply_kong_ming_window_bounds() -> void: pass
	func apply_zhou_cang_window_bounds() -> void: pass
	func apply_guan_zhang_window_bounds() -> void: pass
	func apply_shop_window_bounds() -> void: pass
	func apply_field_talk_window_bounds() -> void: pass
	func apply_flood_window_bounds() -> void: pass
	func apply_field_quake_window_bounds() -> void: pass


func _make_app() -> FakeApp:
	var app := FakeApp.new()
	return app


func _initialize() -> void:
	_run.call_deferred()


var live: GameApplication

func _run() -> void:
	live = load("res://game/main/main.tscn").instantiate()
	root.add_child(live)
	live.set_process(false)
	live.begin_new_game()
	live.return_to_world()
	print("== RTD flow selfcheck ==")
	_t1_fade_tables()
	_t2_advance_monotonic()
	_t3_pipeline_black_and_fade()
	_t4_redraw_stage_table()
	live.free()
	_t5_encounter_rules()
	_t6_source_countdown()
	_t7_title_clock()
	_t8_title_flow()
	_t9_new_game_opening()
	_t10_ending_chain()
	_t11_sima_recovery()
	_t12_field_key_wait()
	_t13_ending_data_invariants()
	print("checks=" + str(checks) + " failures=" + str(failures))
	print("SMOKE RTD " + ("OK" if failures == 0 else "FAILED failures=" + str(failures)))
	quit(0 if failures == 0 else 1)


## T1：AddScreenFade 段表 + ScreenFade 曲线手抄样本（3 点精确值）。
func _t1_fade_tables() -> void:
	print("T1 fade tables")
	var app := _make_app()
	var out: Array = []
	TRANSITIONS.add_screen_fade(app, out, true, false)
	_check_eq(out.size(), 4, "T1 fadeout stage count")
	var offsets: Array = []
	for s in out:
		offsets.append(s.source_palette_offset)
	_check_eq(offsets, [16, 32, 48, 64], "T1 fadeout palette offsets (byte-exact)")
	for i in 4:
		_check_eq(out[i].frames, 3, "T1 fadeout stage %d frames" % i)
		_check_eq(out[i].after, false, "T1 fadeout stage %d after" % i)
		_check_eq(out[i].fade.start_frame, -3 * i, "T1 fadeout stage %d startFrame" % i)
		_check_eq(out[i].fade.duration, 12, "T1 fadeout duration")
		_check_eq(out[i].fade.fading_out, true, "T1 fadeout fadingOut")
	# 手抄样本（源 ScreenFade.BrightnessAt = Mathf.SmoothStep）：
	# 段 s 首帧 t=(5s)/20：s=0→1.0；s=1→1-s(0.25)=0.84375；s=2→1-s(0.5)=0.5；s=3→0.15625
	_check_approx(out[0].fade.brightness_at(0.0), 1.0, "T1 fadeout brightness @0")
	_check_approx(out[1].fade.brightness_at(0.0), 0.84375, "T1 fadeout brightness @5")
	_check_approx(out[2].fade.brightness_at(0.0), 0.5, "T1 fadeout brightness @10")
	_check_approx(out[3].fade.brightness_at(0.0), 0.15625, "T1 fadeout brightness @15")
	var fin: Array = []
	TRANSITIONS.add_screen_fade(app, fin, false, true)
	var foffsets: Array = []
	for s in fin:
		foffsets.append(s.source_palette_offset)
	_check_eq(foffsets, [48, 32, 16, 0], "T1 fadein palette offsets (byte-exact)")
	for s in fin:
		_check_eq(s.after, true, "T1 fadein after")
		_check_eq(s.fade.fading_out, false, "T1 fadein fadingOut")
	_check_approx(fin[0].fade.brightness_at(0.0), 0.0, "T1 fadein brightness @0")
	_check_approx(fin[1].fade.brightness_at(0.0), 0.15625, "T1 fadein brightness @5")
	_check_approx(fin[2].fade.brightness_at(0.0), 0.5, "T1 fadein brightness @10")
	# attract 变体（stageFrames=10）
	var attract: Array = []
	TRANSITIONS.add_screen_fade(app, attract, true, false, 10)
	_check_eq(attract.size(), 4, "T1 attract count")
	var aoffsets: Array = []
	for s in attract:
		aoffsets.append(s.source_palette_offset)
	_check_eq(aoffsets, [16, 32, 48, 64], "T1 attract offsets")
	for i in 4:
		_check_eq(attract[i].frames, 10, "T1 attract frames@10")
		_check_eq(attract[i].fade.start_frame, -10 * i, "T1 attract startFrame@10")
		_check_eq(attract[i].fade.duration, 40, "T1 attract duration@10")
	# updateEveryFrame 变体
	var every: Array = []
	var enter_box := Counter.new()
	var enter := func() -> void: enter_box.n += 1
	TRANSITIONS.add_screen_fade(app, every, false, true, 5, enter, true)
	_check_eq(every.size(), 20, "T1 updateEveryFrame count")
	for s in every:
		_check_eq(s.frames, 1, "T1 updateEveryFrame interval")
		_check(s.enter.is_valid(), "T1 updateEveryFrame enter attached")


## T2：转场推进帧 0→N 单调（场景转场段形：4×3 淡出 + 3 黑 + 4×3 淡入 = 27 tick；2026-12-07 用户要求提速，段长 5→3，偏离原作计时）。
func _t2_advance_monotonic() -> void:
	print("T2 advance monotonic")
	var app := _make_app()
	var stages: Array = []
	TRANSITIONS.add_screen_fade(app, stages, true, false)
	var black = TRANSITIONS.VisualStage.new()
	black.frames = 3
	black.black = true
	var enter_box := Counter.new()
	black.enter = func() -> void: enter_box.n += 1
	stages.append(black)
	TRANSITIONS.add_screen_fade(app, stages, false, true)
	_check_eq(stages.size(), 9, "T2 stage count")
	var expected_frames: Array = []
	for s in stages:
		expected_frames.append(s.frames)
	_check_eq(expected_frames, [3, 3, 3, 3, 3, 3, 3, 3, 3], "T2 frames layout")
	app.visual_stages = stages
	app.visual_stage_index = 0
	app.visual_stage_frame = 0
	app.visual_frame_accumulator = 0.0
	app.transition_music_held = true
	app.visual_completed = Callable(app, "on_completed")
	var idxs: Array = []
	var frames: Array = []
	for tick in range(43):
		TRANSITIONS.update_visual_transition(app, 1.0 / 60.0)
		if app.visual_stages == null:
			break
		idxs.append(app.visual_stage_index)
		frames.append(app.visual_stage_frame)
	_check_eq(idxs.size(), 26, "T2 ticks consumed (27th completes)")
	var mono := true
	for i in range(1, idxs.size()):
		if idxs[i] < idxs[i - 1]:
			mono = false
	_check(mono, "T2 stage index non-decreasing")
	var last_idx: int = idxs[idxs.size() - 1]
	var last_frame: int = frames[frames.size() - 1]
	_check_eq(last_idx, 8, "T2 last stage index")
	_check_eq(last_frame, 2, "T2 last stage frame")
	_check_eq(enter_box.n, 1, "T2 black enter fired once")
	_check(app.visual_stages == null, "T2 stages cleared after completion")
	_check_eq(app.completed_calls, 1, "T2 completed fired once")
	_check_eq(app.transition_music_held, false, "T2 music held released")
	# 重入哨兵（刻意 push_error 负例）
	app.mode = 7
	TRANSITIONS.begin_visual_transition(app, [], Callable())
	_check_eq(app.mode, 7, "T2 re-entry refused (mode unchanged)")


## T3：黑场渲染管线 + 淡入亮度手抄样本 + 帧缓存。headless 回退 1024×960 ⇒ 画布 256。
func _t3_pipeline_black_and_fade() -> void:
	print("T3 pipeline black render")
	var app := live
	var completed := Counter.new()
	app.return_to_world()
	app.visual_x = 0.0
	app.visual_y = 0.0
	var stages: Array = []
	var black = TRANSITIONS.VisualStage.new()
	black.frames = 3
	black.black = true
	stages.append(black)
	TRANSITIONS.add_screen_fade(app, stages, false, true)
	_check_eq(app.mode, 1, "T3 pre-mode World")
	TRANSITIONS.begin_visual_transition(app, stages, func() -> void: completed.n += 1, false)
	_check_eq(app.mode, 7, "T3 mode Transition")
	_check_eq(app.visual_stage_index, 0, "T3 stage index 0")
	_check(app.visual_before != null, "T3 visualBefore captured")
	var width := GameTransitions.window_canvas_width()
	_check_eq(app.visual_before.width, width, "T3 frozen canvas width")
	_check_eq(app.transition_camera_x, -128 - ((width - 256) >> 1), "T3 camera X")
	_check_eq(app.transition_camera_y, -112, "T3 camera Y")
	var frozen: SceneCapture = app.visual_before.frame
	_check(frozen.viewport.get_parent() == app.transition_scene, "T3 snapshot viewport attached")
	app.render_frame()
	var shader: ShaderMaterial = app.transition_scene.get_node("Image").material
	_check(shader.get_shader_parameter("black"), "T3 black shader")
	_check(app.transition_scene.visible and not app.world_scene.visible, "T3 only transition visible")
	_check_eq(frozen.viewport.render_target_update_mode, SubViewport.UPDATE_ONCE, "T3 single render")
	# 3 tick 后进入淡入首段（frames=3 → 第 3 tick 即推进）
	TRANSITIONS.update_visual_transition(app, 1.0 / 60.0)
	TRANSITIONS.update_visual_transition(app, 1.0 / 60.0)
	TRANSITIONS.update_visual_transition(app, 1.0 / 60.0)
	_check_eq(app.visual_stage_index, 1, "T3 advanced into fade stage")
	# 淡入组首段 startFrame=0：f0 亮度 = SmoothStep(0,1,0)=0（淡入起点全暗，
	# 手抄样本，与 T1 孤立段表一致：s=0 段 f0 → t=0）。
	_check_approx(TRANSITIONS.transition_brightness(app), 0.0, "T3 fade brightness @fade s0 f0")
	TRANSITIONS.update_visual_transition(app, 1.0 / 60.0)
	TRANSITIONS.update_visual_transition(app, 1.0 / 60.0)
	TRANSITIONS.update_visual_transition(app, 1.0 / 60.0)
	_check_eq(app.visual_stage_index, 2, "T3 fade second stage")
	_check_approx(TRANSITIONS.transition_brightness(app), 0.15625, "T3 fade brightness @fade s1 f0")
	app.render_frame()
	_check(not shader.get_shader_parameter("black"), "T3 fade enabled")
	_check_approx(app.transition_scene.modulate.r, 0.15625, "T3 shader brightness")
	app.render_frame()
	_check(app.visual_before.frame == frozen, "T3 cache identity stable")
	for tick in range(20):
		TRANSITIONS.update_visual_transition(app, 1.0 / 60.0)
	_check_eq(completed.n, 1, "T3 completed fired")
	_check(app.visual_stages == null, "T3 cleared")


## T4：CC81 场重绘 16 段表（1+2×15=31 == FieldRedrawFrames）+ 重绘管线。
func _t4_redraw_stage_table() -> void:
	print("T4 field redraw table")
	var app := live
	var completed := Counter.new()
	app.return_to_world()
	var stages: Array = []
	FIELD_REDRAW.add_source_field_redraw_stages(app, stages)
	_check_eq(stages.size(), 16, "T4 stage count 16")
	var total: int = 0
	for i in 16:
		total += stages[i].frames
		_check_eq(stages[i].field_redraw_bottom_rows, i, "T4 rows @%d" % i)
	_check_eq(stages[0].frames, 1, "T4 first stage single frame")
	_check_eq(stages[15].frames, 2, "T4 last stage two frames")
	_check_eq(total, 31, "T4 total frames 31")
	_check_eq(total, TransitionRules.FIELD_REDRAW_FRAMES, "T4 == FieldRedrawFrames (truth)")
	_check(stages[0].enter.is_valid(), "T4 enter at rows 0")
	_check(not stages[5].enter.is_valid(), "T4 no enter at rows 5")
	# 全管线：RedrawSourceFieldPrepared → 重绘采集 → 逐行下刷渲染 → 完成
	app.dialogue = null
	app.menu = null
	FIELD_REDRAW.redraw_source_field_prepared(app, func() -> void: completed.n += 1, Callable())
	_check_eq(app.mode, 7, "T4 mode Transition")
	_check_eq(app.visual_stages.size(), 16, "T4 pipeline stages")
	_check(app.redraw_before_background != null, "T4 redraw before background")
	_check(app.redraw_before_actors != null, "T4 redraw before actors")
	_check(app.redraw_after_background != null, "T4 redraw after background (enter hook)")
	# 推进到 rows=9（1+2×8=17 tick 后 idx9 f0），中段渲染不越界不崩溃
	for tick in range(17):
		TRANSITIONS.update_visual_transition(app, 1.0 / 60.0)
	_check_eq(app.visual_stage_index, 9, "T4 mid stage 9")
	_check_eq(app.visual_stages[9].field_redraw_bottom_rows, 9, "T4 rows 9 active")
	app.render_frame()
	var shader: ShaderMaterial = app.transition_scene.get_node("Image").material
	_check_eq(shader.get_shader_parameter("redraw_top"), 96, "T4 top of 9 restored rows")
	_check(shader.get_shader_parameter("has_actors"), "T4 actor overlay")
	for tick in range(31 - 17):
		TRANSITIONS.update_visual_transition(app, 1.0 / 60.0)
	_check_eq(completed.n, 1, "T4 completed once")
	_check(app.visual_stages == null, "T4 cleared")


## T5：转场规则表逐字节（WipeMasks/帧边界/调色板减法算术）。
func _t5_encounter_rules() -> void:
	print("T5 encounter rules")
	var expected: Array = [0xE7, 0xE7, 0xC3, 0xC3, 0x81, 0x81, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
	var masks: Array = []
	for i in 16:
		masks.append(TransitionRules.encounter_stage_mask(i))
	_check_eq(masks, expected, "T5 WipeMasks byte-exact")
	_check_eq(TransitionRules.ENCOUNTER_FRAMES, 62, "T5 EncounterFrames")
	_check_eq(TransitionRules.ENCOUNTER_WIPE_START_FRAME, 30, "T5 WipeStart")
	_check_eq(TransitionRules.ENCOUNTER_PERMANENT_BLACK_FRAME, 57, "T5 PermanentBlack")
	_check_eq(TransitionRules.BATTLE_RETURN_BLACK_FRAMES, 21, "T5 BattleReturnBlack")
	_check_eq(TransitionRules.BATTLE_REVEAL_FRAMES, 40, "T5 BattleRevealFrames")
	var enabled := {}
	for f in [-1, 0, 1, 2, 3, 29, 30, 31, 32, 33, 61]:
		enabled[f] = TransitionRules.encounter_rendering_enabled(f)
	_check_eq(enabled[-1], false, "T5 enabled -1")
	_check_eq(enabled[0], true, "T5 enabled 0")
	_check_eq(enabled[1], true, "T5 enabled 1")
	_check_eq(enabled[2], false, "T5 enabled 2")
	_check_eq(enabled[3], true, "T5 enabled 3 (odd)")
	_check_eq(enabled[29], true, "T5 enabled 29 (odd)")
	_check_eq(enabled[30], false, "T5 enabled 30")
	_check_eq(enabled[31], false, "T5 enabled 31")
	_check_eq(enabled[32], true, "T5 enabled 32 (even)")
	_check_eq(enabled[33], false, "T5 enabled 33 (odd)")
	_check_eq(enabled[61], false, "T5 enabled 61 (>=62 domain false)")
	_check_eq(TransitionRules.encounter_completed_wipe_stages(30), 0, "T5 wipe stages 30")
	_check_eq(TransitionRules.encounter_completed_wipe_stages(31), 1, "T5 wipe stages 31")
	_check_eq(TransitionRules.encounter_completed_wipe_stages(32), 1, "T5 wipe stages 32")
	_check_eq(TransitionRules.encounter_completed_wipe_stages(33), 2, "T5 wipe stages 33")
	_check_eq(TransitionRules.encounter_completed_wipe_stages(61), 16, "T5 wipe stages 61")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(9, 4, 0), true, "T5 keep pre-wipe (odd frame 9)")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(8, 4, 0), false, "T5 pre-wipe even frame 8 not rendered")
	# frame=32（偶数可见段，1 完成段）→ 行 0 掩码 0xE7：
	# x0(0x80)✓ x1(0x40)✓ x2(0x20)✓ x3(0x10)✗ x4(0x08)✗
	_check_eq(TransitionRules.encounter_keeps_background_pixel(32, 0, 0), true, "T5 wipe32 x0")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(32, 1, 0), true, "T5 wipe32 x1")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(32, 2, 0), true, "T5 wipe32 x2")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(32, 3, 0), false, "T5 wipe32 x3")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(32, 4, 0), false, "T5 wipe32 x4")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(32, 0, 1), true, "T5 wipe32 row1 unaffected by stage0")
	# frame=36 → 3 完成段 {0,1,2}。掩码成对重复（WipeMasks=[E7,E7,C3,C3,81,81,0…]）：
	# 行 0 命中 stage0(0xE7)：x0..x2 保留、x3 擦除；行 1 命中 stage1(0xE7 同掩码)；
	# 行 2 首次命中 0xC3：x0(0x80)✓ x1(0x40)✓ x2(0x20)✗。
	_check_eq(TransitionRules.encounter_keeps_background_pixel(36, 0, 0), true, "T5 wipe36 row0 x0")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(36, 1, 0), true, "T5 wipe36 row0 x1")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(36, 3, 0), false, "T5 wipe36 row0 x3")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(36, 2, 1), true, "T5 wipe36 row1 x2 (pair mask E7)")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(36, 3, 1), false, "T5 wipe36 row1 x3")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(36, 0, 2), true, "T5 wipe36 row2 x0 (mask C3)")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(36, 1, 2), true, "T5 wipe36 row2 x1 (mask C3)")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(36, 2, 2), false, "T5 wipe36 row2 x2 (mask C3)")
	_check_eq(TransitionRules.encounter_keeps_background_pixel(32, 3, 0, false), true, "T5 CHR-unaffected keeps")
	_check_eq(TransitionRules.fade_in_palette_index(0x35, 15), 0x15, "T5 fadein step1 subtract 0x20")
	_check_eq(TransitionRules.fade_in_palette_index(0x25, 0), 0x0F, "T5 fadein step0 negative → 0x0F")
	_check_eq(TransitionRules.fade_in_palette_index(0x25, 35), 0x25, "T5 fadein step3 subtract 0")
	_check_eq(TransitionRules.fade_out_palette_index(0x05, 15, 10), 0x0F, "T5 fadeout negative")
	_check_eq(TransitionRules.fade_out_palette_index(0x35, 0, 10), 0x25, "T5 fadeout step0 subtract 0x10")
	_check_eq(TransitionRules.skip_encounter_for_continuation(0x46, 0x47), true, "T5 skip 46→47")
	_check_eq(TransitionRules.skip_encounter_for_continuation(0x4D, 0x36), true, "T5 skip 4D→36")
	_check_eq(TransitionRules.skip_encounter_for_continuation(0x01, 0x02), false, "T5 skip none")


## T6：标题源倒计时 31→0 严格递减（C 批真值 SourceCountdown）。
func _t6_source_countdown() -> void:
	print("T6 title countdown")
	var monotonic := true
	for stage in range(32):
		var v: int = TitleRasterRules.source_countdown(stage)
		if v != 31 - stage:
			monotonic = false
	_check(monotonic, "T6 countdown 31..0 exact")
	_check_eq(TitleRasterRules.STAGE_COUNT, 32, "T6 StageCount 32")
	# 越界哨兵（刻意 push_error 负例）
	_check_eq(TitleRasterRules.source_countdown(32), -1, "T6 out-of-range sentinel")


## T7：标题时钟（桩内忠实实现）——环绕/循环计数/输入窗口/音乐请求/out music。
func _t7_title_clock() -> void:
	print("T7 title clock")
	var data := FakeTitleData.new()
	var w2 := FakeTitleWindow.new(); w2.kind = 2; w2.start_frame = 120; w2.end_frame = 124
	var w3 := FakeTitleWindow.new(); w3.kind = 3; w3.start_frame = 130; w3.end_frame = 134
	var w1 := FakeTitleWindow.new(); w1.kind = 1; w1.start_frame = 140; w1.end_frame = 144
	data.input_windows = [w1, w2, w3]
	var req := FakeTitleRequest.new(); req.frame = 101; req.id = 0x22
	data.music_requests = [req]
	var c := TitleClock.new(data)
	_check_eq(c.frame, 0, "T7 restart frame")
	_check_eq(c.loops, 0, "T7 restart loops")
	var last: Array = [0, -1]
	for i in range(101):
		last = c.tick(false, false)
	_check_eq(c.frame, 101, "T7 frame after 101 ticks")
	_check_eq(last[1], 0x22, "T7 music request fired")
	_check_eq(c.tick(false, false)[1], -1, "T7 no music elsewhere")
	_check_eq(c.input_kind(121), 2, "T7 input kind window")
	_check_eq(c.input_kind(199), 0, "T7 input kind none")
	# 环绕：fresh clock Tick 200 次 —— 第 200 tick 使 Frame 达 loopEndFrame(200)
	# 即回绕到 loopStartFrame(100) 并 Loops++（帧 200 从不被观测）。
	var cw := TitleClock.new(data)
	for i in range(200):
		cw.tick(false, false)
	_check_eq(cw.frame, 100, "T7 wrapped to loopStart")
	_check_eq(cw.loops, 1, "T7 loops incremented")
	# 回绕后 Frame 再达 101 → 同一 musicRequest 再次命中（每轮循环重新入乐，
	# 忠实语义：源按 frame==Frame 逐轮扫描）
	_check_eq(cw.tick(false, false)[1], 0x22, "T7 music request re-fires each loop")
	_check_eq(cw.frame, 101, "T7 continues after wrap")
	# Records：帧 120..124 kind2 + newStart
	var c2 := TitleClock.new(data)
	for i in range(120):
		c2.tick(false, false)
	_check_eq(c2.frame, 120, "T7 clock2 at 120")
	_check_eq(c2.tick(true, false)[0], TitleClock.ACTION_RECORDS, "T7 Records action")
	# ReturnToTitle：帧 130..134 kind3 + heldStart
	var c3 := TitleClock.new(data)
	for i in range(131):
		c3.tick(false, false)
	_check_eq(c3.tick(false, true)[0], TitleClock.ACTION_RETURN_TO_TITLE, "T7 ReturnToTitle action")
	# 等待：kind1 + newStart → 回跳 titleWaitStartFrame 且动作 None
	var c4 := TitleClock.new(data)
	for i in range(140):
		c4.tick(false, false)
	var wait := c4.tick(true, false)
	_check_eq(wait[0], TitleClock.ACTION_NONE, "T7 wait action None")
	_check_eq(c4.frame, 150, "T7 jumped to titleWaitStartFrame")


## T8：EnterOriginalTitle 取消面 + 更新循环音乐重启 + attract → 转场集成。
func _t8_title_flow() -> void:
	print("T8 title flow")
	var app := _make_app()
	app.audio_player.current_music = 0x22
	var data := FakeTitleData.new()
	data.loop_end_frame = 3000
	var w3 := FakeTitleWindow.new(); w3.kind = 3; w3.start_frame = 5; w3.end_frame = 9
	data.input_windows = [w3]
	var req := FakeTitleRequest.new(); req.frame = 1; req.id = 0x22
	data.music_requests = [req]
	var view := FakeTitleView.new(); view.data = data
	app.title_view = view
	OPENING.enter_original_title(app, false)
	_check_eq(app.cancel_flags.size(), 8, "T8 all 8 cancels")
	_check_eq(app.mode, 0, "T8 mode Title")
	_check(app.title_clock != null, "T8 clock built")
	_check_eq(app.title_music, 0x22, "T8 music retained on relaunch")
	OPENING.enter_original_title(app, true)
	_check_eq(app.title_music, -1, "T8 first boot silent")
	OPENING.update_original_title(app, 1.0 / 60.0, false, false)
	_check_eq(app.audio_player.restarts, [0x22], "T8 music request restarted")
	_check_eq(app.title_music, 0x22, "T8 music tracked")
	_check_eq(app.mode, 0, "T8 still Title")
	# heldStart 在 kind3 窗口（帧5..9）触发 attract → 转场（1+4×10=41 段）
	for tick in range(5):
		OPENING.update_original_title(app, 1.0 / 60.0, false, true)
	_check_eq(app.mode, 7, "T8 attract entered Transition")
	_check_eq(app.visual_stages.size(), 5, "T8 attract stage count (1 + fade group 4)")
	var attract_frames: int = 0
	for s in app.visual_stages:
		attract_frames += s.frames
	_check_eq(attract_frames, 41, "T8 attract total frames 1+4×10")
	_check_eq(app.transition_music_held, true, "T8 attract holds music")
	# Records：kind2 窗口帧 1..2 + newStart（pressed 首 tick 消费）
	var app2 := _make_app()
	var data2 := FakeTitleData.new()
	var w2 := FakeTitleWindow.new(); w2.kind = 2; w2.start_frame = 1; w2.end_frame = 2
	data2.input_windows = [w2]
	data2.loop_end_frame = 3000
	var view2 := FakeTitleView.new(); view2.data = data2
	app2.title_view = view2
	OPENING.enter_original_title(app2, true)
	OPENING.update_original_title(app2, 1.0 / 60.0, true, false)
	_check_eq(app2.show_records_calls, 1, "T8 Records opened")
	_check_eq(app2.mode, 2, "T8 mode after records")


## T9：新开局开场帧计数 0→TotalFrames（226）单次投递 + 相位表抽核。
func _t9_new_game_opening() -> void:
	print("T9 new game opening")
	_check_eq(OpeningRules.TOTAL_FRAMES, 226, "T9 TotalFrames 226")
	_check_eq(OpeningRules.phase_at(0), OpeningRules.OpeningPhase.BLACK, "T9 phase black")
	_check_eq(OpeningRules.phase_at(10), OpeningRules.OpeningPhase.HEROES, "T9 phase heroes")
	_check_eq(OpeningRules.phase_at(225), OpeningRules.OpeningPhase.OATH, "T9 phase oath")
	var app := _make_app()
	app.database = FakeDb.new()
	OPENING.begin_original_new_game_opening(app)
	_check_eq(app.mode, 9, "T9 mode Opening")
	var prev: int = 0
	var monotonic := true
	var frames: Array = []
	for tick in range(260):
		OPENING.update_original_new_game_opening(app, 1.0 / 60.0)
		if app.new_game_opening_frame != prev:
			if app.new_game_opening_frame != prev + 1:
				monotonic = false
			prev = app.new_game_opening_frame
			frames.append(prev)
	_check(monotonic, "T9 frame 0→N strictly +1")
	_check_eq(app.new_game_opening_frame, 226, "T9 reached TotalFrames")
	_check_eq(app.queued.size(), 1, "T9 QueueActions fired once")
	_check(app.queued[0] is Array, "T9 queued actions array")
	_check_eq(app.mode, 1, "T9 left Opening (queue pumps to World)")
	_check_eq(frames.size(), 226, "T9 counted frames")


## T10：结局链全量推进（真实 ending_data.json，178 stage / 6288 帧）越界防护。
func _t10_ending_chain() -> void:
	print("T10 ending chain")
	var app := _make_app()
	app.database = FakeDb.new()
	app.state = GameState.new()
	var data: EndingRules.EndingData = EndingRules.data()
	_check(data != null, "T10 data loaded")
	if data == null:
		return
	ENDING.begin_original_ending(app)
	_check(app.ending_logo_card != null, "T10 logo card decoded (real assets)")
	_check_eq(app.mode, 8, "T10 mode Ending")
	_check_eq(app.ending_active, true, "T10 active")
	_check_eq(app.ending_stage_entries.size(), 1, "T10 first stage entered")
	_check_eq(ENDING.validation_ending_stage(app), data.stages[0].key, "T10 first stage key")
	# 前缀和：stage j 起始帧 S_j；endingFrame==f 时索引 = 最大 j 使 S_j<=f（frames==0 仅 Terminal）
	var starts: Array = []
	var acc: int = 0
	for s in data.stages:
		starts.append(acc)
		acc += s.frames
	_check_eq(acc, 6288, "T10 total frames sum")
	var expected_idx: int = 0
	var bounds_ok := true
	var entry_ok := true
	for tick in range(6400):
		ENDING.update_ending(app, 1.0 / 60.0)
		var f: int = app.ending_frame
		while expected_idx + 1 < data.stages.size() and f >= starts[expected_idx + 1]:
			expected_idx += 1
		if app.ending_stage_index < 0 or app.ending_stage_index >= data.stages.size():
			bounds_ok = false
		if app.ending_stage_index != expected_idx:
			bounds_ok = false
		if app.ending_stage_entries.size() != expected_idx + 1:
			entry_ok = false
	_check(bounds_ok, "T10 stage index always in [0,178) and on schedule")
	_check(entry_ok, "T10 entries appended exactly once per stage")
	_check_eq(app.ending_stage_index, data.stages.size() - 1, "T10 parked at Terminal")
	_check_eq(app.ending_stage_entries.size(), data.stages.size(), "T10 all 178 stages entered")
	_check_eq(app.ending_frame, 6400, "T10 frame counts past total (parked)")
	_check_eq(app.state.story_phase, 8, "T10 Map0Load applied storyPhase 8")
	_check(app.audio_player.tracks.size() > 0 or app.audio_player.stops > 0, "T10 music cues dispatched")
	_check_eq(ENDING.validation_ending_active(app), true, "T10 still active")
	_check_eq(ENDING.validation_ending_stage(app), "Terminal", "T10 parked on Terminal")
	ENDING.cancel_ending(app)
	_check_eq(ENDING.validation_ending_active(app), false, "T10 cancel deactivates")


## T11：司马剧情恢复（真实 GameState 旗标面 + 坐标 + 朝廷事件）。
func _t11_sima_recovery() -> void:
	print("T11 sima recovery")
	var app := _make_app()
	app.state = GameState.new()
	RECOVERY.apply_sima_scripted_recovery(app)
	_check_eq(app.state.place, 1, "T11 place")
	_check_eq(app.state.x, 52, "T11 x")
	_check_eq(app.state.y, 21, "T11 y")
	_check_eq(app.state.direction, 2, "T11 direction")
	_check_eq(app.state.returns.size(), 2, "T11 two returns")
	_check_eq(app.state.returns[0].x, 317, "T11 return home x")
	_check_eq(app.state.returns[1].place, 0x57, "T11 return court place")
	_check(app.state.flag(0x637100), "T11 0x637100 set")
	_check(app.state.flag(0x630000 + (0x72 << 8) + 0x90), "T11 general batch flag 0x72")
	_check(app.state.flag(0x630000 + (0x96 << 8) + 0x90), "T11 general batch flag 0x96")
	_check(app.state.flag(CampaignContracts.CampaignFlags.place_changed(0x27)), "T11 place changed 0x27")
	_check(app.state.flag(CampaignContracts.CampaignFlags.place_entered(0x27)), "T11 place entered 0x27")
	_check(app.state.flag(CampaignContracts.CampaignFlags.story_bit(6)), "T11 story bit 6 set")
	_check(not app.state.flag(0x672700 | 4), "T11 6727 bit4 cleared")
	_check(not app.state.flag(0x67A700 | 1), "T11 67A7 bit1 cleared")
	_check(not app.state.flag(0x670A04), "T11 670A04 cleared")
	_check_eq(app.recalc_calls, 1, "T11 capacity recalculated")
	_check_eq(app.reset_visuals_args, [true], "T11 visuals reset")


## T12：场键等待（null 哨兵 + FieldMask 过滤 + 一次性触发）。
func _t12_field_key_wait() -> void:
	print("T12 field key wait")
	var app := _make_app()
	FIELD_REDRAW.start_source_field_key_wait(app, Callable())
	_check_eq(app.completed_calls, 0, "T12 null completed rejected")
	_check_eq(app.mode, 1, "T12 mode untouched")
	FIELD_REDRAW.start_source_field_key_wait(app, Callable(app, "on_key_done"))
	_check_eq(app.mode, 4, "T12 mode Waiting")
	_check_eq(app.return_to_world_calls, 1, "T12 returned to world first")
	_check_eq(DialogueWaitRules.FIELD_MASK, 0xCF, "T12 FieldMask truth")
	app.fresh_dialogue_buttons = 0x10
	_check_eq(FIELD_REDRAW.update_source_field_key_wait(app), true, "T12 waiting true")
	_check_eq(app.completed_calls, 0, "T12 non-mask bit ignored")
	_check_eq(FIELD_REDRAW.validation_is_field_key_wait(app), true, "T12 validation still waiting")
	app.fresh_dialogue_buttons = 0x80
	_check_eq(FIELD_REDRAW.update_source_field_key_wait(app), true, "T12 waiting true (mask hit)")
	_check_eq(app.completed_calls, 1, "T12 key fired once")
	_check_eq(app.field_key_wait_completed.is_valid(), false, "T12 cleared after fire")
	_check_eq(FIELD_REDRAW.update_source_field_key_wait(app), false, "T12 no longer waiting")


## T13：结局数据不变式（真值表面：sha/8 图/Terminal/边界 StageAt/演员可见性）。
func _t13_ending_data_invariants() -> void:
	print("T13 ending data invariants")
	var data: EndingRules.EndingData = EndingRules.data()
	_check(data != null, "T13 data loaded")
	if data == null:
		return
	_check_eq(data.source_sha256, EndingRules.REFERENCE_SHA256, "T13 sha matches")
	_check_eq(data.maps.size(), 8, "T13 eight maps")
	_check_eq(data.stages.size(), 178, "T13 stage count")
	_check_eq(data.stages[data.stages.size() - 1].key, "Terminal", "T13 terminal last")
	_check_eq(data.stages[data.stages.size() - 1].frames, 0, "T13 terminal zero frames")
	_check_eq(EndingRules.stage_at(data, 0), [0, 0], "T13 StageAt 0")
	_check_eq(EndingRules.stage_at(data, -9)[0], 0, "T13 StageAt negative clamped")
	_check_eq(EndingRules.stage_at(data, 6287)[0], 176, "T13 StageAt inside penultimate stage")
	_check_eq(EndingRules.stage_at(data, 6288)[0], 177, "T13 StageAt terminal boundary")
	_check_eq(EndingRules.stage_at(data, 99999)[0], 177, "T13 StageAt parked at terminal")
	_check_eq(EndingRules.actor_visible(4, 4, true), false, "T13 cottage actor hidden when joined")
	_check_eq(EndingRules.actor_visible(4, 4, false), true, "T13 cottage actor shown")
	_check_eq(EndingRules.actor_visible(2, 3, false), true, "T13 general alive shown")
	_check_eq(EndingRules.actor_visible(2, 3, false, 0x90), false, "T13 general not-alive hidden")
	_check_eq(EndingCredits.AUTHOR, "林克斯", "T13 producer")
	_check_eq(EndingCredits.STAFF.size(), 7, "T13 staff table")
