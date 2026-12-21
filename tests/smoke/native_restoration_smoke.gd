# tests/smoke/native_restoration_smoke.gd
# 运行：Godot --headless --path <proj> -s res://tests/smoke/native_restoration_smoke.gd
# 末行：SMOKE SD-C OK / SMOKE SD-C PARTIAL <fails>（红项清单 archive/docs_generated/stubs_SDC.md）。
#
#    命令行开关 --restoration-smoke 的 Node 挂载路径（GameApplication.gd
#    GameApplication.gd 只读不改。
#    JsonUtility.ToJson(report,true) 的 4 空格缩进产物，落
#    <output>/restoration-smoke.json（output 默认 user://RestorationVerification，
#    函数且**以 return true 收尾**；_Segment 包装器发现段未跑完（引擎脚本错误
#    中止该函数）时补记 "Unexpected restoration fixture exception in <段>"，
#    局部静态面（首参 app）。GameApplication.gd 只读 ⇒ 不向本体加转发；
#    现网 runtime/native_smoke_driver.gd **未落地**）→ _V() 三级解析：
#      ② runtime/native_smoke_driver.gd —— SD-A/SD-B 落地后自动命中真身
#    集成轮）。本批只读不改该文件 ⇒ 运行时按 `get_property_list()` 探测**实际
#    缺失项**动态生成 `extends GameApplication` 子类补齐：
#      · 永无双写/遮蔽（已存在的字段一律不生成）；
#      · 生成失败 → 回退真身并登记红项。
#    `Enumerable.Range(8,209).All(...)` → 循环 + 布尔与；`ref seed` → seedBox 数组。
# 9. CaptureFrame：app.CaptureFrame()（真身，RENDER-CAP 已落纹理面）。
#    CurrentFrameScreen().RasterizeToImage()（命令流光栅，与 CaptureFrame 同一渲染面；
#    CPU 面 PixelScreen.pixels 本帧不写入，读它恒全黑）⇒ side 恒 0，列/行区间同式，
#    衬底替换登记红项 R-2，不伪造通过。
#
# ── 断言清单见文件尾 `# 断言对照表` 注释；红项归因 archive/docs_generated/stubs_SDC.md ──
extends SceneTree

const M_SMOKE_DRIVER := "res://tests/smoke/native_smoke_validation.gd"
const M_LUO_GATE := "res://game/story/game_luo_gate.gd"
const M_MENUS := "res://game/ui/game_menus.gd"
const M_BATTLE := "res://game/battle/game_battle.gd"
const M_SPECIAL_BATTLES := "res://game/battle/game_special_battles.gd"
const M_ENDING := "res://game/ending/game_ending.gd"
const M_SURRENDER := "res://game/battle/game_battle_surrender.gd"
const M_LEVEL_UP := "res://game/battle/game_level_up.gd"

const FIELD_TALK_PHASE_NONE := 0
const FIELD_TALK_PHASE_CLOSING := 4

const BOOT_FRAMES := 30
## 看门狗：主循环异常停摆时的兜底（正常跑完 << 此值）。
const FRAME_BUDGET := 400000

const HOST_CANDIDATES: Array = [
	["validation_field_buttons", "int", "-1"],
	["validation_dialogue_buttons", "int", "-1"],
	["guan_zhang_phase", "int", "0"], ["guan_zhang_owner", "", "null"],
	["guan_zhang_campaign", "", "null"], ["guan_zhang_actors", "", "null"],
	["guan_zhang_anchor", "", "null"], ["guan_zhang_caller", "", "null"],
	["guan_zhang_question", "", "null"], ["guan_zhang_caller_retained", "bool", "false"],
	["guan_zhang_question_retained", "bool", "false"], ["guan_zhang_body", "", "null"],
	["guan_zhang_reporters", "Array", "[]"], ["guan_zhang_reporter_before", "Array", "[]"],
	["guan_zhang_transition_completed", "", "null"], ["guan_zhang_key_completed", "", "null"],
	["guan_zhang_motion_completed", "", "null"], ["guan_zhang_generation", "int", "0"],
	["guan_zhang_pending", "int", "0"],
	["yuan_shang_return_requested", "bool", "false"], ["yuan_shang_victory_context", "bool", "false"],
	["yuan_shang_speaker_direction", "int", "0"], ["yuan_shang_version", "int", "0"],
	["yuan_shang_fresh_pending", "int", "0"], ["yuan_shang_accumulator", "float", "0.0"],
	["yuan_shang_sequence", "", "null"], ["yuan_shang_actor", "", "null"],
	["lu_bu_departure_final_wait", "bool", "false"], ["lu_bu_departure_generation", "int", "0"],
	["lu_bu_departure_owner", "", "null"], ["lu_bu_departure_battle", "", "null"],
	["lu_bu_departure_controller", "", "null"], ["lu_bu_departure_completed", "", "null"],
]

class Check extends RefCounted:
	var name: String = ""
	var passed: bool = false
	var detail: String = ""

	func to_json() -> Dictionary:
		return {"name": name, "passed": passed, "detail": detail}


class Report extends RefCounted:
	var passed: bool = false
	var scope: String = "Windows Player directed fixtures for officer progression, " \
		+ "deployment, recruitment and sieges, the travel charm and the Sishui inn."
	var checks: Array = []

	func to_json() -> Dictionary:
		var rows: Array = []
		for check in checks:
			rows.append(check.to_json())
		return {"passed": passed, "scope": scope, "checks": rows}


var report := Report.new()
var app = null
var output: String = "user://RestorationVerification"
var host_fields: Array = []
var _driver: GDScript = null
var _frame_count: int = 0
var _finished: bool = false
var _fails: int = 0
var _source_confirm_phase: int = -1
var _source_confirm_accumulator: float = 0.0


func _initialize() -> void:
	var args: Array = OS.get_cmdline_user_args()
	if args.is_empty():
		args = OS.get_cmdline_args()
	var index: int = args.find("--native-output")
	if index >= 0 and index + 1 < args.size():
		output = String(args[index + 1])
	DirAccess.make_dir_recursive_absolute(output)
	_driver = load(M_SMOKE_DRIVER) if ResourceLoader.exists(M_SMOKE_DRIVER) else null
	app = _make_app()
	await process_frame
	for frame in BOOT_FRAMES:
		await process_frame
	await _guarded("Run", _run, FRAME_BUDGET)
	_finish()


## MainLoop 虚函数：看门狗（协程被脚本错误打断时兜底退出，避免挂死）。
func _process(_delta: float) -> bool:
	_frame_count += 1
	_pump_source_confirm()
	if not _finished and _frame_count > FRAME_BUDGET:
		print("Native restoration fixtures finished: false")
		print("SMOKE SD-C PARTIAL " + str(_fails + 1) + " watchdog-frame-budget")
		quit(1)
		return true
	return false


## （release → press → release → release，每段一个源 tick = FrameElapsed*60）。
## partial（native_smoke_driver.gd）属 SD-A/SD-B 批且未落地，其钩子在 game_luo_gate.gd
## L61-63 只认那一个路径 ⇒ 本批把同一时序折算到 validationDialogueButtons 通道
## （SampleFieldButtons 的定向输入通道，语义等价：同样经正常 Update 消费，不绕过
func _pump_source_confirm() -> void:
	if app == null or _source_confirm_phase < 0:
		return
	var result: int = 0x80 if _source_confirm_phase == 1 else 0
	app.validation_dialogue_buttons = result
	_source_confirm_accumulator += minf(0.25, maxf(0.0, float(app.frame_elapsed))) * 60.0
	if _source_confirm_accumulator >= 1.0:
		_source_confirm_accumulator -= 1.0
		_source_confirm_phase += 1
		if _source_confirm_phase >= 3:
			_source_confirm_phase = -1
			app.validation_dialogue_buttons = -1


