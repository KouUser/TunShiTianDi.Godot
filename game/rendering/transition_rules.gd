class_name TransitionRules
extends RefCounted
## 定义逐帧演出时序和遇敌擦除图案。图案按世界坐标每八行重复。

const ENCOUNTER_FRAMES: int = 62
const ENCOUNTER_LOAD_AT_FRAME: int = 62
const ENCOUNTER_WIPE_START_FRAME: int = 30
const ENCOUNTER_PERMANENT_BLACK_FRAME: int = 57
const ENCOUNTER_SOUND_ID: int = 0x0F
const ENCOUNTER_BACKGROUND_COLOR_NES_INDEX: int = 0x0F
const BATTLE_REVEAL_FRAMES_PER_STEP: int = 10
const BATTLE_REVEAL_FRAMES: int = 40
const FIELD_REDRAW_FRAMES: int = 31
const BATTLE_RETURN_BLACK_FRAMES: int = 21
const STORY_BLACK_FRAMES: int = 18
const WIPE_MASKS: Array = [0xE7, 0xE7, 0xC3, 0xC3, 0x81, 0x81, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

## Original bank0D 98E7-996D, reached by ordinary random/fixed battle entry 9B75.
## PPUMASK is committed at vblank. The first captured frame is already
## visible, so the first two presented frames retain the full world.
static func encounter_rendering_enabled(frame: int) -> bool:
	if frame < 0 or frame >= ENCOUNTER_FRAMES:
		return false
	if frame <= 1:
		return true
	if frame < ENCOUNTER_WIPE_START_FRAME:
		return (frame & 1) != 0
	return frame >= 32 and (frame & 1) == 0

static func encounter_shows_actors(frame: int) -> bool:
	return frame < ENCOUNTER_WIPE_START_FRAME and encounter_rendering_enabled(frame)

static func encounter_completed_wipe_stages(frame: int) -> int:
	if frame < 31:
		return 0
	@warning_ignore("integer_division")
	return mini(16, (frame - 29) / 2)

static func encounter_stage_mask(stage: int) -> int:
	if stage < 0 or stage >= WIPE_MASKS.size():
		push_error("ArgumentOutOfRangeException: stage")
		return 0
	return WIPE_MASKS[stage]

## 990A-9969 processes one pattern row per stage, ANDing BOTH bitplanes
## of all 128 patterns in 1800..1FFF. A second pass clears rows 0..7.
static func encounter_pattern_row_keep_mask(frame: int, pattern_row: int) -> int:
	var mask: int = 255
	for stage in range(encounter_completed_wipe_stages(frame)):
		if (stage & 7) == (pattern_row & 7):
			mask &= WIPE_MASKS[stage]
	return mask

## At a settled encounter the source tile origin is aligned to 8px; pass pixel
## coordinates relative to that origin. Wider world views repeat exactly the
## same 8px rule. Pattern IDs below 80 are not modified by the original CHR wipe.
static func encounter_keeps_background_pixel(frame: int, pixel_x: int, pixel_y: int, affected_by_chr_wipe: bool = true) -> bool:
	if not encounter_rendering_enabled(frame):
		return false
	if frame < ENCOUNTER_WIPE_START_FRAME or not affected_by_chr_wipe:
		return true
	return (encounter_pattern_row_keep_mask(frame, pixel_y & 7) & (0x80 >> (pixel_x & 7))) != 0

## Original bank0E A38D/A398 jumps directly to 9B85, bypassing 98E7.
static func skip_encounter_for_continuation(completed_battle_id: int, next_battle_id: int) -> bool:
	return (completed_battle_id == 0x46 and next_battle_id == 0x47) \
		or (completed_battle_id == 0x4D and next_battle_id == 0x36)

## Fixed C51A/C53A-C590: restore the source palette each stage, subtract
## 30/20/10/00, use 0F when negative. The caller maps the returned NES index
## through its source palette; never RGB lerp.
static func fade_in_palette_index(source_index: int, presented_frame: int, frames_per_step: int = BATTLE_REVEAL_FRAMES_PER_STEP, affected: bool = true) -> int:
	if frames_per_step <= 0:
		push_error("ArgumentOutOfRangeException: framesPerStep")
		return palette_index_after_subtract(source_index, 0x30, affected)
	@warning_ignore("integer_division")
	var step: int = maxi(0, mini(3, presented_frame / frames_per_step))
	return palette_index_after_subtract(source_index, 0x30 - step * 0x10, affected)

## Fixed C522 uses the same loop with 10/20/30/40.
static func fade_out_palette_index(source_index: int, presented_frame: int, frames_per_step: int, affected: bool = true) -> int:
	if frames_per_step <= 0:
		push_error("ArgumentOutOfRangeException: framesPerStep")
		return palette_index_after_subtract(source_index, 0x10, affected)
	@warning_ignore("integer_division")
	var step: int = maxi(0, mini(3, presented_frame / frames_per_step))
	return palette_index_after_subtract(source_index, 0x10 + step * 0x10, affected)

static func palette_index_after_subtract(source_index: int, subtraction: int, affected: bool = true) -> int:
	var source: int = source_index & 63
	if not affected:
		return source
	var result: int = source - subtraction
	return 0x0F if result < 0 else result

## Original A5 bit=1 preserves a group of four colors.
static func palette_entry_affected(entry: int, preserved_groups: int) -> bool:
	return (preserved_groups & (1 << ((entry & 31) >> 2))) == 0
