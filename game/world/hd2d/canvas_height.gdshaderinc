// 每格 16 行，A 记录条带在当前格内的起始行加一。空地和水面的 A 为零。
uniform sampler2D relief : filter_nearest, repeat_disable;

float height_at(vec4 s, float row) {
	if (s.a == 0.0) return 0.0;
	float dy = fract(row) - (round(s.a * 255.0) - 1.0) / 16.0;
	return max(0.0, s.g * 4.0 + dy * (s.b * 8.0 - 4.0));
}
