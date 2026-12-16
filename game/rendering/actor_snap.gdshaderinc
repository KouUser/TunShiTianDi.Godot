// 站姿用中心定位，攻击帧从左上角定位。统一在屏幕坐标中吸附中心，
// 对称取整半宽和半高，避免同一帧横移时左右边缘分别进位。
highp vec2 side = sign(VERTEX - quad_center);
VERTEX += side;
highp mat4 screen = CANVAS_MATRIX * MODEL_MATRIX;
highp mat2 basis = mat2(screen);
highp vec2 center = (screen * vec4(quad_center, 0.0, 1.0)).xy;
highp vec2 corner = basis * (VERTEX - quad_center);
highp vec2 half_size = max(floor(abs(corner) + 0.5), vec2(1.0));
highp vec2 snapped = floor(center + 0.5) + sign(corner) * half_size;
VERTEX += inverse(basis) * (snapped - center - corner);

// 卧床和倒地时旋转了 90 度，采样仍按图集原来的横纵方向。
if (abs(basis[0].y) > abs(basis[0].x)) half_size = half_size.yx;
outline_grid = vec4(side * half_size, half_size);
