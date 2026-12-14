// 光束和地表光在线性空间相加，再一起做曝光和颜色映射。
uniform float beam_strength = 0.0;
uniform float beam_offset = 0.0;

vec3 sunbeams(vec2 st, float aspect, float t, bool coast) {
	if (beam_strength <= 0.0) return vec3(0.0);
	float sway = sin(t * 0.39);
	float plane = (st.x - 0.5) * aspect + beam_offset * 0.21 - st.y * (0.55 + 0.026 * sway);
	plane += 0.035 * sin(t * 0.26);
	float light = beam_strength * (0.88 + 0.12 * sin(t * 0.91));
	float y = st.y;
	float x = fract(plane / 1.27 + 0.86);
	float spread = 0.69 + 0.76 * y;
	// 同一束光分成明暗不同的几股，边缘和远端逐渐消隐。
	vec4 d = (vec4(x) - vec4(0.20, 0.285, 0.65, 0.72)) / spread;
	vec4 beams = exp2(-d * d * vec4(155.0, 1450.0, 490.0, 95.0));
	float shaft = dot(beams, vec4(0.90, 0.53, 0.44, 0.52));
	float air = 1.0 - smoothstep(0.0, coast ? 0.78 : 1.0, y);
	vec3 hue = coast ? vec3(1.0, 0.87, 0.59) : vec3(1.0, 0.74, 0.37);
	return hue * light * air * shaft * (coast ? 0.115 : 0.084);
}
