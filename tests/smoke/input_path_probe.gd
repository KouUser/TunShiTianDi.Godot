# 真实输入路径探针：Input.action_press 注入，验证 Input Map 动作链路
#（fc_confirm/fc_cancel/move_*）到游戏响应的完整闭环。窗口模式运行。
extends SceneTree

var app
var failures: Array = []
const MAX_OPENING_SECONDS := 65

func _ok(cond: bool, label: String) -> void:
	print(("ok   " if cond else "FAIL ") + label)
	if not cond:
		failures.append(label)

func _press(action: String, hold: int = 8) -> void:
	Input.action_press(action)
	for i in hold:
		await process_frame
	Input.action_release(action)
	await process_frame

func _initialize() -> void:
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	for i in 40:
		await process_frame
	print("PROBE boot mode=", app.mode)
	_ok(app.mode == ScreenMode.MENU and app.records_active and app.menu is RecordPanel
			and app.menu.entries[0].menu_label == "新的游戏", "boot directly to main menu")
	await _press("fc_confirm")
	_ok(app.mode == ScreenMode.OPENING, "one confirm starts new game")
	for i in 20:
		await process_frame
	# 结义和父亲的逐字对白会超过 2,000 帧，按游戏时间封顶，卡在同一页则提前失败。
	var deadline: float = app.clock + MAX_OPENING_SECONDS
	var progress_timeout: float = app.clock + 10.0
	var last_progress := []
	var reached_world := false
	var visited_dialogue := false
	while app.clock < deadline and app.clock < progress_timeout:
		if app.mode == ScreenMode.WORLD and app.visual_stages == null:
			reached_world = true
			break
		var progress := [app.mode]
		if app.mode == ScreenMode.DIALOGUE and app.dialogue != null:
			visited_dialogue = true
			progress.append_array([app.dialogue.current, app.dialogue.revealed, app.dialogue.parts.size()])
		if progress != last_progress:
			last_progress = progress
			progress_timeout = app.clock + 10.0
		await _press("fc_confirm")
		for i in 10:
			await process_frame
	_ok(visited_dialogue, "opening dialogue via Input Map")
	_ok(reached_world, "reach world via confirm chain (mode=%d)" % int(app.mode))
	if not reached_world:
		_finish()
		return
	# 世界移动：move_down 应改变玩家坐标或朝向
	var x0: int = app.state.x
	var y0: int = app.state.y
	Input.action_press("move_down")
	for i in 40:
		await process_frame
	Input.action_release("move_down")
	await process_frame
	_ok(app.state.x != x0 or app.state.y != y0, "move_down walks (x%d→%d y%d→%d)" % [x0, app.state.x, y0, app.state.y])
	# 打开菜单（fc_cancel 在野外开菜单）
	await _press("fc_cancel")
	for i in 15:
		await process_frame
	var menu_open: bool = app.menu != null and app.mode == ScreenMode.MENU
	_ok(menu_open, "field menu opens (mode=%d menu=%s)" % [int(app.mode), str(app.menu != null)])
	if menu_open:
		# 下移光标再取消退出
		await _press("move_down")
		await _press("fc_cancel")
		for i in 12:
			await process_frame
		_ok(app.mode == ScreenMode.WORLD, "cancel returns to world (mode=%d)" % int(app.mode))
	_finish()

func _finish() -> void:
	print("PROBE failures=", failures.size())
	quit(1 if failures.size() > 0 else 0)