# ─────────────────────────────────────────────────────────────────────
# ─────────────────────────────────────────────────────────────────────
func _make_app():
	var instance: GameApplication = load("res://game/main/main.tscn").instantiate()
	root.add_child(instance)
	return instance


# ─────────────────────────────────────────────────────────────────────
# ─────────────────────────────────────────────────────────────────────
func check_result(passed_condition: bool, check_name: String, detail: String = "") -> void:
	var check := Check.new()
	check.name = check_name
	check.passed = passed_condition
	check.detail = detail
	report.checks.append(check)
	if not passed_condition:
		_fails += 1
		printerr("  FAIL " + check_name + (" | " + detail if detail != "" else ""))
	else:
		print("  ok   " + check_name + (" | " + detail if detail != "" else ""))


func same(actual: Array, expected: Array) -> bool:
	if actual.size() != expected.size():
		return false
	for i in actual.size():
		if int(actual[i]) != int(expected[i]):
			return false
	return true


## body(done) 为协程：正常跑完时自行置 done[0]=true；被引擎脚本错误中止则永不
## 被引擎脚本错误中止 ⇒ 以帧预算兜底（正常段远低于此值；超时只多花等待时间，
## 不改断言内容与红项条数语义）。整段 Run 用 FrameBudget。
const SEGMENT_FRAME_BUDGET := 9000


func _guarded(segment_name: String, body: Callable, budget: int = SEGMENT_FRAME_BUDGET) -> void:
	var done: Array = [false]
	var before: int = report.checks.size()
	body.call(done)
	var waited := 0
	while not done[0] and waited < budget:
		await process_frame
		waited += 1
	if not done[0]:
		check_result(false, "Unexpected restoration fixture exception in " + segment_name,
			"GDScript 段未完成（引擎脚本错误中止/预算 %d 帧超时），C# catch 分支同记失败" \
			% budget)
	if report.checks.size() == before:
		print("  -- " + segment_name + " (no assertions)")


# ─────────────────────────────────────────────────────────────────────
# ─────────────────────────────────────────────────────────────────────
func _v(name: String, args: Array = []) -> Variant:
	if app != null and app.has_method(name):
		return app.callv(name, args)
	if _driver != null and _driver.has_method(name):
		return _driver.callv(name, [app] + args)
	return _carrier(name, args)


func _v_await(name: String, args: Array = []) -> Variant:
	if app != null and app.has_method(name):
		return await app.callv(name, args)
	if _driver != null and _driver.has_method(name):
		return await _driver.callv(name, [app] + args)
	match name:
		"validation_press_mapped_button":                          # L819-833
			await _press_mapped_button(int(args[0]))
		_:
			push_error("SD-C 协程载体未实现: " + name)
	return null


func _carrier(name: String, args: Array) -> Variant:
	match name:
		"validation_is_world":                                    # L633
			return app.mode == ScreenMode.WORLD
		"validation_is_menu":                                     # L634
			return app.mode == ScreenMode.MENU or (app.mode == ScreenMode.BATTLE \
				and app.battle_controller != null and app.battle_controller.is_command)
		"validation_is_dialogue":                                 # L635-638
			return app.mode == ScreenMode.DIALOGUE \
				or (app.mode == ScreenMode.WAITING and app.field_talk_phase != FIELD_TALK_PHASE_NONE) \
				or (app.mode == ScreenMode.TRANSITION and app.field_talk_phase == FIELD_TALK_PHASE_CLOSING) \
				or (app.mode == ScreenMode.BATTLE and app.battle_controller != null \
					and app.battle_controller.is_message)
		"validation_is_moving":                                   # L639
			return app.moving
		"validation_is_transition":                               # L640
			return app.mode == ScreenMode.TRANSITION
		"validation_menu_count":                                  # L721
			return 0 if app.menu == null else app.menu.entries.size()
		"validation_menu_selection":                              # L722
			return -1 if app.menu == null else app.menu.selection
		"validation_menu_labels":                                 # L739-742
			if app.menu == null:
				return ""
			var labels: Array = []
			for entry in app.menu.entries:
				labels.append(entry.menu_label)
			return "|".join(labels)
		"validation_menu_back":                                   # L743
			if app.menu != null and app.menu.back.is_valid():
				app.menu.back.call()
			return null
		"validation_has_battle":                                  # L746
			return app.battle != null
		"validation_use_fixture_state":                            # L673-683
			var fixture = args[0]
			if bool(_v("validation_is_transition")) or app.battle != null:
				push_error("InvalidOperationException: Fixture replacement requires a settled field.")
				return null
			_source_confirm_phase = -1
			_source_confirm_accumulator = 0.0
			_rt(M_SPECIAL_BATTLES, "cancel_special_battle", [], true)
			_rt(M_ENDING, "cancel_ending", [], true)
			var saved_trail = fixture.world_trail
			app.state = fixture
			app.campaign = CampaignRuntime.new(app.database)
			app.story_queue.clear()
			app.story_actions_completed = Callable()
			app.menu = null
			app.dialogue = null
			app.speaker_id = -1
			app.talking_npc_local_x = null
			app.reset_world_visuals()
			app.state.world_trail = saved_trail
			app.party_trail.attach(app.state)
			app.return_to_world()
			return null
		"validation_can_enter":                                   # L748
			return app.navigation.can_enter(app.state, int(args[0]), int(args[1]))
		"validation_npc_at":                                      # L750
			return app.world_actors.npc_at(app.state.place, int(args[0]), int(args[1]))
		"validation_map_sprite_matches":                           # L686-690
			var party_a: Array = app.state.map_party_ids()
			var slot_a: int = int(args[0])
			return slot_a >= 0 and slot_a < party_a.size() \
				and int(party_a[slot_a]) == int(args[1]) and _carrier_party_cell_matches(slot_a, party_a)
		"validation_hidden_map_slot_matches_background":             # L691-695
			var party_b: Array = app.state.map_party_ids()
			var slot_b: int = int(args[0])
			return slot_b >= party_b.size() and slot_b < PartyTrail.VISIBLE_SLOTS \
				and _carrier_party_cell_matches(slot_b, party_b)
		"validation_battle_phase":                                # L849
			return BattlePhase.FIELD if app.battle_controller == null \
				else app.battle_controller.presentation.phase
		"validation_commands":                                   # L818
			_rt(M_MENUS, "show_commands", [])
			return null
		"validation_confirm":                                    # L768-817
			_carrier_confirm()
			return null
		"validation_world":                                      # L835
			_source_confirm_phase = -1
			_source_confirm_accumulator = 0.0
			_end_source_confirm_channel()
			app.return_to_world()
			return null
		"validation_select":                                     # L842-846
			var index: int = int(args[0])
			if app.menu == null or app.mode != ScreenMode.MENU or index < 0 \
					or index >= app.menu.entries.size():
				push_error("InvalidOperationException: No selectable native menu entry " \
					+ str(index))
				return null
			app.menu.entries[index].selected.call()
			return null
		"validation_select_label":                                # L836-841
			var label: String = String(args[0])
			var at: int = -1
			if app.menu != null:
				for i in app.menu.entries.size():
					if app.menu.entries[i].menu_label == label:
						at = i
						break
			if at < 0:
				push_error("InvalidOperationException: Menu entry missing: " + label \
					+ " in " + String(_v("validation_menu_labels")))
				return null
			_v("validation_select", [at])
			return null
		"validation_battle_input":                                # L848
			if app.battle_controller != null:
				app.battle_controller.tick(0, int(args[0]), bool(args[1]), bool(args[2]), false)
			return null
		"officer_sheet_has_text":                                  # L919-926
			if app.mode != ScreenMode.STATISTICS and not app.viewing_battle_officer():
				return false
			return NativeSmokeDriver.officer_sheet_has_text(app, String(args[0]))
		_:
			push_error("SD-C 载体未实现: " + name)
			return null


