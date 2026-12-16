uniform sampler2D map_tex : source_color, filter_nearest, repeat_disable;
uniform sampler2D map_cells : filter_linear, repeat_disable;
uniform vec2 origin;
uniform vec2 cell_origin;
uniform vec2 span;
uniform float seconds;
uniform bool overworld;
// 按 HdLighting.Mood 区分室内、洞窟与露天地面。
uniform int mood;

#include "res://game/world/hd2d/light_noise.gdshaderinc"

// 与 HdScenery.Surface 的图层编号对应。
const int LEAVES = 1;
const int ROOF = 2;
const int WALL = 3;
const int BRIDGE = 4;
const int RIDGE = 5;
const int STONE = 6;
const int FURNITURE = 7;
const int CANVAS = 8;
const int PILLAR = 9;
const int RAMPART = 10;
const int HALL_PROP = 11;
const int CHEST = 12;
const int HALL_SCREEN = 15;
const int CAVERN = 2;
const int RUIN = 6;

vec3 map_color(vec2 coord) {
	vec3 source = texture(map_tex, coord).rgb;
	return linear_color(source);
}

bool water_color(vec3 c) {
	return c.b > 0.25 && c.r < 0.055 && c.g > 0.01;
}

// 沿光照方向反查岸线覆盖率。偏移以原图像素计，桥沿、坡脚和拐角共用一条软影。
float bank_shadow(vec2 st) {
	vec2 px = 1.0 / (span * 16.0);
	float shade = water_color(map_color(st - vec2(1.0, 1.0) * px)) ? 0.0 : 0.32;
	shade += water_color(map_color(st - vec2(2.0, 2.0) * px)) ? 0.0 : 0.22;
	shade += water_color(map_color(st - vec2(4.0, 3.0) * px)) ? 0.0 : 0.16;
	shade += water_color(map_color(st - vec2(5.0, 5.0) * px)) ? 0.0 : 0.12;
	shade += water_color(map_color(st - vec2(3.0, 6.0) * px)) ? 0.0 : 0.09;
	shade += water_color(map_color(st - vec2(7.0, 3.0) * px)) ? 0.0 : 0.09;
	return shade;
}

