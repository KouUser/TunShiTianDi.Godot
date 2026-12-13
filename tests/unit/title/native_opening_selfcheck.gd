# tests/unit/title/native_opening_selfcheck.gd
# A. headless 结构面：独立场景实例 + fake app（frame + art），对开场帧表逐帧
#    核对精灵池（纹理/朝向/位置）——期望由本文件独立镜像 RomArt.draw_character
#    映射重算，不共享场景实现。
# B. windowed 接线面：真实 GameApplication 进 OPENING，实时帧角色不产命令、
#    opening_scene 激活且池内容与 rasterize oracle 命令流一致（截图通道完好）。
# headless 无真渲染 → B 段自动跳过。
# 运行：Godot --headless --path . -s res://tests/unit/title/native_opening_selfcheck.gd
extends SceneTree

const GameApplicationScript := preload("res://game/main/game_application.gd")
const GameStateScript := preload("res://game/state/game_state.gd")
const OpeningMod := preload("res://game/title/game_opening.gd")

var _fails := 0
var _checks := 0

## fake app：present 只消费 new_game_opening_frame 与 art。
class FakeApp extends RefCounted:
	var new_game_opening_frame: int = 0
	var art = null


func _ok(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("  ok  " + what)
	else:
		_fails += 1
		printerr("FAIL: " + what)


func _initialize() -> void:
	AudioServer.set_bus_mute(AudioServer.get_bus_index(&"Master"), true)
	_structural_phase()
	if DisplayServer.get_name() != "headless":
		await _pixel_phase()
	print("── native_opening_selfcheck done: %d checks, %d fails ──" % [_checks, _fails])
	print("SMOKE NATIVE-OPENING %s" % ("OK" if _fails == 0 else "FAILS=%d" % _fails))
	quit(1 if _fails > 0 else 0)


# ─── A. 结构面 ────────────────────────────────────────────────────────────────
func _structural_phase() -> void:
	print("── native_opening_selfcheck: 结构面（帧表直读 vs 独立镜像）──")
	var db = RomDatabase.load_data()
	var art = RomArt.new(db)
	var app := FakeApp.new()
	app.art = art
	var scene: OpeningScene = load("res://game/title/opening.tscn").instantiate()
	root.add_child(scene)
	scene.setup(app)
	var frames: Array = [0, 4, 5, 12, 90, 170, 215, 216, 220, 225]
	for frame in frames:
		app.new_game_opening_frame = frame
		scene.set_native_active(true)
		scene.present(Vector2.ZERO, 1.0)
		var visible_count := 0
		for node in scene.get_children():
			if node is FieldActor and node.visible:
				visible_count += 1
		if OpeningRules.phase_at(frame) \
				== OpeningRules.OpeningPhase.HEROES:
			var _unused := 0
			for slot in range(OpeningRules.HERO_COUNT):
				var pose: Array = OpeningRules.get_pose(frame, slot)
				_unused += 1 if pose[0] else 0
			_ok(visible_count == 3, "frame %d：HEROES 三精灵可见" % frame)
			# 独立镜像：slot 绘制序 2→0，池序同序。
			var pool: Array = []
			for node in scene.get_children():
				if node is FieldActor:
					pool.append(node)
			var all_ok := true
			var detail := ""
			var k := 0
			for slot in [2, 1, 0]:
				var pose: Array = OpeningRules.get_pose(frame, slot)
				var dir: int = int(pose[3])
				var frame_idx: int = (2 if dir == 0 else 0 if dir == 2 else 4) \
						+ (int(pose[4]) & 1)
				var flip: bool = bool(pose[5])
				if frame_idx >= 4:
					flip = not flip
				var sheet: PixelImage = art.characters.walk(0xA8 + slot)
				var sp: FieldActor = pool[k]
				k += 1
				var want_pos := Vector2(float(pose[1]) + 8.0, float(pose[2]) + 8.0)
				if not _same_frame(sp, sheet.source_texture, frame_idx * 16) or sp.flip_h != flip \
						or sp.position != want_pos or int(sp.z_index) != k - 1:
					all_ok = false
					detail = "slot %d tex=%s flip=%s pos=%s z=%d" % [
							slot, str(sp.current_texture()), str(sp.flip_h), str(sp.position),
							int(sp.z_index)]
			_ok(all_ok, "frame %d：池纹理/朝向/位置/层序与镜像一致 %s" % [frame, detail])
		else:
			_ok(visible_count == 0, "frame %d：非 HEROES 阶段全隐藏" % frame)
	scene.set_native_active(false)
	_ok(not scene.visible, "停用后场景隐藏")
	# 阶段常量自检锚点（与 Rules 常量一致性；帧表改动时本自检先知会）。
	_ok(OpeningRules.phase_at(
			OpeningRules.FIRST_HERO_FRAME)
			== OpeningRules.OpeningPhase.HEROES,
			"FIRST_HERO_FRAME 落在 HEROES")


# ─── B. 接线面（窗口模式）────────────────────────────────────────────────────
func _pixel_phase() -> void:
	print("── native_opening_selfcheck: windowed 接线面（GameApplication 真实接线）──")
	var app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	for i in 3:
		await process_frame
	if app.database == null:
		_ok(false, "GameApplication 引导失败")
		return
	app.set_process(false)
	# 进场：需要 state 非 null（OPENING 分支在 state==null 时黑场）。用驱动夹具
	# 装一个最简 state 后进开场（不动开场帧号语义）。
	var state = GameStateScript.new_game()
	if not NativeSmokeDriver.validation_use_fixture_state(app, state):
		_ok(false, "夹具 state 安装失败")
		return
	OpeningMod.begin_original_new_game_opening(app)
	var frame := 0
	for spec in [[10, "黑场10"], [60, "行军60"], [150, "行军150"], [210, "停步210"],
			[222, "结义整图222"]]:
		app.new_game_opening_frame = int(spec[0])
		frame = int(spec[0])
		var tag: String = String(spec[1])
		var native_expected: bool = OpeningRules.phase_at(frame) \
				== OpeningRules.OpeningPhase.HEROES
		app.render_frame()
		_ok(app.opening_scene.visible, tag + " 开场场景可见")
		_ok(app.opening_scene.get_node("Oath").visible == (OpeningRules.phase_at(frame) == OpeningRules.OpeningPhase.OATH),
				tag + " 结义图独立节点")
		var active := 0
		for actor in app.opening_scene.get_children():
			if actor is FieldActor and actor.visible:
				active += 1
		_ok(active == (3 if native_expected else 0), tag + " 开场角色数量")
		_ok(not app.has_node("UiLayer"), tag + " 无重叠背景")
		var reference := CanvasReference.of(app).render(app)
		var oracle_actor := 0
		var oracle_texts := 0
		for c in reference.commands:
			if c.layer == "Actor":
				oracle_actor += 1
			elif c.text != "":
				oracle_texts += 1
		_ok(oracle_actor == (3 if native_expected else 0),
				"%s：截图通道角色命令数 =%d" % [tag, oracle_actor])
		# 接线核对：oracle Actor 命令纹理/位置 与节点池一致（s=视图缩放）。
		if native_expected:
			var s := maxf(app.ui_scene.ratio, 0.0001)
			var nodes: Array = []
			for node in app.opening_scene.get_children():
				if node is FieldActor and node.visible:
					nodes.append(node)
			var match_ok := nodes.size() == 3
			var detail := "nodes=%d" % nodes.size()
			if match_ok:
				# 池序 = 绘制序（slot 2,1,0）＝ oracle 命令序。
				var want: Array = []
				for c in reference.commands:
					if c.layer == "Actor":
						want.append(c)
				for i in 3:
					var c: PixelDrawCommand = want[i]
					var sp: FieldActor = nodes[i]
					var want_pos := Vector2((float(c.x) + 8.0) * s,
							(float(c.y) + 8.0) * s)
					if not _same_frame(sp, c.texture, c.source_x) or sp.flip_h != c.flip_x \
							or sp.position.distance_to(want_pos) > 0.01:
						match_ok = false
						detail += " #%d pos=%s want=%s flip=%s/%s" % [
								i, str(sp.position), str(want_pos),
								str(sp.flip_h), str(c.flip_x)]
			_ok(match_ok, "%s：节点池与 oracle 命令纹理/位置一致 %s" % [tag, detail])
	var before_dialogue: Vector2 = app.opening_scene.position
	GameDialogue.say(app, "刘备 关羽 张飞", -1, Callable(), true)
	app.render_frame()
	var oath: Sprite2D = app.opening_scene.get_node("Oath")
	var middle := oath.global_position.x + oath.region_rect.size.x * oath.global_scale.x * 0.5
	_ok(oath.is_visible_in_tree() and oath.global_position.is_equal_approx(before_dialogue)
			and is_equal_approx(middle, GameDisplay.render_size().x * 0.5),
			"结义对白出现前后插图保持居中")
	_ok(app.opening_scene != null and app.ending_scene != null,
			"OpeningScene 节点已接线")
	print("── native_opening_selfcheck 接线面完成 ──")

func _same_frame(sp: FieldActor, expected: Texture2D, source_x: int) -> bool:
	var a := sp.current_texture().get_image()
	var b := expected.get_image()
	if a == null or b == null or a.get_size() != Vector2i(16, 16):
		return false
	a.convert(Image.FORMAT_RGBA8)
	b.convert(Image.FORMAT_RGBA8)
	return a.get_data() == b.get_region(Rect2i(source_x, 0, 16, 16)).get_data()
