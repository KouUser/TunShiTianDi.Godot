// 以格为单位。xy 是王座或房间中心，zw 是房间有效范围的宽高。
const int HOME = 1;
const int COURT = 3;
uniform vec4 interior_frame;

float wall_edge(vec2 p, vec2 offset, vec2 extent) {
	vec4 texel = texture(relief, (floor(p) + 0.5 + offset) / extent);
	return float(int(round(texel.r * 255.0)) == STONE);
}

// 只有柱脚下方的青砖出现一段微弱的金色倒影。按真实的柱身轮廓反查，地毯不反光。
vec3 pillar_glint(vec2 st, vec2 cell, vec2 extent) {
	float gap = fract(cell.y);
	vec2 rise = vec2(0.0, 2.0 * gap);
	vec4 reflected = texture(relief, (cell - rise) / extent);
	if (int(round(reflected.r * 255.0)) != PILLAR || reflected.a > 0.125) return vec3(0.0);
	float fade = 1.0 - smoothstep(0.04, 0.95, gap);
	vec2 uv = st - rise / span;
	vec2 dx = vec2(0.09 / span.x, 0.0);
	vec3 metal = 0.5 * map_color(uv) + 0.25 * (map_color(uv - dx) + map_color(uv + dx));
	return vec3(1.0, 0.80, 0.54) * metal * (0.074 * fade);
}

void interior_light(vec2 st, vec2 p, vec2 cell, vec2 extent, int kind, float h, vec3 source,
		inout vec3 lighting, inout vec3 glow) {
	vec2 local = p - interior_frame.xy;
	vec2 size = interior_frame.zw;
	bool hall = mood == COURT;
	bool floor_tile = kind == 0;
	bool stone = kind == STONE || kind == HALL_SCREEN;
	// 贴墙处压暗，采样只查相邻墙砖。黑色虚空、墙体和物件本身不接地面明暗。
	if (floor_tile) {
		vec2 f = fract(cell) - 0.5;
		vec2 edge = smoothstep(vec2(0.03), vec2(0.54), abs(f));
		float wall = max(edge.x * wall_edge(cell, vec2(sign(f.x), 0.0), extent),
			edge.y * wall_edge(cell, vec2(0.0, sign(f.y)), extent));
		lighting *= 1.0 - 0.39 * wall;
	}
	if (stone) {
		// 墙顶留亮边，朝向地面的砖脚沉入冷色阴影。
		float top = smoothstep(0.47, 0.94, h);
		lighting *= mix(vec3(0.41, 0.49, 0.62), vec3(0.84, 0.90, 1.02), top);
	}
	if (hall) {
		float aisle = 1.0 - smoothstep(1.6, 6.7, abs(local.x));
		float throne = exp2(-dot(local * local, vec2(0.046, 0.069)));
		vec3 ambient = mix(vec3(0.40, 0.52, 0.77), vec3(0.91, 0.83, 0.84), aisle);
		lighting *= ambient + vec3(0.50, 0.43, 0.28) * throne;
		if (kind == PILLAR) {
			float rim = 1.0 - smoothstep(0.03, 0.27, abs(fract(cell.x) - 0.31));
			lighting *= vec3(1.87, 1.40, 0.85) * mix(0.83, 1.47, rim);
			glow += vec3(0.18, 0.082, 0.017) * rim * smoothstep(0.12, 0.55, source.r);
		}
		if (floor_tile && source.b > source.r && source.g > source.r) {
			glow += pillar_glint(st, cell, extent);
		}
	} else {
		vec2 center = local * 2.0 / size;
		float falloff = smoothstep(0.13, 1.24, dot(center, center));
		lighting *= mix(vec3(1.08, 1.0, 0.99), vec3(0.52, 0.60, 0.81), falloff);
		if (kind == FURNITURE) lighting *= 0.87 + 0.87 * h;
	}
}
