shader_type canvas_item;
render_mode unshaded;

#include "res://game/world/hd2d/canvas_color.gdshaderinc"
#include "res://game/battle/battle_light.gdshaderinc"
#include "res://game/world/hd2d/sunbeams.gdshaderinc"

void fragment() {
	vec3 color, glow;
	battle_light(UV, TIME, color, glow);
	glow += sunbeams(UV, span.x / span.y, TIME, terrain == 3);
	vec3 sun = terrain == 7 ? vec3(0.262, 0.422, 0.74) : vec3(1.08, 0.83, 0.58);
	float row = UV.y * span.y * 16.0 - horizon;
	float face = row < 0.0 ? 0.62 : 0.777;
	float shade = row < 0.0 ? 0.0 : 1.0 - smoothstep(0.0, 4.0, row);
	COLOR = vec4(film_color(color * (SKY_LIGHT + sun * face * (1.0 - 0.66 * shade)) + glow), 1.0);
}
