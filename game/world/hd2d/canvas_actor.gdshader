shader_type canvas_item;
render_mode unshaded;

#include "res://game/world/hd2d/upright.gdshaderinc"
#include "res://game/world/hd2d/light_noise.gdshaderinc"
uniform float seconds;
uniform bool snap_actor;
uniform vec2 scene_origin;
instance uniform vec2 base_pixel = vec2(0.0);
instance uniform vec3 projected_pose = vec3(0.0, 0.0, 1.0);
varying vec2 screen_point;
varying float actor_y;
varying flat vec3 foot_light;

void vertex() {
	if (snap_actor) {
		#include "res://game/rendering/actor_snap.gdshaderinc"
	}
	// 过门时演员可能单独合成，始终以地图内坐标测试遮挡。
	screen_point = projected_pose.xy + VERTEX * projected_pose.z;
	// 站姿始终以原图中心定位，外加的一圈黑边不改变头脚的受光范围。
	actor_y = VERTEX.y / 16.0 + 0.5;
	// 脚底坐标对整张精灵相同，云影和遮光只在顶点采样。轮廓遮挡仍逐像素判定。
	foot_light = vec3(1.0);
	if (cloud_strength > 0.0) {
		float shade = cloud_cover(scene_origin + base_pixel, seconds) * cloud_strength;
		foot_light = mix(vec3(1.0), vec3(0.80, 0.88, 0.98), shade);
		vec2 shadow = base_pixel + ground_origin - vec2(6.0, 7.0);
		vec4 v = textureLod(relief, shadow / vec2(textureSize(relief, 0)), 0.0);
		if (v.a > 0.0 && int(round(v.r * 255.0)) != 4) foot_light *= vec3(0.87, 0.91, 0.98);
	}
}

void fragment() {
	if (COLOR.a <= 0.0) discard;
	if (cloud_strength > 0.0) {
		float top = 1.0 - smoothstep(0.0, 0.95, actor_y);
		vec3 light = mix(vec3(0.83, 0.82, 0.91), vec3(1.22, 1.06, 0.9), top);
		COLOR.rgb *= light * foot_light;
	}
	// 被近处的檐角或枝叶遮住时仍留人物剪影，避免隐藏可交谈对象。
	vec2 src;
	float line = upright_at(screen_point, ground_at(screen_point), src);
	if (line > base_pixel.y + 3.0) COLOR.a *= 0.65;
}
