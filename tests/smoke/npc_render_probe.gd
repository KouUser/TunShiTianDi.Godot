# 渲染层探针：世界场景中各 Sprite2D 的纹理/位置是否随时间变化。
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
	var ws = app.world_scene
	print("PROBE mode=", int(app.mode), " pool=", ws.actor_pool.size(),
			" active=", ws.actors_root.visible if ws.actors_root else -1)
	for t in 100:
		await process_frame
		if t % 20 == 0:
			var rec: Array = []
			for sp in ws.actor_pool:
				if sp.visible:
					rec.append([int(sp.position.x), int(sp.position.y),
							sp.current_texture().get_width() if sp.current_texture() != null else -1,
							sp.current_texture().get_rid().get_id() % 100000 if sp.current_texture() != null else 0])
			print("PROBE t=", t, " sprites=", rec)
	quit(0)
