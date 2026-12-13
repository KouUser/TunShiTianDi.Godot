extends RefCounted
class_name UguiCanvasLayout

var world_viewport = null
var interface_viewport = null
var transition_viewport = null
var frozen_wide = null
var frozen_center = null
var draw_run = null
var pixel_texture: PixelRawImage = null
var solid_rectangle = null
var song_text = null


var is_configured: bool:
	get:
		return world_viewport != null and interface_viewport != null and transition_viewport != null \
			and frozen_wide != null and frozen_center != null and draw_run != null and pixel_texture != null \
			and solid_rectangle != null and song_text != null
