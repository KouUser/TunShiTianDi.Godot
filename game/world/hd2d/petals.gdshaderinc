#include "res://game/world/hd2d/perspective.gdshaderinc"
uniform float seconds;
uniform float detail;
varying flat float tint;

void vertex() {
	// 花瓣每片占 3×3 个原图像素，时间取自场景，转场快照无需另启计时器。
	float seed = fract(float(INSTANCE_ID) * 0.618034);
	float cycle = fract(seconds * (0.12 + 0.06 * seed) + seed);
	float angle = cycle * 12.566 + seed * 31.0;
	float sway = sin(angle);
	vec2 drift = vec2(2.9 * cycle + 0.29 * sway - 0.45, 2.8 * cycle - 1.6 + 0.17 * cos(angle));
	VERTEX += floor(drift * vec2(16.0, -16.0));
	vec2 pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy / detail;
	VERTEX += projected_point(pos) - pos;
	tint = sway;
}

void fragment() {
	vec2 pixel = floor(UV * 3.0) - 1.0;
	if (abs(pixel.x + pixel.y) > 0.5 && (pixel.x != 0.0 || pixel.y < 0.0 || tint < 0.0)) {
		discard;
	}
	vec3 petal = mix(vec3(1.0,0.245,0.406), vec3(1.0,0.83,0.89), 0.55 + 0.4 * tint);
	COLOR = vec4(film_color(petal + vec3(0.18,0.065,0.076)), 1.0);
}
