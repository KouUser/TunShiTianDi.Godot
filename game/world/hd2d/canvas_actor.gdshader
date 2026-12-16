shader_type canvas_item;
render_mode unshaded;

#include "res://game/world/hd2d/upright.gdshaderinc"
#include "res://game/world/hd2d/light_noise.gdshaderinc"
#define ACTOR_SHEET TEXTURE
uniform float seconds;
uniform bool outline;
uniform vec2 scene_origin;
instance uniform vec2 quad_center = vec2(0.0);
instance uniform vec2 base_pixel = vec2(0.0);
instance uniform vec3 projected_pose = vec3(0.0, 0.0, 1.0);
varying highp vec4 outline_grid;
varying vec2 screen_point;
varying vec4 tint;

void vertex() {
	outline_grid = vec4(0.0);
	if (outline) {
		#include "res://game/rendering/actor_snap.gdshaderinc"
	}
	// 过门时演员可能单独合成，始终以地图内坐标测试遮挡。
	screen_point = projected_pose.xy + VERTEX * projected_pose.z;
	tint = COLOR;
}

void fragment() {
	highp vec2 sheet_size = vec2(textureSize(TEXTURE, 0));
	highp vec4 frame_rect = round(abs(REGION_RECT) * sheet_size.xyxy);
	highp vec2 pos;
	vec4 sample_color;
	if (outline) {
		#include "res://game/rendering/actor_outline.gdshaderinc"
		sample_color = pixel;
	} else {
		pos = UV * sheet_size;
		sample_color = texture(TEXTURE, UV);
	}
	if (sample_color.a <= 0.0) discard;
	if (cloud_strength > 0.0) {
		float shade = cloud_cover(scene_origin + base_pixel, seconds) * cloud_strength;
		float top = 1.0 - smoothstep(0.0, 0.95, (pos.y - frame_rect.y) / frame_rect.w);
		vec3 light = mix(vec3(0.83, 0.82, 0.91), vec3(1.22, 1.06, 0.9), top);
		light *= mix(vec3(1.0), vec3(0.80, 0.88, 0.98), shade);
		vec2 shadow = base_pixel + ground_origin - vec2(6.0, 7.0);
		vec4 v = texture(relief, shadow / vec2(textureSize(relief, 0)));
		if (v.a > 0.0 && int(round(v.r * 255.0)) != 4) light *= vec3(0.87, 0.91, 0.98);
		sample_color.rgb *= light;
	}
	// 被近处的檐角或枝叶遮住时仍留人物剪影，避免隐藏可交谈对象。
	vec2 src;
	float line = upright_at(screen_point, ground_at(screen_point), src);
	if (line > base_pixel.y + 3.0) sample_color.a *= 0.65;
	COLOR = sample_color * tint;
}
