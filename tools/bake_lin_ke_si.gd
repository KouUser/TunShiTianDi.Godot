extends SceneTree
## Godot --headless -s res://tools/bake_lin_ke_si.gd
## 保留一代刘备的六帧。头像按一代周瑜的前景分区取外沿，采用二代 0E 神秘将军的三色。
const SRC := "res://docs/FC1/"
const OUT := "res://assets/resources/SanguowaiArt/"
const HOST := "lin_ke_si"
# 周瑜的黑线和背景的黑网点共用色码，帽檐、眉尾和领角的分界要逐行确认。
const INK_EDGE := {7: 39, 15: 39, 18: 38, 19: 38, 20: 38, 22: 37, 30: 35, 32: 35,
	39: 36, 40: 37, 42: 40, 43: 42, 44: 42, 45: 44}
const RIM := [1, 3, 6, 8, 12, 16, 19, 22, 24, 27, 29, 33, 36, 40, 42, 45, 47]


func _initialize() -> void:
	var atlas := Image.new()
	if atlas.load_png_from_buffer(FileAccess.get_file_as_bytes(SRC + "walk/characters_walk.png")) != OK:
		quit(1)
		return
	var strip := atlas.get_region(Rect2i(166 % 16 * 96, 166 / 16 * 16, 96, 16))
	# 一代侧面朝右，本工程的侧面贴图统一朝左。逐帧翻转，不调换步态。
	for i in [4, 5]:
		var rect := Rect2i(i * 16, 0, 16, 16)
		var frame := strip.get_region(rect)
		frame.flip_x()
		strip.blit_rect(frame, Rect2i(0, 0, 16, 16), rect.position)
	var rows := FileAccess.get_file_as_string(SRC + "regions.txt").replace("\r", "").split("\n", false)
	var profiles: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SRC + "palette.json"))
	var tiles: Array = profiles["102"].tiles
	var face := Image.create(48, 48, false, Image.FORMAT_RGBA8)
	face.fill(Color("f8f8f8"))
	for y in 48:
		var mask: String = rows[int(tiles[y / 8]) * 9 + 1 + y % 8]
		var edge: int = INK_EDGE.get(y, mask.rstrip("#.").length() + 1)
		face.fill_rect(Rect2i(0, y, edge, 1), Color.BLACK)
		if y in RIM:
			face.set_pixel(edge - 1, y, Color("ff6d47"))
	var ok := strip.save_png(OUT + "walk_" + HOST + ".png") == OK
	ok = ok and face.save_png(OUT + "Portraits/portrait_" + HOST + ".png") == OK
	print("Lin Ke Si ", strip.get_size(), " ", face.get_size(), " ", ok)
	quit(0 if ok else 1)
