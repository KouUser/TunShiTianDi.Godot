## 窗口模式下实测进出城与遇敌，包括地图首次铺设和再次访问。
## -- --frames-dir=绝对目录 可另外保存对照帧，截图耗时不计入采样。
extends SceneTree

const ROUTE := {
	"village": Vector3i(384, 385, 127),
	"field": Vector3i(310, 123, 0),
	"city": Vector3i(28, 130, 126),
	"palace": Vector3i(24, 60, 3),
	"cave": Vector3i(66, 54, 4),
	"wild": Vector3i(310, 123, 0),
}
const ROUNDS := 6

var app: GameApplication
var samples := {}
var frames_dir := ""
var round_id := 0
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("需要窗口渲染才能测量转场")
		quit(2)
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--frames-dir="):
			frames_dir = argument.trim_prefix("--frames-dir=")
			DirAccess.make_dir_recursive_absolute(frames_dir)
	GameplaySettings.settings_path = "user://transition_profile/settings.json"
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	await process_frame
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	# 单独保留冷启动基准。加 --warm-scenes 时复现正式启动层的分帧准备。
	if "--warm-scenes" in OS.get_cmdline_user_args():
		for step in app.warmup_count():
			await process_frame
			app.warm_scene(step)
		await process_frame
		app.finish_warmup()
	app.begin_new_game()
	app.return_to_world()
	app.starting_house_music = false
	app.late_update()
	for i in 6:
		await process_frame
	print("render_size=", GameDisplay.render_size())
	for n in ROUNDS:
		round_id = n
		for label in ROUTE:
			await _sample(label, _enter.bind(ROUTE[label]))
			await _sample("idle")
		await _sample("encounter", _encounter)
		await _advance("into_battle")
		if app.battle == null or app.mode != ScreenMode.BATTLE:
			push_error("遇敌后未进入战斗")
			failed = true
			break
		await _sample("return", GameBattle.finish_battle_presentation.bind(app))
		await _advance("to_world")
		if app.battle != null or app.mode != ScreenMode.WORLD:
			push_error("战斗后未返回地图")
			failed = true
			break
		print("round=", n, " nodes=", Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for label in samples:
		var times: Array = samples[label]
		var cold: Vector3 = times.pop_front()
		print("%s first_ms=%.3f/%.3f/%.3f warm_ms=%s" % [label, cold.x, cold.y, cold.z, _stats(times)])
	app.queue_free()
	await process_frame
	quit(1 if failed else 0)


func _enter(cell: Vector3i) -> void:
	app.start_scene_transition(func():
		app.state.x = cell.x
		app.state.y = cell.y
		app.state.place = cell.z
		app.state.direction = 2
		app.reset_world_visuals(true)
	, true)


func _encounter() -> void:
	var seed_box := [123]
	var enemies := []
	for i in 3:
		enemies.append(EncounterRules.create_troop(app.database, 3, 1, seed_box))
	GameBattle.begin_battle(app, enemies, -1)


func _advance(prefix: String) -> void:
	var count := 0
	while app.visual_stages != null and count < 240:
		count += 1
		var label := "animation"
		if count in [1, 2, 6, 29, 30, 31, 32, 40, 61, 62, 63, 101, 110, 140, 141, 21, 28, 33]:
			label = prefix + str(count)
		await _sample(label, GameTransitions.update_visual_transition.bind(app, 1.0 / 60.0))


func _sample(label: String, change := Callable()) -> void:
	var start := Time.get_ticks_usec()
	if change.is_valid():
		change.call()
	var changed := Time.get_ticks_usec()
	app.late_update()
	var submitted := Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	var drawn := Time.get_ticks_usec()
	if round_id == 0 and not frames_dir.is_empty() and label not in ["animation", "idle"]:
		var image := root.get_texture().get_image()
		if image.save_png(frames_dir.path_join(label + ".png")) != OK:
			failed = true
	await process_frame
	if not samples.has(label):
		samples[label] = []
	samples[label].append(Vector3(changed - start, submitted - start, drawn - start) / 1000.0)


## 依次是逻辑、逻辑含提交、至帧绘制结束的墙钟时间。最后一项受显卡和调度影响。
func _stats(rows: Array) -> String:
	var parts := PackedStringArray()
	if rows.is_empty():
		return "-"
	for column in 3:
		var values: Array = rows.map(func(row): return row[column])
		values.sort()
		parts.append("%.3f(max %.3f)" % [values[values.size() >> 1], values.back()])
	return "/".join(parts)
