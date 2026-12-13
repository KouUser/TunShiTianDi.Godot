shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, depth_test_disabled, fog_disabled;

uniform float aspect;
uniform float offset;
uniform float strength;
uniform bool coast;
uniform float seconds = -1.0;
varying vec2 plane;
varying float light;

void vertex() {
	float t = seconds < 0.0 ? TIME : seconds;
	float sway = sin(t * 0.39);
	// 高处光束略窄，越靠地面越散。城市上空的光隙随镜头缓慢掠过。
	plane.x = (UV.x - 0.5) * aspect + offset * 0.21 - UV.y * (0.55 + 0.026 * sway);
	plane.x += 0.035 * sin(t * 0.26);
	plane.y = UV.y;
	light = strength * (0.88 + 0.12 * sin(t * 0.91));
}

void fragment() {
	float y = plane.y;
	float x = fract(plane.x / 1.27 + 0.86);
	float spread = 0.69 + 0.76 * y;
	// 同一束光分成明暗不同的几股，边缘和远端逐渐消隐。
	vec4 d = (vec4(x) - vec4(0.20, 0.285, 0.65, 0.72)) / spread;
	vec4 beams = exp2(-d * d * vec4(155.0, 1450.0, 490.0, 95.0));
	float shaft = dot(beams, vec4(0.90, 0.53, 0.44, 0.52));
	float air = 1.0 - smoothstep(0.0, coast ? 0.78 : 1.0, y);
	ALBEDO = coast ? vec3(1.0, 0.87, 0.59) : vec3(1.0, 0.74, 0.37);
	ALPHA = light * air * shaft * (coast ? 0.115 : 0.084);
}
