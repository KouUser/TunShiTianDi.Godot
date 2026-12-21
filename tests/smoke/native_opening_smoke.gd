# tests/smoke/native_opening_smoke.gd
# 运行：Godot --path <proj> -s res://tests/smoke/native_opening_smoke.gd
#       可选 `-- --native-output <dir>`。
#       同口径：非编辑器、非 batchmode、Windows、非 Null 图形），headless 下
#       该项必红（stubs_SDA.md 红项 R3）。
#
# ── 起手式（shop_selfcheck.RTB2 + native_display_smoke 先例）───────────────
# _initialize：add_child 真实 GameApplication（只读，不改 GameApplication.gd），
# 再 add_child 驱动节点（兄弟顺序在 app 之后 ⇒ 每帧驱动 _process 跑在
# 首个 Update 前，frame==0 ≤2 成立）。
#
# - Time.realtimeSinceStartup → Time.get_ticks_msec()/1000.0
# - Time.frameCount → Engine.get_process_frames()；Time.renderedFrameCount →
#   Engine.get_frames_drawn()。
# - app.enabled → app.is_processing()/set_process()（_process=Update+LateUpdate
#   同生共死，语义一致）。
#   以 has_method 验收；dialogue/completion 字段以 `"dialogue" in app` /
#   DialoguePanel 原型 `"completion" in proto` 验收。
#   位掩码字段 ≥0 覆盖键盘（game_luo_gate.SampleFieldButtons L111-112 现网
#   消费面）。驱动本地三拍 release(0)/press(0x80)/release(0) 状态机，每拍恰好
#   终拍复位 -1 恢复自动采样。若 RTF2 的 validationDialogueButtons 字段尚未
#   集成（stubs_SDA.md 红项 R2），回退到面板公开面
#   一次性登记，断言不减）。
#   lambda 绑定参数不含捕获（探针实测 get_bound_arguments()==[]），该路径不可
#   FormatRomText + ReferenceFieldLayout/ApplyOriginalRecordParagraphIndent +
#   DialoguePanel._init 同序换行（rstrip("\f")/split/Wrap(144)/pop_front），
# - ui.ActiveCommandGraphics → 呈现帧命令按 pixel_screen_view._draw_command
#   分发规则计数（Text≠"" / texture≠null / Width>0&&Height>0 各计 1；宽画布
#   世界层由 extendedWorldView 呈现不计入，本烟火的两个使用点——菜单图形、
#   标题文字层——都在前景画布上，等价）。
# - ui.ActiveActorCommands → 呈现帧 Layer=="Actor" 计数；ui.UsesFrozenFrame →
#   mode==Transition 且 visualAfter!=null（冻结帧窗口等价）。
# - ScreenCapture → 任务书规定读 PixelScreen 缓冲：CurrentFrameScreen()
#   宽画布期即 WideCanvasWidth()，非固定 PixelScreen.Width=256 → 判据不写死
#   256，登记 stubs_SDA.md R8 第②项）。
# - 标题与界面使用同一个 UiSkin.FONT，按引用比较。
# - Application.persistentDataPath → user://；JsonUtility → JSON.stringify；
#   Application.Quit → quit()。report 纯平台元数据键改名 godotVersion /
#   assemblyMvid 无等价物，非断言项，stubs_SDA.md R4 登记）；其余键名 1:1。
# - Application.runInBackground：Godot 无焦点节流等价需求（验收不用键盘输入，
#   注入全走 API），无字段可存，跳过并登记 R4。
extends SceneTree


func _initialize() -> void:
	print("── SD-A native opening smoke（NativeOpeningSmoke.cs 移植）──")
	var app: GameApplication = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	var drv: OpeningDriver = OpeningDriver.new()
	drv.app = app
	root.add_child(drv)


