class_name ItemBag
extends RefCounted

## 每种道具只占一个位置。数量省略时为一，战斗单位只复制这一部分。
var inventory: Array = []
var item_counts: Dictionary = {}


func copy_items_from(other: ItemBag) -> void:
	inventory = other.inventory.duplicate()
	item_counts = other.item_counts.duplicate()


func quantity(item: int) -> int:
	return int(item_counts.get(str(item), 1)) if inventory.has(item) else 0


func quantity_suffix(item: int) -> String:
	var count := quantity(item)
	return "×" + str(count) if count > 1 else ""


func add_consumable(item: int) -> bool:
	if item <= 0:
		return false
	if inventory.has(item):
		item_counts[str(item)] = quantity(item) + 1
	elif inventory.has(0):
		inventory[inventory.find(0)] = item
	elif inventory.size() < FieldInventoryRules.SLOT_COUNT:
		inventory.append(item)
	else:
		return false
	return true


func consume_item(item: int) -> bool:
	var index := inventory.find(item)
	if index < 0:
		return false
	remove_inventory_at(index)
	return true


func remove_inventory_at(index: int) -> int:
	if index < 0 or index >= inventory.size():
		return 0
	var item: int = inventory[index]
	var remaining := quantity(item) - 1
	if remaining > 1:
		item_counts[str(item)] = remaining
	else:
		item_counts.erase(str(item))
		if remaining == 0:
			inventory.remove_at(index)
	return item
