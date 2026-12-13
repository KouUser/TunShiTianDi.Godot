shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

void fragment() {
	float radius = length((UV - vec2(0.40, 0.5)) * vec2(2.46, 2.0));
	float cast = length((UV - vec2(0.68, 0.48)) * vec2(3.1, 2.25));
	ALBEDO = vec3(0.025, 0.012, 0.04);
	ALPHA = max(0.66 * (1.0 - smoothstep(0.15, 0.98, radius)),
			0.42 * (1.0 - smoothstep(0.16, 0.99, cast)));
}