class OpeningDriver extends Node:
	const TIMEOUT_SECONDS: float = 300.0
	const STAGE_NAMES: Array[String] = ["Boot", "RealCycle", "ApiRecordsVisible",
		"TitleReady", "ApiFade", "NewGame", "Dialogues", "Done"]
	const OpeningMod := preload("res://game/title/game_opening.gd")
	const RecordsMod := preload("res://game/ui/game_records.gd")
	const TransitionsMod := preload("res://game/rendering/game_transitions.gd")
	const DialogueMod := preload("res://game/ui/game_dialogue.gd")
	const LevelUpMod := preload("res://game/battle/game_level_up.gd")
	const FieldTalkMod := preload("res://game/ui/game_field_talk.gd")
	const RulesMod := preload("res://game/title/opening_rules.gd")

	var app: GameApplication
	var report: Dictionary = {}
	var stage: int = 0  # Stage.Boot
	var output: String = ""
	var started: float = 0.0
	var cycle_started: float = 0.0
	var new_game_started: float = 0.0
	var last_progress: float = 0.0
	var cycle_start_player: int = 0
	var cycle_start_rendered: int = 0
	var previous_source: int = -1
	var previous_loops: int = 0
	var fade_ticks: int = 0
	var first_leader_y: int = -2147483648
	var last_dialogue: int = -1
	var last_captured_dialogue: int = -1
	var capturing_dialogue: bool = false
	var saved_enabled: bool = false
	var finished: bool = false
	var music_playing_observed: bool = false
	var wrap_observed: bool = false
	var saw_heroes: bool = false
	var saw_oath: bool = false
	var heroes_moved: bool = false
	var audio: GameAudio
	var introduction: AudioStreamPlayer
	var looping: AudioStreamPlayer
	var pending_capture: String = ""
	var confirm_pulse_phase: int = -1
	var confirm_pulse_acc: float = 0.0
	var can_inject_dialogue_buttons: bool = false
	var fallback_warned: bool = false
	var dialogue_id_cache: Dictionary = {}
	var board_font: Font

	func _now() -> float:
		return Time.get_ticks_msec() / 1000.0

	func _native_output() -> String:
		var args: Array = OS.get_cmdline_user_args()
		var at: int = args.find("--native-output")
		if at >= 0 and at + 1 < args.size():
			return String(args[at + 1])
		return "user://OpeningVerification"

	func _ready() -> void:
		var title := "Native opening application is ready"
		report = {
			"passed": false, "graphicalPlayer": false, "recordsUnchanged": false,
			"scope": "The graphical Windows Player advances the title cycle and new-game sequence in real time. Later START branches use production API ticks. The 080/081/082 display captures read back the presented screen. Reference captures use the software renderer. This check leaves Records untouched. [Godot port: Player=headless/windowed Godot 4.7.2]",
			"godotVersion": OS.get_executable_path().get_file(),
			"godotBuild": str(Engine.get_version_info()),
			"graphicsDevice": RenderingServer.get_video_adapter_name(),
			"exception": "", "recordsBefore": "", "recordsAfter": "",
			"firstCycleSeconds": 0.0, "newGameSeconds": 0.0, "totalSeconds": 0.0,
			"firstCycleObservedPlayerFrames": 0, "firstCycleRenderedFrames": 0,
			"firstWrapSourceFrame": 0, "distinctSourceFramesObserved": 0,
			"observedSourceFramesSkipped": 0,
			"dialogueIds": [], "checks": [], "samples": [],
		}
		if app == null or not app.is_ready:
			_fail("InvalidOperationException: " + title + " (app null or not ready)")
			return
		output = _native_output()
		DirAccess.make_dir_recursive_absolute(output)
		started = _now()
		saved_enabled = app.is_processing()
		report.godotVersion = OS.get_executable_path().get_file()
		report.graphicsDevice = RenderingServer.get_video_adapter_name()
		report.graphicalPlayer = not Engine.is_editor_hint() and OS.get_name() == "Windows" \
			and DisplayServer.get_name() != "headless" \
			and String(report.graphicsDevice) != ""
		_require(report.graphicalPlayer,
			"Actual graphical Windows Player, without batchmode or null graphics")
		if finished:
			return
		_require(app.database.translation_sha256 == TitleView.REFERENCE_SHA256,
			"Selected source translation is loaded")
		_require(app.records_active and app.menu is RecordPanel, "Boot displays the main menu immediately")
		OpeningMod.validation_restart_original_title(app, true)
		_require(OpeningMod.validation_original_title_active(app) \
			and OpeningMod.validation_original_title_loops(app) == 0 \
			and OpeningMod.validation_original_title_frame(app) <= 2,
			"Title animation fixture starts at frame zero")
		_require(app.has_method("render_frame") and app.title_scene is TitleScene and app.opening_scene is OpeningScene,
			"Native render and present entry points are reachable")
		var transitions_script: Variant = TransitionsMod
		_require(transitions_script.has_method("update_visual_transition"),
			"Native visual transition entry point is reachable")
		var proto := DialoguePanel.new("", 0, Callable(), app.text_formatter, false, Callable())
		# 签名：_init(text, speaker, completion_, formatter_, portrait_, glyphSound_, ...)
		_require("dialogue" in app and "completion" in proto,
			"Dialogue panel completion surface is reachable for scripted advance")
		proto = null
		audio = app.audio_player
		introduction = audio.introduction
		looping = audio.looping
		board_font = UiSkin.FONT
		can_inject_dialogue_buttons = "validation_dialogue_buttons" in app
		if not can_inject_dialogue_buttons:
			push_warning("SD-A R2: app.validationDialogueButtons 未集成（RTF2），" +
				"源页对话注入回退为面板公开面 Continue()")
		# 首轮要验证无人操作时的待机循环，隔离桌面上无关的开始键。
		if can_inject_dialogue_buttons:
			app.validation_dialogue_buttons = 0
		report.recordsBefore = _record_fingerprint()
		cycle_started = _now()
		cycle_start_player = Engine.get_process_frames()
		cycle_start_rendered = Engine.get_frames_drawn()
		stage = 1  # RealCycle
		_sample_now("fresh-title")
		_write_progress()

	func _process(delta: float) -> void:
		if finished or stage == 0 or stage == 7:
			return
		if _now() - started > TIMEOUT_SECONDS:
			_fail("TimeoutException: Opening smoke exceeded300seconds at " + STAGE_NAMES[stage])
			return
		if _now() - last_progress >= 5.0:
			_write_progress()
		if pending_capture != "":
			var file := pending_capture
			pending_capture = ""
			_render_normal()
			_require(_save_buffer_png(output.path_join(file)),
				"Captured the presented opening screen", file)
			capturing_dialogue = false
			return
		match stage:
			1: _observe_real_cycle()
			2: _start_attract_input_checks()
			3:
				if not capturing_dialogue:
					_check_attract_input()
			4: _advance_api_fade()
			5: _observe_new_game()
			6: _advance_dialogues()
		_tick_confirm_pulse(delta)

	func _observe_real_cycle() -> void:
		_require_active_title()
		var frame: int = OpeningMod.validation_original_title_frame(app)
		var loops: int = OpeningMod.validation_original_title_loops(app)
		if frame != previous_source or loops != previous_loops:
			report.distinctSourceFramesObserved += 1
			if loops == previous_loops and previous_source >= 0:
				report.observedSourceFramesSkipped += maxi(0, frame - previous_source - 1)
			previous_source = frame
			previous_loops = loops
		if frame >= 20 or loops > 0:
			if audio.current_music != 0x22:
				_fail("InvalidOperationException: Observed source music changed from22 during real cycle: " + str(audio.current_music))
				return
			music_playing_observed = music_playing_observed or introduction.playing or looping.playing
		if not wrap_observed and loops > 0:
			wrap_observed = true
			report.firstWrapSourceFrame = frame
			report.firstCycleSeconds = _now() - cycle_started
			report.firstCycleObservedPlayerFrames = Engine.get_process_frames() - cycle_start_player
			report.firstCycleRenderedFrames = Engine.get_frames_drawn() - cycle_start_rendered
			_require(loops == 1 and frame >= 13 and frame < 40,
				"First normal Update loop returns toward original source13", "observed " + str(frame))
			_require(report.firstCycleSeconds >= 175.0 and report.firstCycleSeconds <= 230.0,
				"First title+attract cycle uses real elapsed time near180.5seconds",
				"%.3f" % report.firstCycleSeconds)
			_sample_now("first-real-loop-wrap")
		if not wrap_observed or frame < 20 or audio.music_start_count(0x22) < 2:
			return
		_require(music_playing_observed,
			"At least one original music22 AudioSource was observed playing")
		_require(audio.current_music == 0x22 and audio.music_start_count(0x22) == 2,
			"Original22 is scheduled again after the complete real loop",
			"actual clip scheduling count " + str(audio.music_start_count(0x22)))
		_sample_now("second-original22-request")
		_reference("title-after-real-loop-reference.png")
		app.set_process(false)
		if can_inject_dialogue_buttons:
			app.validation_dialogue_buttons = -1
		OpeningMod.validation_restart_original_title(app, true)
		_tick_title_to(40)
		OpeningMod.validation_tick_original_title(app, 1.0 / 60.0, true, true)
		_require(OpeningMod.validation_original_title_active(app) \
			and OpeningMod.validation_original_title_frame(app) == 227 and not _is_menu(),
			"API START during scan40 only skips to227")
		OpeningMod.validation_tick_original_title(app, 1.0 / 60.0, false, true)
		_require(OpeningMod.validation_original_title_active(app) and not _is_menu(),
			"Same held START does not enter Records after scan skip")
		OpeningMod.validation_tick_original_title(app, 1.0 / 60.0, false, false)
		OpeningMod.validation_tick_original_title(app, 1.0 / 60.0, true, true)
		var records: String = _menu_labels()
		var source_records: bool = records in [
			"新的游戏|读取存档", "新的游戏|读取存档|复制存档|删除存档", "新的游戏|读取存档|删除存档"]
		_require(_is_menu() and source_records and app.menu is RecordPanel,
			"Released then new START opens the title actions for the three-slot directory", records)
		_reference("records-menu-reference.png")
		stage = 2  # ApiRecordsVisible
		_write_progress()

	func _start_attract_input_checks() -> void:
		_require(_is_menu() and _active_controls() > 0,
			"Three-record menu has active Godot controls")
		OpeningMod.validation_restart_original_title(app, true)
		_tick_title_to(230)
		_reference("title-ready-reference.png")
		var centered: int = 0
		var root_width: int = app.get_viewport().get_visible_rect().size.x
		for label in app.title_scene.get_node("Headings").get_children():
			if label is Label and label.is_visible_in_tree():
				var font: Font = label.get_theme_font(&"font")
				var size_px: int = label.get_theme_font_size(&"font_size")
				var text_width: float = font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x * label.scale.x
				var tolerance: float = label.scale.x + 0.01 if GameplaySettings.pixel_font() else 1.5
				_require(absf(label.global_position.x * 2.0 + text_width - root_width) < tolerance,
						"Copyrights share the screen center", label.text)
				centered += 1
		_require(centered == 2, "Only the two copyright labels remain")
		stage = 3  # TitleReady
		capturing_dialogue = true
		pending_capture = "title-ready-display.png"

	func _check_attract_input() -> void:
		_tick_title_to(2310)
		_require(OpeningMod.validation_original_title_input_kind(app) == 0,
			"Attract2310 is outside the original held-START polling window")
		OpeningMod.validation_tick_original_title(app, 1.0 / 60.0, true, true)
		_require(OpeningMod.validation_original_title_active(app) and not _is_transition(),
			"Short API START in unpolled attract2310 is ignored")
		OpeningMod.validation_tick_original_title(app, 1.0 / 60.0, false, false)
		OpeningMod.validation_tick_original_title(app, 1.0 / 60.0, true, true)
		var guard: int = 0
		while OpeningMod.validation_original_title_frame(app) < 2328:
			OpeningMod.validation_tick_original_title(app, 1.0 / 60.0, false, true)
			guard += 1
			if guard > 100000:
				_fail("InvalidOperationException: attract polling window loop runaway")
				return
		_require(OpeningMod.validation_original_title_active(app) and not _is_transition(),
			"Held START waits until original2329 polling")
		OpeningMod.validation_tick_original_title(app, 1.0 / 60.0, false, true)
		_require(_is_transition(), "Held START at2329 enters real native palette-fade consumer")
		fade_ticks = 0
		stage = 4  # ApiFade
		_render_normal()
		_write_progress()

	func _advance_api_fade() -> void:
		TransitionsMod.update_visual_transition(app, 1.0 / 60.0)
		fade_ticks += 1
		if fade_ticks == 40:
			_require(_is_transition(), "Original41tick return fade is not complete at40 API ticks")
		if fade_ticks < 41:
			_render_normal()
			return
		_require(not _is_transition() and app.records_active and app.menu is RecordPanel,
			"Attract fade returns directly to the main menu")
		_require(audio.current_music == 0x22, "Attract return fade retains original22 scheduling")
		_sample_now("api-return-fade-complete")
		app.begin_new_game()
		app.set_process(true)
		new_game_started = _now()
		_require(OpeningMod.validation_new_game_opening_active(app) \
			and OpeningMod.validation_new_game_opening_frame(app) == 0,
			"BeginNewGame starts the real procedural opening at0")
		stage = 5  # NewGame
		_write_progress()

	func _observe_new_game() -> void:
		if not OpeningMod.validation_new_game_opening_active(app):
			report.newGameSeconds = _now() - new_game_started
			_require(OpeningMod.validation_new_game_opening_frame(app) == 226 and _is_dialogue() \
				and _opening_oath_scene(),
				"Normal Update automatically hands226tick opening to actual080CG dialogue")
			_require(report.newGameSeconds >= 3.0 and report.newGameSeconds <= 6.0,
				"NewGame opening advances in real time near226/60seconds",
				"%.3f" % report.newGameSeconds)
			_require(saw_heroes and heroes_moved and saw_oath,
				"Actual procedural opening presents moving three-hero graphics and the CG phase")
			_observe_dialogue()
			_reference("dialogue080-cg-reference.png")
			stage = 6  # Dialogues
			_write_progress()
			return
		var frame: int = OpeningMod.validation_new_game_opening_frame(app)
		var phase: int = RulesMod.phase_at(frame)
		if phase == RulesMod.OpeningPhase.HEROES:
			if not saw_heroes:
				# 实时帧不再产 Actor 命令 → 断言改核节点池（item 6 预告方向）。
				_require(app.opening_scene.visible and _native_hero_sprites() == 3 \
					and not _uses_frozen_frame(),
					"Three opening heroes use individual Godot controls")
				_reference("newgame-walk-reference.png")
				saw_heroes = true
			var leader_y: int = _native_leader_y()
			if first_leader_y == -2147483648:
				first_leader_y = leader_y
			else:
				heroes_moved = heroes_moved or leader_y != first_leader_y
		if phase == RulesMod.OpeningPhase.OATH and not saw_oath:
			_reference("newgame-before080-cg-reference.png")
			var pixels: Array = CanvasReference.of(app).screen.copy_top_left_pixels()
			var upper: int = 0
			var lower_black: bool = true
			for y in range(24, 120):
				for x in range(32, 224):
					var c: Color = pixels[y * 256 + x]
					if c.r8 != 0 or c.g8 != 0 or c.b8 != 0:
						upper += 1
			for y in range(144, 224):
				for x in range(48, 208):
					var c2: Color = pixels[y * 256 + x]
					lower_black = lower_black and c2.r8 == 0 and c2.g8 == 0 and c2.b8 == 0
			_require(upper > 1000 and lower_black,
				"Corrected banked-CHR CG body appears before080 without unbanked intermediate window borders")
			saw_oath = true

	func _advance_dialogues() -> void:
		if capturing_dialogue:
			return
		if _is_dialogue():
			_observe_dialogue()
			var panel = app.dialogue
			if last_captured_dialogue != last_dialogue:
				if panel.is_typing:
					return
				_verify_dialogue_frame(panel)
				last_captured_dialogue = last_dialogue
				capturing_dialogue = true
				pending_capture = "dialogue-%03X-display.png" % last_dialogue
				return
			_validation_confirm()
			return
		_require(app.mode == ScreenMode.WORLD \
			and not OpeningMod.validation_new_game_opening_active(app),
			"Original opening dialogue chain returns to the father house")
		_require(report.dialogueIds.size() == 3 and report.dialogueIds[0] == 0x80 \
			and report.dialogueIds[1] == 0x81 and report.dialogueIds[2] == 0x82,
			"Actual dialogue consumers execute080 then081 then082")
		var state: GameState = app.state
		_require(state.place == 5 and state.x == 454 and state.y == 18 and state.direction == 0,
			"Original father-house spawn is retained")
		_require(state.member(0xA8).soldiers == 314 and state.member(0xA9).soldiers == 185 \
			and state.member(0xAA).soldiers == 180,
			"opening officers start with their individual troop limits")
		var preset_ok: bool = state.party.size() == 3
		if preset_ok:
			for member in state.party:
				preset_ok = preset_ok and member.weapon == OfficerLoot.OPENING_WEAPONS[member.id] and not member.inventory.has(member.weapon)
		_require(preset_ok, "The three opening officers carry basic weapons")
		_reference("father-house-reference.png")
		_finish()

	func _observe_dialogue() -> void:
		var panel = app.dialogue
		var id: int = _resolve_dialogue_id(panel)
		_require(id >= 0, "Actual dialogue closure retains its source RomDialogue identity")
		if id == last_dialogue:
			return
		last_dialogue = id
		report.dialogueIds.append(id)
		_require(_opening_oath_scene() if id == 0x80 \
			else (not _opening_oath_scene() and app.state.place == 5),
			"Dialogue background matches its original source consumer", "%03X" % id)
		_sample_now("dialogue-%03X" % id)

	func _verify_dialogue_frame(panel) -> void:
		_render_normal()
		var width := app.hud_width()
		var bounds := DialoguePanel.field_frame(width)
		bounds.position.x += (width - 256) >> 1
		var boards: int = 0
		var lines: int = 0
		var ratio: float = app.ui_scene.ratio
		var box := Rect2(bounds)
		for node in app.ui_scene.get_node("DialogueBox").get_children():
			if not node.is_visible_in_tree():
				continue
			var rect := Rect2(node.position / ratio, node.size * node.scale / ratio)
			if node is NinePatchRect and node.texture.resource_path.get_file() == "Board.png" \
					and rect.is_equal_approx(box):
				boards += 1
			if node is Label and not node.text.strip_edges().is_empty():
				var points: int = node.get_theme_font_size("font_size")
				var expected_font := PixelUiFont.font_for(points) if GameplaySettings.pixel_font() else board_font
				if node.get_theme_font("font") != expected_font:
					continue
				var ink: Vector2 = expected_font.get_string_size(node.text,
						HORIZONTAL_ALIGNMENT_LEFT, -1, points) * node.scale / ratio
				if box.grow(1.0).encloses(Rect2(rect.position, ink)):
					lines += 1
		_require(panel.field_canvas_width == width and boards == 1 and lines > 0,
			"Opening dialogue uses the in-game framed board and Chinese typeface",
			"%03X" % last_dialogue)

	func _rect_contains(b: Rect2i, x: int, y: int) -> bool:
		# 旧写法 b.w/b.h 触发运行时软错（Invalid access to 'w' on Rect2i）⇒
		# 该判定恒不成立 ⇒ lines 恒 0 ⇒ 本断言红（假红，非呈现缺口）。
		# 不给共享 shim 新增 Contains（rect_int.gd L52 决策：只保留全工程用到的成员）。
		return x >= b.position.x and x < b.position.x + b.size.x and y >= b.position.y and y < b.position.y + b.size.y

	# ── 对话 id 重建解析（反射闭包路径在 GDScript 不可达，见文件头映射）──
	func _resolve_dialogue_id(panel) -> int:
		var key: int = panel.get_instance_id()
		if dialogue_id_cache.has(key):
			return dialogue_id_cache[key]
		var resolved: int = -1
		for cid in [0x80, 0x81, 0x82]:
			var source = app.database.dialogue(cid)
			if source == null:
				continue
			var context = app.create_rom_dialogue_context(cid)
			var visible: String = DialogueMod.format_rom_text(app, source, context)
			var layout = app.database.reference_field_layout(cid, visible)
			visible = RecordsMod.apply_original_record_paragraph_indent(app, cid, visible) \
				if layout == null else layout.text
			# DialoguePanel._init（L154-163）+ SetSourcePageContinuations（L80-91）
			# + Continue（L191-208）同序重建，三点缺一不可：
			# ① 仅原始数据保留尾部空页。整理稿的开场应完整显示手工断句。
			# ② 逐页复刻 Continue 的 retain-rows 前缀：layout.ContinuePages[k-1]
			#    为 true 的第 k 页显示成「上一页显示文末3行 + \n + 本页文」
			#    （仅原始数据）；
			# ③ 面板是逐页 pop 的队列（Current=当前页显示文，parts=后续页原文队列），
			#    故按「命中第 i 页」判定：Current==shown[i] 且 parts==pages[i+1..]。
			#    旧实现只比首页（Current==pages[0] and parts==pages[1..]）⇒ 一翻页
			#    就恒 -1 ⇒ `Actual dialogue closure retains its source RomDialogue
			#    候选集仍为 {0x80,0x81,0x82} 且要求整页尾队列逐元素相等，强度不降。
			var trimmed: String = visible.rstrip("\f")
			var trailing: int = visible.length() - trimmed.length()
			var segments: Array = [""] if trimmed == "" else trimmed.split("\f", true)
			var pages: Array = []
			for part in segments:
				if app.database.revised_dialogues.has(cid):
					pages.append(part)
				else:
					pages.append("\n".join(app.text_formatter.wrap_text(part, 144)))
			if pages.is_empty():
				pages.append("……")
			for t in trailing:
				pages.append("")
			var shown: Array = []
			for i in pages.size():
				if i == 0:
					shown.append(pages[0])
					continue
				# 非源流板（layout==null）无 continuations ⇒ Continue 取
				# SourceRetainPageRows（dialogue_panel.gd L65 默认 false）。
				var append: bool = layout != null and layout.continue_pages != null \
					and i - 1 < layout.continue_pages.size() \
					and bool(layout.continue_pages[i - 1])
				if append:
					var rows: Array = shown[i - 1].split("\n", true)
					var first: int = maxi(0, rows.size() - 3)
					shown.append("\n".join(rows.slice(first, rows.size())) + "\n" + pages[i])
				else:
					shown.append(pages[i])
			for i in pages.size():
				if panel.current == shown[i] and panel.parts == pages.slice(i + 1):
					resolved = cid
					break
			if resolved >= 0:
				break
		dialogue_id_cache[key] = resolved
		return resolved

	func _is_menu() -> bool:
		return app.menu != null and app.mode == ScreenMode.MENU

	func _is_transition() -> bool:
		return app.mode == ScreenMode.TRANSITION

	func _is_dialogue() -> bool:
		# 无 dialogue!=null 前置、无 phase!=None 前置）。判据来源逐字对照
		# 旧 GD 形（dialogue!=null and mode==Dialogue and phase!=None）把三项 AND：
		# 开场 080 旁白不是 field-talk（game_dialogue.gd Say L692 →
		# RememberOriginalFieldTalkBody 在 IsOriginalFieldTalkOwner==false 时早退，
		# game_field_talk.gd L121-123），故交接帧 mode==Dialogue=true、
		return app.mode == ScreenMode.DIALOGUE \
			or (app.mode == ScreenMode.WAITING \
				and app.field_talk_phase != FieldTalkMod.FieldTalkPhase.NONE) \
			or (app.mode == ScreenMode.TRANSITION \
				and app.field_talk_phase == FieldTalkMod.FieldTalkPhase.CLOSING) \
			or (app.mode == ScreenMode.BATTLE and app.battle_controller != null \
				and app.battle_controller.is_message)


	func _opening_oath_scene() -> bool:
		return app.opening_oath_scene and app.art.opening_oath != null \
			and app.art.opening_oath.width == 256 and app.art.opening_oath.height == 240

	func _menu_labels() -> String:
		if app.menu == null:
			return ""
		var labels: Array[String] = []
		for entry in app.menu.entries:
			labels.append(entry.menu_label)
		return "|".join(labels)

	func _validation_confirm() -> void:
		if app.level_up_sequence != null:
			var held: int = app.held_dialogue_buttons
			var fresh: int = app.fresh_dialogue_buttons
			app.held_dialogue_buttons = 0x80
			app.fresh_dialogue_buttons = 0x80
			LevelUpMod.update_original_level_ups(app, 0.0)
			app.held_dialogue_buttons = held
			app.fresh_dialogue_buttons = fresh
			return
		if app.mode == ScreenMode.TRANSITION \
				and app.field_talk_phase == FieldTalkMod.FieldTalkPhase.CLOSING:
			return
		if app.mode == ScreenMode.DIALOGUE and app.dialogue != null \
				and app.dialogue.has_source_page_controls \
			or app.mode == ScreenMode.WAITING \
				and app.field_talk_phase != FieldTalkMod.FieldTalkPhase.NONE:
			if can_inject_dialogue_buttons:
				if confirm_pulse_phase < 0:
					confirm_pulse_phase = 0
					confirm_pulse_acc = 0.0
				return
			if app.mode == ScreenMode.DIALOGUE and app.dialogue != null:
				if not fallback_warned:
					fallback_warned = true
					push_warning("SD-A R2 fallback: 源页对话经面板 CompleteTypingForValidation" +
						"+Continue 推进（validationDialogueButtons 缺失，装配后自动回源时序）")
				app.dialogue.complete_typing_for_validation()
				app.dialogue.continue_page()
			return
		if app.mode == ScreenMode.DIALOGUE:
			app.dialogue.complete_typing_for_validation()
			app.dialogue.continue_page()
		elif app.mode == ScreenMode.BATTLE:
			if app.source_aftermath_message or app.surrender_active:
				if has_submodule("game_battle_surrender", "update_battle_surrender"):
					var held2: int = app.held_dialogue_buttons
					var fresh2: int = app.fresh_dialogue_buttons
					app.held_dialogue_buttons = 0x80
					app.fresh_dialogue_buttons = 0x80
					call_submodule("game_battle_surrender", "update_battle_surrender", [0.0])
					app.held_dialogue_buttons = held2
					app.fresh_dialogue_buttons = fresh2
				else:
					_fail("MissingInvalidOperationException: game_battle_surrender.UpdateBattleSurrender (stubs_BT)")
			elif app.battle_controller != null and (app.battle_controller.uses_reference_message \
					or app.battle_controller.presentation.source_held_confirmation):
				if can_inject_dialogue_buttons and confirm_pulse_phase < 0:
					confirm_pulse_phase = 0
					confirm_pulse_acc = 0.0
			elif app.battle_controller != null:
				app.battle_controller.continue_message()

	func has_submodule(path: String, method: String) -> bool:
		var m = GameModules.script(path)
		return m != null and m.has_method(method)

	func call_submodule(path: String, method: String, call_args: Array) -> Variant:
		var m = GameModules.script(path)
		return m.callv(method, [app] + call_args)

	# 三拍 release(0)/press(0x80)/release(0) 脉冲，每拍跨一个 app 帧；
	# SourceConfirmButtons 消费面，经 validationDialogueButtons FC 位掩码字段）。
	func _tick_confirm_pulse(delta: float) -> void:
		if confirm_pulse_phase < 0:
			return
		if can_inject_dialogue_buttons:
			app.validation_dialogue_buttons = 0x80 if confirm_pulse_phase == 1 else 0
		confirm_pulse_acc += minf(0.25, maxf(0.0, delta)) * 60.0
		if confirm_pulse_acc >= 1.0:
			confirm_pulse_acc -= 1.0
			confirm_pulse_phase += 1
			if confirm_pulse_phase >= 3:
				confirm_pulse_phase = -1
				if can_inject_dialogue_buttons:
					app.validation_dialogue_buttons = -1

	func _active_controls() -> int:
		var count := 0
		for node in app.ui_scene.find_children("*", "Control", true, false):
			if node.is_visible_in_tree() and (node is Label or node is TextureRect or node is NinePatchRect):
				count += 1
		return count

	func _uses_frozen_frame() -> bool:
		return app.mode == ScreenMode.TRANSITION and app.visual_after != null

	func _native_hero_sprites() -> int:
		if app.opening_scene == null:
			return 0
		var count: int = 0
		for node in app.opening_scene.get_children():
			if node is FieldActor and node.visible:
				count += 1
		return count

	## leader = slot0（y=49+step 行军）＝池末位（绘制序 2,1,0）；中心化 +8、
	#  随视图缩放 → 还原画布 y 与原命令 command.y 同值域。
	func _native_leader_y() -> int:
		if app.opening_scene == null:
			return -2147483648
		var last: FieldActor = null
		for node in app.opening_scene.get_children():
			if node is FieldActor and node.visible:
				last = node
		if last == null or app.ui_scene.ratio <= 0.0:
			return -2147483648
		return int(round(last.position.y / app.ui_scene.ratio - 8.0))

	func _tick_title_to(target: int) -> void:
		var i: int = 0
		while i < target and OpeningMod.validation_original_title_frame(app) < target:
			OpeningMod.validation_tick_original_title(app, 1.0 / 60.0, false, false)
			i += 1
		_require(OpeningMod.validation_original_title_frame(app) == target,
			"Directed API source frame reached", str(target))

	func _require_active_title() -> void:
		if not OpeningMod.validation_original_title_active(app) or not app.is_processing():
			_fail("InvalidOperationException: Real-cycle observation lost normal enabled title Update")

	func _render_normal() -> void:
		app.render_frame()

	func _reference(capture_name: String) -> void:
		var path: String = output.path_join(capture_name)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var frame := CanvasReference.of(app).render(app)
		NativeSmokeDriver.write_buffer_png(path, frame.copy_top_left_pixels(), frame.canvas_width, 240)
		_render_normal()

	func _clip_name(player: AudioStreamPlayer) -> String:
		if player.stream == null:
			return ""
		return player.stream.resource_path.get_file().get_basename()

	func _time_samples(player: AudioStreamPlayer) -> int:
		if player.stream == null:
			return 0
		if not player.playing:
			return 0
		return int(round(player.get_playback_position() * AudioServer.get_mix_rate()))

	func _sample_now(sample_name: String) -> void:
		report.samples.append({
			"stage": sample_name,
			"elapsedSeconds": _now() - started,
			"sourceFrame": OpeningMod.validation_original_title_frame(app),
			"loops": OpeningMod.validation_original_title_loops(app),
			"playerFrame": Engine.get_process_frames(),
			"renderedFrame": Engine.get_frames_drawn(),
			"music": audio.current_music,
			"music22Starts": audio.music_start_count(0x22),
			"introClip": _clip_name(introduction),
			"loopClip": _clip_name(looping),
			"introPlaying": introduction.playing,
			"loopPlaying": looping.playing,
			"introSamples": _time_samples(introduction),
			"loopSamples": _time_samples(looping),
			"activeUgui": _active_controls(),
		})

	func _write_progress() -> void:
		last_progress = _now()
		_sample_now(STAGE_NAMES[stage])
		_write_text(output.path_join("opening-progress.json"), JSON.stringify({
			"stage": STAGE_NAMES[stage],
			"elapsedSeconds": last_progress - started,
			"titleFrame": OpeningMod.validation_original_title_frame(app),
			"loops": OpeningMod.validation_original_title_loops(app),
			"newGameFrame": OpeningMod.validation_new_game_opening_frame(app),
			"music22Starts": audio.music_start_count(0x22),
			"renderedFrame": Engine.get_frames_drawn(),
		}, "\t"))

	func _record_fingerprint() -> String:
		var folder := "user://Records"
		if not DirAccess.dir_exists_absolute(folder):
			return "directory-absent"
		var files: Array[String] = []
		var stack: Array[String] = [folder]
		while not stack.is_empty():
			var dir := DirAccess.open(stack.pop_back())
			if dir == null:
				continue
			dir.list_dir_begin()
			var entry := dir.get_next()
			while entry != "":
				if not entry.begins_with("."):
					var full: String = dir.get_current_dir().path_join(entry)
					if dir.current_is_dir():
						stack.append(full)
					else:
						files.append(full)
				entry = dir.get_next()
			dir.list_dir_end()
		files.sort()
		var lines := PackedStringArray()
		for file in files:
			lines.append(file.substr(folder.length()) + ":" + FileAccess.get_sha256(file))
		return "\n".join(lines)

	func _require(success: bool, check_name: String, detail: String = "") -> void:
		report.checks.append({"passed": success, "name": check_name, "detail": detail})
		if success:
			print("  ok  ", check_name)
		else:
			print("  FAIL", check_name, " ", detail)
			_fail("InvalidOperationException: " + check_name + " " + detail)

	func _fail(error_text: String) -> void:
		push_error(error_text)
		report.exception = error_text
		report.checks.append({"passed": false, "name": "Opening smoke exception/timeout",
			"detail": error_text})
		_finish()

	func _finish() -> void:
		if finished:
			return
		finished = true
		stage = 7  # Done
		report.recordsAfter = _record_fingerprint()
		report.recordsUnchanged = report.recordsBefore == report.recordsAfter
		report.checks.append({"passed": report.recordsUnchanged,
			"name": "Records content and file set were not modified",
			"detail": "Menu inspected; no save or load action was selected"})
		report.totalSeconds = _now() - started
		var all_passed: bool = true
		for check in report.checks:
			if not check.passed:
				all_passed = false
		report.passed = String(report.exception) == "" and report.checks.size() > 0 and all_passed
		_write_text(output.path_join("opening-smoke.json"), JSON.stringify(report, "\t"))
		print("Native opening smoke finished: ", report.passed)
		var red: int = 0
		for check in report.checks:
			if not check.passed:
				red += 1
		if report.passed:
			print("SMOKE SD-A OK")
		else:
			print("SMOKE SD-A PARTIAL ", red)
		if app != null:
			app.set_process(saved_enabled)
		get_tree().quit(0 if report.passed else 1)

	func _write_text(path: String, text: String) -> void:
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			push_error("Unable to write " + path)
			return
		f.store_string(text)
		f.close()

	func _save_buffer_png(path: String) -> bool:
		var image := app.get_viewport().get_texture().get_image()
		return image != null and image.get_size() == GameDisplay.render_size() and image.save_png(path) == OK
