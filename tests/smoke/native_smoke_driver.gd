# tests/smoke/native_smoke_driver.gd
# MonoBehaviour 本体（L10-629 Start/Run/夹具）→ 本文件（extends SceneTree，SD-D
# 同文件 L631-935 partial GameApplication 校验面 → scripts/runtime/
# 硬编码消费该路径）。本文件对校验面一律 `NativeSmokeDriver.X(app, ...)` 直调
#
# 运行：Godot --path <proj> -s res://tests/smoke/native_smoke_driver.gd
#       可选 `-- --native-output <dir>`（默认 user://Verification，
#
#    catch 的 CheckResult(false,…)+终止 同构），报告仍落盘。
# 3. Report/Check/VisualSample 字段名与 JSON 键 1:1；JsonUtility.ToJson(report,
#    平台元数据键 unityVersion 值写 Godot 版本（SD-A R4 口径，键名不重映射）。
# 4. 像素断言一律读 PixelScreen CopyTopLeftPixels（任务书 + SD-A R6）；
#    ScreenCapture 回读 = get_viewport().get_texture().get_image()（SD-B R6），
#    「1920×1080==Screen」按 SD-A R6 组合取项映射为「回读==窗口==桌面」。
# 5. 输入=FC 位掩码赋值：ValidationPressMappedButton(0x80=A/0x40=B/0x20=SELECT)
# 6. Screen.fullScreen/FullScreenMode → window_get_mode()（SD-A 映射表）；
#    Display.main.systemWidth/Height → screen_get_size()。
#    （模块 static func 内 await app.get_tree().process_frame）。
# 8. DateTime.UtcNow.Ticks（诊断文件唯一名）→ Time.get_ticks_usec()。
# 9. 宿主前向字段：GameApplication.gd 现已声明 validation* 与 guanZhang*/
#    探测式补齐（缺才生成，装配回退安全网；探测结果写报告宿主行）。
# 10. 源对 Native*Smoke 姊妹件无静态调用（grep 证）；SD-A/B/C 五姊妹件各为
#     独立驱动入口，无本文件消费点 → 无 load 依赖（等待清单：不适用）。
extends SceneTree

# ─── 依赖模块 ───
const M_LUO_GATE := "res://game/story/game_luo_gate.gd"
const M_OPENING := "res://game/title/game_opening.gd"
const M_BATTLE := "res://game/battle/game_battle.gd"

const TRANSLATION_SHA256_EXPECTED := "d3b1eaf05069ab82796b66593f7d0b2fe6bf888718fcfa00bf527270d4df9e2e"

const BOOT_FRAMES := 30
## 看门狗：主循环异常停摆兜底（正常跑完 << 此值）。
const FRAME_BUDGET := 400000
## 单段帧预算（最重 battle 段 1800+1200+5000+… < 40000）。
const SEGMENT_FRAME_BUDGET := 40000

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


class VisualSample extends RefCounted:
	var fixture: String = ""
	var file: String = ""
	var unshaded_file: String = ""
	var frame: int = 0
	var stage: int = 0
	var stage_frame: int = 0
	var stage_frames: int = 0
	var palette_offset: int = 0
	var encounter_frame: int = 0
	var brightness: float = 0.0
	var subframe: float = 0.0
	var explicit_black: bool = false
	var pixels_black: bool = false

	func to_json() -> Dictionary:
		return {"fixture": fixture, "file": file, "unshadedFile": unshaded_file,
			"frame": frame, "stage": stage, "stageFrame": stage_frame,
			"stageFrames": stage_frames, "paletteOffset": palette_offset,
			"encounterFrame": encounter_frame, "brightness": brightness,
			"subframe": subframe, "explicitBlack": explicit_black,
			"pixelsBlack": pixels_black}


class Report extends RefCounted:
	var passed: bool = false
	var unity_version: String = ""
	var scope: String = ""
	var full_screen_capture_status: String = ""
	var full_screen_capture_method: String = ""
	var full_screen_capture_detail: String = ""
	var world_pixel_buffer_artifact: String = ""
	var checks: Array = []
	var visual_samples: Array = []

	func to_json() -> Dictionary:
		var rows: Array = []
		for check in checks:
			rows.append(check.to_json())
		var samples: Array = []
		for sample in visual_samples:
			samples.append(sample.to_json())
		return {"passed": passed, "unityVersion": unity_version, "scope": scope,
			"fullScreenCaptureStatus": full_screen_capture_status,
			"fullScreenCaptureMethod": full_screen_capture_method,
			"fullScreenCaptureDetail": full_screen_capture_detail,
			"worldPixelBufferArtifact": world_pixel_buffer_artifact,
			"checks": rows, "visualSamples": samples}


var report := Report.new()
var app = null
var output: String = "user://Verification"
var visual_run: int = 0
var host_fields: Array = []
var _fails: int = 0
var _frame_count: int = 0
var _finished: bool = false


func _initialize() -> void:
	print("── SD-D native smoke（NativeSmokeDriver.cs 移植）──")
	var args: Array = OS.get_cmdline_user_args()
	if args.is_empty():
		args = OS.get_cmdline_args()
	var index: int = args.find("--native-output")
	if index >= 0 and index + 1 < args.size():
		output = String(args[index + 1])
	DirAccess.make_dir_recursive_absolute(output)
	report.unity_version = "Godot " + String(Engine.get_version_info().get("string", "?"))
	report.scope = "Actual Windows player: fullscreen, original artwork and reference-ROM translation, native dialogue/walking, moving NPC tracking/collision/talk, gift, equipment, directed siege/battle and fixed-victory callback chain, save, joke, and a directed two-way 15-row region-boundary walking fixture. This is not a complete playthrough. [Godot port]"
	app = _make_app()
	await process_frame
	for frame in BOOT_FRAMES:
		await process_frame
	await _run()
	_finish()


## MainLoop 虚函数：看门狗（协程被脚本错误打断时兜底退出，避免挂死）。
func _process(_delta: float) -> bool:
	_frame_count += 1
	if not _finished and _frame_count > FRAME_BUDGET:
		print("Native player smoke finished: false")
		print("watchdog-frame-budget 超时（FrameBudget=" + str(FRAME_BUDGET) + "）")
		print("SMOKE SD-D PARTIAL " + str(_fails + 1))
		quit(1)
		return true
	return false


func _run() -> void:
	var segments: Array = [
		["Boot", _smoke_boot],                          # L60-67
		["NewGameOpening", _smoke_new_game_opening],       # L68-75（guard 可终止）
		["WorldStart", _smoke_world_start],               # L76-79
		["WalkToVillage", _smoke_walk_to_village],         # L80-82
		["extended_world", _smoke_extended_world],         # L83-86
		["VillageCapture", _smoke_village_capture],       # L87
		["merchant", _smoke_merchant],                   # L88-108
		["FieldMenu", _smoke_field_menu],                 # L109-139
		["SaveRoundTrip", _smoke_save_round_trip],         # L141-145
		["DirectedBattle", _smoke_directed_battle],       # L147-192（guard 可终止）
		["Himalaya", _smoke_himalaya],                   # L194-199
		["fixed_victory", _smoke_fixed_victory],           # L201-208
		["SceneCategories", _smoke_scene_categories],     # L212-229（guard 可终止）
		["RegionCrossing", _smoke_region_crossing],       # L230/L486-548
		["DeploymentFixtures", _smoke_deployment_fixtures],  # L231/L555-590
		["InnFixture", _smoke_inn_fixture],               # L232/L591-622
	]
	for segment in segments:
		var continue_run: bool = await _guarded(String(segment[0]), segment[1])
		if not continue_run:
			break


