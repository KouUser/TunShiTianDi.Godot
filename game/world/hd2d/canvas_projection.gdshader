shader_type canvas_item;
render_mode unshaded;

#include "res://game/world/hd2d/upright.gdshaderinc"

// 老图块同时含地面和物件。立面移开才需要补缝，沿露出的边向邻近地面取色。
vec2 uncovered(vec2 p) {
	float side = sign(view_size.x * 0.5 - p.x);
	for (int i = 1; i <= 9; i++) {
		float d = float(i);
		vec2 pick = p + vec2(side * d, 0.0);
		if (foot_line(pick) < -900.0) return pick;
		pick = p - vec2(0.0, d);
		if (foot_line(pick) < -900.0) return pick;
		pick = p + vec2(side * d, -d);
		if (foot_line(pick) < -900.0) return pick;
		pick = p - vec2(side * d, 0.0);
		if (foot_line(pick) < -900.0) return pick;
	}
	return p;
}

void fragment() {
	vec2 pixel = UV / TEXTURE_PIXEL_SIZE;
	vec2 floor_point = ground_at(pixel);
	vec2 src;
	float line = upright_at(pixel, floor_point, src);
	bool side_face = false;
	if (line < -900.0) {
		int kind;
		float base = foot_line(floor_point, kind);
		if (base > -900.0) {
			// 城门和折角露出的是两侧石壁。沿用同一砖行，防止把街道或水纹拉进门柱。
			if (kind == CITY_WALL || kind == WALL_WALK) {
				line = base;
				src.y = base - upright_rise((pixel.y - view_center().y) / depth_scale(base), base);
				side_face = true;
			} else {
				src = uncovered(floor_point);
			}
		}
	}
	// 光照图以地图整像素开头，镜头在四分之一原像素上滚动。
	ivec2 at = ivec2(floor(src + fract(ground_origin)));
	vec3 color = texelFetch(TEXTURE, clamp(at, ivec2(0), textureSize(TEXTURE, 0) - 1), 0).rgb;
	if (side_face) color *= vec3(0.66, 0.71, 0.79);
	float depth = (line < -900.0 ? floor_point.y : line) / view_size.y;
	float air = max(0.0, 1.0 - depth * 1.78);
	float foreground = smoothstep(0.55, 1.0, pixel.y / view_size.y);
	float weight = min(lens.z * 4.0, 1.0);
	color *= mix(vec3(1.0), vec3(0.72, 0.79, 0.86), foreground * weight);
	// 房间外的黑色区域保持透明度和黑位，洞穴不受室外暖雾影响。
	if (card_rows > 1 && lens.z > 0.12) {
		color = mix(color, vec3(0.95, 0.85, 0.74), air * air * 0.28 * weight * smoothstep(0.0, 0.18, length(color)));
	}
	COLOR = vec4(color, 1.0);
}
