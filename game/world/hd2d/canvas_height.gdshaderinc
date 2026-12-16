// A 为零表示空地。非零时减一，低四位是条带起始行，高四位是立面的底边偏移。
uniform sampler2D relief : filter_nearest, repeat_disable;

// 城墙的光照和透视补面共用 HdScenery.Surface 编号。
const int CITY_WALL = 13;
const int WALL_WALK = 14;

float strip_start(vec4 s) {
	return mod(round(s.a * 255.0) - 1.0, 16.0) / 16.0;
}

float height_at(vec4 s, float row) {
	if (s.a == 0.0) return 0.0;
	float dy = fract(row) - strip_start(s);
	return max(0.0, s.g * 4.0 + dy * (s.b * 8.0 - 4.0));
}
