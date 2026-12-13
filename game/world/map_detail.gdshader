shader_type canvas_item;

// 4× 像素描线。只在连续阶梯斜边的外角补一个子像素。
// 取色局限于原图相邻像素，保留单像素花纹、直线和每个像素的中心。
void fragment() {
	vec2 p = UV / TEXTURE_PIXEL_SIZE;
	vec2 uv = (floor(p) + 0.5) * TEXTURE_PIXEL_SIZE;
	vec2 f = fract(p) - 0.5;
	vec4 ink = texture(TEXTURE, uv);
	if (abs(f.x) + abs(f.y) > 0.625) {
		vec2 d = sign(f) * TEXTURE_PIXEL_SIZE;
		vec4 x = texture(TEXTURE, uv + vec2(d.x, 0.0));
		vec4 y = texture(TEXTURE, uv + vec2(0.0, d.y));
		if (x == y && x != ink && texture(TEXTURE, uv + d) == x
				&& texture(TEXTURE, uv - vec2(d.x, 0.0)) == ink
				&& texture(TEXTURE, uv - vec2(0.0, d.y)) == ink
				&& (texture(TEXTURE, uv + vec2(d.x, -d.y)) == ink
					|| texture(TEXTURE, uv + vec2(-d.x, d.y)) == ink)) {
			ink = x;
		}
	}
	COLOR = ink;
}
