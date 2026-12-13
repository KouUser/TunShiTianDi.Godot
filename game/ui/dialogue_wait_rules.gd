## 对话推进等待（Fixed D442/D44C 读 fresh F5；D456 读 held F7）。
##
##   DialogueWaitRules.DialogueWait.Legacy 或扁平 DialogueWaitRules.Legacy。
## - 位掩码 FieldMask=0xCF（去掉 A/B? 保留 Up|Down|Select|Start|B|A 组合）与
##   ABMask=0xC0 原样照抄；无 int 除法/取负。
## - 无 out/ref、无集合。

class_name DialogueWaitRules
extends RefCounted

enum DialogueWait {
	LEGACY,
	FRESH_FIELD_BUTTON,
	FRESH_AB,
	HELD_AB_WITH_DELAY,
	AUTOMATIC,
}

## Fixed D442/D44C read fresh F5; D456 reads held F7.
## Internal FD pages use D456 even when the caller's last page is automatic.
const FIELD_MASK := 0xCF
const AB_MASK := 0xC0
const CONFIRMATION_FRAMES := 10
const CONFIRMATION_EFFECT := 0x0A


static func accepts(wait: int, last_page: bool, held: int, fresh: int) -> bool:
	if wait == DialogueWait.LEGACY:
		return (held & AB_MASK) != 0
	if not last_page or wait == DialogueWait.HELD_AB_WITH_DELAY:
		return (held & AB_MASK) != 0
	if wait == DialogueWait.FRESH_FIELD_BUTTON:
		return (fresh & FIELD_MASK) != 0
	if wait == DialogueWait.FRESH_AB:
		return (fresh & AB_MASK) != 0
	return false


static func delays(wait: int, last_page: bool) -> bool:
	return wait != DialogueWait.LEGACY \
		and ((not last_page) or wait == DialogueWait.HELD_AB_WITH_DELAY)
