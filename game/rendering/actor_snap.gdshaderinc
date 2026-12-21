// 所有姿势以局部原点为锚。对称取整半宽和半高，避免横移时左右边缘分别进位。
highp mat4 screen = CANVAS_MATRIX * MODEL_MATRIX;
highp mat2 basis = mat2(screen);
highp vec2 center = screen[3].xy;
highp vec2 corner = basis * VERTEX;
highp vec2 half_size = max(floor(abs(corner) + 0.5), vec2(1.0));
highp vec2 snapped = floor(center + 0.5) + sign(corner) * half_size;
VERTEX = inverse(basis) * (snapped - center);
