// 地图和转场各有自己的高度图。战斗场地没有立面，不启用地图裁切。
#include "res://game/world/hd2d/upright.gdshaderinc"
uniform bool clip_to_ground = false;
uniform float detail;
varying vec2 ground_pixel;
const int BRIDGE = 4; // HdScenery.Surface.BRIDGE

void vertex() {
	if (clip_to_ground) {
		ground_pixel = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy / detail;
	}
}

void fragment() {
	if (clip_to_ground) {
		vec2 point = ground_at(ground_pixel);
		vec2 src;
		if (card_rows > 0 && upright_at(ground_pixel, point, src) > -900.0) discard;
		ivec2 pos = ivec2(floor(ground_origin + point));
		if (any(lessThan(pos, ivec2(0))) || any(greaterThanEqual(pos, textureSize(relief, 0)))) discard;
		vec4 surface = texelFetch(relief, pos, 0);
		// 桥板和地面都能接住脚影。墙、树和屋檐仅挡住实际不透明的部分。
		if (surface.a > 0.0 && int(round(surface.r * 255.0)) != BRIDGE) discard;
	}
	float radius = length((UV - vec2(0.40, 0.5)) * vec2(2.46, 2.0));
	float cast = length((UV - vec2(0.68, 0.48)) * vec2(3.1, 2.25));
	float alpha = max(0.66 * (1.0 - smoothstep(0.15, 0.98, radius)),
			0.42 * (1.0 - smoothstep(0.16, 0.99, cast)));
	COLOR = vec4(0.065, 0.03, 0.085, alpha * COLOR.a);
}