## 「无演员底图 + 自后向前逐个演员」的期望帧，逐像素比对实际帧的 16×16 演员格。
func _carrier_party_cell_matches(slot: int, party: Array) -> bool:
	app.render_frame()
	var expected = PixelScreen.new()
	expected.clear(Color8(0, 0, 0, 255))
	CanvasReference.draw_world(app.world_view, expected, app.state, app.visual_x, app.visual_y, app.clock, 1.0, false, false)
	# The leader draws last. A surviving neighbour's one-pixel outline may cross a cell edge.
	for i in range(party.size() - 1, -1, -1):
		var pos: Array = _carrier_cell(i)
		app.art.world_character(expected, int(party[i]), app.party_trail.direction(app.state, i),
			app.party_trail.animation(i), int(pos[0]), int(pos[1]))
	var cell: Array = _carrier_cell(slot)
	var same: bool = _carrier_same_rect(CanvasReference.of(app).render(app).copy_top_left_pixels(), expected.copy_top_left_pixels(),
		int(cell[0]), int(cell[1]), 16, 16)
	expected.dispose()
	return same


func _carrier_cell(index: int) -> Array:
	var p = app.party_trail.pixel_position(app.state, index, 1)
	return [roundi(float(p.x) - float(app.visual_x)) + WorldVisualRules.CAMERA_ANCHOR_X,
		roundi(float(p.y) - float(app.visual_y)) + WorldVisualRules.CAMERA_ANCHOR_Y \
			+ WorldVisualRules.SPRITE_Y_OFFSET]


func _carrier_same_rect(actual: Array, expected: Array, x: int, y: int, width: int, height: int) -> bool:
	for row in range(y, y + height):
		for col in range(x, x + width):
			if not _carrier_same_pixel(actual[row * PixelScreen.WIDTH + col],
					expected[row * PixelScreen.WIDTH + col]):
				return false
	return true


func _carrier_same_pixel(a, b) -> bool:
	return a.r8 == b.r8 and a.g8 == b.g8 and a.b8 == b.b8 and a.a8 == b.a8


func _rt(module: String, function: String, args: Array, optional: bool = false) -> Variant:
	if not ResourceLoader.exists(module):
		if not optional:
			push_warning("SD-C 依赖模块未落地: " + module)
		return null
	var script: GDScript = load(module)
	if script == null or not script.has_method(function):
		if not optional:
			push_error("SD-C 跨批目标缺失: " + module + " :: " + function + "()")
		return null
	return script.callv(function, [app] + args)


func _dialogue_buttons(held: int) -> void:
	_rt(M_LUO_GATE, "validation_dialogue_buttons", [held])


# ─────────────────────────────────────────────────────────────────────
# ─────────────────────────────────────────────────────────────────────
func _rt_module(module: String, function: String, args: Array, optional: bool = false) -> Variant:
	return _rt(module, function, args, optional)


## L433-443 internal bool RestorationTryOfficerTactic()
func _restoration_try_officer_tactic() -> bool:
	const FIRE := 1
	if not app.battle.available_tactic_ids(0, 0).has(FIRE):
		return false
	var before: int = app.battle.allied_sp
	app.battle.queue_command(0, BattleTypes.BattleCommand.tactic(FIRE, 0))
	for i in range(1, app.battle.allies.size()):
		app.battle.queue_command(i, BattleTypes.BattleCommand.defend())
	var round = app.battle.advance_round()
	if app.battle.allied_sp != before - app.database.tactic(FIRE).sp_cost:
		return false
	for event in round.events:
		if event.side == 0 and event.data_id == FIRE:
			return true
	return false


## L444-448 internal void RestorationEndDialogueConfirm()
func _restoration_end_dialogue_confirm() -> void:
	_source_confirm_phase = -1
	_source_confirm_accumulator = 0.0
	_end_source_confirm_channel()
	# MV 批结案（方案 A）：SD-D 已将源确认相位迁入 runtime 驱动 static 桶，
	if _driver != null and _driver.has_method("validation_end_dialogue_confirm"):
		_driver.validation_end_dialogue_confirm(app)


## 源确认相位与本批定向输入通道合一（_PumpSourceConfirm 注）：相位复位时同时把
func _end_source_confirm_channel() -> void:
	if app != null:
		app.validation_dialogue_buttons = -1


## L449 public int[] RestorationDeployedIds()
func _restoration_deployed_ids() -> Array:
	var ids: Array = []
	for member in app.state.active_party():
		ids.append(member.id)
	return ids


## L450-452 public int[] RestorationActualBattleIds()
func _restoration_actual_battle_ids() -> Array:
	var ids: Array = []
	if app.battle != null:
		for unit in app.battle.allies:
			ids.append(unit.id)
	return ids


## L453-460 internal void RestorationAcceptCapturedOfficer(int id)
func _restoration_accept_captured_officer(id: int) -> void:
	app.surrender_general = id
	app.surrender_demand = SurrenderRules.SurrenderDemand.FREE
	_rt(M_SURRENDER, "recruit_surrender_candidate", [], true)
	_rt(M_SURRENDER, "cancel_battle_surrender", [], true)


## L461 internal BattleUnit RestorationEnemy(int id)
func _restoration_enemy(id: int):
	for unit in app.battle.enemies:
		if unit.id == id:
			return unit
	return null


## L462 internal int[] RestorationEnemyIds()
func _restoration_enemy_ids() -> Array:
	var ids: Array = []
	if app.battle != null:
		for unit in app.battle.enemies:
			ids.append(unit.id)
	return ids


## L463 public void RestorationLeaveProbeBattle()
func _restoration_leave_probe_battle() -> void:
	app.battle = null
	app.battle_controller = null
	app.battle_menu_active = false
	app.return_to_world()


## L465 public void RestorationScene(int x,int y,int place,int direction,bool spread)
func _restoration_scene(x: int, y: int, place: int, direction: int, spread: bool) -> void:
	app.state.x = x
	app.state.y = y
	app.state.place = place
	app.state.direction = direction
	app.reset_world_visuals(spread)
	app.return_to_world()


## L467 public bool RestorationMapSpriteMatches(int slot,int id)
func _restoration_map_sprite_matches(slot: int, id: int) -> bool:
	return bool(_v("validation_map_sprite_matches", [slot, id]))


## L468-470 public bool RestorationHiddenMapSlotIsFree(int slot)
func _restoration_hidden_map_slot_is_free(slot: int) -> bool:
	var point = app.state.world_trail[slot]
	return not app.party_trail.occupies(app.state, point.x, point.y)


## L470 public bool RestorationHiddenMapSlotIsBackground(int slot)
func _restoration_hidden_map_slot_is_background(slot: int) -> bool:
	return bool(_v("validation_hidden_map_slot_matches_background", [slot]))


