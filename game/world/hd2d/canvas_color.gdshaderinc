// 2D 渲染目标是 sRGB。将调色和光照放在线性空间，最后按日光环境的曝光和白点压缩高光。
const vec3 SKY_LIGHT = vec3(0.305, 0.398, 0.64);

vec3 linear_color(vec3 c) {
	return c * (c * (0.305306 * c + 0.682171) + 0.012523);
}

vec3 film_color(vec3 light) {
	const mat3 to_aces = mat3(vec3(0.59719, 0.076, 0.0284), vec3(0.35458, 0.90834, 0.13383), vec3(0.04823, 0.01566, 0.83777));
	const mat3 from_aces = mat3(vec3(1.60475, -0.10208, -0.00327), vec3(-0.53108, 1.10813, -0.07276), vec3(-0.07367, -0.00605, 1.07602));
	vec3 v = to_aces * (light * (0.91 * 1.8));
	vec3 a = v * (v + 0.0245786) - 0.000090537;
	vec3 b = v * (v * 0.983729 + 0.432951) + 0.238081;
	vec3 rgb = clamp(from_aces * (a / b) / 0.94, vec3(0.0), vec3(1.0));
	return max(1.055 * pow(rgb, vec3(1.0 / 2.4)) - 0.055, vec3(0.0));
}
