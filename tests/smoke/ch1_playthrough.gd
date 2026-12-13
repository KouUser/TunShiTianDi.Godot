# 第一章实玩捕获：真实输入驱动游戏，逐帧截取转场与移动画面供人工目检。
# 窗口模式运行（禁 headless）。输出 user://ch1/*.png
extends SceneTree

var app
var frame_no: int = 0
var phase: int = 0
var phase_frame: int = 0
var last_transitioning: bool = false
var walk_plan: Array = []
var walk_idx: int = 0
var walk_left: int = 0
var confirm_cooldown: int = 0

func _cap(tag: String) -> void:
	var img = root.get_viewport().get_texture().get_image()
	img.save_png("user://ch1/%05d_%s.png" % [frame_no, tag])

func _press(action: String, hold: int = 8) -> void:
	Input.action_press(action)
	for i in hold:
		await process_frame
	Input.action_release(action)
	await process_frame

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute("user://ch1")
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	# 移动巡回计划：方向×保持帧数（覆盖行走动画与探索）
	walk_plan = [["move_down", 100], ["move_right", 100], ["move_up", 100], ["move_left", 100],
			["move_down", 140], ["move_right", 140], ["move_up", 140], ["move_left", 140]]
	for i in 40:
		await process_frame
	_cap("boot")
	_run()

func _process(_delta: float) -> bool:
	frame_no += 1
	if app == null:
		return false
	var transitioning: bool = app.visual_stages != null
	# 转场全程逐帧捕获
	if transitioning:
		_cap("trans")
	elif last_transitioning:
		_cap("trans_end")
	last_transitioning = transitioning
	return false

func _run() -> void:
	# 标题→新游戏→开场→对话→世界：确认链推进，开场阶段稀疏截图
	await _press("fc_confirm")
	var rounds := 0
	while not (int(app.mode) == 1 and app.visual_stages == null) and rounds < 120:
		rounds += 1
		await _press("fc_confirm")
		for i in 10:
			await process_frame
		if rounds % 4 == 0:
			_cap("intro")
	print("PLAY reached world rounds=", rounds, " mode=", app.mode, " pos=", app.state.x, ",", app.state.y, " place=", app.state.place)
	_cap("world_start")
	# 行走巡回：每方向先密拍 24 帧（序列帧动画检查）再稀疏
	for plan in walk_plan:
		var dir: String = plan[0]
		var dur: int = plan[1]
		Input.action_press(dir)
		for i in dur:
			await process_frame
			if i < 24 or i % 20 == 0:
				_cap("walk_" + dir.trim_prefix("move_"))
			if app.mode != 1:
				break
		Input.action_release(dir)
		if int(app.mode) != 1:
			print("PLAY left world mode=", int(app.mode), " frame=", frame_no)
			break
	print("PLAY tour done frame=", frame_no, " mode=", int(app.mode))
	_cap("tour_end")
	quit(0)
