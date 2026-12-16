shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_nearest;
uniform float scan_strength : hint_range(0.0, 0.4) = 0.19;
uniform float mask_strength : hint_range(0.0, 0.1) = 0.035;

void fragment() {
	// 以实际屏幕像素固定栅格，移动镜头时纹理不会跟着场景游动。
	vec2 pixel = floor(FRAGCOORD.xy);
	float scale = 1.0 / (240.0 * SCREEN_PIXEL_SIZE.y);
	float pitch = max(2.0, floor(scale + 0.5));
	float strength = smoothstep(1.0, 3.0, scale);
	float gap = 0.5 + 0.5 * cos(TAU * pixel.y / pitch);
	float scan = 1.0 + scan_strength * (0.25 - gap * gap);

	// 每三列一组荧光条。只改变亮度，保留像素字形和画面边界。
	float stripe = mod(pixel.x, 3.0);
	vec3 rgb = 1.0 - step(vec3(0.5), abs(vec3(0.0, 1.0, 2.0) - stripe));
	vec3 grille = 1.0 + mask_strength * (rgb - 1.0 / 3.0);
	vec2 d = SCREEN_UV * 2.0 - 1.0;
	float falloff = 1.0 - 0.035 * dot(d * d, d * d);
	vec3 color = texture(screen_tex, SCREEN_UV).rgb;
	COLOR = vec4(color * mix(vec3(1.0), scan * grille * falloff, strength), 1.0);
}