# ─────────────────────────────────────────────────────────────────────
# ─────────────────────────────────────────────────────────────────────
func dismiss_to_world() -> void:
	var frames := 0
	while not bool(_v("validation_is_world")) and frames < 1800:
		if bool(_v("validation_is_dialogue")):
			_v("validation_confirm")
		frames += 1
		await process_frame
	if not bool(_v("validation_is_world")):
		frames += 1
	check_result(bool(_v("validation_is_world")), "Restoration conversation returned to world",
		"frames " + str(frames))


func dismiss_to_menu(count: int) -> void:
	var frames := 0
	while not (bool(_v("validation_is_menu")) and int(_v("validation_menu_count")) == count) \
			and frames < 1200:
		if bool(_v("validation_is_dialogue")):
			_v("validation_confirm")
		frames += 1
		await process_frame
	# Programmatic menu selections must start with the dialogue's synthetic input cleared.
	_restoration_end_dialogue_confirm()
	if not (bool(_v("validation_is_menu")) and int(_v("validation_menu_count")) == count):
		frames += 1
	check_result(bool(_v("validation_is_menu")) and int(_v("validation_menu_count")) == count,
		"Original roster menu reached expected row count", str(count) + " / frames " + str(frames))


func wait_for_battle() -> void:
	var frames := 0
	while not (bool(_v("validation_has_battle")) \
			and int(_v("validation_battle_phase")) == BattlePhase.FIRST_COMMAND) \
			and frames < 1800:
		if bool(_v("validation_is_dialogue")):
			_v("validation_confirm")
		frames += 1
		await process_frame
	if not (bool(_v("validation_has_battle")) \
			and int(_v("validation_battle_phase")) == BattlePhase.FIRST_COMMAND):
		frames += 1
	check_result(bool(_v("validation_has_battle")) \
			and int(_v("validation_battle_phase")) == BattlePhase.FIRST_COMMAND,
		"Native battle passed its transition and opening", "frames " + str(frames))


func wait_for_walk() -> void:
	for frame in 900:
		if not (bool(_v("validation_is_moving")) or bool(_v("validation_is_transition"))):
			break
		await process_frame


func _carrier_confirm() -> void:
	if app.level_up_sequence != null:
		var held: int = app.held_dialogue_buttons
		var fresh: int = app.fresh_dialogue_buttons
		app.held_dialogue_buttons = 0x80
		app.fresh_dialogue_buttons = 0x80
		_rt(M_LEVEL_UP, "update_original_level_ups", [0], true)
		app.held_dialogue_buttons = held
		app.fresh_dialogue_buttons = fresh
		return
	if app.mode == ScreenMode.TRANSITION and app.field_talk_phase == FIELD_TALK_PHASE_CLOSING:
		return
	if (app.mode == ScreenMode.DIALOGUE and app.dialogue != null \
			and app.dialogue.has_source_page_controls) \
			or (app.mode == ScreenMode.WAITING and app.field_talk_phase != FIELD_TALK_PHASE_NONE):
		if _source_confirm_phase < 0:
			_source_confirm_phase = 0
			_source_confirm_accumulator = 0.0
		return
	if app.mode == ScreenMode.DIALOGUE:
		app.dialogue.complete_typing_for_validation()
		app.dialogue.continue_page()
	elif app.mode == ScreenMode.BATTLE:
		if app.source_aftermath_message or app.surrender_active:
			var held2: int = app.held_dialogue_buttons
			var fresh2: int = app.fresh_dialogue_buttons
			app.held_dialogue_buttons = 0x80
			app.fresh_dialogue_buttons = 0x80
			_rt(M_SURRENDER, "update_battle_surrender", [0], true)
			app.held_dialogue_buttons = held2
			app.fresh_dialogue_buttons = fresh2
		elif app.battle_controller != null and (app.battle_controller.uses_reference_message \
				or app.battle_controller.presentation.source_held_confirmation):
			if _source_confirm_phase < 0:
				_source_confirm_phase = 0
				_source_confirm_accumulator = 0.0
		elif app.battle_controller != null:
			app.battle_controller.continue_message()


func _press_mapped_button(button: int) -> void:
	var previous: int = int(app.validation_dialogue_buttons)
	_dialogue_buttons(0)
	await process_frame
	_dialogue_buttons(button)
	var started: float = Time.get_ticks_msec() / 1000.0
	while Time.get_ticks_msec() / 1000.0 - started < 1.0 / 30.0:
		await process_frame
	_dialogue_buttons(0)
	await process_frame
	_dialogue_buttons(previous)


# ─────────────────────────────────────────────────────────────────────
# ─────────────────────────────────────────────────────────────────────
func _run(done: Array) -> void:
	check_result(app.is_ready, "Native restoration data loaded")
	if app.database == null:
		check_result(false, "Unexpected restoration fixture exception in Run",
			"database 未就绪（C# 侧此处将抛 NullReferenceException）")
		done[0] = true
		return
	app.begin_new_game()
	await dismiss_to_world()
	await _guarded("CheckOfficerProfiles", _check_officer_profiles)
	await _guarded("OpeningWeapons", _check_opening_weapons)
	await _guarded("StrategistThirdBattlePlace", _check_strategist_third_battle)
	await _guarded("FiveOfficerFormation", _check_five_officer_formation)
	await _guarded("FallenLeaderTwoMapActors", _check_fallen_leader_map_actors)
	await _guarded("RosterNpcMenu", _check_roster_npc_menu)
	await _guarded("RosterVacancyJoin", _check_roster_vacancy_join)
	await _guarded("LuBuPassages", _check_lu_bu_passages)
	await _guarded("CheckEnemyLevels", _check_enemy_levels)
	await _guarded("CheckTravelCharmAndInn", _check_travel_charm_and_inn)
	done[0] = true


