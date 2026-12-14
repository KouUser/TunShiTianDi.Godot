## 窗口模式下逐像素检查外描边。左右相邻帧全实色，中间帧留有透明缺口。
extends SceneTree

const SIZE := Vector2i(80, 80)
const FRAME := Rect2i(0, 0, 16, 16)


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("需要窗口模式读取角色精灵和地图画布。")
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

	var field: HdField = load("res://game/world/hd2d/canvas_field.tscn").instantiate()
	root.add_child(field)
	field.transparent_bg = true
	field.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	field.canvas.ground.hide()
	field.frame_ground(SIZE)
	var actors := Node2D.new()
	actors.name = "Actors"
	field.canvas.add_child(actors)
	var figure: FieldActor = WorldScene.ACTOR_SCENE.instantiate()
	actors.add_child(figure)
	figure._show_frame(pose)
	figure.position = Vector2(40, 40)
	var failures := 0
	for flip in 4:
		actor.flip_h = (flip & 1) != 0
		actor.flip_v = (flip & 2) != 0
		figure.flip_h = actor.flip_h
		figure.flip_v = actor.flip_v
		# 用地图的实际四倍缩放和镜头偏移，关闭落地影以单测轮廓。
		field.canvas.present(Vector2(30, 30), Vector2.ZERO, [figure], 0.0)
		field.canvas.hide_unused(0)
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
