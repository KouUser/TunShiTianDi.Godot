extends "res://tests/smoke/campaign_progress_smoke.gd"

## Godot --headless --fixed-fps 60 --path . -s res://tests/smoke/npc_exit_smoke.gd
## 地点、部署槽、优先方向。水计走到屋前后沿原路返回。
const EXITS := [
	[0x20, 0, 1], [0x21, 0, 1], [0x74, 0, 3], [0x71, 6, 1],
	[0x64, 6, 2], [0x58, 1, 1], [0x67, 4, 1], [0x5C, 2, 3],
]


func run() -> void:
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	db = app.database
	var approaches := 0
	for row in EXITS:
		for entry in ([0, 2] if row[0] == 0x20 else [0]):
			fresh()
			state.story_phase = 2
			state.returns.back().direction = entry
			enter(row[0])
			var actor = app.world_actors.get_actor(state.place, row[1])
			var start := Vector2i(actor.x, actor.y)
			for direction in 4:
				var x: int = start.x - WorldNavigation.DELTA_X[direction]
				var y := WorldNavigation.neighbor_y(start.y, (direction + 2) % 4)
				if not app.navigation.can_enter(state, x, y):
					continue
				state.x = x
				state.y = y
				state.direction = direction
				app.party_trail.reset(state, true)
				var route := NpcExitRoute.plan(app.world_actors, actor, row[2], state.place == 0x5C)
				var label := "%02X/%d 从方向 %d 交谈" % [state.place, row[1], direction]
				check(route.cells.size() > 1, label + " 能走开")
				if state.place == 0x20:
					check(route.cells.back().y == (384 if entry == 2 else 398), label + " 孙策从同侧山口走")
				elif state.place == 0x21:
					check(route.cells.back().y == 430, label + " 袁术走南侧空地")
				elif state.place == 0x74:
					check(route.cells.back() == Vector2i(455, 74), label + " 曹操走帐门")
				check_walk(route, label)
				if state.place == 0x5C:
					check_walk(route.return_trip(), label)
					check(Vector2i(actor.x, actor.y) == start, label + " 水计原路返回")
				actor.x = start.x
				actor.y = start.y
				approaches += 1
	test_blocked_exit()
	print("NPC exits: approaches=", approaches, " checks=", checks, " failures=", failures)
	quit(1 if failures else 0)


func check_walk(route: NpcExitRoute, label: String) -> void:
	var actor := route.actor
	var pos := Vector2(actor.pixel_x, actor.pixel_y)
	var faded := false
	while not route.complete:
		route.tick()
		var next := Vector2(actor.pixel_x, actor.pixel_y)
		check(pos.distance_to(next) <= 2.0, label + " 无跳格或屏幕回绕")
		if actor.moving and actor.progress_frames == 2:
			var b := db.behavior_at(actor.x, actor.y, app.navigation.category(state.place), state.map_variants, state.place)
			check(b < 6 and not app.world_actors.occupied(actor, state, actor.x, actor.y), label + " 避开障碍和人物")
		pos = next
		faded = faded or (actor.exit_opacity > 0 and actor.exit_opacity < 1)
	check(faded and not actor.moving and actor.exit_opacity == 1.0, label + " 淡入淡出后复位")


func test_blocked_exit() -> void:
	fresh()
	state.story_phase = 2
	enter(0x21, 119, 424)
	for i in 3:
		app.world_actors.add_stationary_guest(5 + i, 0xEE, Vector2i(119, 423) + [Vector2i.LEFT, Vector2i.UP, Vector2i.RIGHT][i])
	var actor = app.world_actors.get_actor(0x21, 0)
	check(press_a() and not actor.visible and state.flag(F.place_exited(0x71)), "袁术无路可走时对白仍正常结束")
	check(Vector2i(actor.x, actor.y) == Vector2i(119, 423) and not press_a(), "原地淡出且不重复触发")
