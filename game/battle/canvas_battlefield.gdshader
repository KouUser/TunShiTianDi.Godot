shader_type canvas_item;
render_mode unshaded;

#include "res://game/world/hd2d/canvas_color.gdshaderinc"
#include "res://game/battle/battle_light.gdshaderinc"
#include "res://game/world/hd2d/sunbeams.gdshaderinc"

void fragment() {
	vec3 color, glow;
	battle_light(UV, TIME, color, glow);
	vec3 sun = terrain == 7 ? vec3(0.262, 0.422, 0.74) : vec3(1.08, 0.83, 0.58);
	float row = UV.y * span.y * 16.0 - horizon;
	// 光束主要落在远景，淡出后保留地面云影。
	glow += sunbeams(UV, span.x / span.y, TIME, terrain == 3) * (1.0 - 0.84 * smoothstep(0.0, 12.0, row));
	float face = mix(0.62, 0.777, smoothstep(-2.0, 5.0, row));
	COLOR = vec4(film_color(color * (SKY_LIGHT + sun * face) + glow), 1.0);
}
