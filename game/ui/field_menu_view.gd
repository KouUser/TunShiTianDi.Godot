extends RefCounted
class_name FieldMenuView


static func window(screen, art: RomArt, labels: Array,
		x: int, y: int, width: int, rows: int, selection: int = -1,
		modern_highlight: bool = false) -> void:
	UiSkin.frame(screen, Rect2i(x, y, width, rows * 16 + 14))
	for i in range(mini(rows, labels.size())):
		if selection == i and modern_highlight:
			RpgPanelStyle.focus(screen, x + 4, y + 6 + i * 16, width - 8, 16)
		var label: String = str(labels[i]) if labels[i] != null else ""
		UiSkin.choice_row(screen, label, Rect2i(x + 2, y + 7 + i * 16, width - 4, 16),
			10, selection == i and not modern_highlight)


static func entry_label(database, owner, index: int) -> String:
	var id: int = owner.entry_id(index)
	var item = database.item(OfficerLoot.inventory_id(id))
	if id == 0 or item == null:
		return ""
	if owner.worn_entry(index):
		return "*" + item.name
	if index >= OfficerInventory.SPARES:
		var count: int = owner.equipment_bag.count(id)
		return item.name + ("×" + str(count) if count > 1 else "")
	return item.name + owner.quantity_suffix(id)


static func inventory_labels(database, owner) -> Array:
	var result := []
	for index in FieldInventoryRules.SLOT_COUNT:
		result.append(entry_label(database, owner, index))
	return result


## RomDatabase database, PartyMember owner)（L42-52）：道具窗右侧攻防小面板。
static func equipment(screen, art: RomArt, database, owner) -> void:
	BattleView.draw_source_aftermath_frame(screen, 193, 17, 46, 78, 1)
	art.text(screen, database.ui("attack", "攻击"), 200, 24, Color8(248, 248, 248, 255), 32)
	art.text(screen, database.ui("defense", "防御"), 200, 56, Color8(248, 248, 248, 255), 32)
	var totals := BattleLoadout.equipment_totals(database, owner)
	number_right(screen, art, totals.x, 232, 48)
	number_right(screen, art, totals.y, 232, 80)


## int right, int y)（L54-58）：右对齐数字（8px 字宽）。
static func number_right(screen, art: RomArt, value: int, right: int, y: int) -> void:
	var number := str(maxi(0, value))
	art.number(screen, number, right - number.length() * 8, y, Color8(248, 248, 248, 255))
