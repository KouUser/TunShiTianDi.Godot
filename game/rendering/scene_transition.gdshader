shader_type canvas_item;
render_mode unshaded;

uniform sampler2D source_frame : filter_nearest, repeat_disable;
uniform sampler2D actor_layer : filter_nearest, repeat_disable;
uniform sampler2D restored_frame : filter_nearest, repeat_disable;
uniform sampler2D flash_reference : filter_nearest, repeat_disable;
uniform int canvas_width = 256;
uniform bool black = false;
uniform float thunder_phase = -1.0;
uniform bool has_reference = false;
uniform bool has_actors = false;
uniform bool wipe = false;
uniform bool actor_wipe = false;
uniform int row_masks[8];
uniform ivec2 camera_cell;
uniform int scroll = 0;
uniform int redraw_top = 241;
uniform vec4 backdrop : source_color = vec4(0.0);

// 用逻辑像素确定折线。两次落雷各自固定形状，余光消退时电弧不会逐帧跳动。
float zigzag(float y) {
	vec4 waves = abs(fract(y / vec4(73.0, 29.0, 12.0, 5.0)) - 0.5) - 0.25;
	return dot(waves, vec4(27.0, 16.0, 10.0, 4.0));
}

float bolt(float x, float y, float seed, float slope) {
	float bend = clamp((y - 31.0 - seed) * 2.3, 0.0, 20.0)
			+ clamp((y - 116.0 - seed * 0.4) * 2.0, 0.0, 16.0);
	float trunk = x - y * slope + bend - zigzag(y + seed);
	float fork = y - 86.0 + seed;
	float branch = abs(trunk + fork * 1.25 + zigzag(fork) - zigzag(0.0));
	float twig = abs(trunk - (fork - 46.0) * 0.7 + zigzag(fork - 46.0) - zigzag(0.0));
	return min(abs(trunk), min(
			branch * 1.8 + max(-fork, 0.0) + max(fork - 76.0, 0.0),
			twig * 2.1 + max(46.0 - fork, 0.0) + max(fork - 93.0, 0.0)));
}

vec3 thunder(vec3 scene, vec2 p) {
	float age = fract(thunder_phase);
	float second = floor(thunder_phase);
	float width = float(canvas_width);
	float x = mix(p.x, width - p.x, second);
	float main_arc = bolt(x - width * (0.17 + second * 0.14), p.y, 19.0 + second * 36.0, 0.74);
	float far_arc = bolt(width * (0.76 + second * 0.06) - x, p.y, 57.0 - second * 45.0, 0.42);
	float d = min(main_arc, far_arc * 1.5 + max(p.y - 158.0, 0.0) * 0.23);
	float glow = (1.0 - age) * (1.0 - age);
	float arc = (1.0 - smoothstep(0.10, 0.65, age)) * (1.0 - smoothstep(156.0, 240.0, p.y));
	vec3 lit = mix(scene, vec3(0.66, 0.83, 1.0), 0.60 * glow);
	lit += vec3(0.19, 0.38, 0.94) * arc / (1.0 + 0.045 * d * d);
	return mix(lit, vec3(1.0), arc * (1.0 - smoothstep(0.9, 2.0, d)));
}

void fragment() {
	ivec2 point = ivec2(UV * vec2(float(canvas_width), 240.0));
	vec2 source_uv = vec2(UV.x, fract(UV.y - float(scroll) / 240.0));
	vec3 rgb = texture(source_frame, source_uv).rgb;
	if (point.y >= redraw_top) {
		rgb = texture(restored_frame, UV).rgb;
	}
	bool empty = all(lessThan(rgb, vec3(0.002)));
	if (thunder_phase >= 0.0) {
		// 用整幅战场作遮罩，保留前景的武将、头像与对白。
		bool match_bg = has_reference ? all(lessThan(abs(rgb - texture(flash_reference, UV).rgb), vec3(0.002))) : empty;
		if (match_bg) {
			rgb = thunder(rgb, vec2(point));
		}
	} else if (backdrop.a > 0.5 && empty) {
		rgb = backdrop.rgb;
	}
	bool erased = false;
	if (wipe) {
		ivec2 world = point + camera_cell;
		erased = (row_masks[world.y & 7] & (128 >> (world.x & 7))) == 0;
	}
	if (has_actors && !(actor_wipe && erased)) {
		vec4 actor = texture(actor_layer, UV);
		rgb = mix(rgb, actor.rgb, actor.a);
	}
	COLOR = vec4(black || (erased && !actor_wipe) ? vec3(0.0) : rgb * COLOR.rgb, 1.0);
}
