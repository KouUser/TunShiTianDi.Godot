shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled;

uniform sampler2D sheet : source_color, filter_nearest, repeat_disable;
uniform vec4 frame_rect;
uniform vec2 pixel_step;

#define ACTOR_SHEET sheet

void vertex() {
	vec2 sheet_size = vec2(textureSize(sheet, 0));
	vec2 corner = sign(UV * sheet_size - frame_rect.xy - frame_rect.zw * 0.5);
	VERTEX.xy += corner * pixel_step;
	UV += corner / sheet_size;
}

void fragment() {
	vec2 pos = UV * vec2(textureSize(sheet, 0));
	#include "res://game/rendering/actor_outline.gdshaderinc"
	pixel *= COLOR;
	ALBEDO = pixel.rgb;
	ALPHA = pixel.a;
}