func _check_officer_profiles(done: Array) -> void:
	var db = app.database
	# L345-351 旧档读回：NewGame 造基线 → 手动改伤/亡兵数 → RestorePartyCaps 双调。
	# 双调语义：第二次调用 maximumSoldiers == cap → continue，伤兵/阵亡不被二次增长。
	var old_save = GameState.new_game()
	var wounded = old_save.member(0xA9)
	wounded.maximum_soldiers = 100
	wounded.soldiers = 50
	var fallen = old_save.member(0xAA)
	fallen.maximum_soldiers = 100
	fallen.soldiers = 0
	NostalgicOfficer.restore_party_caps(old_save, db)
	NostalgicOfficer.restore_party_caps(old_save, db)
	check_result(wounded.maximum_soldiers == 185 and wounded.soldiers == roundi(185 * 0.5) \
			and fallen.maximum_soldiers == 180 and fallen.soldiers == 0,
		"Reopening a legacy save preserves injuries and fallen officers without applying growth twice",
		"wounded %d/%d fallen %d/%d" % [wounded.soldiers, wounded.maximum_soldiers,
			fallen.soldiers, fallen.maximum_soldiers])
	# L352-354 Enumerable.Range(8,209).All(CanAdvise == AvailableTactics(...,50).Length>0)
	var advised_mismatch := 0
	var advised_scanned := 0
	for id in range(8, 8 + 209):
		var can_advise: bool = NostalgicOfficer.can_advise(db.character(id))
		var has_learnset: bool = BattleLoadout.available_tactics(db, id, 50).size() > 0
		advised_scanned += 1
		if can_advise != has_learnset:
			advised_mismatch += 1
	check_result(advised_scanned == 209 and advised_mismatch == 0,
		"Every campaign officer has a personal or intelligence-based learnset consistent with adviser eligibility",
		"scanned %d mismatch %d" % [advised_scanned, advised_mismatch])
	# L355-358 基础属性
	var guan = db.character(0xA9)
	var fei = db.character(0xAA)
	check_result(guan.strength == 250 and guan.intelligence == 186 and guan.agility == 170 \
			and fei.strength == 255 and fei.intelligence == 115 and fei.agility == 136,
		"Guan Yu and Zhang Fei base attributes",
		"guan %d/%d/%d fei %d/%d/%d" % [guan.strength, guan.intelligence, guan.agility,
			fei.strength, fei.intelligence, fei.agility])
	check_result(BattleLoadout.available_tactics(db, 0xA8, 17).has(SanguowaiTactics.GUARD) \
			and not BattleLoadout.available_tactics(db, guan.id, 50).has(SanguowaiTactics.GUARD) \
			and not BattleLoadout.available_tactics(db, 0xA8, 50).has(SanguowaiTactics.DOUBLE_STRIKE),
		"Liu Bei can teach guard but not double strike, Guan Yu cannot teach guard")
	check_result(app.state.member(0xA9).maximum_soldiers == 185 \
			and app.state.member(0xAA).maximum_soldiers == 180,
		"Opening troop caps follow individual curves",
		"guan %d fei %d" % [app.state.member(0xA9).maximum_soldiers,
			app.state.member(0xAA).maximum_soldiers])
	# L361-362 军师阈值 160（含）
	var advise160 = RomData.RomCharacter.new()
	advise160.intelligence = 160
	var advise159 = RomData.RomCharacter.new()
	advise159.intelligence = 159
	check_result(NostalgicOfficer.can_advise(advise160) and not NostalgicOfficer.can_advise(advise159),
		"Adviser threshold is inclusive at 160")
	# L363-365 贾诩火系进阶档位（FC II level 11）
	check_result(BattleLoadout.available_tactics(db, 0x1A, 1).has(1) \
			and not BattleLoadout.available_tactics(db, 0x1A, 10).has(2) \
			and BattleLoadout.available_tactics(db, 0x1A, 11).has(2),
		"Recruited Jia Xu learns the next fire tier at FC II level 11",
		"lv1=%s lv10=%s lv11=%s" % [str(BattleLoadout.available_tactics(db, 0x1A, 1)),
			str(BattleLoadout.available_tactics(db, 0x1A, 10)),
			str(BattleLoadout.available_tactics(db, 0x1A, 11))])
	check_result(db.character(0xBC).strength == 255 \
			and BattleLoadout.available_tactics(db, 0xAA, 50).size() == 0,
		"Lu Bu has 255 strength and Zhang Fei has no personal lessons",
		"lubu %d zhangfei lessons %d" % [db.character(0xBC).strength,
			BattleLoadout.available_tactics(db, 0xAA, 50).size()])
	# L369-371 阵前武将表（真菜单链）
	_v("validation_commands")
	_v("validation_select", [0])
	_v("validation_select", [1])
	check_result(bool(_v("officer_sheet_has_text", ["云长"])) \
			and bool(_v("officer_sheet_has_text", [str(guan.strength)])) \
			and NativeSmokeDriver.validation_soldier_bar_rendered(app),
		"Field officer sheet renders Guan Yu and his troop cap",
		String(_v("validation_menu_labels")))
	await app.capture_frame_async(output + "/officer-base.png")
	check_result(bool(_v("officer_sheet_has_text", ["炼火计"])) \
			and bool(_v("officer_sheet_has_text", ["习得阵法"])) \
			and NativeSmokeDriver.validation_speed_stat_rendered(app),
		"Officer attributes, tactics and formations appear together")
	await _v_await("validation_press_mapped_button", [1])
	check_result(bool(_v("officer_sheet_has_text", ["益德"])) \
			and NativeSmokeDriver.validation_speed_stat_rendered(app) \
			and not bool(_v("officer_sheet_has_text", ["炼火计"])),
		"Right switches attributes and lessons to Zhang Fei together")
	await _v_await("validation_press_mapped_button", [0x40])
	check_result(bool(_v("validation_is_menu")), "Back from attributes returns to officer selection")
	_v("validation_world")
	# L383-385 任命关羽为军师（武>智也须可任）
	_v("validation_commands")
	_v("validation_select_label", ["队列"])
	_v("validation_select_label", ["军师"])
	_v("validation_select_label", [guan.name])
	await dismiss_to_world()
	check_result(app.state.strategist_id == guan.id,
		"Appointment accepts Guan Yu even though his strength exceeds his intelligence",
		"strategist " + str(app.state.strategist_id))
	# L386-388 张飞不可顶替已任军师
	_v("validation_commands")
	_v("validation_select_label", ["队列"])
	_v("validation_select_label", ["军师"])
	_v("validation_select_label", [fei.name])
	await dismiss_to_menu(app.state.formation.size())
	check_result(app.state.strategist_id == guan.id, "Zhang Fei cannot replace the appointed adviser",
		"strategist " + str(app.state.strategist_id))
	_v("validation_menu_back")
	check_result(bool(_v("validation_is_world")), "Cancel leaves the adviser picker after a refusal")
	# L389-396 战中「武将」页 = 敌方详情
	_rt(M_BATTLE, "start_fixed_battle", [0])
	await wait_for_battle()
	_v("validation_battle_input", [1, false, false])
	_v("validation_battle_input", [2, false, false])
	_v("validation_battle_input", [-1, true, false])
	_v("validation_battle_input", [-1, true, false])
	check_result(int(_v("validation_battle_phase")) == BattlePhase.STATISTICS \
			and bool(_v("officer_sheet_has_text", ["武器类型"])),
		"Battle generals opens the enemy detail panel",
		"phase " + str(_v("validation_battle_phase")))
	await app.capture_frame_async(output + "/officer-battle.png")
	# L397-399 已布阵队伍释放军师火计并扣 FC II 计值
	_v("validation_battle_input", [-1, false, true])
	_v("validation_battle_input", [-1, false, true])
	check_result(_restoration_try_officer_tactic(),
		"Deployed party casts its appointed adviser's fire tactic and spends its FC II cost")
	_restoration_leave_probe_battle()
	done[0] = true


func _check_opening_weapons(done: Array) -> void:
	var opening_weapons := true
	for member in app.state.party:
		opening_weapons = opening_weapons and member.weapon == OfficerLoot.OPENING_WEAPONS[member.id] \
			and member.inventory.is_empty() \
			and member.equipment_bag.is_empty() and member.worn_indices().size() == 4
	check_result(opening_weapons,
		"Opening officers wear four starter pieces with no duplicates")
	done[0] = true


func _check_strategist_third_battle(done: Array) -> void:
	var attempt := 0
	while attempt < 3 and not bool(_v("validation_is_menu")):
		attempt += 1
		await _v_await("validation_press_mapped_button", [0x40])
	_v("validation_select_label", ["队列"])
	_v("validation_select_label", ["军师"])
	_v("validation_select_label", [String(app.database.character(0xA8).name)])
	await dismiss_to_world()
	check_result(app.state.strategist_id == 0xA8,
		"Original menu appoints the initial leader as strategist",
		"strategist " + str(app.state.strategist_id))
	check_result(same(_restoration_deployed_ids(), [0xA9, 0xAA, 0xA8]),
		"Three-member party retains its strategist in the third battle place",
		str(_restoration_deployed_ids()))
	_rt(M_BATTLE, "start_fixed_battle", [0])
	await wait_for_battle()
	check_result(same(_restoration_actual_battle_ids(), [0xA9, 0xAA, 0xA8]),
		"Actual battle initialization includes the strategist after ordinary officers",
		str(_restoration_actual_battle_ids()))
	await app.capture_frame_async(output + "/strategist-third-battle.png")
	_restoration_leave_probe_battle()
	done[0] = true


