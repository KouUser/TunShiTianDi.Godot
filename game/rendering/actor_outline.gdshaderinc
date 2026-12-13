// 顶点和 UV 向外各延伸一个原像素。图集只允许读取当前帧，不能把邻帧画进留边。
ivec2 cell = ivec2(floor(pos));
ivec2 first = ivec2(frame_rect.xy);
ivec2 last = first + ivec2(frame_rect.zw) - 1;
vec4 pixel = vec4(0.0);
if (all(equal(cell, clamp(cell, first, last)))) {
	pixel = texelFetch(ACTOR_SHEET, cell, 0);
}
// 只在透明处取相邻像素的覆盖范围，衣甲和面部的色块原样保留。
if (pixel.a == 0.0) {
	ivec2 lo = max(first, cell - 1);
	ivec2 hi = min(last, cell + 1);
	float ink = 0.0;
	for (int y = lo.y; y <= hi.y; y++) {
		for (int x = lo.x; x <= hi.x; x++) {
			ink = max(ink, texelFetch(ACTOR_SHEET, ivec2(x, y), 0).a);
		}
	}
	pixel = vec4(0.0, 0.0, 0.0, ink);
}
