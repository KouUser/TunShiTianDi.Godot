class_name EndingScene
extends Node2D
## 每页字幕在独立的 Control 中编辑，复用主场景的相机和世界图层。

@export_range(0, 8) var preview_card := 0
var current_card := -1


func _ready() -> void:
	if get_tree().current_scene == self:
		show_card(preview_card, 1.0)
	else:
		hide()


func show_card(index: int, brightness: float) -> void:
	if current_card != index:
		current_card = index
		for page in get_children():
			page.visible = page.get_index() == index
	visible = index >= 0
	if visible:
		var viewport_size := GameDisplay.render_size()
		var frame := GameDisplay.frame_rect(viewport_size.x, viewport_size.y)
		position = frame.position
		var page: GamePanel = get_child(index)
		page.fit(frame.size.y / 240.0)
		modulate = Color(brightness, brightness, brightness, 1.0)


func card_page() -> GamePanel:
	return get_child(current_card) as GamePanel if current_card >= 0 else null