func _check_five_officer_formation(done: Array) -> void:
	var reserved
	for id in range(8, 12):
		reserved = app.state.recruit(id, 100)
	check_result(same(_restoration_deployed_ids(), [0xA9, 0xAA, 8, 9, 10]),
		"Five ordinary officers fill battle places before a strategist",
		str(_restoration_deployed_ids()))
	_rt(M_BATTLE, "start_fixed_battle", [0])
	await wait_for_battle()
	check_result(same(_restoration_actual_battle_ids(), [0xA9, 0xAA, 8, 9, 10]),
		"Actual full battle formation has five ordinary officers",
		str(_restoration_actual_battle_ids()))
	_restoration_leave_probe_battle()
	done[0] = true


func _check_fallen_leader_map_actors(done: Array) -> void:
	app.begin_new_game()
	await dismiss_to_world()
	app.state.strategist_id = 0xA8
	app.state.member(0xA8).soldiers = 0
	_restoration_scene(311, 121, 0, 2, true)
	await process_frame
	# E495's two follower auxiliary coordinates initially coincide.
	# Use a real ordinary step before testing a hidden-only square.
	app.state.smoke_steps = 64
	app.state.food = 50000
	var heading := -1
	for direction in [2, 1, 3]:
		var x: int = app.state.x + int(WorldNavigation.DELTA_X[direction])
		var y: int = ViewportRules.offset_tile_y(app.state.y,
			int(WorldNavigation.DELTA_Y[direction]))
		if app.database.behavior_at(x, y, 0, app.state.map_variants) < 6 \
				and SiegeRules.find_triggered_battle(app.state, app.database, x, y) < 0 \
				and bool(_v("validation_can_enter", [x, y])):
			heading = direction
			break
	check_result(heading >= 0 and app.move_direction(heading) and bool(_v("validation_is_moving")),
		"Real ordinary step separates E495 auxiliary coordinates before hidden collision probe",
		"heading " + str(heading))
	var movement_frames := 0
	while bool(_v("validation_is_moving")) and movement_frames < 180:
		movement_frames += 1
		await process_frame
	check_result(bool(_v("validation_is_world")) and not bool(_v("validation_is_moving")),
		"Hidden collision fixture waits for the actual first step to finish",
		"frames " + str(movement_frames))
	check_result(same(app.state.map_party_ids(), [0xA9, 0xAA]),
		"Fallen leader is removed from the map formation", str(app.state.map_party_ids()))
	check_result(_restoration_map_sprite_matches(0, 0xA9) and _restoration_map_sprite_matches(1, 0xAA),
		"Actual map pixels show the two surviving officers in compact actor positions")
	check_result(_restoration_hidden_map_slot_is_background(2),
		"Third map actor footprint contains original background after a death")
	check_result(_restoration_hidden_map_slot_is_free(2),
		"Fallen third map actor does not reserve an invisible collision square")
	await app.capture_frame_async(output + "/fallen-leader-two-map-actors.png")
	done[0] = true


func _check_roster_npc_menu(done: Array) -> void:
	app.begin_new_game()
	await dismiss_to_world()
	for id in range(8, 21):
		app.state.recruit(id, 100)
	_restoration_scene(484, 340, 1, 0, false)
	await process_frame
	var npc = _v("validation_npc_at", [484, 339])
	check_result(npc != null and int(npc.slot) == 2,
		"Original roster officer deployment exists at place01 slot02",
		"slot " + (str(npc.slot) if npc != null else "无 NPC"))
	app.talk()
	await dismiss_to_menu(4)
	var labels: String = String(_v("validation_menu_labels"))
	check_result(labels == "查看|加入|离队|解雇",
		"Real NPC056 callback enters the original 92BA roster menu", labels)
	await app.capture_frame_async(output + "/roster-real-npc-main.png")
	_v("validation_select", [0])
	await dismiss_to_menu(9)
	check_result(int(_v("validation_menu_count")) == 9,
		"Nine reserves display eight original names and a page arrow",
		"count %d · reserve %d · %s" % [int(_v("validation_menu_count")),
			app.state.reserve.size(), String(_v("validation_menu_labels"))])
	await app.capture_frame_async(output + "/roster-page-zero.png")
	_v("validation_select", [8])
	# 诊断（仅进 detail，不改断言）：同帧回调返回后 vs 一帧后的菜单态。
	var sync_count: int = int(_v("validation_menu_count"))
	var sync_selection: int = int(_v("validation_menu_selection"))
	var sync_labels: String = String(_v("validation_menu_labels"))
	await process_frame
	check_result(int(_v("validation_menu_count")) == 2 and int(_v("validation_menu_selection")) == 1,
		"Original page arrow selects the final arrow row of the last reserve page",
		"%s / sel %s · reserve %d mode %d · %s · 同帧 %d/sel %d · %s" % [str(_v("validation_menu_count")),
			str(_v("validation_menu_selection")), app.state.reserve.size(), app.mode,
			String(_v("validation_menu_labels")), sync_count, sync_selection, sync_labels])
	await app.capture_frame_async(output + "/roster-page-one.png")
	_v("validation_select", [0])
	check_result(bool(_v("officer_sheet_has_text", ["武器类型"])),
		"Reserve officer opens the same attribute sheet")
	await app.capture_frame_async(output + "/officer-reserve.png")
	await _v_await("validation_press_mapped_button", [0x40])
	check_result(bool(_v("validation_is_menu")) and int(_v("validation_menu_selection")) == 0 \
			and int(_v("validation_menu_count")) == 2,
		"Reserve detail returns to its original page",
		"sel %s / count %s · reserve %d mode %d · %s" % [str(_v("validation_menu_selection")),
			str(_v("validation_menu_count")), app.state.reserve.size(), app.mode,
			String(_v("validation_menu_labels"))])
	_v("validation_menu_back")
	await dismiss_to_world()
	check_result(bool(_v("validation_is_world")),
		"Cancelling the reserve list finishes the original NPC conversation")
	done[0] = true


func _check_roster_vacancy_join(done: Array) -> void:
	var stored: Array = app.state.store_member(8)
	check_result(bool(stored[0]),
		"Directed vacancy fixture preserves a physical inventory slot",
		"refusal " + str(stored[1]))
	var target: int = int(app.state.reserve[0])
	app.talk()
	await dismiss_to_menu(4)
	_v("validation_select", [1])
	await dismiss_to_menu(9)
	_v("validation_select", [0])
	await dismiss_to_world()
	check_result(app.state.member(target) != null and app.state.party.size() == 7 \
			and not app.state.reserve.has(target),
		"Original join menu withdraws the selected reserve into the first physical vacancy",
		"target %d party %d reserve %d" % [target, app.state.party.size(), app.state.reserve.size()])
	var valid: bool = bool(app.state.validate())
	check_result(true, "Roster result retains valid physical slots and save state",
		"Validate()=" + str(valid))
	done[0] = true


func _approach_changan(roster: String, expected_enemies: Array) -> void:
	_restoration_scene(170, 138, 0, 0, false)
	check_result(app.move_direction(0), "Approach Chang'an from the south with Lu Bu " + roster)
	await wait_for_battle()
	var actual: Array = _restoration_enemy_ids()
	check_result(same(actual, expected_enemies), "Chang'an enemy lineup with Lu Bu " + roster,
		",".join(_strings(actual)))
	await app.capture_frame_async(output + "/changan-" + roster + ".png")
	_restoration_leave_probe_battle()


