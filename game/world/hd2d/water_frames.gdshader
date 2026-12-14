shader_type canvas_item;
render_mode unshaded;

// 水面图集的八帧等宽。只换采样列，岸线、各象限的行号和地图分区均保持不动。
uniform float frame_offset = 0.0;

void vertex() {
	UV.x += frame_offset;
}
