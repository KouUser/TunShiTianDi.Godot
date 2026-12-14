## Godot --windowed --resolution 1280x720 --audio-driver Dummy --path . -s res://tests/smoke/runtime_profile.gd
## 比较同一台机器上的脚本耗时。循环里没有等待显示帧，也不计入 GPU 合成和垂直同步。
extends SceneTree

const BATCHES := 7
var app: GameApplication
var _visibility_changes := 0
var _fade_step := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("请在窗口模式下测量界面性能。")
		quit(2)
		return
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	var scene := load("res://game/main/main.tscn") as PackedScene
	app = scene.instantiate()
	var start := Time.get_ticks_usec()
	root.add_child(app)
	print("主场景初始化 %.2f ms" % ((Time.get_ticks_usec() - start) / 1000.0))
	app.set_process(false)
	await process_frame
	# 游戏会在启动时切到全屏，进树之后再固定对照用的窗口尺寸。
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280, 720)
	app.begin_new_game()
	app.return_to_world()
	app.starting_house_music = false
	app.state.gold = 90000
	for id in [213, 176, 181, 175]:
		app.state.recruit(id, app.database)
	app.render_frame()
	await process_frame
	print("窗口 ", root.size, "  队伍 ", app.state.formation.size(), " 人")
	_measure("按键采样", GameLuoGate.sample_field_buttons.bind(app), 800)
	_measure("世界画面", app.render_frame, 60)
	app.ui_scene.frozen = true
	GameMenus.show_field_command_menu(app, GameMenus.FieldCommand.EQUIPMENT)
	_measure("行军菜单", _draw_hud, 100)
	GameShops.open_shop(app, 4, false)
	app.menu.selection = 3
	_draw_hud()
	var shop := app.ui_scene.get_node("Shop") as HudSection
	shop.visibility_changed.connect(func(): _visibility_changes += 1)
	_measure("商店静止", _draw_hud, 100)
	var stable := shop.is_visible_in_tree() and _visibility_changes == 0
	print("静止时商店显隐变化 ", _visibility_changes, " 次")
	_measure("逐项切换商品", _scroll, 90)
	app.menu.selection = 3
	app.ui_scene.frozen = false
	_measure("商店淡入", _fade, 45)
	GameShops.cancel_shops(app)
	app.menu = null
	app.queue_free()
	await process_frame
	quit(0 if stable else 1)


func _measure(label: String, job: Callable, count: int) -> void:
	# 先建立控件池和字形缓存，再取七批平均耗时的中位数。
	for i in 5:
		job.call()
	var samples := PackedFloat64Array()
	for batch in BATCHES:
		var start := Time.get_ticks_usec()
		for i in count:
			job.call()
		samples.append((Time.get_ticks_usec() - start) / float(count))
	samples.sort()
	print("%s %.2f μs/次" % [label, samples[BATCHES >> 1]])


func _draw_hud() -> void:
	app.update_hud(app.ui_scene, null)


func _scroll() -> void:
	app.menu.move(1)
	_draw_hud()


func _fade() -> void:
	# 交替抽取两个过渡时刻，确保每次绘制都要更新透明度。
	_fade_step = not _fade_step
	var elapsed := UiScene.WINDOW_ENTRANCE * (0.25 if _fade_step else 0.75)
	var appeared := Time.get_ticks_msec() / 1000.0 - elapsed
	for rect in app.ui_scene._windows:
		app.ui_scene._windows[rect] = appeared
	_draw_hud()
