class_name TouchControls
extends CanvasLayer
## 常驻于转场和游戏场景之上。每个触点只管理自己的键，动作由原有的 Input Map 采样。

const ACTIONS := [&"move_up", &"move_right", &"move_down", &"move_left", &"fc_confirm", &"fc_cancel"]
const A := 4
const B := 5
const NONE := -1
const MOUSE := -2
const BACK := -3
const DESIGN := 400.0
const PAD_RADIUS := 178.0
const KEY_RADIUS := 86.0
# 只缩小图案，按键中心、触摸半径和滑动容差仍按原尺寸计算。
const VISUAL_SCALE := 0.9

@onready var _pad: Control = $DirectionPad
@onready var _keys: Array[Control] = [
	$DirectionPad/Up, $DirectionPad/Right, $DirectionPad/Down, $DirectionPad/Left,
	$Confirm, $Cancel,
]
var _fingers: Dictionary[int, int] = {}
var _down := 0
var _pulse := 0
var _unit := 1.0


func _ready() -> void:
	visible = GameDisplay.touch_enabled
	if not visible:
		process_mode = Node.PROCESS_MODE_DISABLED
		return
	get_tree().quit_on_go_back = false
	get_window().size_changed.connect(_layout)
	get_window().focus_entered.connect(_layout)
	_layout()
	set_process(false)


func _layout() -> void:
	_clear()
	var window := get_window().size
	if window.x < 2 or window.y < 2:
		return
	var margin := Vector2i.ZERO
	if OS.has_feature("android"):
		var safe := DisplayServer.get_display_safe_area().intersection(Rect2i(Vector2i.ZERO, window))
		if safe.has_area():
			margin = safe.position.max(window - safe.end).min(window / 4)
	GameDisplay.safe_margin = margin
	var play := GameDisplay.play_area(window, margin)
	var side := float(play.position.x)
	var span := side - margin.x
	var height := float(window.y - 2 * margin.y)
	_unit = minf(span, height * 0.43) / DESIGN
	GameDisplay.touch_hud_width = maxi(256, 2 * floori(120.0 * play.size.x / play.size.y))
	var center_y := margin.y + height * 0.684
	var x := margin.x + span * 0.5
	_place(_pad, Vector2(x, center_y))
	_place($Confirm, Vector2(window.x - x, center_y) + Vector2(89, -77) * _unit)
	_place($Cancel, Vector2(window.x - x, center_y) + Vector2(-89, 77) * _unit)


func _place(node: Control, center: Vector2) -> void:
	node.scale = Vector2.ONE * (_unit * VISUAL_SCALE)
	node.position = center - node.size * 0.5 * node.scale


func _center(node: Control) -> Vector2:
	return node.position + node.size * 0.5 * node.scale


## 十字键的四个扇区可以一指连续转向。回到中心或离开按键区即停。
func _hit(point: Vector2, previous: int = NONE) -> int:
	var offset := (point - _center(_pad)) / _unit
	var radius := offset.length()
	var reach := PAD_RADIUS * (1.30 if previous >= 0 and previous < A else 1.12)
	if radius <= reach:
		if radius < PAD_RADIUS * 0.18:
			return NONE
		if absf(offset.x) > absf(offset.y):
			return 1 if offset.x > 0.0 else 3
		return 2 if offset.y > 0.0 else 0
	for button in [A, B]:
		if point.distance_to(_center(_keys[button])) <= KEY_RADIUS * 1.22 * _unit:
			return button
	return NONE


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		if event.canceled:
			_release(event.index, true)
		elif event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position)
	elif not OS.has_feature("android") and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press(MOUSE, event.position)
			else:
				_release(MOUSE)
		elif event is InputEventMouseMotion:
			_drag(MOUSE, event.position)


func _press(id: int, point: Vector2) -> void:
	var key := _hit(point)
	if key != NONE or point.distance_to(_center(_pad)) < PAD_RADIUS * _unit:
		_change(id, key)


func _drag(id: int, point: Vector2) -> void:
	if _fingers.has(id):
		var key := _hit(point, _fingers[id])
		if key != _fingers[id]:
			_change(id, key)


func _change(id: int, key: int) -> void:
	var previous := _fingers.get(id, NONE) as int
	if previous != NONE:
		_pulse &= ~(1 << previous)
	_fingers.erase(id)
	_fingers[id] = key
	# 同一帧内滑过的中间方向不应额外走一步。
	if key >= 0 and key < A:
		_pulse &= ~15
	if key != NONE:
		_pulse |= 1 << key
		set_process(true)
	_sync()


func _release(id: int, canceled := false) -> void:
	if not _fingers.has(id):
		return
	if canceled and _fingers[id] != NONE:
		_pulse &= ~(1 << _fingers[id])
	_fingers.erase(id)
	_sync()


func _sync() -> void:
	var mask := _pulse
	for key in _fingers.values():
		if key != NONE:
			if key < A:
				mask &= ~15
			mask |= 1 << key
	var changed := mask ^ _down
	_down = mask
	for i in ACTIONS.size():
		var bit := 1 << i
		if not (changed & bit):
			continue
		if mask & bit:
			Input.action_press(ACTIONS[i])
			_keys[i].modulate = Color(1.32, 1.30, 1.04)
			_keys[i].get_node("Light").show()
		else:
			Input.action_release(ACTIONS[i])
			_keys[i].modulate = Color.WHITE
			_keys[i].get_node("Light").hide()


## 主场景在本节点前更新。两次采样间已抬起的轻触仍能被采样一次。
func _process(_delta: float) -> void:
	_pulse = 0
	_sync()
	set_process(false)


func _clear() -> void:
	_fingers.clear()
	_pulse = 0
	_sync()


func _notification(what: int) -> void:
	if not is_node_ready() or not visible:
		return
	match what:
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			_clear()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_change(BACK, B)
			_release(BACK)


func _exit_tree() -> void:
	_clear()
