class_name ShopPurchaseView
extends RefCounted
## 买卖共用商品说明、提示和确认区域，出售清单按来源分页。

const GAP := 4
const HEADER := 23
const ROW := 17
const PROMPT := 36
const DETAILS := 24
const SALE_ROWS := 7
const LINE := Color8(87, 86, 89)
const SELECTED := Color8(56, 59, 66)

var items: Array
var members: Array
var sale_title := ""
var sale_counts: Array
var sale_row := 0
var _item_id := -1
var _current: Array[int] = []
var _equipped: Array[int] = []


func _init(stock: Array, party: Array) -> void:
	items = stock
	members = party


func bounds(canvas_width: int) -> Rect2i:
	var width := mini(336, GameDisplay.hud_width(canvas_width) - 12)
	var rows := maxi(5, maxi(items.size() + 1, members.size()))
	if sale_title != "":
		rows = mini(rows, SALE_ROWS + 1)
	var height := HEADER + rows * ROW + 6 + 2 * GAP + DETAILS + PROMPT
	return Rect2i((GameDisplay.LOGICAL_WIDTH - width) >> 1, (GameDisplay.LOGICAL_HEIGHT - height) >> 1,
			width, height)


## 装备加成按实际替换后的攻防算，沿用战斗的防御上限。只在商品改变时重算。
func _compare(database, item, group: int) -> void:
	if _item_id == item.id:
		return
	_item_id = item.id
	_current.clear()
	_equipped.clear()
	var stat := 0 if group == 0 else 1
	for member in members:
		_current.append(BattleLoadout.equipment_totals(database, member)[stat])
		_equipped.append(BattleLoadout.equipment_totals(database, member, group, item.id)[stat]
				if member.can_equip(item.id) else -1)


func draw(app, target, panel: MenuPanel, template: int, stock_selection: int) -> void:
	if target is UiScene:
		target.use_section(&"Shop")
	var selling := sale_title != ""
	var choosing := template == 0x1A or template == 0x06
	var confirming := template == 0x02
	var selected := panel.selection if choosing else sale_row if selling else stock_selection
	if selected < 0 or selected >= items.size():
		return
	var item = items[selected]
	var group := FieldInventoryRules.equipment_group(item.id)
	var area := bounds(target.canvas_width)
	var split := roundi(area.size.x * 0.42)
	var height := area.size.y - DETAILS - PROMPT - 2 * GAP
	var stock := Rect2i(area.position.x, area.position.y, split, height)
	var party := Rect2i(stock.end.x + GAP, stock.position.y, area.size.x - split - GAP, height)
	var details := Rect2i(area.position.x, stock.end.y + GAP, area.size.x, DETAILS)
	var prompt := Rect2i(area.position.x, details.end.y + GAP, area.size.x, PROMPT)
	if selling:
		_draw_sale(app, target, Rect2i(stock.position, Vector2i(area.size.x, height)), selected, choosing)
	else:
		_draw_goods(target, stock, selected, app.state.gold & 0xFFFFFF, group >= 0, choosing)
		_draw_party(app, target, party, item, group, panel.selection if template == 0x0C else -1, not confirming)
	if app.mode != ScreenMode.MENU:
		return
	UiSkin.frame(target, details)
	var description := ItemDetails.equipment_description(item) if group >= 0 else ItemDetails.inventory_description(item)
	_text(target, description, details.grow_individual(-9, 0, -9, 0))
	if confirming and not selling:
		var options := Rect2i(prompt.end.x - 54, prompt.position.y, 54, prompt.size.y)
		prompt.end.x = options.position.x - GAP
		UiSkin.confirmation(target, options, 0.24, panel.entries[0].menu_label,
				panel.entries[1].menu_label, panel.selection, 14)
	var feedback := "请选择商品。"
	if panel.dialogue_backdrop != null:
		feedback = panel.dialogue_backdrop.current.replace("\n", "")
	UiSkin.frame(target, prompt)
	if confirming and selling:
		# 确认报价沿用提示框，保留上方的持有人、数量和单价。
		var options := Rect2i(prompt.end.x - 44, prompt.position.y + 3, 40, PROMPT - 6)
		target.fill(options.position.x, options.position.y + 1, 1, options.size.y - 2, LINE)
		for i in 2:
			UiSkin.choice_row(target, panel.entries[i].menu_label, FieldMenuLayout.row(options, i, 2),
					10, panel.selection == i, true)
		prompt.end.x = options.position.x
	_text(target, feedback, prompt.grow_individual(-9, 0, -9, 0))


static func sale_price(item) -> int:
	if item.id < 0x28:
		return 0
	return ((item.price & 0xFFFF) * 3) >> 2


