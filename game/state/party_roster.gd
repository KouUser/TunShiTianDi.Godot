class_name PartyRoster
extends RefCounted

## 队伍操作直接修改传入的存档对象，不维护第二份名单。
const CAPACITY := RosterRules.PARTY_CAPACITY


static func has_room(team: GameState) -> bool:
	return team.party.size() < CAPACITY or team.reserve.size() < RosterRules.RESERVE_CAPACITY


static func first_vacancy(team: GameState) -> int:
	# 沿用最小空槽编号，不能按离队先后取 vacant_slots 首项。
	for slot in CAPACITY:
		if team.member_at_physical_slot(slot) == null:
			return slot
	return -1


## 返回 [是否成功, 是否直接进入编成所]。已拥有的武将重复加入不改变队伍。
static func recruit(team: GameState, id: int, maximum: int) -> Array:
	if team.owns_character(id):
		return [true, false]
	var slot := first_vacancy(team)
	if slot >= 0 and team.formation.size() < CAPACITY:
		var soldiers := maxi(1, maximum)
		return [occupy_slot(team, id, slot, soldiers, soldiers), false]
	if team.reserve.size() >= RosterRules.RESERVE_CAPACITY:
		return [false, false]
	team.reserve.append(id)
	team.set_officer_status(id, OfficerStatus.ALLIED)
	return [true, true]


## 整队只改变出场顺序，装备和道具保留在各自的物理槽位。
static func reorder(team: GameState, slots: Array) -> bool:
	if slots.size() != team.party.size():
		return false
	var order := []
	for slot in slots:
		var officer = team.member_at_physical_slot(slot)
		if officer == null or order.has(officer.id):
			return false
		order.append(officer.id)
	if order != team.formation:
		team.clear_map_formation()
		team.formation.assign(order)
	return true


## 剧情可先撤出队列，再单独处理背包和离队。普通寄存走 store_member。
static func remove_from_order(team: GameState, id: int) -> bool:
	if not team.formation.has(id):
		return false
	team.formation.erase(id)
	team.clear_map_formation()
	return true


static func active_party(team: GameState) -> Array:
	var tables = deployment_tables(team)
	if tables == null:
		return []
	var result: Array = []
	for slot in PartyDeploymentRules.battle_physical_slots(tables[0], tables[1]):
		result.append(team.member_at_physical_slot(slot))
	return result


static func map_party_ids(team: GameState) -> Array:
	var tables = deployment_tables(team)
	if tables == null:
		return []
	var slots: Array = PartyDeploymentRules.map_physical_slots(tables[0], tables[1])
	var ids: Array = []
	for i in range(slots.size()):
		ids.append(team.member_at_physical_slot(slots[i]).id)
	return ids


static func deployment_tables(team: GameState):
	var order: Array = []
	var statuses: Array = []
	for i in range(CAPACITY):
		order.append(0xFF)
		statuses.append(0)
	for member in team.party:
		if member.physical_slot < 0 or member.physical_slot >= CAPACITY:
			push_error("Deployment requires a valid physical party slot.")
			return null
		if not team.is_alive(member):
			continue
		if member.id == team.strategist_id:
			statuses[member.physical_slot] = PartyDeploymentRules.STRATEGIST_ALIVE_STATUS
		else:
			statuses[member.physical_slot] = PartyDeploymentRules.NORMAL_ALIVE_STATUS
	for i in range(min(team.formation.size(), CAPACITY)):
		var placed = team.member(team.formation[i])
		order[i] = placed.physical_slot if placed != null else 0xFF
	return [order, statuses]


static func initialize_vacant_slots(team: GameState) -> void:
	for member in team.party:
		member.join_equipment_bag(team.equipment_bag)
	team.vacant_slots = []
	for slot in range(CAPACITY):
		if team.member_at_physical_slot(slot) == null:
			var vacant := GameState.VacantPartySlot.new()
			vacant.join_equipment_bag(team.equipment_bag)
			vacant.physical_slot = slot
			team.vacant_slots.append(vacant)


## 名器只发一次。补发时优先保留原有装备。
static func equip_signature_weapon(
		team: GameState, member: GameState.PartyMember, keep_equipped: bool = false) -> void:
	var weapon := OfficerLoot.recruit_weapon(member.id)
	if weapon == 0 or team.issued_weapons.has(weapon) or not member.can_equip(weapon):
		return
	team.issued_weapons.append(weapon)
	if member.weapon == weapon or team.party.any(func(other): return other.is_equipped(weapon)):
		return
	# 旧档已穿戴的同系武器继续生效，首次补发的名器放备用栏。
	if keep_equipped and member.weapon != 0:
		if not team.equipment_bag.has(weapon):
			team.equipment_bag.append(weapon)
		return
	team.take_spare(weapon)
	if member.weapon != 0:
		team.equipment_bag.append(member.weapon)
	member.weapon = weapon


static func occupy_slot(team: GameState, id: int, slot: int, maximum: int, soldiers: int) -> bool:
	var storage = null
	for candidate in team.vacant_slots:
		if candidate.physical_slot == slot:
			storage = candidate
			break
	if storage == null:
		return false
	var member := GameState.PartyMember.new()
	member.id = id
	member.physical_slot = slot
	member.maximum_soldiers = maximum
	member.soldiers = soldiers
	member.join_equipment_bag(team.equipment_bag)
	member.copy_from(storage)
	member.stash_incompatible_weapon()
	# 楼桑村的宋氏兄弟入伍时各带一件基础兵器，不覆盖原队列位置留下的装备。
	if id in [0x0A, 0x0B] and member.weapon == 0 \
			and not team.flag(OfficerStatus.key(id, OfficerStatus.ALLIED)):
		member.weapon = 0x108 # 宋仁、宋勇的小人均使用短剑动作。
	equip_signature_weapon(team, member)
	storage.leave_equipment_bag()
	team.vacant_slots.erase(storage)
	team.party.append(member)
	team.formation.append(id)
	team.clear_map_formation()
	team.set_officer_status(id, OfficerStatus.ALLIED)
	return true


