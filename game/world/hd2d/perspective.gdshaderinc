// 与 HdProjection 共用同一投影。坐标是可见画布内的原图像素，不含地图偏移。
uniform vec4 lens = vec4(1.0, 1.0, 0.0, 1.0);
uniform vec2 view_size = vec2(256.0, 240.0);

float depth_scale(float y) {
	return 1.0 / (1.0 - lens.z * (y / view_size.y - 0.5));
}

vec2 view_center() {
	return view_size * vec2(0.5, 0.5 - 0.25 * lens.z);
}

vec2 projected_point(vec2 point) {
	return view_center() + (point - 0.5 * view_size) * lens.xy * depth_scale(point.y);
}

vec2 ground_at(vec2 pixel) {
	vec2 q = (pixel - view_center()) / view_size;
	float y = q.y / (lens.y + lens.z * q.y);
	return view_size * (0.5 + vec2(q.x * (1.0 - lens.z * y) / lens.x, y));
}