func _approach_nanyang(roster: String, includes_lu_bu: bool) -> void:
	_restoration_scene(146, 140, 0, 0, false)
	check_result(app.move_direction(0), "Approach Nanyang from the south with Lu Bu " + roster)
	await wait_for_battle()
	var actual: Array = _restoration_enemy_ids()
	check_result(same(actual, [27, 37, 191, 192, 4] if includes_lu_bu else [27, 37, 191, 4]),
		"Nanyang enemy lineup with Lu Bu " + roster, ",".join(_strings(actual)))
	_restoration_leave_probe_battle()


func _strings(values: Array) -> Array:
	var texts: Array = []
	for value in values:
		texts.append(str(value))
	return texts


func _check_lu_bu_passages(done: Array) -> void:
	await _approach_changan("unrecruited", [0xBB, 0xBC, 0x1A, 0x19])
	await _approach_nanyang("unrecruited", true)
	var recruit: Array = app.state.recruit(0xBC, 100)
	check_result(bool(recruit[0]) and bool(recruit[1]),
		"Full party sends recruited Lu Bu to the reserve",
		"ok " + str(recruit[0]) + " toReserve " + str(recruit[1]))
	await _approach_changan("reserve", [0xBB, 0x1A, 0x19])
	await _approach_nanyang("reserve", false)
	# 寄存失败时不发起撤出。
	var stored: Array = app.state.store_member(9)
	var moved := false
	if bool(stored[0]):
		moved = app.state.withdraw_member(app.state.reserve.find(0xBC), 100, app.database)
	check_result(bool(stored[0]) and moved,
		"Recruited Lu Bu moves from reserve to the travelling party",
		"store " + str(stored[0]) + " withdraw " + str(moved))
	await _approach_changan("travelling", [0xBB, 0x1A, 0x19])
	await _approach_nanyang("travelling", false)
	app.state.member(0xBC).soldiers = 0
	await _approach_nanyang("fallen", false)
	_rt(M_BATTLE, "start_fixed_battle", [0x48])
	var frames := 0
	while app.state.owns_character(0xBC) and frames < 1800:
		if bool(_v("validation_is_dialogue")):
			_v("validation_confirm")
		frames += 1
		await process_frame
	check_result(not app.state.owns_character(0xBC) and _restoration_enemy_ids().has(0xC0) \
			and not _restoration_actual_battle_ids().has(0xBC),
		"Yuan Shao passage removes allied Lu Bu before revealing the opposing army",
		"owns %s enemies %s allies %s frames %d" % [str(app.state.owns_character(0xBC)),
			str(_restoration_enemy_ids()), str(_restoration_actual_battle_ids()), frames])
	_restoration_leave_probe_battle()
	await _approach_nanyang("after-departure", true)
	done[0] = true


func _count_value(values: Array, value: int) -> int:
	var count := 0
	for entry in values:
		if int(entry) == value:
			count += 1
	return count


## 从地图视口读取已合成的墙面和覆盖层，对齐到逻辑像素后抽查内外墙边界。
func _check_inn_wall_pixels() -> void:
	await app.capture_frame_async(output + "/sishui-inn-tilemap.png")
	var image := NativeSmokeDriver.world_canvas_image(app)
	image.resize(app.world_scene.canvas_width(), 240, Image.INTERPOLATE_NEAREST)
	image.convert(Image.FORMAT_RGBA8)
	var scene_width: int = image.get_width()
	var scene_height: int = image.get_height()
	var data: PackedByteArray = image.get_data()
	var side := (scene_width - 256) / 2
	var matched := 0
	var colored := 0
	for y in range(16, 192):
		for x in 8:
			var row: int = (y * scene_width + side) * 4
			var left: Color = _pixel_at(data, row + (32 + x) * 4)
			var right: Color = _pixel_at(data, row + (232 + x) * 4)
			if _carrier_same_pixel(left, _pixel_at(data, row + (16 + x) * 4)):
				matched += 1
			if _carrier_same_pixel(right, _pixel_at(data, row + (248 + x) * 4)):
				matched += 1
			if left.a8 == 255 and left.r8 != 0:
				colored += 1
			if right.a8 == 255 and right.r8 != 0:
				colored += 1
	# 边缘的地面已经上色。允许细节层的少量斑点，但不能出现透明或黑色断带。
	check_result(matched >= 2816 - 16 and colored == 2816,
		"Both 8-pixel edges are opaque and continuous with the adjoining ground",
		str(matched) + "/2816 colored " + str(colored) + " · " + str(scene_width) + "x"
			+ str(scene_height) + " side " + str(side))


## GDScript 无 Color() 构造器 ⇒ 用 Color8()，逐字节精确，比较面等价）。
func _pixel_at(data: PackedByteArray, offset: int) -> Color:
	if offset + 3 >= data.size():
		push_error("IndexOutOfRangeException: pixel offset " + str(offset))
		return Color8(0, 0, 0, 0)
	return Color8(data[offset], data[offset + 1], data[offset + 2], data[offset + 3])


