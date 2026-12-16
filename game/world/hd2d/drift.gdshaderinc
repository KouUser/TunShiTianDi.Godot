#include "res://game/world/hd2d/perspective.gdshaderinc"

// HdAtmosphere.Kind。单位为原图像素，视口缩放不改变飘动的速度。
const int SNOW = 1;
const int PETALS = 2;
const int DUST = 3;
const int CITY = 4;
const int COAST = 5;
const int BREEZE = 6;
const int EMBERS = 7;
const int CAVERN = 8;
uniform sampler2D field_light : hint_default_white, filter_linear, repeat_disable;
uniform int kind;
uniform vec2 extent;
uniform vec2 origin;
uniform float strength;
uniform float seconds = -1.0;
uniform bool battle;

varying flat vec4 tint;
varying flat float turn;
varying flat float wisp;

void vertex() {
	float t = seconds < 0.0 ? TIME : seconds;
	float id = float(INSTANCE_ID) + 1.0;
	vec2 seed = fract(id * vec2(0.75487767, 0.56984029));
	float layer = fract(id * 0.41421356);
	float phase = id * 2.40;
	float wave = sin(t * (1.1 + seed.y) + phase);
	// 用三个固定景深做视差。将连续随机系数乘上很大的地图坐标会把一整片花瓣挤在一起。
	vec2 pos = seed * extent - origin * (0.31 + 0.22 * mod(id, 3.0));
	vec2 size;
	turn = 0.0;
	wisp = 0.0;
	if (kind == SNOW) {
		pos += vec2((4.5 + 5.0 * layer) * t + wave * 4.4 + 6.0 * sin(0.6 * t),
				(12.0 + 14.0 * layer) * t + 1.5 * cos(phase + t));
		size = vec2(1.5 + 1.9 * layer);
		tint = vec4(1.45, 1.65, 1.9, 0.44 + 0.36 * layer);
	} else if (kind == PETALS || kind == BREEZE) {
		bool leaf = kind == BREEZE;
		float gust = 0.95 * t - 0.25 * sin(1.7 * t);
		pos.x += (leaf ? 32.0 : 11.0) * (0.7 + layer * 0.65) * gust + 6.0 * wave;
		pos.y += (leaf ? 3.0 : 14.0) * t + 5.0 * cos(phase + t * 1.5) + 3.0 * wave;
		turn = sin(phase + t * (2.1 + layer));
		size = vec2(leaf ? 5.0 : 3.9, 1.4 + 2.0 * abs(turn)) * (0.8 + layer * 0.38);
		tint = leaf ? vec4(0.24 + 0.25 * layer, 0.63, 0.086, 0.49) : vec4(1.48, 0.44, 0.65, 0.85);
	} else if (kind == DUST) {
		wisp = float(INSTANCE_ID % 6 == 0);
		pos.x += (t - 0.48 * sin(1.25 * t)) * (27.0 + 20.0 * layer);
		pos.y += 3.5 * wave - 1.9 * t;
		size = mix(vec2(1.9 + layer, 0.8), vec2(54.0 + 24.0 * layer, 9.0), wisp);
		tint = vec4(1.05, 0.66, 0.27, mix(0.42, 0.16, wisp) * (0.76 + 0.24 * wave));
		turn = wave;
	} else if (kind == EMBERS) {
		// 焦灰随风翻落，火星从废墟升起，先亮后暗。着火点跟随地面，飘灰保留视差。
		float gust = 4.0 * sin(0.71 * t) + 2.5 * wave;
		if (INSTANCE_ID % 3 == 0) {
			pos += vec2(t * (7.0 + 6.0 * layer) + gust, t * (3.0 + 4.0 * layer) + 2.4 * wave);
			size = vec2(1.7 + layer, 0.7 + 0.9 * abs(wave));
			turn = wave;
			tint = vec4(0.50, 0.42, 0.34, 0.42 + 0.17 * wave);
		} else {
			float age = fract(seed.y + 0.73 * seed.x + t * (0.22 + 0.16 * layer));
			float heat = smoothstep(0.0, 0.12, age) * (1.0 - smoothstep(0.55, 1.0, age));
			vec2 start = mod(seed * extent - origin, extent);
			pos = start + vec2(age * (7.0 + 11.0 * layer) + gust, -age * (25.0 + 33.0 * layer));
			// 取已有的地面光照图，不在城河和地图外侧点火。
			vec3 ground = textureLod(field_light, (start + fract(origin)) / vec2(textureSize(field_light, 0)), 0.0).rgb;
			heat *= smoothstep(0.04, 0.17, ground.r) * (1.0 - smoothstep(0.03, 0.16, ground.b - ground.r));
			wisp = 1.0;
			size = vec2(4.4 + layer * 2.3, 5.3 + layer * 3.0);
			tint = vec4(2.5, 0.14 + 0.32 * (1.0 - age), 0.012, heat * (0.83 + 0.15 * wave));
		}
	} else if (kind == CAVERN) {
		// 缓慢悬浮的矿尘随火光变暖，洞壁深处和地图外的纯黑区域不发光。
		float pulse = 0.5 + 0.5 * sin(phase + t * (0.64 + 0.7 * seed.x));
		pos += vec2(1.7 * wave + t * (1.3 + 2.7 * layer), 2.8 * cos(phase + 0.7 * t) - t * (0.9 + 1.8 * layer));
		size = vec2(2.6 + 2.2 * layer);
		tint = vec4(0.46, 0.75, 1.18, (0.26 + 0.43 * pulse) * (0.72 + 0.28 * layer));
		if (!battle) {
			vec2 uv = (mod(pos, extent) + fract(origin)) / vec2(textureSize(field_light, 0));
			vec3 light = textureLod(field_light, uv, 0.0).rgb;
			float warmth = smoothstep(0.02, 0.19, light.r - light.b);
			tint.rgb = mix(tint.rgb, vec3(1.5, 0.79, 0.24), warmth);
			tint.a *= smoothstep(0.025, 0.18, max(light.b, light.r));
		}
	} else {
		// 斜光里的浮尘和海风卷起的亮点缓慢上升，明灭错开。
		float glint = 0.5 + 0.5 * sin(t * (1.7 + layer) + phase);
		pos += vec2(t * (kind == CITY ? 2.0 : 7.0) + 3.0 * wave, -t * (3.0 + 4.0 * layer));
		size = vec2(2.0 + 2.4 * layer);
		tint = vec4(1.9, 1.36, kind == COAST ? 0.84 : 0.41, 0.52 * glint * glint);
	}
	// 边缘淡出后再环绕，不会突然从另一侧冒出来。远近层各自跟随镜头。
	pos = mod(pos, extent);
	if (!battle && (kind == EMBERS || kind == CAVERN)) pos = projected_point(pos);
	vec2 edge = min(pos, extent - pos);
	tint.a *= strength * smoothstep(0.0, 9.0 + wisp * 20.0, min(edge.x, edge.y));
	if (battle) {
		// 姓名、兵力在阵位两侧。按画面高度量距离，宽屏边缘与中间交战区仍保留飘动。
		float side = abs(pos.x - extent.x * 0.5) / extent.y;
		float column = smoothstep(0.19, 0.36, side) * (1.0 - smoothstep(0.66, 0.75, side));
		float row = smoothstep(0.11, 0.17, pos.y / extent.y) * (1.0 - smoothstep(0.68, 0.77, pos.y / extent.y));
		tint.a *= 1.0 - 0.91 * column * row;
	}
	if (kind == DUST) {
		tint.a *= smoothstep(0.04, 0.53, pos.y / extent.y);
	}
	if (kind == COAST) {
		tint.a *= 1.0 - smoothstep(0.15, 0.82, pos.y / extent.y);
	}
	vec2 local = VERTEX.xy * size;
	if (kind == PETALS || kind == BREEZE || (kind == EMBERS && wisp < 0.5)) {
		float angle = 0.85 * wave - 0.23;
		local = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle))) * local;
	}
	VERTEX = pos + local;
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	vec4 ink = tint;
	if (kind == SNOW) {
		float radius = length(uv);
		// 一点冷色边缘让白色雪片在雪原上仍能辨认。
		ink.rgb = mix(ink.rgb, vec3(0.23, 0.40, 0.66), smoothstep(0.42, 0.82, radius));
		ink.a *= 1.0 - smoothstep(0.43, 1.0, radius);
	} else if (kind == PETALS || kind == BREEZE) {
		vec2 p = floor(UV * vec2(5.0, 3.0)) - vec2(2.0, 1.0);
		if (abs(p.x) + abs(p.y) > 2.0 || (kind == PETALS && p.x == 2.0)) {
			discard;
		}
		ink.rgb *= 0.84 + 0.18 * turn + 0.28 * p.y * sign(turn);
	} else if (kind == EMBERS && wisp > 0.5) {
		float r2 = dot(uv, uv);
		float core = 1.0 - smoothstep(0.025, 0.17, r2);
		ink.rgb = mix(vec3(1.2, 0.035, 0.004), ink.rgb, core);
		ink.a *= 0.77 * core + 0.28 * exp2(-4.8 * r2);
	} else if (kind == CAVERN) {
		ink.a *= exp2(-5.2 * dot(uv, uv));
	} else if (wisp > 0.5) {
		uv.y += 0.34 * sin(4.0 * uv.x + turn);
		ink.a *= pow(max(0.0, 1.0 - dot(uv, uv)), 2.0) * (0.7 + exp2(-25.0 * uv.y * uv.y));
	} else if (kind != DUST && kind != EMBERS) {
		ink.a *= exp2(-6.0 * dot(uv, uv));
	}
	COLOR = vec4(film_color(ink.rgb), ink.a);
}
