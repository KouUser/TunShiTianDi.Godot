shader_type canvas_item;
render_mode unshaded;

#define ACTOR_SHEET TEXTURE
instance uniform vec2 quad_center = vec2(0.0);
varying vec4 tint;
varying highp vec4 outline_grid;

void vertex() {
	tint = COLOR;
	#include "res://game/rendering/actor_snap.gdshaderinc"
}

void fragment() {
	// 翻转时 REGION_RECT 的宽或高为负，起点仍是原图集的左上角。
	highp vec2 sheet_size = vec2(textureSize(TEXTURE, 0));
	highp vec4 frame_rect = round(abs(REGION_RECT) * sheet_size.xyxy);
	highp vec2 pos;
	#include "res://game/rendering/actor_outline.gdshaderinc"
	COLOR = pixel * tint;
}
