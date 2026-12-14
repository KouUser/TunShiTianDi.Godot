void fragment() {
	float radius = length((UV - vec2(0.40, 0.5)) * vec2(2.46, 2.0));
	float cast = length((UV - vec2(0.68, 0.48)) * vec2(3.1, 2.25));
	float alpha = max(0.66 * (1.0 - smoothstep(0.15, 0.98, radius)),
			0.42 * (1.0 - smoothstep(0.16, 0.99, cast)));
	COLOR = vec4(0.065, 0.03, 0.085, alpha);
}
