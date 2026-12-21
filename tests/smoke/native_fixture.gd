extends SceneTree
## 调查与结局测试共用的检查记录和画面采集。

var app: Node
var output := ""
var report := {"passed": false, "scope": "", "checks": []}


func check_result(passed: bool, check_name: String, detail := "") -> bool:
	report.checks.append({"name": check_name, "detail": detail, "passed": passed})
	if not passed:
		printerr("FAIL ", check_name, " ", detail)
	return passed


func _all_checks_passed() -> bool:
	return not report.checks.is_empty() and report.checks.all(func(item): return item.passed)


func _write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("无法写入测试报告 " + path)
		return
	file.store_string(text)


func capture_frame(path: String) -> void:
	# 窗口截图直接回读视口。同一秒内连续截图时，修改时间无法判断文件是否已更新。
	if DisplayServer.get_name() != "headless":
		await app.capture_frame_async(path)
		return
	var frame := CanvasReference.of(app).render(app)
	var width := frame.canvas_width
	if frame.pixels.size() < width * PixelScreen.HEIGHT:
		check_result(false, "参考帧像素不足", path)
		return
	var image := Image.create_empty(width, PixelScreen.HEIGHT, false, Image.FORMAT_RGBA8)
	for y in PixelScreen.HEIGHT:
		for x in width:
			image.set_pixel(x, y, frame.pixels[y * width + x])
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if image.save_png(path) != OK:
		check_result(false, "无法保存参考帧", path)
