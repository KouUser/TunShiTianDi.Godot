## 窗口模式检查正式启动入口。回读会增加耗时，时间仅供同设备对照。
extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("启动动画检查需要窗口渲染")
		quit(1)
		return
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	var first_visible := -1
	var black_frames := 0
	var menu_frames := 0
	var deadline := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_msec()
		var image := root.get_texture().get_image()
		image.resize(100, 60, Image.INTERPOLATE_BILINEAR)
		var boot := root.get_node_or_null("Boot")
		if _has_content(image):
			if first_visible < 0 and boot != null and boot.stage < boot.stages.size():
				first_visible = now
		elif first_visible >= 0:
			black_frames += 1
		if boot == null and current_scene != null and current_scene.name == "Main" and current_scene.records_active:
			menu_frames += 1
			if menu_frames == 5:
				print("logo_ms=", first_visible, " menu_ms=", now, " black_frames=", black_frames)
				quit(0 if first_visible >= 0 and black_frames == 0 else 1)
				return
	push_error("等待启动菜单超时")
	quit(1)


func _has_content(image: Image) -> bool:
	for y in image.get_height():
		for x in image.get_width():
			if image.get_pixel(x, y).v > 0.1:
				return true
	return false
