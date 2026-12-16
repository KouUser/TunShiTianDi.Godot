extends SceneTree
## 使用真实场景树检查每个结局阶段。缺少节点或仍在回放旧画布时直接失败。
const GameStateScript := preload("res://game/state/game_state.gd")
const ENDING := preload("res://game/ending/game_ending.gd")

var _fails := 0
var _checks := 0


func _ok(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		printerr("FAIL ", what)


func _structural_frames() -> Array:
	return [
		[30, 0, 0, "TailHold无叠层"],
		[90, 1, 0, "TailHold对话菜单"],
		[195, 1, 0, "TailFadeOut1对话淡出"],
		[300, 0, 0, "TailBlackWait黑场"],
		[430, 0, 0, "Map0Load黑场"],
		[457, 0, 0, "Map0FadeIn2世界淡入"],
		[470, 0, 0, "Map0Hold村落演员"],
		[730, 0, 0, "Map0FadeOut2世界淡出"],
		[745, 0, 0, "Credit0Load黑场"],
		[760, 1, 0, "Credit0FadeIn1卡面淡入"],
		[800, 1, 0, "Credit0Hold头像卡面"],
		[1100, 1, 0, "Credit0FadeOut1卡面淡出"],
		[1520, 1, 0, "Credit1Hold双将"],
		[3360, 0, 0, "Map4Hold草庐"],
		[5820, 1, 0, "SpecialThanksHold鸣谢"],
		[6270, 1, 1, "ThankYouFadeIn2logo淡入"],
		[6400, 1, 1, "Terminallogo卡常驻"],
	]


func _install_fixture(app) -> bool:
	var state = GameStateScript.new_game()
	state.story_phase = 8
	state.chapter = 7
	state.set_flag(CampaignContracts.CampaignFlags.story_bit(0x1D), true)
	state.set_flag(0x607E51, true)
	state.set_flag(0x607F51, true)
	state.detach_physical_slot(2, true)
	state.recruit(0x0A, 100)
	state.recruit(0xD5, 100)
	state.set_flag(0x630B90, true)
	state.set_flag(CampaignContracts.CampaignFlags.story_bit(0x10), true)
	state.map_variants[2] = 1
	state.map_variants[7] = 1
	state.map_variants[10] = 1
	state.returns.clear()
	var world_return = GameStateScript.WorldReturn.new()
	world_return.place = 0x51
	world_return.x = 175
	world_return.y = 430
	world_return.direction = 2
	state.returns.append(world_return)
	state.place = 0x35
	state.x = 488
	state.y = 295
	state.direction = 0
	if not NativeSmokeDriver.validation_use_fixture_state(app, state):
		return false
	ENDING.validation_begin_original_ending(app)
	return app.ending_active and app.mode == ScreenMode.ENDING


func _advance(app, target: int) -> void:
	var guard := 0
	while app.ending_frame < target and guard < 20000:
		ENDING.update_ending(app, 1.0 / 60.0)
		guard += 1


## Prelude 叠层（自 frame 90 起）：直接挂真实面板实例到结局引用位（同
## validation_ending_final_page_with_held_confirm 的校验面同型操作，不动时序）。
func _ensure_panels(app, frame: int) -> void:
	if frame < 90 or app.ending_prelude_dialogue != null:
		return
	app.ending_prelude_dialogue = DialoguePanel.new(
			"天下大势，分久必合。", 0xA8, Callable(), app.text_formatter, true, Callable())
	app.ending_prelude_menu = MenuPanel.new("部队", [], Callable())
	app.ending_prelude_menu.retain_during_dialogue = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var app: GameApplication = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	_ok(_install_fixture(app), "进入结局")
	var ending := app.ending_scene
	for spec in _structural_frames():
		var frame: int = spec[0]
		var tag: String = spec[3]
		_ensure_panels(app, frame)
		_advance(app, frame)
		app.render_frame()
		var stage = ENDING.ending_stage(app)
		var has_map: bool = ENDING.ending_shows_world(app) and not stage.black
		var has_card: bool = stage.content == "Card" and not stage.black
		var brightness: float = ENDING.ending_brightness(app)
		_ok(app.world_scene.visible == has_map, tag + " 世界可见性")
		_ok(not app.has_node("WorldLayer"), tag + " 禁止回放旧世界")
		_ok(ending.visible == has_card, tag + " 卡片可见性")
		_ok(not app.title_scene.visible and not app.battle_scene.visible, tag + " 其它场景停用")
		var visible_labels := 0
		if has_map:
			_ok(ENDING.validation_ending_native_world(app), tag + " 真实地图内容")
			_ok(is_equal_approx(app.world_scene.modulate.r, brightness), tag + " 世界亮度")
			if stage.content == "Map":
				_ok(not app.ui_scene.visible, tag + " 关闭覆盖层")
				_ok(app.ending_actors.size() == ENDING.validation_ending_native_actor_count(app),
						tag + " 站位人数")
				for i in app.ending_actors.size():
					var actor = app.ending_actors[i]
					var sprite: FieldActor = app.world_scene.actor_pool[i]
					var world := app.world_scene
					var expected: Vector2 = Vector2(actor.x + 8, actor.y + 8) - world.get_node("Display").position
					if world.hd_field != null and world.backdrop != null:
						# 帧表记录平面位置，窗口中人物按脚底投影并对齐到输出像素。
						expected = world.hd_field.projection.actor_center(expected, actor.bed)
						expected = (expected * world.scale.x).round() / world.scale.x
					_ok(sprite.position == world.camera.position + expected, tag + " 演员坐标 " + str(i))
			elif app.ui_scene.visible:
				for label in app.ui_scene.find_children("*", "Label", true, false):
					visible_labels += int(label.is_visible_in_tree())
		if has_card:
			_ok(ending.current_card == stage.card, tag + " 页码")
			_ok(is_equal_approx(ending.modulate.r, brightness), tag + " 卡片亮度")
			_ok(not app.ui_scene.visible and not app.opening_scene.visible, tag + " 卡片独占图层")
			_ok(not app.has_node("UiLayer"), tag + " 不再生成卡片绘制命令")
			var logos := 0
			for node in ending.find_children("*", "Control"):
				if not node.is_visible_in_tree():
					continue
				if node is Label:
					visible_labels += 1
					_ok(not node.text.is_empty(), tag + " 文字内容")
				if node is TextureRect and node.name == "Logo":
					logos += 1
					_ok(node.texture.get_size() == Vector2(104,16), tag + " 标志裁剪")
			_ok(logos == spec[2], tag + " 标志仅出现一次")
		_ok(int(visible_labels > 0) == spec[1], tag + " 实际可见文本 " + str(visible_labels))
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			_ok(image != null and not image.is_empty(), tag + " 真实视口可读")
			if has_card and stage.card == 8 and brightness >= 0.99:
				var logo: TextureRect = ending.card_page().get_node("Logo")
				# 在根视口验证 1:1 裁剪图案，边缘取整留半像素容差。
				var src := (logo.texture as AtlasTexture).atlas.get_image()
				var bounds := logo.get_global_rect()
				var diff := 0
				for y in 16:
					for x in 104:
						var p := bounds.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * bounds.size / Vector2(104, 16)
						var ref := src.get_pixel(x + 76, y + 96)
						if ref.a > 0.99 and image.get_pixelv(Vector2i(p)).to_rgba32() != ref.to_rgba32():
							diff += 1
				_ok(diff == 0, tag + " 标志画面差异 " + str(diff))
	app.queue_free()
	await process_frame
	print("SMOKE native_ending ", "OK" if _fails == 0 else "FAILED", " CHECKS=", _checks, " FAILS=", _fails)
	quit(0 if _fails == 0 else 1)