func _guarded(segment_name: String, body: Callable) -> bool:
	var done: Array = [false]
	var res: Array = [true]
	var before: int = report.checks.size()
	body.call(done, res)
	var waited := 0
	while not done[0] and waited < SEGMENT_FRAME_BUDGET:
		await process_frame
		waited += 1
	if not done[0]:
		check_result(false, "Unexpected native player exception in " + segment_name,
			"GDScript 段未完成（引擎脚本错误中止/预算 %d 帧超时），C# catch 分支同记失败并终止 Run" \
			% SEGMENT_FRAME_BUDGET)
		return false
	if report.checks.size() == before:
		print("  -- " + segment_name + " (no assertions)")
	return bool(res[0])


func check_result(condition: bool, check_name: String, detail: String = "") -> bool:
	var check := Check.new()
	check.name = check_name
	check.passed = condition
	check.detail = detail
	report.checks.append(check)
	if not condition:
		_fails += 1
		printerr("  FAIL " + check_name + (" | " + detail if detail != "" else ""))
	else:
		print("  ok   " + check_name + (" | " + detail if detail != "" else ""))
	return condition


func _make_app():
	var instance: GameApplication = load("res://game/main/main.tscn").instantiate()
	root.add_child(instance)
	return instance


func _rt(module: String, function: String, arguments: Array = []) -> Variant:
	if not ResourceLoader.exists(module):
		push_error("SD-D 依赖模块未落地: " + module)
		return null
	var script: GDScript = load(module)
	if script == null or not script.has_method(function):
		push_error("SD-D 跨批目标缺失: " + module + " :: " + function + "()")
		return null
	return script.callv(function, [app] + arguments)


func _mode_name(mode: int) -> String:
	match mode:
		DisplayServer.WINDOW_MODE_WINDOWED: return "Windowed"
		DisplayServer.WINDOW_MODE_MINIMIZED: return "Minimized"
		DisplayServer.WINDOW_MODE_MAXIMIZED: return "MaximizedWindow"
		DisplayServer.WINDOW_MODE_FULLSCREEN: return "FullScreenWindow"
		DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN: return "ExclusiveFullScreen"
		_: return "Unknown(%d)" % mode


## 默认同步截帧（零帧推进）：驱动是状态采样脚本，截图点前后紧贴 phase/输入
## 断言，异步版的 1 帧合成等待会让战斗 phase/转场多走一帧，破坏断言时序
## 下同步回读=上一帧合成（同画面差 1 帧，目视用途无碍）；deferred=true 仅供
## 无后置断言的静态画面段拿最新帧。
func _capture_frame(path: String, deferred: bool = false) -> void:
	if deferred:
		await app.capture_frame_async(path)
	else:
		app.capture_frame(path)
	if not FileAccess.file_exists(path):
		check_result(false, "Viewport capture failed", path)


func _smoke_boot(done: Array, res: Array) -> void:
	check_result(bool(app.is_ready), "Native data and pixel renderer boot")
	check_result(String(app.database.translation_sha256) == TRANSLATION_SHA256_EXPECTED,
		"Visible names, dialogue and UI use the explicitly selected new Chinese ROM",
		String(app.database.translation_sha256))
	var window_size: Vector2i = DisplayServer.window_get_size()
	var desktop_size: Vector2i = DisplayServer.screen_get_size()
	var window_mode: int = DisplayServer.window_get_mode()
	var fullscreen: bool = window_mode == DisplayServer.WINDOW_MODE_FULLSCREEN
	check_result(fullscreen \
			and window_mode == DisplayServer.WINDOW_MODE_FULLSCREEN \
			and window_size.x == desktop_size.x and window_size.y == desktop_size.y,
		"Windows player defaults to native-resolution fullscreen",
		_mode_name(window_mode) + " / " + str(fullscreen) + " / " \
			+ str(window_size.x) + "x" + str(window_size.y))
	check_result(NativeSmokeDriver.validation_true_color_assets(app) == 0,
		"Normal launch uses the original ROM artwork without colour experiments",
		"enhanced textures loaded " + str(NativeSmokeDriver.validation_true_color_assets(app)))
	await _capture_frame(output + "/01-title.png")
	done[0] = true


func _smoke_new_game_opening(done: Array, res: Array) -> void:
	app.begin_new_game()
	await process_frame
	var opening_ticks := 0
	while bool(_rt(M_OPENING, "validation_new_game_opening_active")) \
			and opening_ticks < 600:
		opening_ticks += 1
		await process_frame
	check_result(not bool(_rt(M_OPENING, "validation_new_game_opening_active")),
		"Original procedural three-hero opening completes before oath dialogue")
	check_result(NativeSmokeDriver.validation_opening_oath_scene(app),
		"New game shows the original oath background before entering the house")
	await _capture_frame(output + "/02-opening.png")
	await _dismiss_conversation()
	if not NativeSmokeDriver.validation_is_world(app):
		res[0] = false
	done[0] = true


func _smoke_world_start(done: Array, res: Array) -> void:
	var state = app.state
	check_result(state.x == 454 and state.y == 18 and state.place == 5 \
			and state.party.size() == 3 and state.party[0].id == 0xA8 and state.party[0].maximum_soldiers == 314 \
			and state.member(0xA8).soldiers == 314 and state.member(0xA9).soldiers == 185 \
			and state.member(0xAA).soldiers == 180,
		"Initial position, leader and all three troop limits",
		str(state.x) + "," + str(state.y) + " place=" + str(state.place) \
			+ " soldiers=" + str(state.party[0].soldiers))
	var equipped: bool = true
	for member in state.party:
		equipped = equipped and member.weapon == OfficerLoot.OPENING_WEAPONS[member.id] and not member.inventory.has(member.weapon)
	check_result(equipped and state.strategist_id == -1 and state.sp == 0,
		"Each opening officer carries a basic weapon")
	await _capture_frame(output + "/03-father-house.png")
	done[0] = true


func _smoke_walk_to_village(done: Array, res: Array) -> void:
	await _walk_to(456, 25)
	check_result(app.state.place == 127 and app.state.x == 380 and app.state.y == 377,
		"Walked original house exit to Lou Sang village")
	await _capture_frame(output + "/04-lousang-village.png")
	done[0] = true


