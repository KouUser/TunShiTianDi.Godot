shader_type canvas_item;
render_mode unshaded;

#define ACTOR_SHEET TEXTURE
instance uniform vec2 quad_center = vec2(0.0);
varying vec4 tint;
varying vec2 growth;

void vertex() {
	tint = COLOR;
	growth = sign(VERTEX - quad_center);
	VERTEX += growth;
}

void fragment() {
	// 翻转时 REGION_RECT 的宽或高为负，起点仍是原图集的左上角。
	vec2 sheet_size = vec2(textureSize(TEXTURE, 0));
	vec4 frame_rect = round(abs(REGION_RECT) * sheet_size.xyxy);
	vec2 pos = UV * sheet_size + growth * sign(REGION_RECT.zw);
	#include "res://game/rendering/actor_outline.gdshaderinc"
	COLOR = pixel * tint;
}
