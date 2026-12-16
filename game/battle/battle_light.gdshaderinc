#include "res://game/world/hd2d/light_noise.gdshaderinc"

uniform sampler2D panorama : source_color, filter_nearest, repeat_disable;
uniform sampler2D panorama_motion : filter_nearest, repeat_disable;
// 与地面云影分开计时，窗口自检可单独定格远景。
uniform float scenery_seconds = -1.0;
uniform vec2 span;
uniform int terrain;
uniform float horizon;

float mirror_column(float x, float width) {
	return width - abs(mod(x, 2.0 * width) - width);
}

// 只在天际线以上按整像素取样。每种地形在图集中依次存蒙版、云层、旗后底景。
vec3 moving_scenery(vec2 pixel, float width, float seconds, vec3 base) {
	int band = textureSize(panorama_motion, 0).y / 24;
	ivec2 at = ivec2(pixel) + ivec2(0, terrain * 3 * band);
	vec3 mask = texelFetch(panorama_motion, at, 0).rgb;
	float t = scenery_seconds < 0.0 ? seconds : scenery_seconds;
	if (terrain == 3 && pixel.y >= horizon - 16.0) {
		// 远浪一同向岸边流动，各行只相差一像素左右，避免浪花被切碎。
		float drift = t * (16.0 * width / 3600.0) + sin(pixel.y * 0.46 - t * TAU * 0.4);
		int x = int(mod(pixel.x - round(drift), width));
		return texelFetch(panorama, ivec2(x, int(pixel.y)), 0).rgb;
	}
	if (mask.g > 0.0) {
		if (terrain == 0 || terrain == 2) {
			// 一阵风依次经过草丛和树冠。越靠近根部，摆幅越小。
			float gust = sin(t * TAU * 0.35 - pixel.x * 0.075 + pixel.y * 0.07);
			gust += 0.32 * sin(t * TAU * 0.55 - pixel.x * 0.17);
			int dx = int(round(gust * mask.g));
			ivec2 delta = ivec2(dx, 0);
			if (pixel.x + float(dx) > 0.0 && pixel.x + float(dx) < width &&
					texelFetch(panorama_motion, at + delta, 0).g > 0.0) {
				return texelFetch(panorama, ivec2(pixel) + delta, 0).rgb;
			}
		} else if (terrain == 7) {
			// 岩壁亮棱上偶尔泛起一小片冷光，石柱保持静止。
			float ripple = sin(pixel.x * 0.12 + pixel.y * 0.19 - t * TAU * 0.2);
			return base + vec3(0.07, 0.14, 0.20) * smoothstep(0.88, 1.0, ripple);
		} else {
			// 旗面沿离杆距离逐渐起伏，尾端最多移动一格，大营旗最多两格。
			float wave = sin(t * TAU * 0.8 - pixel.x * 0.048 - 2.4 * mask.g);
			int dy = int(round(wave * mask.g * (terrain == 6 ? 2.0 : 1.0)));
			ivec2 delta = ivec2(0, -dy);
			if (texelFetch(panorama_motion, at + delta, 0).b > 0.5) {
				return texelFetch(panorama, ivec2(pixel) + delta, 0).rgb;
			}
			if (mask.b > 0.5) base = texelFetch(panorama_motion, at + ivec2(0, 2 * band), 0).rgb;
		}
	}
	if (mask.r > 0.5) {
		int x = int(mirror_column(pixel.x - floor(t * (8.0 * width / 3600.0)), width));
		return texelFetch(panorama_motion, ivec2(x, at.y + band), 0).rgb;
	}
	return base;
}

// 距离地平线十二行以内仍取全景原图，保留墙脚、浪边和草尖。
// 之后把稀疏交错点的中心投到地面上，每点仍占一个原像素，避免整图缩放吞掉点阵。
vec3 projected_floor(vec2 p) {
	float d = p.y - horizon;
	float depth = (d - 1.5) / (0.96 + 0.0018 * d);
	float row = round(depth * 0.25);
	float y = (1.5 + 3.84 * row) / max(0.1, 1.0 - 0.0072 * row);
	float step_x = 8.0 * (0.98 + 0.0022 * y);
	float x = p.x - span.x * 8.0;
	float col = mod(row, 2.0) * 0.5;
	float center = (round(x / step_x - col) + col) * step_x;
	bool mark = floor(d) == floor(y) && floor(x) == floor(center);
	ivec2 ref = ivec2(0, int(horizon) + 64) + (mark ? ivec2(1, 1) : ivec2(0));
	return texelFetch(panorama, ref, 0).rgb;
}

