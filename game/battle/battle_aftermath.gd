extends RefCounted
class_name BattleAftermath


static func revives_on_defeat(character_id: int) -> bool:
	return character_id == 0xd5 or character_id >= 0xa8 and character_id < 0xae


# Ordinary generals retain their exact remaining count. Only the
# seven original protected IDs are replenished/revived after defeat.
static func soldiers_after_defeat(character_id: int, current_soldiers: int, maximum_soldiers: int) -> int:
	return maxi(0, maximum_soldiers) if revives_on_defeat(character_id) else maxi(0, current_soldiers)


static func apply_defeat_recovery(party) -> void:
	if party == null:
		push_error("ArgumentNullException: party")
		return
	for unit in party:
		if unit == null or not revives_on_defeat(unit.id):
			continue
		unit.soldiers = maxi(0, unit.max_soldiers)
		unit.zero_soldier_alive = unit.soldiers == 0
		unit.has_fled = false