func _walk_to(target_x: int, target_y: int) -> void:
	var path = _find_path(target_x, target_y)
	if not check_result(path != null, "Walking path through original collision map",
			str(target_x) + "," + str(target_y)):
		return
	for direction in path:
		var previous_place: int = app.state.place
		var expected_x: int = app.state.x + WorldNavigation.DELTA_X[direction]
		var expected_y: int = WorldNavigation.neighbor_y(app.state.y, direction)
		if not app.move_direction(direction):
			check_result(false, "Planned step accepted", str(direction))
			return
		await _wait_for_world_step("walk-to-" + str(target_x) + "-" + str(target_y))
		if not NativeSmokeDriver.validation_is_world(app):
			check_result(false, "No unexpected modal event on indoor walking fixture")
			return
		if not check_result(ViewportRules.is_canonical_tile_y(app.state.y) \
				and (app.state.place != previous_place
					or (app.state.x == expected_x and app.state.y == expected_y)),
				"Accepted walking step follows original encoded coordinates",
				str(app.state.x) + "," + str(app.state.y)):
			return


func _find_path(target_x: int, target_y: int):
	if not WorldNavigation.is_inside_map(target_x, target_y):
		return null
	var start_x: int = app.state.x
	var start_y: int = app.state.y
	var start: int = start_y * 512 + start_x
	var target: int = target_y * 512 + target_x
	var start_continuous_y: int = ViewportRules.encoded_tile_y_to_continuous_tile_y(start_y)
	var parents: Dictionary = {}
	var headings: Dictionary = {}
	var pending: Array = []
	pending.append(start)
	parents[start] = start
	while pending.size() != 0:
		var current: int = pending.pop_front()
		if current == target:
			break
		var x: int = current % 512
		var y: int = current / 512
		for heading in 4:
			var nx: int = x + WorldNavigation.DELTA_X[heading]
			var ny: int = WorldNavigation.neighbor_y(y, heading)
			var key: int = ny * 512 + nx
			if absi(nx - start_x) > 32 \
					or absi(ViewportRules.encoded_tile_y_to_continuous_tile_y(ny) - start_continuous_y) > 32 \
					or parents.has(key) \
					or not NativeSmokeDriver.validation_can_enter(app, nx, ny):
				continue
			var behavior: int = app.database.behavior_at(nx, ny,
					NativeSmokeDriver.validation_category(app), app.state.map_variants)
			if (behavior == 14 or behavior == 15) and key != target:
				continue
			parents[key] = current
			headings[key] = heading
			pending.append(key)
	if not parents.has(target):
		return null
	var path: Array = []
	while target != start:
		path.append(headings[target])
		target = parents[target]
	path.reverse()
	return path


func _wait_for_world_step(fixture: String) -> void:
	var frames := 0
	while NativeSmokeDriver.validation_is_moving(app) and frames < 900:
		frames += 1
		await process_frame
	check_result(not NativeSmokeDriver.validation_is_moving(app) \
			and not NativeSmokeDriver.validation_is_transition(app) and app.visual_stages == null,
		"Walking settles without a fade or a loading frame", fixture)


class _TransitionObservation extends RefCounted:
	var light_levels: Dictionary = {}
	var black: bool = false
	var locked: bool = true
	var sleep_wait: bool = false
	var injured_during_sleep: bool = true
	var sleep_start: int = -1
	var first_healed: int = -1


func _observe_transition(fixture: String, observation, sleeping: bool = false) -> void:
	visual_run += 1
	var run: int = visual_run
	var previous_stage := -1
	var frames := 0
	while NativeSmokeDriver.validation_is_transition(app) and frames < 900:
		frames += 1
		var stage: int = NativeSmokeDriver.validation_transition_stage(app)
		if not NativeSmokeDriver.validation_transition_is_black(app):
			observation.light_levels[roundi(NativeSmokeDriver.validation_transition_brightness(app) * 255.0)] = true
		if stage != previous_stage:
			previous_stage = stage
			var file := "transition-" + str(run) + "-" + fixture + "-stage-" + str(stage) + ".png"
			await _capture_frame(output + "/" + file)
			var black := NativeSmokeDriver.validation_current_frame_is_black(app)
			var unshaded_file := ""
			if not NativeSmokeDriver.validation_transition_is_black(app) \
					and (fixture == "walk-to-456-25" or fixture == "inn-sleep"):
				unshaded_file = file.trim_suffix(".png") + "-unshaded.png"
				NativeSmokeDriver.validation_capture_unshaded_transition(app, output + "/" + unshaded_file)
			var sample := VisualSample.new()
			sample.fixture = fixture
			sample.file = file
			sample.unshaded_file = unshaded_file
			sample.frame = NativeSmokeDriver.validation_visual_frame(app)
			sample.stage = stage
			sample.stage_frame = NativeSmokeDriver.validation_transition_stage_frame(app)
			sample.stage_frames = NativeSmokeDriver.validation_transition_stage_frames(app)
			sample.palette_offset = NativeSmokeDriver.validation_transition_palette_offset(app)
			sample.encounter_frame = NativeSmokeDriver.validation_transition_encounter_frame(app)
			sample.explicit_black = NativeSmokeDriver.validation_transition_is_black(app)
			sample.pixels_black = black
			sample.brightness = NativeSmokeDriver.validation_transition_brightness(app)
			sample.subframe = NativeSmokeDriver.validation_transition_subframe(app)
			report.visual_samples.append(sample)
			observation.black = observation.black or black
		if sleeping:
			if NativeSmokeDriver.validation_transition_is_black(app) \
					and NativeSmokeDriver.validation_transition_stage_frames(app) == 120:
				observation.sleep_wait = true
				observation.sleep_start = NativeSmokeDriver.validation_transition_stage_start(app)
				observation.injured_during_sleep = observation.injured_during_sleep \
					and not NativeSmokeDriver.validation_living_party_full(app)
			if NativeSmokeDriver.validation_living_party_full(app) and observation.first_healed < 0:
				observation.first_healed = NativeSmokeDriver.validation_visual_frame(app)
		var x: int = app.state.x
		var y: int = app.state.y
		var place: int = app.state.place
		observation.locked = observation.locked and not app.move_direction(1)
		NativeSmokeDriver.validation_confirm(app)
		observation.locked = observation.locked and NativeSmokeDriver.validation_is_transition(app) \
			and app.state.x == x and app.state.y == y and app.state.place == place
		await process_frame
	check_result(not NativeSmokeDriver.validation_is_transition(app),
		"Visual transition completed", fixture + " / rendered frames " + str(frames))
	check_result(observation.locked,
		"Movement and confirm input stay locked during the visual transition", fixture)


func _dismiss_conversation(limit: int = 1800) -> void:
	var frames := 0
	while not NativeSmokeDriver.validation_is_world(app) and frames < limit:
		frames += 1
		if NativeSmokeDriver.validation_is_dialogue(app):
			NativeSmokeDriver.validation_confirm(app)
		await process_frame
	check_result(NativeSmokeDriver.validation_is_world(app),
		"Conversation returned to the native world", "frames " + str(frames))


func _dismiss_field_item_message(limit: int = 300) -> void:
	var frames := 0
	while NativeSmokeDriver.validation_is_dialogue(app) and frames < limit:
		frames += 1
		NativeSmokeDriver.validation_confirm(app)
		await process_frame
	check_result(NativeSmokeDriver.validation_is_menu(app) \
			and NativeSmokeDriver.validation_menu_selection(app) == 0,
		"Field item message returns to its list first row", "frames " + str(frames))


