## 原版 ROM 音频事件映射（纯静态规则 + Effect 编号表）；调用方拥有事件时序与播放。
##
##   FieldEscapeAnimation=0x13 —— 保留该空洞，不做连续化）。跨文件引用形态
##   SoundRules.SoundCue.MenuMove。
## - Math.Max/Math.Min(int) → GDScript 全局 max/min（整数语义一致，sanguowai_tactics.gd 先例）。
## - int[] tracks = {...} → const Array（只读使用）。
## - state.Flag(CampaignFlags.StoryBit(0x1D))：CampaignFlags 为 CampaignContracts 内部类

class_name SoundRules
extends RefCounted

## Verified original queue IDs. Values12/14 have no verified game caller.
enum SoundCue {
	ALLIED_ATTACK = 0x00,
	ALLIED_CRITICAL_ATTACK = 0x01,
	ENEMY_ATTACK = 0x02,
	ENEMY_CRITICAL_ATTACK = 0x03,
	TACTIC_SUCCEEDED = 0x04,
	# $AD26 branches on actor side:05 is emitted when an allied target dies.
	UNIT_DEFEATED = 0x05,
	TACTIC_FAILED = 0x06,
	TEXT_GLYPH = 0x07,
	RECORD_SAVED = 0x08,
	MENU_MOVE = 0x09,
	CONFIRM = 0x0A,
	REVIVE = 0x0B,
	PURCHASE_OR_SALE = 0x0C,
	BLOCKED_MOVEMENT = 0x0D,
	HAZARD_STEP = 0x0E,
	ENCOUNTER_TRANSITION = 0x0F,
	DOOR_TRANSITION = 0x10,
	TREASURE_OPENED = 0x11,
	FIELD_ESCAPE_ANIMATION = 0x13,
}

const TITLE_MUSIC: int = 0x22
const RECORD_MENU_MUSIC: int = 0x20
const VICTORY_MUSIC: int = 0x2F
const DEFEAT_MUSIC: int = 0x30
const INN_MUSIC: int = 0x31
const LEVEL_UP_MUSIC: int = 0x32
const ENDING_MUSIC: int = 0x2D
const BLOCKED_MOVEMENT_REPEAT_FRAMES: int = 16
const TEXT_GLYPH_INTERVAL_FRAMES: int = 2

# $BF62 category 表（WorldMusicRaw 末路使用）。
const _WORLD_TRACKS: Array = [0x27, 0x2B, 0x2E, 0x2C, 0x2A, 0x29, 0x29]


static func effect(cue: int) -> int:
	return cue


static func canonical_effect(id: int) -> int:
	if id >= 0x15 and id <= 0x1F:
		id -= 0x10
	return id if id >= 0 and id <= 0x14 else -1


static func attack(actor_side: int, critical: bool) -> int:
	# $AC73-$AC83: ally7A=0 ->00/01, enemy7A=1 ->02/03.
	return (0 if actor_side == 0 else 2) + (1 if critical else 0)


static func tactic_result(succeeded: bool) -> int:
	return 0x04 if succeeded else 0x06


static func unit_defeated(target_side: int) -> int:
	return 0x05 if target_side == 0 else -1


static func should_play_blocked_movement(frame: int) -> bool:
	# $F33A-$F342 limits the bump sound to the global16-frame boundary.
	return (frame & 15) == 0


static func should_play_text_glyph(frame: int) -> bool:
	# $DC5C-$DC60 emits07 on every second frame while glyphs appear.
	return (frame & 1) == 0


static func world_music_raw(place: int, category: int, story_phase: int, special_story_music: bool) -> int:
	# $BF62: original $6553&04 (StoryBit1D), then place7F,
	# category table; late world track uses $6010 story phase, not encounter chapter.
	if special_story_music:
		return 0x21
	if place == 0x7F:
		return 0x20
	if category == 0 and story_phase >= 6:
		return 0x28
	return _WORLD_TRACKS[max(0, min(6, category))]


static func world_music(state: GameState, category: int) -> int:
	if state == null:
		push_error("ArgumentNullException: state")
		return -1
	return world_music_raw(state.place, category, state.story_phase,
		state.flag(CampaignContracts.CampaignFlags.story_bit(0x1D)))
