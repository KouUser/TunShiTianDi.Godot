#include "res://game/world/hd2d/light_noise.gdshaderinc"

uniform sampler2D panorama : source_color, filter_nearest, repeat_disable;
uniform vec2 span;
uniform vec2 trim;
uniform int terrain;
uniform float horizon;

void battle_light(vec2 st, float clock_seconds, out vec3 albedo, out vec3 emission) {
	vec2 p = floor(st * span * 16.0) + 0.5;
	vec2 sheet = vec2(textureSize(panorama, 0));
	float col = p.x + floor((sheet.x - span.x * 16.0) * 0.5);
	float row = p.y + step(trim.x, p.y) * trim.y;
	if (row > sheet.y) row = sheet.y - 8.0 + mod(row, 8.0);
	float x = sheet.x - abs(mod(col, 2.0 * sheet.x) - sheet.x);
	vec3 src = linear_color(texture(panorama, vec2(x, row) / sheet).rgb);
	// 树冠投下的光斑随风轻晃，地面的像素和阵位仍然固定。
	vec2 canopy = p;
	if (terrain == 2) {
		canopy.x += 2.7 * sin(1.7 * clock_seconds - p.x * 0.043 + p.y * 0.015);
	}
	float dapple = noise2(canopy * vec2(0.033, 0.057));
	float gap = smoothstep(0.34, 0.86, noise2(vec2(dot(p,vec2(0.023,0.014)),p.y * 0.005)));
	float light = 0.66 + 0.37 * dapple + 0.39 * gap;
	vec3 color = src;
	vec3 shine = vec3(0.0);
	if (p.y < horizon) {
		if (src.g > 0.13 && src.r < src.g * 0.55 && src.b < 0.02) {
			color = src.g > 0.52 ? vec3(0.295,0.557,0.072) : vec3(0.017,0.193,0.069);
		}
		if (terrain == 3) {
			float glint = smoothstep(0.65,0.94,noise2((p - vec2(clock_seconds * 9.0, 0.0)) * vec2(0.16,0.8)));
			color = mix(vec3(0.01,0.08,0.15),vec3(0.05,0.61,0.73),src.g);
			shine = vec3(0.45,0.87,1.0) * glint * src.g;
		} else if (terrain != 7) {
			shine = vec3(0.095,0.12,0.13) * (1.0 - p.y / horizon);
		}
		color += vec3(0.01,0.008,0.017);
	} else {
		// 用原有的地面点阵区分亮暗，两侧阵列下的地面压低亮度，留出白字对比度。
		float dots = max(src.b, min(src.g,src.r) * 0.85);
		if (terrain == 0 || terrain == 2) {
			color = mix(vec3(0.022,0.095,0.044), vec3(0.065,0.215,0.061), src.g);
			if (terrain == 2) light *= 0.61 + 0.52 * dapple;
		} else if (terrain == 7) {
			color = mix(src * 0.97, vec3(0.075,0.079,0.125), 0.47);
			shine = vec3(0.21,0.055,0.01) * pow(abs(st.x - 0.5)*2.0, 3.0) * gap;
		} else {
			color = mix(vec3(0.145,0.063,0.023),vec3(0.28,0.154,0.061),dots);
			if (terrain == 3) color *= vec3(0.88,1.06,1.62);
			if (terrain == 6) color *= vec3(1.15,0.86,0.72);
		}
		light *= 0.54 + 0.46 * smoothstep(0.0,14.0,p.y - horizon);
		light *= 1.16 - 0.34 * smoothstep(0.0,0.30,abs(st.x - 0.5));
		if (cloud_strength > 0.0) {
			vec2 ground = p - vec2(span.x * 8.0, horizon);
			float shade = cloud_cover(ground, clock_seconds);
			// 墙脚已有阴影，近处保留偏冷的天空散射光和地面点阵。
			float weight = cloud_strength * smoothstep(0.0, 18.0, ground.y);
			color *= cloud_light(shade, weight);
		}
	}
	vec2 edge = st - 0.5;
	albedo = color * light * (1.0 - 0.85 * dot(edge,edge));
	emission = shine;
}