static func detach_physical_slot(team: GameState, slot: int, unequip: bool) -> bool:
	var member = team.member_at_physical_slot(slot)
	if member == null:
		return false
	var storage := GameState.VacantPartySlot.new()
	storage.physical_slot = slot
	storage.join_equipment_bag(team.equipment_bag)
	storage.copy_from(member)
	# 剧情离队时收起随身名器，归队装回。编成所已提前卸下全套，保留在共享背包。
	if storage.weapon != 0 and storage.weapon == OfficerLoot.recruit_weapon(member.id):
		team.issued_weapons.erase(storage.weapon)
		storage.weapon = 0
	storage.march_soldiers = member.soldiers
	if unequip:
		storage.unequip_all()
	member.inventory.clear()
	member.item_counts.clear()
	member.leave_equipment_bag()
	team.vacant_slots.append(storage)
	team.party.erase(member)
	team.formation.erase(member.id)
	team.clear_map_formation()
	if team.strategist_id == member.id:
		team.strategist_id = -1
		team.strategy_capacity = 0
		team.sp = 0
	return true


static func detach_story_member(team: GameState, id: int, unequip: bool) -> bool:
	if team.is_in_reserve(id):
		team.reserve.erase(id)
		return true
	var member = team.member(id)
	return member != null and detach_physical_slot(team, member.physical_slot, unequip)


## 界面预览与实际寄存共用拒绝原因。确认前队伍可能变化，需要再次检查。
static func storage_refusal(team: GameState, id: int) -> int:
	var alive: int = 0
	for candidate in team.party:
		if team.is_alive(candidate):
			alive += 1
	var full: bool = team.reserve.size() >= RosterRules.RESERVE_CAPACITY
	return RosterRules.store_refusal_dialogue(id, alive, full)


static func store_member(team: GameState, id: int) -> Array:
	var member = team.member(id)
	var refusal_dialogue := storage_refusal(team, id)
	if member == null or refusal_dialogue >= 0:
		return [false, refusal_dialogue]
	var status := OfficerStatus.ALLIED if team.is_alive(member) else OfficerStatus.FALLEN_RESERVE
	# 编成所只接收武将，连本人名器也入大背包，保留已发放记录防止重新生成。
	member.unequip_all()
	team.reserve.append(id)
	team.set_officer_status(id, status)
	return [detach_physical_slot(team, member.physical_slot, false), refusal_dialogue]


static func withdraw_member(
		team: GameState, reserve_index: int, maximum_soldiers: int, database: RomDatabase) -> bool:
	if reserve_index < 0 or reserve_index >= team.reserve.size() or team.party.size() >= CAPACITY:
		return false
	var id: int = team.reserve[reserve_index]
	var stored_status := team.general_state(id, null)
	var slot := first_vacancy(team)
	var soldiers := RosterRules.withdrawn_soldiers(stored_status, maximum_soldiers)
	if slot < 0 or not occupy_slot(team, id, slot, maximum_soldiers, soldiers):
		return false
	team.reserve.remove_at(reserve_index)
	team.member(id).equip_best(database)
	return true


static func dismiss_reserve(team: GameState, index: int) -> Array:
	var refusal_dialogue: int = -1
	if index < 0 or index >= team.reserve.size():
		return [false, refusal_dialogue]
	var id: int = team.reserve[index]
	refusal_dialogue = RosterRules.dismiss_refusal_dialogue(id)
	if refusal_dialogue >= 0:
		return [false, refusal_dialogue]
	team.reserve.remove_at(index)
	team.set_officer_status(id, OfficerStatus.RECRUITABLE)
	return [true, refusal_dialogue]


static func validate_roster_storage(team: GameState) -> bool:
	if team.party.size() > CAPACITY or team.vacant_slots == null \
			or team.reserve == null or team.reserve.size() > RosterRules.RESERVE_CAPACITY:
		push_error("Invalid roster capacity.")
		return false
	var slots := {}
	var all_ids := {}
	for member in team.party:
		if not _available_slot(slots, member.physical_slot) or all_ids.has(member.id):
			push_error("Invalid physical party slot.")
			return false
		slots[member.physical_slot] = true
		all_ids[member.id] = true
	for slot in team.vacant_slots:
		if not _available_slot(slots, slot.physical_slot) or not slot.valid_inventory():
			push_error("Invalid vacant-slot inventory.")
			return false
		slots[slot.physical_slot] = true
	if slots.size() != CAPACITY:
		push_error("A physical slot is missing.")
		return false
	for id in team.reserve:
		if id <= 0 or id >= 0xD9 or all_ids.has(id):
			push_error("Invalid reserve identity.")
			return false
		all_ids[id] = true
	if team.formation.size() != team.party.size() \
			or _distinct_count(team.formation) != team.formation.size():
		push_error("Formation must contain each deployed member exactly once.")
		return false
	return true


static func _available_slot(used: Dictionary, slot: int) -> bool:
	return slot >= 0 and slot < CAPACITY and not used.has(slot)


static func _distinct_count(values: Array) -> int:
	var seen := {}
	for value in values:
		seen[value] = true
	return seen.size()
