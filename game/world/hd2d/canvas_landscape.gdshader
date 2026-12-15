shader_type canvas_item;
render_mode unshaded;

#include "res://game/world/hd2d/canvas_color.gdshaderinc"
#include "res://game/world/hd2d/landscape_light.gdshaderinc"
#include "res://game/world/hd2d/sunbeams.gdshaderinc"
#include "res://game/world/hd2d/canvas_height.gdshaderinc"

uniform vec3 sunlight;
uniform float shadow_opacity;
uniform int lamp_count;
uniform vec4 lamps[16];
uniform vec3 lamp_colors[16];

// 沿日光反向采样，树冠、屋檐的投影朝底座收拢，山石的投影则贴近地面。
float occlusion(vec2 point, vec2 extent, float receiver, float distance, inout float contact) {
	vec2 pos = point - vec2(0.756, overworld ? 0.44 : 0.71) * distance;
	vec4 cell = texture(relief, pos / extent);
	if (cell.a == 0.0) return 0.0;
	int kind = int(round(cell.r * 255.0));
	float h = height_at(cell, pos.y);
	// 柱、家具和墙脚的近影在灯下仍然可见。沿轮廓向右下延伸，矮件最多四像素。
	if (kind == PILLAR || kind == HALL_PROP || kind == FURNITURE || kind == STONE) {
		float reach = kind == PILLAR ? 0.78 : (kind == STONE ? 0.58 : 0.41);
		float shade = 1.0 - smoothstep(reach - 0.25, reach + 0.09, distance + receiver);
		contact = max(contact, (kind == STONE ? 0.47 : 0.60) * shade);
		return shade;
	}
	if (kind == CHEST) {
		// 箱脚离格边 1 像素。按到箱脚的距离渐淡，避免按采样步长留下阶梯状色带。
		if (receiver > 0.0 || distance > 0.7) return 0.0;
		vec2 edge = max((point - floor(pos)) * 16.0 - vec2(15.0), vec2(0.0));
		float reach = length(edge * vec2(0.9, 1.08));
		float shade = 1.0 - smoothstep(1.5, 5.4 + 2.8 * h, reach);
		// 火把、帐灯照亮的地面也要保留贴地的实影。
		contact = max(contact, 0.79 * shade);
		return shade;
	}
	if (kind == RIDGE) h = 0.26 + min(h, 1.0) * 0.16;
	else if (kind == LEAVES && overworld) h = 0.16 + 0.23 * h;
	else if (kind == LEAVES) {
		// 林间有透光的空隙，只在光线穿过树冠时投影，避免描出三角形的实心侧壁。
		float canopy = h * 0.8 - receiver - distance;
		return smoothstep(-0.19, 0.04, canopy) * (1.0 - smoothstep(0.13, 0.34, canopy));
	}
	else if (kind == RAMPART) h = 0.36;
	else if (kind == ROOF || kind == WALL || kind == CANVAS) h *= 0.8;
	return smoothstep(-0.10, 0.19, h - receiver - distance);
}

void fragment() {
	// 每个片元对应一个原画像素。还原它在四倍底图上的中心，行走时仍按 1/4 像素平移。
	vec2 pixels = span * 16.0;
	vec2 local = floor(UV * (pixels + 1.0)) + 0.5;
	vec2 st = (local - fract(origin * 16.0)) / pixels;
	vec2 p = (floor(origin * 16.0) + local) / 16.0;
	vec2 cell = p - cell_origin;
	vec2 extent = vec2(textureSize(relief, 0)) / 16.0;
	vec4 sample_data = texture(relief, cell / extent);
	int kind = sample_data.a == 0.0 ? 0 : int(round(sample_data.r * 255.0));
	float h = kind == 0 ? 0.0 : height_at(sample_data, cell.y);
	vec3 color, glow;
	light_surface(st, p, map_color(st), kind, h, color, glow);

	float contact = 0.0;
	float shade = 0.0;
	// 只有地表和桥面接收落地投影。墙面、道具的自身明暗由下方的法线和灯光计算。
	if (kind == 0 || kind == BRIDGE) {
		shade = occlusion(cell, extent, h, 0.12, contact);
		shade = max(shade, occlusion(cell, extent, h, 0.34, contact));
		shade = max(shade, occlusion(cell, extent, h, 0.67, contact));
		if (!overworld) {
			shade = max(shade, occlusion(cell, extent, h, 0.94, contact));
			shade = max(shade, occlusion(cell, extent, h, 1.34, contact));
		}
	}
	float slope = kind == 0 ? 0.0 : sample_data.b * 8.0 - 4.0;
	// 还原原来日照方向在南北坡面上的分量，避免垂直墙面和屋顶一样亮。
	vec2 normal = normalize(vec2(1.33333 + 0.88192 * slope, -slope));
	float face = max(0.0, dot(normal, vec2(0.77715, 0.22553)));
	vec3 lighting = SKY_LIGHT + sunlight * face * (1.0 - shadow_opacity * shade);
	for (int i = 0; i < lamp_count; i++) {
		vec2 delta = (p - lamps[i].xy) * vec2(1.0, 1.3333);
		float r2 = dot(delta, delta) + 1.69;
		float fade = max(0.0, 1.0 - r2 / (lamps[i].w * lamps[i].w));
		lighting += lamp_colors[i] * (lamps[i].z * fade * fade / r2);
	}
	glow += sunbeams(st, span.x / span.y, seconds, false);
	COLOR = vec4(film_color(color * lighting * (1.0 - contact) + glow), 1.0);
}
