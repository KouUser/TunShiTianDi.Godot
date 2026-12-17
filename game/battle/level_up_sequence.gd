extends RefCounted
class_name LevelUpSequence

const RandomRulesScript := preload("res://game/state/random_rules.gd")

enum LevelUpStepKind { HELD_AB_WAIT = 0, MUSIC = 1, MESSAGE = 2, COMPLETE = 3, LEVEL_END = 4 }


class LevelUpStep extends RefCounted:
	var kind: int = 0  # LevelUpStepKind 标量
	var source_pc: int = 0
	var level: int = 0
	var dialogue_id: int = -1
	var music_id: int = -1
	var actor_physical: int = -1
	var actor_id: int = -1
	var tactic_id: int = 0
	var amount = null


var database: RomDatabase = null
var state: GameState = null
var learned_skill: int = 0
var draw: Callable = Callable()
var projection = null  # LevelUpRules.LevelUpProjection
var stage: int = 0
var growth_index: int = 0
var learner_index: int = 0
var physical: int = -1
var strategy_capacity: int = 0
var random_calls: int = 0
var completed_levels: int = 0
var finished: bool = false


func _init(database_, state_, draw_: Callable = Callable()) -> void:
	if database_ == null:
		push_error("ArgumentNullException: database")
	if state_ == null:
		push_error("ArgumentNullException: state")
	database = database_
	state = state_
	draw = draw_ if draw_.is_valid() else RandomRulesScript.advance


func step(kind: int, pc: int, dialogue: int = -1, actor: int = -1, amount = null):
	var member = state.member_at_physical_slot(actor) if actor >= 0 else null
	var step := LevelUpStep.new()
	step.kind = kind
	step.source_pc = pc
	step.level = state.level
	step.dialogue_id = dialogue
	step.actor_physical = actor
	step.actor_id = -1 if member == null else member.id
	step.tactic_id = learned_skill
	step.amount = amount
	return step


## 汇总本级时停在下次升级判定之前，避免提前改变下一等级的数值和乱数。
func next(stop_at_level_end := false):
	while true:
		match stage:
			0:
				if stop_at_level_end:
					return step(LevelUpStepKind.LEVEL_END, 0xB5BE)
				if state.level >= Progression.level_limit(state.campaign_cleared) \
						or not LevelUpRules.can_advance(state.level, state.experience):
					finished = true
					return step(LevelUpStepKind.COMPLETE, 0xB5BE)
				state.level += 1
				stage = 1
				return step(LevelUpStepKind.HELD_AB_WAIT, 0xB5C2)
			1:
				stage = 2
				var music = step(LevelUpStepKind.MUSIC, 0xB5C5)
				music.music_id = 0x32
				return music
			2:
				stage = 3
				return step(LevelUpStepKind.MESSAGE, 0xB5CA, 0x02A)
			3:
				projection = LevelUpRules.project(database, state, state.level)
				if projection == null:
					push_error("Level-up aborted: projection failed.")
					return null
				LevelUpRules.apply_maximums(state, projection)
				growth_index = 0
				learner_index = 0
				stage = 4
				continue
			4:
				if growth_index >= projection.growth_physical_slots.size():
					stage = 6
					continue
				physical = projection.growth_physical_slots[growth_index]
				growth_index += 1
				stage = 5
				return step(LevelUpStepKind.HELD_AB_WAIT, 0xB5FE)
			5:
				stage = 4
				return step(LevelUpStepKind.MESSAGE, 0xB601, 0x02B, physical,
						state.member_at_physical_slot(physical).maximum_soldiers)
			6:
				if learner_index >= projection.discoveries.size():
					stage = 0 if projection.discoveries.size() == 0 else 9
					if stage == 0:
						completed_levels += 1
					continue
					# → 发现耗尽后落入 Discoveries[learnerIndex] 越界崩溃。
				var discovery = projection.discoveries[learner_index]
				learner_index += 1
				physical = discovery[0]
				learned_skill = discovery[1]
				stage = 7
				return step(LevelUpStepKind.HELD_AB_WAIT, 0xB632)
			7:
				stage = 6
				return step(LevelUpStepKind.MESSAGE, 0xB635, 0x02C, physical)
			9:
				var drawn: Array = draw.call(state.random_seed)
				var random: int = drawn[0]
				state.random_seed = drawn[1]
				random_calls += 1
				# 存档的 maximumSp 是个人成长基准，队伍合计不受 255 限制。
				state.maximum_sp = min(255, state.maximum_sp + LevelUpRules.strategy_point_gain(random))
				strategy_capacity = BattleLoadout.party_strategy_capacity(database, state)
				# 没有有效军师时仍保留成长，跳过「策略点增至 0」的提示。
				if strategy_capacity == 0:
					stage = 0
					completed_levels += 1
					continue
				stage = 10
				return step(LevelUpStepKind.HELD_AB_WAIT, 0xB668)
			10:
				stage = 0
				completed_levels += 1
				return step(LevelUpStepKind.MESSAGE, 0xB66B, 0x07D, physical, strategy_capacity)
			_:
				push_error("Unknown source level-up stage.")
				return null
