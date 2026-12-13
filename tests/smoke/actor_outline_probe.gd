## 窗口模式下逐像素检查外描边。左右相邻帧全实色，中间帧留有透明缺口。
extends SceneTree

const SIZE := Vector2i(80, 80)
const FRAME := Rect2i(0, 0, 16, 16)


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("需要窗口模式读取 2D 与 3D 渲染结果。")
		quit(1)
		return
	_run.call_deferred()


func _run() -> void:
	var sheet := Image.create_empty(48, 16, false, Image.FORMAT_RGBA8)
	sheet.fill(Color.WHITE)
	sheet.fill_rect(Rect2i(16, 3, 5, 7), Color.TRANSPARENT)
	sheet.fill_rect(Rect2i(28, 10, 1, 2), Color.TRANSPARENT)
	var pose := AtlasTexture.new()
	pose.atlas = ImageTexture.create_from_image(sheet)
	pose.region = Rect2(16, 0, 16, 16)
	var canvas := SubViewport.new()
	canvas.name = "Actor2D"
	canvas.size = SIZE
	canvas.transparent_bg = true
	canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(canvas)
	var actor := WorldScene.ACTOR_SCENE.instantiate() as FieldActor
	canvas.add_child(actor)
	actor._show_frame(pose)
	actor.position = Vector2(40, 40)
	actor.scale = Vector2.ONE * 4

	var field: HdField = load("res://game/world/hd2d/hd_field.tscn").instantiate()
	root.add_child(field)
	field.transparent_bg = true
	field.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	field.bind_ground(pose.atlas)
	field.ground.hide()
	field.get_node("Stage/Daylight").environment = null
	field.camera.attributes = null
	# 原点按地图像素计算，镜头对准小人中心。
	field.frame_ground(SIZE, (actor.position - Vector2(SIZE) / 8.0) / 16.0)
	var failures := 0
	for flip in 4:
		actor.flip_h = (flip & 1) != 0
		actor.flip_v = (flip & 2) != 0
		field._sync_actors([actor])
		field._contacts[0].hide()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		for view in [canvas, field]:
			var actual: Image = view.get_texture().get_image()
			var errors := 0
			for y in SIZE.y:
				for x in SIZE.x:
					var p := Vector2i(SIZE.x - 1 - x if actor.flip_h else x, SIZE.y - 1 - y if actor.flip_v else y)
					var expected := _expected(sheet, p / 4 - Vector2i(2, 2))
					var color := actual.get_pixel(x, y)
					if color.a8 != expected.a8 or (expected.a8 > 0 and not color.is_equal_approx(expected)):
						errors += 1
			print(view.name, " flip=", flip, " mismatches=", errors)
			failures += errors
	quit(0 if failures == 0 else 1)


func _inside(sheet: Image, p: Vector2i) -> bool:
	return FRAME.has_point(p) and sheet.get_pixel(16 + p.x, p.y).a8 > 0


func _expected(sheet: Image, p: Vector2i) -> Color:
	if _inside(sheet, p):
		return Color.WHITE
	for y in range(-1, 2):
		for x in range(-1, 2):
			if _inside(sheet, p + Vector2i(x, y)):
				return Color.BLACK
	return Color.TRANSPARENT
