uniform sampler2D cloud_noise : filter_linear, repeat_enable;
uniform float cloud_strength : hint_range(0.0, 1.0) = 0.0;
// 窗口自检可以单独推进云影，正常绘制使用场景时钟。
uniform float cloud_seconds = -1.0;

// 按原图像素投影。两层云沿同一风向漂移，细边略快，整小时回绕时纹理首尾相接。
float cloud_cover(vec2 ground, float clock_seconds) {
	float t = (cloud_seconds < 0.0 ? clock_seconds : cloud_seconds) / 3600.0;
	vec2 uv = ground / vec2(640.0, 420.0);
	float bank = texture(cloud_noise, uv - vec2(36.0, 9.0) * t).r;
	vec2 fine = mat2(vec2(1.6, -1.2), vec2(1.2, 1.6)) * uv;
	float fringe = texture(cloud_noise, fine - vec2(78.0, -30.0) * t).r;
	return smoothstep(0.44, 0.68, mix(bank, fringe, 0.23));
}

vec3 cloud_light(float shade, float weight) {
	vec3 sunlight = mix(vec3(1.10, 1.09, 1.06), vec3(0.62, 0.73, 0.90), shade);
	return mix(vec3(1.0), sunlight, weight);
}

float hash21(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise2(vec2 p) {
	vec2 f = fract(p);
	f *= f * (3.0 - 2.0 * f);
	vec2 i = floor(p);
	return mix(mix(hash21(i), hash21(i + vec2(1,0)), f.x),
		mix(hash21(i + vec2(0,1)), hash21(i + 1.0), f.x), f.y);
}
