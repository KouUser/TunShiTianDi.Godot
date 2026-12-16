#include "res://game/world/hd2d/perspective.gdshaderinc"
#include "res://game/world/hd2d/canvas_height.gdshaderinc"

uniform vec2 ground_origin;
uniform int card_rows = 0;

// 以建筑的底边为支点，整块屋檐、楼层和墙脚始终使用同一倍率。
// 条带高度按 HdVillage / HdTerrain 生成，透明像素不属于立面。
float foot_line(vec2 local, out int kind) {
	kind = 0;
	vec2 pixel = floor(local + ground_origin);
	ivec2 size = textureSize(relief, 0);
	if (any(lessThan(pixel, vec2(0.0))) || any(greaterThanEqual(pixel, vec2(size)))) return -1000.0;
	vec4 cell = texelFetch(relief, ivec2(pixel), 0);
	kind = int(round(cell.r * 255.0));
	float stamp = round(cell.a * 255.0) - 1.0;
	if (stamp < 16.0) return -1000.0;
	return floor(pixel.y / 16.0) * 16.0 + floor(stamp / 16.0) * 16.0 - ground_origin.y;
}

float foot_line(vec2 local) {
	int kind;
	return foot_line(local, kind);
}

// 立面和城门侧壁沿用同一行砖。
float upright_rise(float y, float base) {
	return ((base - view_size.y * 0.5) * lens.y - y) / lens.w;
}

// 从近向远测试。镜头倾斜后，远处物件的顶端可以跨进上一格。
float upright_at(vec2 pixel, vec2 floor_point, out vec2 src) {
	src = floor_point;
	float row = floor((floor_point.y + ground_origin.y) / 16.0) * 16.0 - ground_origin.y;
	for (int i = card_rows + 1; i >= 1; i--) {
		float base = row + float(i) * 16.0;
		float scale = depth_scale(base);
		vec2 d = (pixel - view_center()) / scale;
		float rise = upright_rise(d.y, base);
		if (rise < 0.0 || rise > float(card_rows) * 16.0) continue;
		vec2 p = vec2(d.x / lens.x + view_size.x * 0.5, base - rise);
		if (any(lessThan(p, vec2(0.0))) || any(greaterThanEqual(p, view_size))) continue;
		if (abs(foot_line(p) - base) < 0.25) {
			src = p;
			return base;
		}
	}
	return -1000.0;
}
