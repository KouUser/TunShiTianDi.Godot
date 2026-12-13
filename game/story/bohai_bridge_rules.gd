## 渤海桥（place 0x69）守桥 NPC 规则：Bank0D A83F-A862 方向判定 + 9DC6 32 tick 滑动。
##
##   GDScript 消费方引用：BohaiBridgeRules.BohaiBridgeStep，
##   或别名 const BohaiBridgeStep := BohaiBridgeRules.BohaiBridgeStep。
##   scriptedPixelOffsetX / direction / x / y / previousX / previousY / flags /
##   progressFrames / scripted / scriptedFrames / animationCounter + ScriptSnapshot()。
## - 无 out/ref 参数、无结构体返回；inner class 经全局类名引用

class_name BohaiBridgeRules
extends RefCounted

## Bank0D A83F-A862: guard actor9 fine-X and source actors0/2 fine-X.
const PLACE := 0x69
const ACTOR_SLOT := 6
const SOURCE_ACTOR := 9
const MOVEMENT_FRAMES := 32


static func horizontal_delta(guard_fine_x: int, leader_fine_x: int, second_follower_fine_x: int) -> int:
	if guard_fine_x == 6 or guard_fine_x == 8:
		return 0
	return 1 if leader_fine_x == 6 or second_follower_fine_x == 6 else -1


## 9DC6: hold logical tile/gait, draw16pixels over32ticks, then commit fine-X.
class BohaiBridgeStep extends RefCounted:
	var actor = null
	var before = null
	var delta := 0
	var ticks := 0
	var complete := false

	## 实例保持未初始化（actor==null），Tick/Cancel 空转。
	func _init(motion_actor, delta_: int) -> void:
		if motion_actor == null or not motion_actor.visible or motion_actor.moving \
				or motion_actor.scripted_pixel_offset_x != 0 or (delta_ != 1 and delta_ != -1):
			push_error("Original bridge actor must be idle and step one square.")
			return
		actor = motion_actor
		delta = delta_
		before = actor.script_snapshot()
		actor.direction = 1 if delta > 0 else 3

	func tick() -> void:
		if actor == null or complete:
			return
		ticks += 1
		actor.scripted_pixel_offset_x = delta * ((ticks + 1) / 2)
		if ticks < BohaiBridgeRules.MOVEMENT_FRAMES:
			return
		actor.x = before.x + delta
		actor.previous_x = actor.x
		actor.scripted_pixel_offset_x = 0
		actor.direction = 2
		complete = true

	func cancel() -> void:
		if actor == null or complete:
			return
		actor.x = before.x
		actor.y = before.y
		actor.previous_x = before.previous_x
		actor.previous_y = before.previous_y
		actor.direction = before.direction
		actor.flags = before.flags
		actor.progress_frames = before.progress_frames
		actor.scripted = before.scripted
		actor.scripted_frames = before.scripted_frames
		actor.animation_counter = before.animation_counter
		actor.scripted_pixel_offset_x = before.scripted_pixel_offset_x