void battle_light(vec2 st, float clock_seconds, out vec3 albedo, out vec3 emission) {
	vec2 p = floor(st * span * 16.0) + 0.5;
	vec2 sheet = vec2(textureSize(panorama, 0));
	float col = p.x + floor((sheet.x - span.x * 16.0) * 0.5);
	float row = p.y;
	if (row > sheet.y) row = sheet.y - 8.0 + mod(row - sheet.y, 8.0);
	vec2 pixel = vec2(mirror_column(col, sheet.x), row);
	vec3 src = p.y >= horizon + 12.0 ? projected_floor(p) : texture(panorama, pixel / sheet).rgb;
	if (row < horizon) src = moving_scenery(pixel, sheet.x, clock_seconds, src);
	src = linear_color(src);
	// 树冠投下的光斑随风轻晃，地面的像素和阵位仍然固定。
	vec2 canopy = p;
	if (terrain == 2) {
		canopy.x += 2.7 * sin(1.7 * clock_seconds - p.x * 0.043 + p.y * 0.015);
	}
	float dapple = noise2(canopy * vec2(0.033, 0.057));
	// 洞窟只留漫反射，避免室外的斜向光带穿过岩顶。
	float light = 0.89 + 0.19 * dapple;
	if (terrain != 7) {
		float gap = smoothstep(0.34, 0.86, noise2(vec2(dot(p,vec2(0.023,0.014)),p.y * 0.005)));
		light = 0.66 + 0.37 * dapple + 0.39 * gap;
	}
	// 全景已按部件上色。只计算入射光和反光，避免按单个通道重映射颜色。
	vec3 color = src;
	vec3 shine = vec3(0.0);
	if (terrain == 3 && p.y >= horizon - 16.0 && p.y < horizon) {
		float water = smoothstep(0.025, 0.14, src.b - src.r);
		float glint = smoothstep(0.68, 0.94, noise2((p - vec2(clock_seconds * 9.0, 0.0)) * vec2(0.16, 0.8)));
		shine = vec3(0.30, 0.56, 0.76) * glint * water * src.g;
	}
	if (p.y < horizon) {
		if (terrain != 7) {
			shine += vec3(0.026,0.035,0.044) * (1.0 - p.y / horizon);
		}
	} else {
		// 阵位下只留柔和的明暗变化，主体和白色兵力读数不受强光斑干扰。
		// 用交界处的几行像素平滑切换光照，避免门扇和岸线中间出现水平亮度断层。
		float ground_mix = smoothstep(0.0, 8.0, p.y - horizon);
		light = mix(light, 0.94, ground_mix * (terrain == 2 ? 0.60 : 0.76));
		light *= 1.0 - 0.22 * ground_mix * smoothstep(0.1, 0.32, abs(st.x - 0.5));
		float depth = smoothstep(0.0, 175.0, p.y - horizon);
		// 远端受天光，近端稍暗偏冷，读数两侧保持干净。
		vec3 tint = mix(vec3(1.16, 1.09, 1.0), vec3(0.77, 0.83, 0.93), depth);
		if (terrain == 7) {
			color += vec3(0.018,0.014,0.016) * ground_mix;
			tint = mix(vec3(0.94, 1.07, 1.24), vec3(0.70, 0.78, 0.93), depth);
		}
		color *= mix(vec3(1.0), tint, ground_mix);
		if (cloud_strength > 0.0) {
			vec2 ground = p - vec2(span.x * 8.0, horizon);
			float shade = cloud_cover(ground / (0.92 + ground.y * 0.002), clock_seconds);
			float weight = 0.48 * cloud_strength * smoothstep(0.0, 18.0, ground.y);
			color *= cloud_light(shade, weight);
		}
	}
	vec2 edge = st - 0.5;
	albedo = color * light * (1.0 - 0.85 * dot(edge,edge));
	emission = shine;
}
