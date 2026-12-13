shader_type canvas_item;
render_mode unshaded;

uniform sampler2D source_frame : filter_nearest, repeat_disable;
uniform sampler2D actor_layer : filter_nearest, repeat_disable;
uniform sampler2D restored_frame : filter_nearest, repeat_disable;
uniform sampler2D flash_reference : filter_nearest, repeat_disable;
uniform int canvas_width = 256;
uniform bool black = false;
uniform bool flash = false;
uniform bool has_reference = false;
uniform bool has_actors = false;
uniform bool wipe = false;
uniform bool actor_wipe = false;
uniform int row_masks[8];
uniform ivec2 camera_cell;
uniform int scroll = 0;
uniform int redraw_top = 241;
uniform vec4 backdrop : source_color = vec4(0.0);
uniform vec4 flash_color : source_color = vec4(1.0);

void fragment() {
	ivec2 point = ivec2(UV * vec2(float(canvas_width), 240.0));
	vec2 source_uv = vec2(UV.x, fract(UV.y - float(scroll) / 240.0));
	vec3 rgb = texture(source_frame, source_uv).rgb;
	if (point.y >= redraw_top) {
		rgb = texture(restored_frame, UV).rgb;
	}
	bool empty = all(lessThan(rgb, vec3(0.002)));
	if (flash) {
		int center = point.x - (canvas_width - 256) / 2;
		bool match_bg = has_reference ? all(lessThan(abs(rgb - texture(flash_reference, UV).rgb), vec3(0.002))) : empty;
		if (match_bg && center >= 8 && center < 248 && point.y >= 8 && point.y < 232) {
			rgb = flash_color.rgb;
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
