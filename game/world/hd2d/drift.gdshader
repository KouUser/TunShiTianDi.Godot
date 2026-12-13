shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, fog_disabled;

// HdAtmosphere.Kind。单位为原图像素，视口缩放不改变飘动的速度。
const int SNOW = 1;
const int PETALS = 2;
const int DUST = 3;
const int CITY = 4;
const int COAST = 5;
const int BREEZE = 6;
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
	} else {
		// 斜光里的浮尘和海风卷起的亮点缓慢上升，明灭错开。
		float glint = 0.5 + 0.5 * sin(t * (1.7 + layer) + phase);
		pos += vec2(t * (kind == CITY ? 2.0 : 7.0) + 3.0 * wave, -t * (3.0 + 4.0 * layer));
		size = vec2(2.0 + 2.4 * layer);
		tint = vec4(1.9, 1.36, kind == COAST ? 0.84 : 0.41, 0.52 * glint * glint);
	}
	// 边缘淡出后再环绕，不会突然从另一侧冒出来。远近层各自跟随镜头。
	pos = mod(pos, extent);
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
	if (kind == PETALS || kind == BREEZE) {
		float angle = 0.85 * wave - 0.23;
		local = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle))) * local;
	}
	VERTEX.xy = ((pos - 0.5 * extent) * vec2(1.0, -1.0) + local) / 16.0;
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
	} else if (wisp > 0.5) {
		uv.y += 0.34 * sin(4.0 * uv.x + turn);
		ink.a *= pow(max(0.0, 1.0 - dot(uv, uv)), 2.0) * (0.7 + exp2(-25.0 * uv.y * uv.y));
	} else if (kind != DUST) {
		ink.a *= exp2(-6.0 * dot(uv, uv));
	}
	ALBEDO = ink.rgb;
	ALPHA = ink.a;
}
