extends SceneTree
## 窗口模式下逐帧比对移动地图和同坐标的一次性快照，覆盖跨格、折返与八帧水纹。

const SPOTS := [
	Vector3i(384, 385, 127), Vector3i(28, 130, 126), Vector3i(310, 123, 0),
	Vector3i(175, 119, 0), Vector3i(66, 54, 4), Vector3i(24, 60, 3),
	Vector3i(26, 233, 124), Vector3i(454, 18, 5),
	Vector3i(119, 389, 32), Vector3i(119, 426, 33), Vector3i(135, 520, 40),
	Vector3i(368, 101, 103), Vector3i(396, 377, 127), Vector3i(423, 242, 105),
	Vector3i(46, 129, 126), Vector3i(31, 141, 126), # 徐州东墙、南门
]
const STEPS := [0, 1, 2, 3, 4, 5, 3, 1, 0]

var app: GameApplication
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("HD2D scroll smoke requires a window")
		quit(2)
		return
	GameplaySettings.settings_path = "user://ScrollCheck/settings.json"
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.start_village_preview()
	app.set_process(false)
	for spot in SPOTS:
		await _check_spot(spot)
	print("HD2D scroll frames=", SPOTS.size() * STEPS.size(), " failures=", failures)
	quit(1 if failures else 0)


func _check_spot(spot: Vector3i) -> void:
	app.state.place = spot.z
	app.state.x = spot.x
	app.state.y = spot.y
	app.reset_world_visuals(true)
	app.return_to_world()
	var start := Vector2(app.visual_x, app.visual_y)
	var world := app.world_scene
	var scene := world.hd_field.canvas
	for index in STEPS.size():
		await process_frame
		var pos := start + Vector2(8.25, 6.75) * int(STEPS[index])
		app.visual_x = pos.x
		app.visual_y = pos.y
		app.clock = (16.0 * index + 0.25) / 60.0
		app.render_frame()
		var capture := SceneCapture.new(app, app.wide_canvas_width())
		capture.render_world(app, true)
		var fresh: WorldScene = capture.viewport.get_node("WorldScene")
		# 用逐格换帧的水层做基准，同时检查两张底图各自的绘制顺序。
		fresh.water_layer.material = null
		fresh._bank_water.material = null
		for cell in fresh._water_cells:
			var entry := fresh._water_cells[cell]
			var layer := fresh._bank_water if entry.z == WorldScene.UNDER_BANK else fresh.water_layer
			layer.set_cell(cell, entry.x, Vector2i(index % 8, entry.y))
		await RenderingServer.frame_post_draw
		var reference := fresh.hd_field.canvas
		var first := scene.light_map.get_texture().get_image().get_data()
		var expected := reference.light_map.get_texture().get_image().get_data()
		if (first != expected or scene._relief.get_data() != reference._relief.get_data()
				or scene.contact_material == reference.contact_material
				or scene.contact_material.get_shader_parameter("ground_origin") !=
				reference.contact_material.get_shader_parameter("ground_origin")):
			push_error("Terrain mismatch at %s frame %d" % [spot, index])
			failures += 1
		if world._resolved.size() > world._map_area.grow(1).get_area():
			push_error("Map cache exceeded visible area at " + str(spot))
			failures += 1
		capture = null
		await RenderingServer.frame_post_draw
		if first != scene.light_map.get_texture().get_image().get_data():
			push_error("Stale lighting at %s frame %d" % [spot, index])
			failures += 1
