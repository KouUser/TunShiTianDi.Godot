shader_type canvas_item;
render_mode unshaded;

#include "res://game/world/hd2d/canvas_height.gdshaderinc"

uniform vec2 span;
uniform vec2 map_offset;
uniform float horizon = 0.0;
uniform float perspective = 0.0;
uniform float blur_scale = 1.0;

varying vec4 tint;
void vertex() {
	tint = COLOR;
}

// 在地形和人物合成之后做上下缘虚焦。文字、战斗指令和触摸键在本层之外绘制。
void fragment() {
	// 原镜头每向南一格靠近 0.882，每升高一格靠近 4/3。景深按这个距离变化。
	float depth = (UV.y - 0.5) * span.y * 0.88192;
	bool battle = horizon > 0.0;
	if (battle) {
		depth += 1.33333 * max(0.0, horizon / 16.0 - UV.y * span.y) * 0.88;
	} else if (perspective == 0.0 && (depth < -4.5 || depth > 0.75)) {
		vec2 cell = (floor((map_offset + UV * span) * 16.0) + 0.5) / 16.0;
		vec4 relief_pixel = texture(relief, cell * 16.0 / vec2(textureSize(relief, 0)));
		depth += 1.33333 * height_at(relief_pixel, cell.y);
	}
	float far_edge = mix(4.5, 3.8, perspective);
	float near_edge = mix(5.4, 4.3, perspective);
	float amount = clamp(max((-far_edge - depth) / (4.0 - 0.4 * perspective),
			(depth - near_edge) / (4.2 - 0.4 * perspective)), 0.0, 1.0);
	if (battle) amount *= 0.58;
	// 清晰区直接取原像素，只有前后景用双线性采样，避免房檐出现多重硬边。
	float blend = smoothstep(0.01, 0.40, amount);
	vec4 center = vec4(0.0);
	if (blend < 1.0) {
		ivec2 size = textureSize(TEXTURE, 0);
		center = texelFetch(TEXTURE, clamp(ivec2(UV / TEXTURE_PIXEL_SIZE), ivec2(0), size - 1), 0);
	}
	if (blend > 0.0) {
		vec2 spread = (0.65 + amount * (9.2 + 1.3 * perspective)) * blur_scale * TEXTURE_PIXEL_SIZE;
		vec2 a = vec2(0.41, 0.17) * spread;
		vec2 b = vec2(-0.17, 0.41) * spread;
		vec2 c = vec2(0.93, -0.23) * spread;
		vec2 d = vec2(0.23, 0.93) * spread;
		vec2 e = vec2(0.63, 0.63) * spread;
		vec2 f = vec2(-0.63, 0.63) * spread;
		vec4 blur = texture(TEXTURE, UV) * 0.08;
		blur += (texture(TEXTURE, UV + a) + texture(TEXTURE, UV - a)
				+ texture(TEXTURE, UV + b) + texture(TEXTURE, UV - b)) * 0.11;
		blur += (texture(TEXTURE, UV + c) + texture(TEXTURE, UV - c)
				+ texture(TEXTURE, UV + d) + texture(TEXTURE, UV - d)
				+ texture(TEXTURE, UV + e) + texture(TEXTURE, UV - e)
				+ texture(TEXTURE, UV + f) + texture(TEXTURE, UV - f)) * 0.06;
		center = mix(center, blur, blend);
	}
	COLOR = center * tint;
}
