class_name OfficerInventory
extends ItemBag

## 0..7 保留为道具事件索引，穿戴栏和备用装备只在菜单中映射为后续编号。
const WORN := FieldInventoryRules.SLOT_COUNT
const SLOTS := [&"weapon", &"armor", &"helmet", &"shield", &"accessory"]
const SPARES := WORN + 5

var id: int = 0  # 在队武将与战斗单位共用，空槽不继承原主的编号。
var weapon: int = 0
var armor: int = 0
var helmet: int = 0
var shield: int = 0
var accessory: int = 0:
	set(value):
		var old := accessory
		accessory = value
		if old != value:
			_accessory_changed(old)
var equipment_bag: Array = []
var _invalid_record := false


func _accessory_changed(_old: int) -> void:
	pass


func is_equipped(item: int) -> bool:
	return item != 0 and (weapon == item or armor == item or helmet == item or shield == item or accessory == item)


func holds(item: int) -> bool:
	return inventory.has(item) or equipment_bag.has(item) or is_equipped(item)


func add_item(item: int) -> bool:
	if FieldInventoryRules.equipment_group(item) >= 0:
		equipment_bag.append(item)
		return true
	return add_consumable(item)


func item_indices() -> Array:
	var indices := []
	for i in inventory.size():
		if inventory[i] != 0:
			indices.append(i)
	return indices


func worn_indices() -> Array:
	var indices := []
	for group in SLOTS.size():
		if get(SLOTS[group]) != 0:
			indices.append(WORN + group)
	return indices


## 商店与剧情要能找到身上的装备，备用栏只统计未穿戴的实物。
func gear_indices() -> Array:
	return worn_indices() + spare_indices()


func spare_indices() -> Array:
	var indices := []
	var seen := {}
	for i in equipment_bag.size():
		var item: int = equipment_bag[i]
		if not seen.has(item):
			seen[item] = true
			indices.append(SPARES + i)
	return indices


func entry_id(index: int) -> int:
	if index < 0:
		return 0
	if index < WORN:
		return inventory[index] if index < inventory.size() else 0
	if index < SPARES:
		return get(SLOTS[index - WORN])
	return equipment_bag[index - SPARES] if index - SPARES < equipment_bag.size() else 0


func worn_entry(index: int) -> bool:
	return index >= WORN and index < SPARES


func entry_raw(index: int) -> int:
	var item := entry_id(index)
	return item | 128 if worn_entry(index) and item > 0 and item < 128 else item


## 剧情检查区分随身物品和带穿戴标记的装备，仍按原始编号匹配。
func find_raw_entry(raw: int) -> int:
	if raw <= 0:
		return -1
	var index := inventory.find(raw)
	if index >= 0:
		return index
	for gear in gear_indices():
		if entry_raw(gear) == raw:
			return gear
	return -1


func take_entry(index: int) -> int:
	var item := entry_id(index)
	if item == 0:
		return 0
	if index < WORN:
		return remove_inventory_at(index)
	if worn_entry(index):
		set(SLOTS[index - WORN], 0)
	else:
		equipment_bag.remove_at(index - SPARES)
	return item


func can_equip(item: int) -> bool:
	var group := FieldInventoryRules.equipment_group(item)
	if group != 0:
		return group > 0
	var required := WeaponRules.for_officer(id)
	return required == 0 or required == WeaponRules.family(item)


func toggle_equipment(index: int) -> bool:
	var group := FieldInventoryRules.equipment_group(entry_id(index))
	if group < 0 or index < WORN:
		return false
	# 卸下始终允许。换装必须在取出备用品前判定，拒绝时保留数量、顺序和穿戴。
	if not worn_entry(index) and not can_equip(entry_id(index)):
		return false
	var item := take_entry(index)
	if worn_entry(index):
		equipment_bag.append(item)
	else:
		var old: int = get(SLOTS[group])
		if old != 0:
			equipment_bag.append(old)
		set(SLOTS[group], item)
	return true


func unequip_all() -> void:
	for group in SLOTS.size():
		if get(SLOTS[group]) != 0:
			toggle_equipment(WORN + group)


func copy_from(other: OfficerInventory) -> void:
	copy_items_from(other)
	equipment_bag = other.equipment_bag.duplicate()
	for slot in SLOTS:
		set(slot, other.get(slot))


func valid_inventory() -> bool:
	if _invalid_record or inventory.size() > WORN:
		return false
	for group in SLOTS.size():
		var item: int = get(SLOTS[group])
		if item != 0 and FieldInventoryRules.equipment_group(item) != group:
			return false
	for item in equipment_bag:
		if FieldInventoryRules.equipment_group(item) < 0:
			return false
	for item in inventory:
		if item <= 0 or FieldInventoryRules.equipment_group(item) >= 0 or inventory.count(item) != 1:
			return false
	for key in item_counts:
		if not inventory.has(int(key)) or item_counts[key] < 2:
			return false
	return true


func bag_data() -> Dictionary:
	var data := {"inventory": inventory.duplicate(), "itemCounts": item_counts.duplicate(),
			"equipmentBag": equipment_bag.duplicate()}
	for slot in SLOTS:
		data[String(slot)] = get(slot)
	return data


func read_bag(data: Dictionary) -> void:
	for slot in SLOTS:
		set(slot, int(data.get(String(slot), 0)))
	var stored = data.get("inventory", [])
	if stored == null:
		stored = []
	if not stored is Array or not data.get("equipmentBag", []) is Array or not data.get("itemCounts", {}) is Dictionary:
		# 类型错误的记录无法安全迁移，让 valid_inventory 拒绝，避免被当作空背包覆盖。
		_invalid_record = true
		return
	if data.has("equipmentBag"):
		for item in stored:
			inventory.append(int(item) if item != null else 0)
		for item in data["equipmentBag"]:
			equipment_bag.append(int(item) if item != null else 0)
		var counts = data.get("itemCounts", {})
		for key in counts:
			item_counts[str(key)] = int(counts[key]) if counts[key] != null else 0
		return
	# 旧档已穿装备在背包里也有一份。每个部位只抵扣一次，多余同名装备仍保留。
	var worn := [weapon, armor, helmet, shield, accessory]
	for raw in stored:
		if raw == null:
			continue
		var item := OfficerLoot.inventory_id(int(raw))
		if item == 0:
			continue
		if worn.has(item):
			worn.erase(item)
		elif not add_item(item):
			# 损坏的超长存档交给校验拒绝，禁止静默丢弃。
			_invalid_record = true
