shader_type canvas_item;
render_mode unshaded;

#include "res://game/world/hd2d/canvas_color.gdshaderinc"
#include "res://game/world/hd2d/landscape_light.gdshaderinc"
#include "res://game/world/hd2d/sunbeams.gdshaderinc"
#include "res://game/world/hd2d/canvas_height.gdshaderinc"
#include "res://game/world/hd2d/interior_light.gdshaderinc"

uniform vec3 sunlight;
uniform float shadow_opacity;
uniform int lamp_count;
uniform bool cave_torches;
uniform vec4 lamps[16];
uniform vec3 lamp_colors[16];

// 沿日光反向采样，树冠、屋檐的投影朝底座收拢，山石的投影则贴近地面。
float occlusion(vec2 point, vec2 extent, float receiver, float distance, inout float contact) {
	vec2 pos = point - vec2(0.756, overworld ? 0.44 : 0.71) * distance;
	vec4 cell = texture(relief, pos / extent);
	if (cell.a == 0.0) return 0.0;
	int kind = int(round(cell.r * 255.0));
	if (kind == HALL_SCREEN) return 0.0;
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
	if (kind == CITY_WALL || kind == WALL_WALK) {
		// 连续砖墙的投影从墙脚开始，按实际像素距离衰减，避免沿长墙出现分段的影带。
		vec2 gap = max(point - (floor(pos) + vec2(1.0)), vec2(0.0)) / vec2(0.756, 0.71);
		float reach = max(gap.x, gap.y) + receiver;
		contact = max(contact, 0.46 * (1.0 - smoothstep(0.0, 0.36, reach)));
		return 1.0 - smoothstep(0.08, 1.05, reach);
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

// 只在可见水面找北岸。反射取同一张像素底图，遮罩剔除地板、过桥和其他水格。
vec3 reflected_bank(vec2 st, vec2 p, vec2 cell, vec2 extent, vec3 color) {
	vec2 pixels = span * 16.0;
	if (!water_color(map_color(st)) || texture(map_cells, cell * 2.0 / vec2(textureSize(map_cells, 0))).r < 0.1) return color;
	float bank = 0.0;
	for (int r = 1; r <= 30; r++) {
		vec2 uv = st - vec2(0.0, float(r)) / pixels;
		if (uv.y <= 0.0) break;
		if (!water_color(map_color(uv))) {
			bank = float(r);
			break;
		}
	}
	if (bank == 0.0) return color;
	float wave = noise2(p * vec2(3.0, 21.0) + seconds * 0.8) - 0.5;
	vec2 delta = vec2(wave * 4.0, -bank * 2.15 + wave * 1.6);
	vec2 uv = st + delta / pixels;
	vec4 mask = texture(relief, (cell + delta / 16.0) / extent);
	if (mask.a == 0.0 || int(round(mask.r * 255.0)) == BRIDGE || uv.y <= 0.0) return color;
	float fade = smoothstep(0.0, 0.05, uv.y) * (1.0 - smoothstep(5.0, 30.0, bank));
	return mix(color, map_color(uv) * vec3(0.57, 0.75, 0.81), (overworld ? 0.27 : 0.46) * fade);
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
	if (kind == CITY_WALL && slope < -0.5) {
		// 压顶下的一道阴影和墙脚的冷色暗部，沿整面墙连续变化。
		color *= mix(vec3(0.45, 0.55, 0.71), vec3(1.0), smoothstep(0.0, 0.52, h));
		float start = strip_start(sample_data);
		if (start > 0.0) color *= 0.56 + 0.44 * smoothstep(0.0, 0.21, fract(cell.y) - start);
	}
	if (kind == WALL_WALK) {
		float x = fract(cell.x);
		color *= mix(vec3(1.10, 1.06, 1.01), vec3(0.34, 0.42, 0.57), smoothstep(0.66, 0.96, x));
	}
	// 还原原来日照方向在南北坡面上的分量，避免垂直墙面和屋顶一样亮。
	vec2 normal = normalize(vec2(1.33333 + 0.88192 * slope, -slope));
	float face = max(0.0, dot(normal, vec2(0.77715, 0.22553)));
	vec3 lighting = SKY_LIGHT + sunlight * face * (1.0 - shadow_opacity * shade);
	if (cloud_strength > 0.0) {
		// 同一束日光照亮树冠和瓦顶，檐下、背阴墙面保留冷色。雪地减少直射光反差。
		vec3 sunlit = SKY_LIGHT * vec3(0.46, 0.56, 0.74) + sunlight * vec3(1.33, 1.16, 0.96) * face * (1.0 - 0.97 * shade);
		if (kind == LEAVES) sunlit *= mix(vec3(0.57, 0.68, 0.87), vec3(1.23, 1.13, 1.04), smoothstep(0.0, 0.98, h));
		if (kind == WALL) sunlit *= vec3(0.82, 0.84, 0.92);
		if (kind == ROOF) sunlit *= vec3(1.19, 1.09, 0.95);
		if (kind == 0 || kind == BRIDGE) {
			float path = smoothstep(0.2, 0.86, noise2(p * vec2(0.19, 0.23) + vec2(4.0, 5.3)));
			sunlit *= vec3(0.77, 0.8, 0.93) + path * vec3(0.40, 0.31, 0.18);
		}
		if (kind == 0) color = reflected_bank(st, p, cell, extent, color);
		lighting = mix(lighting, sunlit, (overworld ? 0.60 : 1.0) * cloud_strength);
		glow *= 1.24;
	}
	if (mood == HOME || mood == COURT) {
		interior_light(st, p, cell, extent, kind, h, color, lighting, glow);
	}
	for (int i = 0; i < lamp_count; i++) {
		vec2 delta = (p - lamps[i].xy) * vec2(1.0, 1.3333);
		float r2 = dot(delta, delta) + 1.69;
		float fade = max(0.0, 1.0 - r2 / (lamps[i].w * lamps[i].w));
		if (fade <= 0.0) continue;
		float power = lamps[i].z;
		if (cave_torches) {
			float phase = dot(lamps[i].xy, vec2(3.43, 1.19));
			float pulse = sin(seconds * 6.0 + phase) * 0.11 + sin(seconds * 11.0 - phase) * 0.06;
			power *= 1.0 + pulse;
			// 两盏火苗错开摆动，保持灯碗和岩壁的像素不动。
			vec2 px = floor((p - lamps[i].xy + vec2(0.5, 0.44)) * 16.0);
			if (px.x >= 0.0 && px.x < 16.0 && px.y >= 2.0 && px.y <= 8.0) {
				float tick = floor(seconds * 8.0 + phase + floor(px.x / 8.0) * 2.4);
				float x = mod(px.x, 8.0);
				float lean = round(sin(tick * 1.73));
				if ((px.y == 4.0 && x == 3.0 + lean) ||
						(px.y == 3.0 && x == 4.0 + lean && mod(tick, 3.0) != 0.0) ||
						(px.y == 2.0 && x == 4.0 + lean && mod(tick, 5.0) == 1.0)) {
					color = vec3(0.86, 0.032, 0.044);
				}
				if (px.y >= 5.0 && px.y <= 8.0 && x >= 2.0 && x <= 5.0 && color.r > 0.48) {
					glow += vec3(0.55, 0.115, 0.018) * (0.75 + pulse + 0.3 * lean);
				}
			}
		}
		if (mood == COURT) {
			// 只让鼎口的火光和附近的地面微微明灭，保留铜器原色。
			float phase = dot(lamps[i].xy, vec2(3.43, 1.19));
			float pulse = 1.0 + 0.08 * sin(seconds * 4.0 + phase) + 0.05 * sin(seconds * 9.0 - phase);
			power *= pulse;
			vec2 bowl = (delta + vec2(0.0, 0.21)) * vec2(3.1, 5.6);
			glow += vec3(0.18, 0.054, 0.012) * exp2(-dot(bowl, bowl)) * pulse;
		}
		lighting += lamp_colors[i] * (power * fade * fade / r2);
	}
	glow += sunbeams(st, span.x / span.y, seconds, false) * 1.48;
	COLOR = vec4(film_color(color * lighting * (1.0 - contact) + glow), 1.0);
}