func _draw_sale(app, target, box: Rect2i, selected: int, focused: bool) -> void:
	var header := _header(target, box)
	var personal := not members.is_empty()
	var holder := header.position.x + roundi(header.size.x * 0.55)
	var quantity := header.position.x + roundi(header.size.x * (0.77 if personal else 0.66))
	_text(target, sale_title, header, UiSkin.muted)
	if personal:
		_number(target, "持有人", header, holder, UiSkin.muted)
	_number(target, "数量", header, quantity, UiSkin.muted)
	_number(target, "单价", header, header.end.x, UiSkin.muted)
	var first := selected - selected % SALE_ROWS
	for i in range(first, mini(items.size(), first + SALE_ROWS)):
		var row := Rect2i(header.position.x, box.position.y + HEADER + ROW * (i - first), header.size.x, ROW)
		var price := sale_price(items[i])
		if i == selected:
			_mark_row(target, box, row, focused)
		var name_box := row
		if personal:
			name_box.size.x = roundi(row.size.x * 0.32)
			_number(target, GameMenus.field_name(app, members[i]), row, holder)
		_text(target, items[i].name, name_box)
		_number(target, "×" + str(sale_counts[i]), row, quantity)
		_number(target, str(price) if price > 0 else "不收购", row, row.end.x, null if price > 0 else UiSkin.muted)
	var footer := Rect2i(header.position.x, box.end.y - ROW - 5, header.size.x, ROW)
	target.fill(box.position.x + 6, footer.position.y - 1, box.size.x - 12, 1, LINE)
	_text(target, "金 " + str(app.state.gold), footer)
	if items.size() > SALE_ROWS:
		var page := floori(float(selected) / SALE_ROWS) + 1
		var total := ceili(float(items.size()) / SALE_ROWS)
		_number(target, "%d/%d" % [page, total], footer, footer.end.x, UiSkin.muted)


static func _text(target, caption: String, box: Rect2i, ink = null, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	UiSkin.text(target, caption, box.position.x, box.position.y, box.size.x, box.size.y, 10,
			ink, align, VERTICAL_ALIGNMENT_CENTER)


static func _header(target, box: Rect2i) -> Rect2i:
	UiSkin.frame(target, box)
	target.fill(box.position.x + 6, box.position.y + HEADER - 2, box.size.x - 12, 1, LINE)
	return Rect2i(box.position.x + 14, box.position.y + 1, box.size.x - 23, HEADER - 3)


static func _mark_row(target, box: Rect2i, row: Rect2i, focused: bool) -> void:
	target.fill(box.position.x + 5, row.position.y + 1, box.size.x - 10, ROW - 2, SELECTED)
	if focused:
		UiSkin.cursor(target, box.position.x + 6, row.position.y + 5)


func _draw_goods(target, box: Rect2i, selected: int, gold: int, gear: bool, focused: bool) -> void:
	var header := _header(target, box)
	_text(target, "装备" if gear else "道具", header, UiSkin.muted)
	_text(target, "价格", header, UiSkin.muted, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in items.size():
		var item = items[i]
		var row := Rect2i(header.position.x, box.position.y + HEADER + ROW * i, header.size.x, ROW)
		var price: int = item.price & 0xFFFF
		if i == selected:
			_mark_row(target, box, row, focused)
		_text(target, item.name, row)
		_text(target, str(price), row, ItemDetails.change_color(-1) if gold < price else null, HORIZONTAL_ALIGNMENT_RIGHT)
	var money := Rect2i(header.position.x, box.end.y - ROW - 5, header.size.x, ROW)
	target.fill(box.position.x + 6, money.position.y - 1, box.size.x - 12, 1, LINE)
	_text(target, "金", money, UiSkin.muted)
	_text(target, str(gold), money, null, HORIZONTAL_ALIGNMENT_RIGHT)


func _draw_party(app, target, box: Rect2i, item, group: int, recipient: int, focused: bool) -> void:
	var header := _header(target, box)
	var gear := group >= 0
	if gear:
		_compare(app.database, item, group)
	var change := header.end.x
	var after := change - (maxi(30, header.size.x >> 2) if gear else 0)
	var current := after - maxi(35, header.size.x >> 2)
	_text(target, "武将", header, UiSkin.muted)
	_number(target, ("攻击" if group == 0 else "防御") if gear else "持有", header, current, UiSkin.muted)
	_number(target, "装备后" if gear else "背包", header, after, UiSkin.muted)
	if gear:
		_number(target, "增减", header, change, UiSkin.muted)
	for i in members.size():
		var member = members[i]
		var row := Rect2i(header.position.x, box.position.y + HEADER + ROW * i, header.size.x, ROW)
		if i == recipient:
			_mark_row(target, box, row, focused)
		_text(target, GameMenus.field_name(app, member), row)
		if not gear:
			_number(target, str(member.quantity(item.id)), row, current)
			var used: int = member.inventory.size() - member.inventory.count(0)
			_number(target, "%d/%d" % [used, FieldInventoryRules.SLOT_COUNT], row, after)
			continue
		_number(target, str(_current[i]), row, current)
		if _equipped[i] < 0:
			_number(target, "无法装备", row, change, ItemDetails.change_color(-1))
			continue
		var delta := _equipped[i] - _current[i]
		_number(target, str(_equipped[i]), row, after)
		_number(target, ItemDetails.change_label(delta), row, change, ItemDetails.change_color(delta))


static func _number(target, value: String, row: Rect2i, right: int, ink = null) -> void:
	row.end.x = right
	_text(target, value, row, ink, HORIZONTAL_ALIGNMENT_RIGHT)
