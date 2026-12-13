## 新开局动画（bank0D 9587 程序化开场：黑屏→三英雄行军→结义）。
##
## - ArgumentOutOfRangeException("slot") → push_error + 返回失败数组（记录差异）。
##   且 build≥0、TicksPerStep>0（GDScript 无 `//`，`@/` 为 floor，勿混用）。

class_name OpeningRules
extends RefCounted

enum OpeningPhase { BLACK, HEROES, OATH }

const HERO_COUNT := 3
const SETUP_TICKS := 4
const STEP_COUNT := 81
const TICKS_PER_STEP := 2
const MOVEMENT_TICKS := STEP_COUNT * TICKS_PER_STEP
const HOLD_TICKS := 50
const OAM_DISPLAY_DELAY := 1
const LOADING_BLACK_TICKS := 5
const OATH_SETUP_TICKS := 5
const FIRST_HERO_FRAME := SETUP_TICKS + OAM_DISPLAY_DELAY
const HERO_END_FRAME := SETUP_TICKS + MOVEMENT_TICKS + HOLD_TICKS
const FIRST_OATH_FRAME := HERO_END_FRAME + LOADING_BLACK_TICKS
const TOTAL_FRAMES := FIRST_OATH_FRAME + OATH_SETUP_TICKS

## Procedural bank0D9587 opening. No pose list or movie is loaded.
## Source control/gait and OAM delay are verified against fresh CPU/PPU
## output in Docs/OpeningAnimation/NewGameNative.


static func phase_at(frame: int) -> int:
	if frame >= FIRST_OATH_FRAME:
		return OpeningPhase.OATH
	return OpeningPhase.HEROES if (frame >= FIRST_HERO_FRAME and frame < HERO_END_FRAME) \
		else OpeningPhase.BLACK


## Original964E +4 once per step, followed by two C8A7 builds.
## C8B3 discards the overshoot when its low7 bits reach20. Hold leaves
## the final gait unchanged; it does not run the world's idle gait.
static func gait_after_oam_build(build: int) -> int:
	if build < 0:
		return 0
	build = mini(build, MOVEMENT_TICKS - 1)
	var gait := 0
	for tick in range(build + 1):
		if tick % TICKS_PER_STEP == 0:
			gait = (gait + 4) & 255
		gait = (gait + 1) & 255
		if (gait & 127) >= 32:
			gait = (gait ^ 128) & 128
	return gait


## Screen-space sprite top-left, including source OAM Y+1.
## Slots0..2 are A8/A9/AA. The source direction bytes are not native
## directions: matching atlas frames establishes down/right/left.
static func get_pose(frame: int, slot: int) -> Array:
	if slot < 0 or slot >= HERO_COUNT:
		push_error("ArgumentOutOfRangeException: slot")
		return [false, 0, 0, 0, 0, false]
	if phase_at(frame) != OpeningPhase.HEROES:
		return [false, 0, 0, 0, 0, false]
	# The completed video frame displays the preceding source tick's
	# OAM. The final build is held until the original clear at216.
	var build: int = mini(frame - FIRST_HERO_FRAME, MOVEMENT_TICKS - 1)
	var step: int = build / TICKS_PER_STEP + 1
	var animation: int = gait_after_oam_build(build) >> 7
	var x := 0
	var y := 0
	var direction := 0
	var flip_x := false
	if slot == 0:
		x = 128
		y = 49 + step
		direction = 2
	else:
		x = (32 + step) if slot == 1 else (224 - step)
		y = 145
		direction = 1 if slot == 1 else 3
		flip_x = slot == 2
	return [true, x, y, direction, animation, flip_x]

#Oath setup uses the original static CG body. C9B8 prepares its window
#while physical CHR pages2/3 hide the border;7FFF enables pages4/5 for
#the next dialogue080 frame. The runtime owns that display handoff.
