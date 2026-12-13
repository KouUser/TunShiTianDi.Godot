class_name NightAmbushRules
extends RefCounted

const TransitionRulesScript := preload("res://game/rendering/transition_rules.gd")
const CAMPAIGN_FLAGS_SCRIPT := preload("res://game/story/campaign_contracts.gd").CampaignFlags

const PLACE := 0x1D
const NPC_SLOT := 5
const BATTLE := 0x1B
const VICTORY_DIALOGUE := 0x1A3
# CDDF's blocking redraw occupies31 ticks; an entry crossing the
# source NMI boundary can present one additional old frame.
const MAP_REDRAW_FRAMES := TransitionRulesScript.FIELD_REDRAW_FRAMES
const FADE_STEP_FRAMES := 5
const FIRST_BLACK_WAIT := 255
const SECOND_BLACK_WAIT := 45
const EFFECT := 2
const EFFECT_REPEATS := 3
const EFFECT_WAIT := 20
const WINDOW_PREPARATION_FRAMES := 6
const SCRIPTED_STEP_FRAMES := 32

## Bank0D AADF-AB87. Binary current soldiers occupy four bytes
## per physical slot; the shift never writes status or maximum soldiers.


static func quarter_soldiers(soldiers: int) -> int:
	return (soldiers & 0xFFFFFFFF) >> 2


static func quarter_physical_slots(state) -> void:
	for member in state.party:
		var alive: bool = state.is_alive(member)
		member.soldiers = quarter_soldiers(member.soldiers)
		member.zero_soldier_alive = alive and member.soldiers == 0
	for slot in state.vacant_slots:
		slot.march_soldiers = quarter_soldiers(slot.march_soldiers)


static func increment_city_byte(state, place: int) -> void:
	var address: int = 0x6700 + (place & 127)
	var value: int = 1 if state.flag(CAMPAIGN_FLAGS_SCRIPT.place_changed(place)) else 0
	var bit := 2
	while bit <= 0x80:
		if state.flag((address << 8) | bit):
			value |= bit
		bit <<= 1
	value = (value + 1) & 255
	state.set_flag(CAMPAIGN_FLAGS_SCRIPT.place_changed(place), (value & 1) != 0)
	bit = 2
	while bit <= 0x80:
		state.set_flag((address << 8) | bit, (value & bit) != 0)
		bit <<= 1