func _finish() -> void:
	_finished = true
	var all_passed: bool = report.checks.size() != 0
	for check in report.checks:
		if not check.passed:
			all_passed = false
	report.passed = all_passed
	var file := FileAccess.open(output + "/runtime-smoke.json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report.to_json(), "    "))
		file = null
	else:
		push_warning("runtime-smoke.json 写入失败: " + output)
	print("Native player smoke finished: " + str(report.passed))
	if _fails == 0 and report.passed:
		print("SMOKE SD-D OK")
		quit(0)
	else:
		print("SMOKE SD-D PARTIAL " + str(_fails))
		quit(1)


func _smoke_extended_world(done: Array, res: Array) -> void:
	var wide_canvas: bool = NativeSmokeDriver.validation_extended_canvas_width(app) \
		> PixelScreen.WIDTH
	check_result(wide_canvas and NativeSmokeDriver.validation_extended_center_matches(app),
		"Extended world shows additional map while its centre matches the original 256 pixels",
		"canvas width " + str(NativeSmokeDriver.validation_extended_canvas_width(app)))
	check_result(NativeSmokeDriver.validation_side_map_block_kinds(app) > 1,
		"Additional view contains different original map blocks",
		"distinct side-map blocks " + str(NativeSmokeDriver.validation_side_map_block_kinds(app)))
	done[0] = true


func _smoke_village_capture(done: Array, res: Array) -> void:
	var full_path := output + "/full-world-village.png"
	if FileAccess.file_exists(full_path):
		DirAccess.rename_absolute(full_path, output + "/capture-diagnostic-previous-" \
				+ str(Time.get_ticks_usec()) + ".png")
	var buffer_name := "world-view-" \
		+ str(NativeSmokeDriver.validation_extended_canvas_width(app)) + "x240.png"
	if NativeSmokeDriver.validation_capture_world_buffer(app, output + "/" + buffer_name):
		report.world_pixel_buffer_artifact = buffer_name
	report.full_screen_capture_status = "unavailable"
	# 原始图块缓冲区不含透视、光照和角色。用独立镜头渲染同一时刻的完整地图核对窗口。
	var frozen: SceneCapture
	if DisplayServer.get_name() != "headless":
		frozen = SceneCapture.new(app, app.world_scene.canvas_width())
		frozen.render_world(app, true)
	await process_frame
	var reference: Image = frozen.texture().get_image() if frozen != null else null
	frozen = null
	var first := _read_window_pixels()
	var outcome: Array = _capture_contains_village(first, reference)   # [valid, detail]
	report.full_screen_capture_method = "CaptureScreenshotAsTexture"
	if first["pixels"].size() != 0:
		# 空回读即等价失败面（上方 size 判定），有像素则必落盘。
		NativeSmokeDriver.write_buffer_png(full_path if bool(outcome[0])
				else output + "/capture-diagnostic-texture.png",
				first["pixels"], int(first["width"]), int(first["height"]))
	report.full_screen_capture_detail = String(outcome[1])
	if bool(outcome[0]):
		report.full_screen_capture_status = "passed"
		check_result(true, "Actual fullscreen screenshot contains an opaque village scene matching the game",
				report.full_screen_capture_detail)
	else:
		# readback can be unavailable; no desktop control or synthetic full-size
		# ScreenCapture.CaptureScreenshot(file)+60 帧轮询 → Godot 无第二独立异步
		# 显示 API，等价备选=再等一帧重读同步回读面（SD-B R6），产物/文案同式。
		var asynchronous := false
		for frame in 60:
			await process_frame
			var second := _read_window_pixels()
			if second["pixels"].size() == 0:
				continue
			var outcome2: Array = _capture_contains_village(second, reference)
			NativeSmokeDriver.write_buffer_png(output + "/capture-diagnostic-async.png",
					second["pixels"], int(second["width"]), int(second["height"]))
			outcome[0] = bool(outcome2[0])
			report.full_screen_capture_method = "CaptureScreenshotAsTexture; CaptureScreenshot(file)"
			report.full_screen_capture_detail += "; async: " + String(outcome2[1])
			if bool(outcome2[0]):
				NativeSmokeDriver.write_buffer_png(full_path, second["pixels"],
						int(second["width"]), int(second["height"]))
			asynchronous = true
			break
		if not asynchronous:
			report.full_screen_capture_method = "CaptureScreenshotAsTexture; CaptureScreenshot(file)"
			report.full_screen_capture_detail += "; async: No image returned"
		if bool(outcome[0]):
			report.full_screen_capture_status = "passed"
			check_result(true, "Actual fullscreen screenshot contains an opaque village scene matching the game",
					report.full_screen_capture_detail)
		else:
			report.scope += " Fullscreen capture unavailable; separately exported world pixel buffer is not a screen-capture acceptance."
			push_warning("Fullscreen capture unavailable: " + report.full_screen_capture_detail)
	done[0] = true


## ScreenCapture.CaptureScreenshotAsTexture 等价回读（SD-B R6：非 headless 走
func _read_window_pixels() -> Dictionary:
	if DisplayServer.get_name() == "headless" or not is_instance_valid(app):
		return {"pixels": [], "width": 0, "height": 0, "topLeft": true}
	var viewport: Viewport = app.get_viewport()
	if viewport == null:
		return {"pixels": [], "width": 0, "height": 0, "topLeft": true}
	var image: Image = viewport.get_texture().get_image()
	if image == null or image.get_width() == 0 or image.get_height() == 0:
		return {"pixels": [], "width": 0, "height": 0, "topLeft": true}
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	var bytes: PackedByteArray = image.get_data()
	var w: int = image.get_width()
	var h: int = image.get_height()
	var pixels: Array = []
	pixels.resize(w * h)
	var i := 0
	var o := 0
	while o + 3 < bytes.size():   # Godot 回读=顶左原点（模块 captureTopLeftOrigin=true）
		pixels[i] = Color8(bytes[o], bytes[o + 1], bytes[o + 2], bytes[o + 3])
		i += 1
		o += 4
	return {"pixels": pixels, "width": w, "height": h, "topLeft": true}


func _capture_contains_village(capture: Dictionary, reference: Image) -> Array:
	var pixels: Array = capture["pixels"]
	if pixels.is_empty():
		return [false, "No image returned"]
	var opaque := 0
	var colored := 0
	var colors: Dictionary = {}
	for pixel in pixels:
		if pixel.a8 >= 250:
			opaque += 1
		if pixel.r8 != 0 or pixel.g8 != 0 or pixel.b8 != 0:
			colored += 1
		colors[(pixel.r8 << 16) | (pixel.g8 << 8) | pixel.b8] = true
	var scene_match: float = NativeSmokeDriver.validation_captured_scene_match(app,
			pixels, int(capture["width"]), int(capture["height"]), bool(capture["topLeft"]), reference)
	var detail := str(capture["width"]) + "x" + str(capture["height"]) \
		+ ", opaque=" + str(opaque) + "/" + str(pixels.size()) \
		+ ", colored=" + str(colored) + ", colors=" + str(colors.size()) \
		+ ", sceneMatch=" + str(scene_match)
	var surface: Viewport = app.get_viewport()
	var desktop: Vector2i = DisplayServer.screen_get_size()
	# → SD-A R6 映射：回读==根视口纹理（Godot 呈现面整体，无裁剪；与模块
	# sceneMatch 守卫同面）且 窗口==桌面（承载 native 1920×1080 桌面字面与
	# Screen 合取；全屏默认值另由 Boot 段合取独立覆盖；无删减）。
	var surface_size := Vector2i.ZERO
	if surface != null:
		surface_size = surface.get_texture().get_size()
	var valid: bool = int(capture["width"]) == surface_size.x and int(capture["height"]) == surface_size.y \
			and surface_size != Vector2i.ZERO \
			and DisplayServer.window_get_size() == desktop \
			and opaque > pixels.size() * 9 / 10 and colored > pixels.size() / 20 \
			and colors.size() >= 8 and scene_match >= 0.8
	return [valid, detail]


func _smoke_merchant(done: Array, res: Array) -> void:
	var merchant = NativeSmokeDriver.validation_npc_actor(app, 0x7F, 1)
	check_result(merchant != null and merchant.visible \
			and NpcMotionRules.can_wander(merchant),
		"Merchant uses the original mobile actor deployment")
	var merchant_start_x: int = -1 if merchant == null else int(merchant.x)
	var merchant_start_y: int = -1 if merchant == null else int(merchant.y)
	var merchant_moved := false
	for frame in 480:
		await process_frame
		merchant = NativeSmokeDriver.validation_npc_actor(app, 0x7F, 1)
		merchant_moved = merchant != null \
				and (int(merchant.x) != merchant_start_x or int(merchant.y) != merchant_start_y)
		if merchant_moved:
			break
	check_result(merchant_moved, "Original mobile merchant changes actual world position",
		"actor missing" if merchant == null
			else str(merchant_start_x) + "," + str(merchant_start_y) + " -> " \
				+ str(merchant.x) + "," + str(merchant.y))
	await _capture_frame(output + "/04b-village-npc-moved.png")
	await _approach_npc(0x7F, 1)
	merchant = NativeSmokeDriver.validation_npc_actor(app, 0x7F, 1)
	var npc_at = null if merchant == null \
		else NativeSmokeDriver.validation_npc_at(app, merchant.x, merchant.y)
	check_result(merchant != null \
			and not NativeSmokeDriver.validation_can_enter(app, merchant.x, merchant.y) \
			and npc_at != null and npc_at.slot == 1,
		"Moved merchant shares one occupied square for collision and talking")
	await NativeSmokeDriver.validation_press_mapped_button(app, 0x80)
	await _dismiss_conversation()
	check_result(app.state.gold == 200 and app.state.food == 1000,
		"Original merchant gives 200 gold and 1000 food")
	await _approach_npc(0x7F, 1)
	await NativeSmokeDriver.validation_press_mapped_button(app, 0x80)
	await _dismiss_conversation()
	check_result(app.state.gold == 200 and app.state.food == 1000,
		"Merchant cannot be farmed for repeated gifts")
	done[0] = true


func _smoke_field_menu(done: Array, res: Array) -> void:
	await NativeSmokeDriver.validation_press_mapped_button(app, 0x40)
	check_result(NativeSmokeDriver.validation_menu_count(app) == 8 \
			and NativeSmokeDriver.validation_menu_labels(app) == "部将|队列|装备|物品|谋略|保存|读取|设置",
		"K opens the eight field menu entries", NativeSmokeDriver.validation_menu_labels(app))
	# 在同一个武器部位完成卸下和重新穿戴。
	NativeSmokeDriver.validation_select(app, 2)
	NativeSmokeDriver.validation_select(app, 0)
	NativeSmokeDriver.validation_select(app, 0)
	NativeSmokeDriver.validation_select(app, 0)
	await _dismiss_field_item_message()
	check_result(app.state.party[0].weapon == 0 and app.state.party[0].equipment_bag == [0x109],
		"Equipment menu unequips the starting Bronze Sword")
	NativeSmokeDriver.validation_select(app, 0)
	NativeSmokeDriver.validation_select(app, 0)
	await _dismiss_field_item_message()
	check_result(app.state.party[0].weapon == 0x109, "Equipment menu re-equips the Bronze Sword")
	var leader = app.state.party[0]
	check_result(NativeSmokeDriver.validation_is_menu(app) and leader.spare_indices().is_empty() \
			and NativeSmokeDriver.validation_menu_count(app) == 7 \
			and NativeSmokeDriver.validation_menu_selection(app) == 0 \
			and NativeSmokeDriver.validation_menu_labels(app).ends_with("饰品　无|最强装备|全部卸下"),
		"Re-equipping returns to the weapon row of the five-slot equipment page",
		NativeSmokeDriver.validation_menu_labels(app))
	await NativeSmokeDriver.validation_press_mapped_button(app, 0x40)
	check_result(NativeSmokeDriver.validation_is_menu(app) \
			and NativeSmokeDriver.validation_menu_count(app) == 3,
		"K from the equipment list returns to the equipment member list")
	await NativeSmokeDriver.validation_press_mapped_button(app, 0x40)
	var expected := GameMenus.FieldCommand.EQUIPMENT if GameplaySettings.input_memory() else GameMenus.FieldCommand.GENERALS
	check_result(NativeSmokeDriver.validation_is_menu(app) \
			and NativeSmokeDriver.validation_menu_selection(app) == expected \
			and NativeSmokeDriver.validation_menu_count(app) == 8,
		"K from the equipment member list returns to " + GameMenus.FIELD_COMMAND_LABELS[expected])
	await NativeSmokeDriver.validation_press_mapped_button(app, 0x40)
	check_result(NativeSmokeDriver.validation_is_world(app),
		"K from the field menu returns to the world")
	await NativeSmokeDriver.validation_press_mapped_button(app, 0x20)
	check_result(NativeSmokeDriver.validation_is_world(app),
		"SELECT stays inert on the field now that its status screen is removed")
	await NativeSmokeDriver.validation_press_mapped_button(app, 0x40)
	NativeSmokeDriver.validation_select(app, 0)
	await _capture_frame(output + "/05-party-menu.png")
	NativeSmokeDriver.validation_select(app, 0)
	await _capture_frame(output + "/05b-officer-statistics.png")
	check_result(NativeSmokeDriver.validation_speed_stat_rendered(app),
		"Officer sheet shows the effective speed")
	check_result(NativeSmokeDriver.validation_soldier_bar_rendered(app),
		"Officer sheet shows the officer troop limit")
	NativeSmokeDriver.validation_world(app)
	done[0] = true


func _approach_npc(scene: int, slot: int) -> void:
	for attempt in 180:
		var actor = NativeSmokeDriver.validation_npc_actor(app, scene, slot)
		if actor == null or not actor.visible:
			break
		var dx: int = int(actor.x) - app.state.x
		var dy: int = ViewportRules.encoded_tile_y_to_continuous_tile_y(int(actor.y)) \
				- ViewportRules.encoded_tile_y_to_continuous_tile_y(app.state.y)
		if absi(dx) + absi(dy) == 1 and not actor.moving:
			app.state.direction = 1 if dx == 1 else (3 if dx == -1 else (2 if dy == 1 else 0))
			check_result(true, "Player approached the NPC's current moving position",
					str(actor.x) + "," + str(actor.y))
			return
		var shortest = null
		for heading in 4:
			var x: int = int(actor.x) + WorldNavigation.DELTA_X[heading]
			var y: int = WorldNavigation.neighbor_y(int(actor.y), heading)
			if (x != app.state.x or y != app.state.y) \
					and not NativeSmokeDriver.validation_can_enter(app, x, y):
				continue
			var candidate = _find_path(x, y)
			if candidate != null and (shortest == null or candidate.size() < shortest.size()):
				shortest = candidate
		# Replan every step: collision targets may have changed while the
		if shortest == null or shortest.is_empty() or not app.move_direction(shortest[0]):
			await process_frame
			continue
		await _wait_for_world_step("approach-npc")
		if not NativeSmokeDriver.validation_is_world(app):
			break
	check_result(false, "Player approached the NPC's current moving position",
			("%02X" % scene) + "/" + str(slot))


func _smoke_save_round_trip(done: Array, res: Array) -> void:
	var store = SaveStore.new(output + "/test-records")
	store.save(app.state, 1)
	var outcome: Array = store.try_load(1)
	check_result(bool(outcome[0]) and outcome[1] != null \
			and outcome[1].gold == 200 and outcome[1].party[0].weapon == 0x109,
		"Native save round trip preserves reward, equipment and position")
	done[0] = true


func _smoke_directed_battle(done: Array, res: Array) -> void:
	# Directed battle fixture. This does not claim the chapter was naturally
	for member in app.state.party:
		member.weapon = 0x41
		member.armor = 0x59
	app.state.chapter = 1
	app.state.heal_party()
	NativeSmokeDriver.validation_teleport(app, 295, 100, 0, 2)
	var siege_started: bool = app.move_direction(2)
	check_result(siege_started \
			and (NativeSmokeDriver.validation_is_transition(app) \
				or NativeSmokeDriver.validation_has_battle(app)) \
			and app.state.x == 295 and app.state.y == 100 \
			and not NativeSmokeDriver.validation_is_moving(app),
		"Approaching an unconquered gate starts its siege before collision or stepping onto the gate")
	await _wait_for_battle_commands("main-siege")
	if not NativeSmokeDriver.validation_has_battle(app) \
			or NativeSmokeDriver.validation_is_transition(app) \
			or NativeSmokeDriver.validation_battle_phase(app) != BattlePhase.FIRST_COMMAND:
		res[0] = false
		done[0] = true
		return
	await _capture_frame(output + "/06-directed-battle.png")
	check_result(NativeSmokeDriver.validation_battle_phase(app) == BattlePhase.FIRST_COMMAND,
		"Original first command menu is active")
	NativeSmokeDriver.validation_battle_input(app, -1, true, false)
	check_result(NativeSmokeDriver.validation_battle_phase(app) == BattlePhase.ENEMY_TARGET,
		"Attack uses the original hand target selection")
	await _capture_frame(output + "/06b-attack-target.png")
	NativeSmokeDriver.validation_battle_input(app, -1, false, true)
	NativeSmokeDriver.validation_battle_input(app, 1, false, false)
	NativeSmokeDriver.validation_battle_input(app, 2, false, false)
	NativeSmokeDriver.validation_battle_input(app, -1, true, false)
	NativeSmokeDriver.validation_battle_input(app, -1, true, false)
	check_result(NativeSmokeDriver.validation_battle_phase(app) == BattlePhase.STATISTICS,
		"Generals command opens original individual statistics")
	await _capture_frame(output + "/06c-enemy-statistics.png")
	NativeSmokeDriver.validation_battle_input(app, -1, false, true)
	NativeSmokeDriver.validation_battle_input(app, -1, false, true)
	NativeSmokeDriver.validation_auto_battle(app)
	for frame in 8:
		await process_frame
	await _capture_frame(output + "/06d-total-attack.png")
	NativeSmokeDriver.validation_battle_input(app, -1, false, true)
	var cancel_frames := 0
	while NativeSmokeDriver.validation_has_battle(app) \
			and not NativeSmokeDriver.validation_is_menu(app) \
			and not NativeSmokeDriver.validation_is_dialogue(app) \
			and cancel_frames < 1200:
		cancel_frames += 1
		await process_frame
	check_result(not NativeSmokeDriver.validation_total_attack(app) \
			and (NativeSmokeDriver.validation_is_menu(app) \
				or NativeSmokeDriver.validation_is_dialogue(app) \
				or not NativeSmokeDriver.validation_has_battle(app)),
		"B leaves continuous total attack after the current round", "frames " + str(cancel_frames))
	var round := 0
	while NativeSmokeDriver.validation_has_battle(app) \
			or NativeSmokeDriver.validation_is_transition(app):
		if round >= 5000:
			break
		round += 1
		if NativeSmokeDriver.validation_is_menu(app):
			NativeSmokeDriver.validation_auto_battle(app)
		elif NativeSmokeDriver.validation_is_dialogue(app):
			NativeSmokeDriver.validation_confirm(app)
		await process_frame
	check_result(app.state.is_battle_won(0) and not NativeSmokeDriver.validation_has_battle(app),
		"Directed native battle resolves victory and persists progress",
		"round attempts " + str(round))
	await _dismiss_conversation()
	check_result(NativeSmokeDriver.validation_sound_count(app, 0x0F) > 0 \
			and NativeSmokeDriver.validation_sound_count(app, 0x10) > 0 \
			and NativeSmokeDriver.validation_sound_count(app, 0x09) > 0 \
			and NativeSmokeDriver.validation_sound_count(app, 0x0A) > 0 \
			and NativeSmokeDriver.validation_sound_count(app, 0x00) \
				+ NativeSmokeDriver.validation_sound_count(app, 0x01) > 0 \
			and NativeSmokeDriver.validation_sound_count(app, 0x02) \
				+ NativeSmokeDriver.validation_sound_count(app, 0x03) > 0,
		"Original sound clips play through actual movement, transition, menus and battle events")
	await _capture_frame(output + "/07-after-battle.png")
	done[0] = true


func _wait_for_battle_commands(fixture: String) -> void:
	var frames := 0
	while frames < 1800 and (NativeSmokeDriver.validation_is_transition(app) \
			or not NativeSmokeDriver.validation_has_battle(app) \
			or NativeSmokeDriver.validation_battle_phase(app) != BattlePhase.FIRST_COMMAND):
		frames += 1
		if NativeSmokeDriver.validation_is_transition(app):
			var observed := _TransitionObservation.new()
			await _observe_transition(fixture, observed)
		else:
			if NativeSmokeDriver.validation_is_dialogue(app):
				NativeSmokeDriver.validation_confirm(app)
			await process_frame
	check_result(NativeSmokeDriver.validation_has_battle(app) \
			and not NativeSmokeDriver.validation_is_transition(app) \
			and NativeSmokeDriver.validation_battle_phase(app) == BattlePhase.FIRST_COMMAND,
		"Encounter, original opening and army reveal finish before battle commands", fixture)


func _smoke_himalaya(done: Array, res: Array) -> void:
	NativeSmokeDriver.validation_teleport(app, 166, 754, 0x1E, 0)
	app.talk()
	await process_frame
	await _capture_frame(output + "/08-himalaya.png")
	var count: int = app.state.party.size()
	await _dismiss_conversation(1200)
	check_result(app.state.party.size() == count and NativeSmokeDriver.validation_is_world(app),
		"Native Himalaya fixed dialogue returns without recruiting the road NPC")
	await _capture_frame(output + "/09-himalaya-finished.png")
	done[0] = true


func _smoke_fixed_victory(done: Array, res: Array) -> void:
	var gold_before: int = app.state.gold
	var experience_before: int = app.state.experience
	NativeSmokeDriver.validation_fixed_victory(app, 0x42)
	await _dismiss_conversation(600)
	var reopened := true
	for id in range(0x43, 0x47):
		reopened = reopened and not app.state.flag(SiegeRules.ownership_flag(id))
	check_result(reopened,
		"Original fixed-victory dialogue executes its callback and reopens all four Wei sieges")
	check_result(app.state.gold == gold_before and app.state.experience == experience_before,
		"Victory dialogue callbacks do not award gold or experience a second time")
	done[0] = true


func _smoke_scene_categories(done: Array, res: Array) -> void:
	# Rendering fixtures cover every ROM map category, independent of
	app.begin_new_game()
	await _dismiss_conversation()
	if not NativeSmokeDriver.validation_is_world(app):
		res[0] = false
		done[0] = true
		return
	var views: Array = [
		[0, 311, 121, 0], [5, 454, 18, 1],
		[0x17, 63, 515, 2], [3, 24, 78, 3],
		[0x7C, 24, 238, 4], [0x7D, 32, 190, 5],
		[0x71, 464, 237, 6],
	]
	for view in views:
		check_result(ViewportRules.is_canonical_tile_y(int(view[2])),
			"Scene fixture uses a real row rather than storage row15",
			("%02X" % int(view[0])) + " / " + str(view[2]))
		NativeSmokeDriver.validation_teleport(app, int(view[1]), int(view[2]), int(view[0]), 2)
		await process_frame
		check_result(NativeSmokeDriver.validation_is_world(app) \
				and NativeSmokeDriver.validation_category(app) == int(view[3]),
			"Actual assembled scene renders map category " + str(view[3]),
			("%02X" % int(view[0])) + " / " + str(view[1]) + "," + str(view[2]))
		await _capture_frame(output + "/scene-category-" + str(view[3]) + ".png")
	done[0] = true


func _smoke_region_crossing(done: Array, res: Array) -> void:
	var old_x: int = app.state.x
	var old_y: int = app.state.y
	var old_place: int = app.state.place
	var old_direction: int = app.state.direction
	var old_smoke: int = app.state.smoke_steps
	var old_effects: int = app.state.march_effect_flags
	var old_effects_explicit: bool = app.state.march_effects_explicit
	var crossing_x := -1
	var upper_y := -1
	var lower_y := -1
	# Select two ordinary, traversable source-map squares. Neither is
	var region := 4
	while region < 16 and crossing_x < 0:
		var top: int = region * 16 + 14
		var bottom: int = WorldNavigation.neighbor_y(top, 2)
		for x in 512:
			var a: int = app.database.behavior_at(x, top, 0, app.state.map_variants)
			var b: int = app.database.behavior_at(x, bottom, 0, app.state.map_variants)
			if a >= 6 or b >= 6 \
					or SiegeRules.find_triggered_battle(app.state, app.database, x, top) >= 0 \
					or SiegeRules.find_triggered_battle(app.state, app.database, x, bottom) >= 0:
				continue
			NativeSmokeDriver.validation_teleport(app, x, top, 0, 2)
			if not NativeSmokeDriver.validation_can_enter(app, x, top) \
					or not NativeSmokeDriver.validation_can_enter(app, x, bottom):
				continue
			crossing_x = x
			upper_y = top
			lower_y = bottom
			break
		region += 1
	if check_result(crossing_x >= 0,
			"Found an ordinary original-map 14/0 row boundary for real walking"):
		GameMarch.activate_item(app.state, FieldResourceRules.SMOKE_ITEM)
		for direction in [2, 0]:
			var from_y: int = app.state.y
			var target_y: int = lower_y if direction == 2 else upper_y
			var from_pixel: float = NativeSmokeDriver.validation_visual_y(app)
			var party_pixels: Array = []
			for slot in PartyTrail.VISIBLE_SLOTS:
				party_pixels.append(NativeSmokeDriver.validation_party_pixel_y(app, slot))
			var expected_party_pixels: Array = []
			expected_party_pixels.append(ViewportRules.tile_y_to_pixel_y(target_y))
			for slot in range(1, PartyTrail.VISIBLE_SLOTS):
				expected_party_pixels.append(ViewportRules.tile_y_to_pixel_y(
						app.state.world_trail[slot - 1].y))
			var planned = _find_path(crossing_x, target_y)
			check_result(planned != null and planned.size() == 1 and int(planned[0]) == direction,
				"Smoke pathfinding crosses the 15-row boundary in one step",
				str(from_y) + " -> " + str(target_y))
			if not check_result(app.move_direction(direction) \
					and NativeSmokeDriver.validation_is_moving(app) \
					and not NativeSmokeDriver.validation_has_battle(app),
					"Actual player accepts the directed region-boundary step",
					str(from_y) + " -> " + str(target_y)):
				break
			var within_one_tile := true
			var frames := 0
			var keep_going := true
			while keep_going:
				await process_frame
				var offset: float = (NativeSmokeDriver.validation_visual_y(app) - from_pixel) \
						* (1.0 if direction == 2 else -1.0)
				within_one_tile = within_one_tile and offset >= -0.01 and offset <= 16.01
				keep_going = (NativeSmokeDriver.validation_is_moving(app) \
						or NativeSmokeDriver.validation_is_transition(app)) and frames < 900
				frames += 1
			var canonical_party := true
			var party_followed_history := true
			for point in app.state.world_trail:
				canonical_party = canonical_party \
						and ViewportRules.is_canonical_tile_y(int(point.y))
			for slot in PartyTrail.VISIBLE_SLOTS:
				party_followed_history = party_followed_history \
						and absf(NativeSmokeDriver.validation_party_pixel_y(app, slot)
							- float(expected_party_pixels[slot])) < 0.01 \
						and absf(NativeSmokeDriver.validation_party_pixel_y(app, slot)
							- float(party_pixels[slot])) <= 16.01
			check_result(NativeSmokeDriver.validation_is_world(app) and app.state.place == 0 \
					and app.state.x == crossing_x and app.state.y == target_y \
					and ViewportRules.is_canonical_tile_y(app.state.y) and canonical_party,
				"Real player and followers skip storage row15 at the region boundary",
				str(from_y) + " -> " + str(app.state.y))
			check_result(within_one_tile \
					and absf(absf(NativeSmokeDriver.validation_visual_y(app) - from_pixel) - 16.0) < 0.01 \
					and party_followed_history,
				"Real leader and camera move16px while followers keep the original overlap/path history",
				"frames " + str(frames))
			await _capture_frame(output + ("/scene-boundary-down.png" if direction == 2
					else "/scene-boundary-up.png"))
	app.state.smoke_steps = old_smoke
	app.state.march_effect_flags = old_effects
	app.state.march_effects_explicit = old_effects_explicit
	NativeSmokeDriver.validation_teleport(app, old_x, old_y, old_place, old_direction)
	done[0] = true


func _smoke_deployment_fixtures(done: Array, res: Array) -> void:
	var main = app.state
	var gold: int = main.gold
	var x: int = main.x
	var y: int = main.y
	var place: int = main.place
	var fixture = GameState.new_game()
	fixture.chapter = 1
	NativeSmokeDriver.validation_use_fixture_state(app, fixture)
	await NativeSmokeDriver.validation_press_mapped_button(app, 0x40)
	NativeSmokeDriver.validation_select_label(app, "队列")
	NativeSmokeDriver.validation_select_label(app, "军师")
	NativeSmokeDriver.validation_select_label(app, String(app.database.character(0xA8).name))
	await _dismiss_conversation()
	check_result(fixture.strategist_id == 0xA8 \
			and _same_ids(NativeSmokeDriver.validation_deployed_ids(app), [0xA9, 0xAA, 0xA8]),
		"Appointing Liu Bei in the original three-person party keeps all three and places the strategist last")
	_rt(M_BATTLE, "start_fixed_battle", [0])
	await _wait_for_initialized_fixture_battle("strategist-three")
	check_result(_same_ids(NativeSmokeDriver.validation_actual_battle_ids(app), [0xA9, 0xAA, 0xA8]),
		"Actual three-person battle includes the strategist in the last position")
	await _capture_frame(output + "/fixture-strategist-three-battle.png")
	NativeSmokeDriver.validation_leave_fixture_battle(app)
	var recruited := true
	for id in [8, 9, 10]:
		var outcome: Array = fixture.recruit(id, 100)
		recruited = recruited and bool(outcome[0]) and not bool(outcome[1])
	check_result(recruited \
			and _same_ids(NativeSmokeDriver.validation_deployed_ids(app), [0xA9, 0xAA, 8, 9, 10]),
		"Five ordinary officers fill all battle places when a sixth member is strategist")
	_rt(M_BATTLE, "start_fixed_battle", [0])
	await _wait_for_initialized_fixture_battle("strategist-six")
	check_result(_same_ids(NativeSmokeDriver.validation_actual_battle_ids(app), [0xA9, 0xAA, 8, 9, 10]),
		"Actual full battle keeps all five ordinary officers instead of replacing one with the strategist")
	await _capture_frame(output + "/fixture-five-ordinary-battle.png")
	NativeSmokeDriver.validation_leave_fixture_battle(app)
	fixture = GameState.new_game()
	fixture.member(0xA8).soldiers = 0
	fixture.strategist_id = 0xA8
	NativeSmokeDriver.validation_use_fixture_state(app, fixture)
	NativeSmokeDriver.validation_fixture_scene(app, 311, 121, 0, 2, true)
	await process_frame
	check_result(_same_ids(fixture.map_party_ids(), [0xA9, 0xAA]),
		"Fallen leader is absent from the actual map actor list")
	check_result(NativeSmokeDriver.validation_map_sprite_matches(app, 0, 0xA9) \
			and NativeSmokeDriver.validation_map_sprite_matches(app, 1, 0xAA) \
			and NativeSmokeDriver.validation_hidden_map_slot_matches_background(app, 2),
		"Actual map pixels show compact survivors and background in the fallen leader's unused footprint")
	await _capture_frame(output + "/fixture-fallen-leader-map.png")
	NativeSmokeDriver.validation_use_fixture_state(app, main)
	check_result(main == app.state and main.gold == gold and main.x == x \
			and main.y == y and main.place == place,
		"Deployment fixtures restore the original game state")
	done[0] = true


func _smoke_inn_fixture(done: Array, res: Array) -> void:
	var main = app.state
	var gold: int = main.gold
	var x: int = main.x
	var y: int = main.y
	var place: int = main.place
	var fixture = GameState.new_game()
	fixture.gold = 10
	for member in fixture.party:
		member.soldiers = 1
	fixture.member(0xA9).soldiers = 0
	NativeSmokeDriver.validation_use_fixture_state(app, fixture)
	app.queue_actions([CampaignContracts.CampaignAction.new(
			CampaignContracts.CampaignActionKind.INN, 0, 3)])
	check_result(NativeSmokeDriver.validation_is_menu(app) \
			and NativeSmokeDriver.validation_menu_count(app) == 2,
		"Inn fixture uses the real yes/no price menu")
	NativeSmokeDriver.validation_select(app, 0)
	check_result(fixture.gold == 7 and NativeSmokeDriver.validation_is_dialogue(app) \
			and NativeSmokeDriver.validation_dialogue_current(app).contains("早些歇息"),
		"Paying the real inn menu shows original043 before sleeping")
	await _capture_frame(output + "/fixture-inn-043.png")
	var frames := 0
	while NativeSmokeDriver.validation_is_dialogue(app) and frames < 600:
		frames += 1
		await process_frame
	check_result(NativeSmokeDriver.validation_is_transition(app),
		"Original043 starts sleep automatically without an A press", "frames " + str(frames))
	var observed := _TransitionObservation.new()
	if NativeSmokeDriver.validation_is_transition(app):
		await _observe_transition("inn-sleep", observed, true)
	check_result(observed.black and observed.sleep_wait and observed.injured_during_sleep \
			and observed.first_healed >= observed.sleep_start + 120,
		"Inn remains black for the original120-frame rest before soldiers recover",
		"rest start " + str(observed.sleep_start) + ", first healed " + str(observed.first_healed))
	check_result(NativeSmokeDriver.validation_living_party_full(app) \
			and NativeSmokeDriver.validation_is_dialogue(app) \
			and NativeSmokeDriver.validation_dialogue_current(app).contains("一路顺风"),
		"Original044 appears after living officers recover and the sleep transition")
	check_result(fixture.member(0xA9).soldiers == 0,
		"Inn preserves the fallen GuanYu status instead of reviving him")
	await _capture_frame(output + "/fixture-inn-044.png")
	await _dismiss_conversation()
	NativeSmokeDriver.validation_use_fixture_state(app, main)
	check_result(main == app.state and main.gold == gold and main.x == x \
			and main.y == y and main.place == place,
		"Inn fixture restores the original gold, party and location")
	done[0] = true


func _wait_for_initialized_fixture_battle(fixture: String) -> void:
	var frames := 0
	while frames < 900 and (NativeSmokeDriver.validation_is_transition(app) \
			or not NativeSmokeDriver.validation_has_battle(app)):
		frames += 1
		if NativeSmokeDriver.validation_is_transition(app):
			var observed := _TransitionObservation.new()
			await _observe_transition(fixture, observed)
		else:
			await process_frame
	check_result(NativeSmokeDriver.validation_has_battle(app) \
			and not NativeSmokeDriver.validation_is_transition(app),
		"Directed battle actually initializes after the encounter transition", fixture)


func _same_ids(actual: Array, expected: Array) -> bool:
	if actual.size() != expected.size():
		return false
	for i in actual.size():
		if int(actual[i]) != int(expected[i]):
			return false
	return true
