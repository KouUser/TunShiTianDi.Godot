extends RefCounted
class_name YuanShangRules

const CALLER_TOKEN: int = 0xA903
const PLACE: int = 0x67
const NPC_SLOT: int = 4
const GENERAL_ID: int = 0x27
const BATTLE_ID: int = 0x17
const HOLD_FRAMES: int = 32
const RETURN_BLACK_FRAMES: int = 22
const WINDOW_PREPARATION_FRAMES: int = 6

const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags


static func is_caller(battle: int, caller: int, place: int) -> bool:
	return battle == BATTLE_ID and caller == CALLER_TOKEN and place == PLACE


static func to_nes_direction(direction: int) -> int:
	return 3 if direction == 1 else (1 if direction == 2 else (2 if direction == 3 else 0))


static func dialogue_wait(source, wait: int) -> int:
	if source != null and source.id == 0x17B and source.callbacks != null:
		for callback in source.callbacks:
			if callback.kind == 0xF9 and callback.address == CALLER_TOKEN:
				return DialogueWaitRulesScript.DialogueWait.FRESH_AB
	return wait


static func persist_victory(state) -> void:
	state.set_flag(CampaignFlags.general_available(GENERAL_ID), false)
	state.set_officer_status(OfficerStatus.Id.YUAN_SHANG, OfficerStatus.ABSENT)
	state.set_flag(0x676704, true)