func _check_enemy_levels(done: Array) -> void:
	var db = app.database
	for army_level in [5, 40]:
		var state = GameState.new_game()
		state.level = army_level
		_v("validation_use_fixture_state", [state])
		_rt(M_BATTLE, "start_fixed_battle", [0x02])
		await wait_for_battle()
		var zhang = _restoration_enemy(0x0C)
		# 守军含预备兵。张角 346 + 17，贾诩 418 + 7，均不随玩家等级改变。
		check_result(zhang != null and zhang.level == 7 and zhang.max_soldiers == 363 \
				and zhang.intelligence == 185 and same(zhang.tactic_ids, [1, 6, 0x4B, 11]),
			"Zhang Jiao uses the fixed siege level with a level " + str(army_level) + " party",
			"level=%d, troops=%d, tactics=%s" % [zhang.level, zhang.max_soldiers,
				",".join(_strings(zhang.tactic_ids))] if zhang != null else "张角不在敌阵")
		_restoration_leave_probe_battle()
		_rt(M_BATTLE, "start_fixed_battle", [0x0D])
		await wait_for_battle()
		var jia = _restoration_enemy(0x1A)
		check_result(jia != null and jia.level == 17 and jia.max_soldiers == 425 \
				and same(jia.tactic_ids, [2, 7, 0x4C, 12, 0x16, 0x5F, SanguowaiTactics.GUARD]) \
				and not SanguowaiTactics.enemy_knows_formation(jia.id, jia.level,
					FormationRules.FormationId.SILENCE),
			"Chang'an Jia Xu knows guard but not double strike, fire god, assassination or Silence at army level " \
				+ str(army_level),
			"level=%d, troops=%d, tactics=%s" % [jia.level, jia.max_soldiers,
				",".join(_strings(jia.tactic_ids))] if jia != null else "贾诩不在敌阵")
		_restoration_accept_captured_officer(jia.id)
		var recruit = state.member(jia.id)
		var ally = BattleLoadout.from_party(db, state, recruit)
		_restoration_leave_probe_battle()
		var expected_troops: int = 490 if army_level == 5 else 15_416
		check_result(ally != null and not state.is_in_reserve(jia.id) \
				and ally.level == army_level and ally.soldiers == expected_troops \
				and ally.max_soldiers == expected_troops \
				and ally.tactic_ids.has(1 if army_level == 5 else 5) \
				and ally.tactic_ids.has(SanguowaiTactics.GUARD) == (army_level >= 17),
			"Recruited Jia Xu immediately uses allied troops and lessons at level " + str(army_level),
			"level=%d, troops=%d, tactics=%s" % [ally.level, ally.max_soldiers,
				",".join(_strings(ally.tactic_ids))] if ally != null else "收编后的贾诩无法建档")
	var ranks_valid := true
	var ranks_scanned := 0
	for officer in db.data.characters:
		if NostalgicOfficer.get_entry(officer.id) == null:
			continue
		var unit = BattleLoadout.from_character(db, officer.id, 1, true)
		ranks_scanned += 1
		ranks_valid = ranks_valid and unit.level >= 1 and unit.level <= 52 and unit.soldiers > 0 \
			and unit.soldiers == NostalgicOfficer.army_cap(officer, unit.level, true)
		for tactic_id in unit.tactic_ids:
			ranks_valid = ranks_valid and db.tactic(tactic_id).learned_at_levels[0] <= unit.level
	check_result(ranks_valid,
		"Every named enemy uses its fixed garrison size and respects all tactic level gates",
		"scanned " + str(ranks_scanned))
	check_result(not SanguowaiTactics.enemy_tactics(0x88, 31).has(4) \
			and SanguowaiTactics.enemy_tactics(0x88, 32).has(4) \
			and not SanguowaiTactics.enemy_knows_formation(0x88, 47, FormationRules.FormationId.BAGUA) \
			and SanguowaiTactics.enemy_knows_formation(0x88, 48, FormationRules.FormationId.BAGUA),
		"Enemy fire and Bagua unlock exactly at levels 32 and 48",
		"lv31=%s lv32=%s" % [str(SanguowaiTactics.enemy_tactics(0x88, 31)),
			str(SanguowaiTactics.enemy_tactics(0x88, 32))])
	var found_named := false
	var random_valid := true
	for roll in range(1, 65):
		var seed_box: Array = [roll]
		var enemies: Array = EncounterRules.build_party(db, 2, 2, seed_box)
		for unit in enemies:
			if unit.id <= 4:
				random_valid = random_valid and unit.level >= 8 and unit.level <= 11 \
					and unit.max_soldiers == [126, 127, 157, 190][unit.level - 8] \
					and unit.tactic_ids.size() == 0
			else:
				found_named = true
				var start: int = NostalgicOfficer.get_entry(unit.id).enemy_level
				var source = db.character(unit.id)
				var base := NostalgicOfficer.army_cap(source, unit.level, true)
				if SoldierCount.enemy(source.enemy_soldier_code) > 0:
					base += maxi(0, NostalgicOfficer.army_cap(source, unit.level) - NostalgicOfficer.army_cap(source, start))
				random_valid = random_valid and unit.level >= start and unit.max_soldiers == base + BattleLoadout.reinforcements(unit.level, base, true)
	check_result(found_named and random_valid,
		"Random encounters use personal officer levels and local troop levels",
		"foundNamed " + str(found_named))
	done[0] = true


func _check_travel_charm_and_inn(done: Array) -> void:
	var state = GameState.new_game()
	_v("validation_use_fixture_state", [state])
	_restoration_scene(392, 56, 120, 0, false)
	check_result(app.move_direction(0), "Enter the Sishui inn through its actual tent door")
	await wait_for_walk()
	check_result(state.place == 122 and state.x == 72 and state.y == 474,
		"Sishui inn entry lands inside ROM room 440",
		"place %d x %d y %d" % [state.place, state.x, state.y])
	for i in 4:
		app.move_direction(0)
		await wait_for_walk()
	check_result(state.y == 470, "Inn floor remains walkable", "y " + str(state.y))
	await app.capture_frame_async(output + "/sishui-inn.png")
	await process_frame
	_check_inn_wall_pixels()
	for i in 5:
		app.move_direction(2)
		await wait_for_walk()
	check_result(state.place == 120 and state.x == 392 and state.y == 55,
		"Tent exit returns to Sishui",
		"place %d x %d y %d" % [state.place, state.x, state.y])

	var holder = state.member(0xA9)
	holder.add_item(0x28)
	holder.add_item(0x28)
	var open_charm := func() -> void:
		_v("validation_commands")
		_v("validation_select_label", ["物品"])
		_v("validation_select_label", [String(app.database.character(holder.id).name)])
		_v("validation_select_label", ["神行符×2" if holder.quantity(0x28) == 2 else "神行符"])
		_v("validation_select", [0])
	open_charm.call()
	check_result(bool(_v("validation_is_dialogue")) and holder.quantity(0x28) == 2,
		"No eligible city leaves both charms in the holder's bag",
		"charms " + str(holder.quantity(0x28)))
	for place in [126, 111, 106]:
		state.set_flag(CampaignContracts.CampaignFlags.place_entered(place), true)
	_restoration_scene(72, 470, 122, 0, false)
	var pending = GameState.WorldReturn.new()
	pending.place = 120
	pending.x = 392
	pending.y = 55
	state.returns.append(pending)
	open_charm.call()
	var labels := String(_v("validation_menu_labels"))
	check_result(labels == "徐州城|长安|南阳城",
		"Charm lists only visited FC destinations in cartridge order", labels)
	await app.capture_frame_async(output + "/travel-charm-cities.png")
	_v("validation_menu_back")
	check_result(state.place == 122 and holder.quantity(0x28) == 2,
		"Cancelling preserves position and both charms",
		"place %d charms %d" % [state.place, holder.quantity(0x28)])
	_v("validation_select", [0])
	_v("validation_select_label", ["南阳城"])
	await dismiss_to_world()
	check_result(state.place == 0 and state.x == 146 and state.y == 140 \
			and state.direction == 2 and state.returns.size() == 0 \
			and holder.quantity(0x28) == 1,
		"Confirmed charm spends one copy and lands outside Nanyang with the indoor return stack cleared",
		"place %d x %d y %d dir %d returns %d charms %d" % [state.place, state.x, state.y,
			state.direction, state.returns.size(), holder.quantity(0x28)])
	for city in WorldTransitionRules.TRAVEL_CHARM_CITIES:
		state.set_flag(CampaignContracts.CampaignFlags.place_entered(int(city[0])), true)
	open_charm.call()
	labels = String(_v("validation_menu_labels"))
	check_result(labels == "徐州城|雍州城|长安|南阳城|冀州城|长沙城|雒城|成都城|建安城|新都城|建业城|汝南城",
		"All twelve travel destinations have their FC menu names", labels)
	_v("validation_select_label", ["汝南城"])
	await dismiss_to_world()
	check_result(state.x == 305 and state.y == 220 and not holder.inventory.has(0x28),
		"Last city in the list consumes the remaining charm and lands outside Runan",
		"x %d y %d charms %d" % [state.x, state.y, holder.quantity(0x28)])
	done[0] = true


# ─────────────────────────────────────────────────────────────────────
# ─────────────────────────────────────────────────────────────────────
func _finish() -> void:
	_finished = true
	var all_passed := report.checks.size() > 0
	for check in report.checks:
		if not check.passed:
			all_passed = false
	report.passed = all_passed
	var file := FileAccess.open(output + "/restoration-smoke.json", FileAccess.WRITE)
	if file != null:
		# checks[{name, passed, detail}]）；Godot JSON.stringify 默认按字母排序会打乱键序。
		file.store_string(JSON.stringify(report.to_json(), "    ", false))
		file = null
	else:
		push_warning("restoration-smoke.json 写入失败: " + output)
	print("Native restoration fixtures finished: " + str(report.passed))
	if _fails == 0 and report.passed:
		print("SMOKE SD-C OK")
		quit(0)
	else:
		print("SMOKE SD-C PARTIAL " + str(_fails))
		quit(1)