void light_surface(vec2 st, vec2 p, vec3 src, int surface, float height, out vec3 albedo, out vec3 emission) {
	bool green = src.g > 0.07 && src.r < src.g * 0.77 && src.b < 0.14 && src.g > src.b;
	bool ink = max(src.r,max(src.g,src.b)) < 0.026;
	bool interior = mood >= 1 && mood <= 4;
	bool cavern = mood == CAVERN || mood == 4;
	float light = noise2(p * vec2(0.28, 0.22));
	float dapple = noise2(p * 1.8);
	float band = p.x * 0.68 + p.y * 0.53;
	float gap = smoothstep(0.38, 0.78, noise2(vec2(band, p.y * 0.1)));
	float sun = 0.69 + 0.40 * light + 0.18 * gap + 0.07 * dapple;
	vec3 color = src;
	vec3 bloom = vec3(0.0);

	if (surface == LEAVES) {
		float crown = smoothstep(0.10,0.95,height);
		color *= mix(vec3(0.44,0.58,0.83), vec3(1.10,1.02,0.86), crown);
	} else if (surface == 0 && green && !interior) {
		// 草地的冷暖随地图坐标固定，镜头跟随时不会在同一块地上明暗跳变。
		color *= mix(vec3(0.75,0.89,1.07), vec3(1.04,1.02,0.83), light);
	}
	if (surface == ROOF) {
		color *= 1.05;
		if (src.g > 0.55) bloom = vec3(0.18,0.14,0.075) * gap;
	}
	if (surface == WALL || surface == RAMPART) {
		color *= 1.0 - 0.29 * smoothstep(0.73,1.4,height);
	}
	if (surface == RIDGE) {
		color *= mix(vec3(0.68,0.77,0.98), vec3(1.22,1.19,1.14), smoothstep(0.0,1.1,height));
	}
	if (surface == CANVAS) {
		color *= 0.69 + 0.36 * height;
	}
	if (surface == PILLAR) {
		color *= 0.78 + height * 0.21;
	}
	if (mood == RUIN && !water_color(src)) {
		// 火场留在地面的烟熏痕迹跟随地图。砖缝与炭木保持局部对比，避开活动水纹。
		float soot = smoothstep(0.28, 0.75, 0.56 * noise2(p * 0.64) + 0.34 * dapple + 0.10 * hash21(p));
		color *= mix(vec3(1.0, 0.98, 0.97), vec3(0.46, 0.43, 0.46), soot);
		if (ink && (surface == WALL || surface == FURNITURE) && hash21(p * 16.0) > 0.982) {
			// 焦梁里零星的余烬只在原像素上明灭。
			float ember = 0.5 + 0.5 * sin(seconds * 1.6 + p.x * 24.0 + p.y * 5.0);
			bloom += vec3(1.1, 0.15, 0.018) * ember * ember;
		}
	}
	if (interior) {
		// 石缝和房间外侧保持纯黑，只补亮地面与墙身。
		if (cavern && !ink) {
			float value = dot(color, vec3(0.30,0.56,0.14));
			color += vec3(0.025,0.034,0.055) * (1.0 - smoothstep(0.02,0.24,value));
			if (mood == CAVERN && surface == 0 && src.r > 0.96 && src.g > 0.09 && src.b < 0.4) {
				bloom += vec3(1.24,0.45,0.05) * (0.96 + 0.04 * sin(seconds * 4.0));
			}
			sun *= 0.88 + 0.21 * light;
		}
		if (surface == STONE || surface == HALL_SCREEN) color *= 0.76 + 0.31 * height;
	}

	// 原始水纹按地形里的水帧流动，亮斑也沿正 X 向东走。
	if (surface == 0 && water_color(src)) {
		vec2 cell = (p - cell_origin) * 2.0;
		ivec2 size = textureSize(map_cells, 0);
		if (texelFetch(map_cells, clamp(ivec2(cell), ivec2(0), size - 1), 0).r > 0.0) {
			vec2 flow = p - vec2(seconds * 0.47, 0.0);
			float ripple = noise2(flow * vec2(2.7, 13.0));
			float sky = smoothstep(0.69,0.95,ripple);
			vec3 deep = overworld ? vec3(0.022,0.127,0.275) : vec3(0.016,0.153,0.208);
			vec3 crest = overworld ? vec3(0.098,0.353,0.548) : vec3(0.089,0.461,0.452);
			color = mix(deep, crest, smoothstep(0.08,0.67,src.g) * 0.83 + ripple * 0.17);
			color *= 0.86 + 0.40 * dapple;
			bloom = vec3(0.70,0.94,1.0) * sky * (0.05 + 1.12 * gap * gap);
			if (mood == RUIN) {
				color *= vec3(0.96, 0.66, 0.64);
				bloom *= 0.30;
			}
			if (!overworld) {
				// 水纹只用明水帧，岩壁和桥下的掩码补足透明岸线以外的投影。
				float bank_mask = smoothstep(0.51, 1.0, texture(map_cells, cell / vec2(size)).r);
				float shade = max(bank_shadow(st), 0.78 * bank_mask);
				color *= mix(vec3(1.0), vec3(0.24, 0.35, 0.45), shade);
				bloom *= 1.0 - shade;
			}
		}
	}
	// 地面、树冠、屋顶共用地图坐标，走动和切换视口时云影仍落在同一地块上。
	float direct = 1.0;
	if (cloud_strength > 0.0) {
		float shade = cloud_cover(p * 16.0, seconds);
		vec3 tint = cloud_light(shade, cloud_strength);
		color *= tint;
		// 遮住直射光时，水面的闪光和瓦面的反光也随之减弱。
		direct -= 0.70 * shade * cloud_strength;
	}
	vec2 edge = st - 0.5;
	float vignette = 1.0 - 0.78 * dot(edge, edge);
	albedo = color * sun * vignette;
	// 用地图坐标固定光隙，镜头跟随时明暗不随屏幕纹理漂移。
	float air = interior ? 0.0 : (0.012 + 0.041 * gap) * pow(max(0.0, 1.0 - st.y), 2.0);
	emission = (bloom + vec3(1.0, 0.70, 0.40) * air) * direct;
}
