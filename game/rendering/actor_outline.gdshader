shader_type canvas_item;
render_mode unshaded;

// 轮廓已在纹理中。这里只对齐几何，不重新计算 UV 或读取邻近像素。
void vertex() {
	#include "res://game/rendering/actor_snap.gdshaderinc"
}
