# NPC/玩家动画数据层探针：采样 animation_counter/位置 120 帧，判断是否推进。
extends SceneTree

func _initialize() -> void:
	var app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	for i in 40:
		await process_frame
	app.begin_new_game()
	var rounds := 0
	while not (int(app.mode) == 1 and app.visual_stages == null) and rounds < 120:
		rounds += 1
		Input.action_press("fc_confirm")
		for h in 8:
			await process_frame
		Input.action_release("fc_confirm")
		for h2 in 10:
			await process_frame
	print("PROBE mode=", int(app.mode), " rounds=", rounds,
			" actors=", app.world_actors.actors.size() if app.world_actors != null else -1)
	for t in 120:
		await process_frame
		if t % 20 == 0 and app.world_actors != null:
			var rec: Array = []
			for a in app.world_actors.actors:
				if a != null and a.visible:
					rec.append([a.slot, int(a.pixel_x), int(a.pixel_y), a.animation_counter, a.animation])
			print("PROBE t=", t, " actors=", rec)
	quit(0)
