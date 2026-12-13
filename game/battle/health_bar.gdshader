shader_type canvas_item;
render_mode unshaded;

uniform vec4 ink : source_color = vec4(0.988, 0.373, 0.674, 1.0);

void fragment() {
	vec4 pixel = texture(TEXTURE, UV);
	COLOR = vec4(pixel.g < 0.7529 ? ink.rgb : pixel.rgb, pixel.a);
}
