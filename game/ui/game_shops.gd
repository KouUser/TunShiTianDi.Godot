extends RefCounted
class_name GameShops


class ShopSession extends RefCounted:
	var owner = null
	var campaign = null
	var actors = null
	var actor = null
	var place: int = 0
	var talk_generation: int = 0
	var step: int = 0
	var has_talk: bool = false
	var completed: bool = false
	var supplies: bool = false
	var stock_selection: int = 0
	var recipient_id: int = -1
	var greeting = null
	var stock = null
	var purchase: ShopPurchaseView
	var windows: Array = []


class ShopWindow extends RefCounted:
	var template: int = 0
	var gold: int = 0
	var panel_ref = null


static func owns_shop(app, shop) -> bool:
	return shop != null and app.shop_session == shop \
		and app.state == shop.owner \
		and app.campaign == shop.campaign and app.world_actors == shop.actors \
		and app.state.place == shop.place \
		and (shop.actor == null or app.world_actors.get_actor(shop.place, shop.actor.slot) == shop.actor) \
		and (not shop.has_talk or (shop.talk_generation == app.field_talk_generation \
			and bool(GameFieldTalk.is_original_field_talk_owner(app))))


static func begin_shop(app, stock_id: int):
	cancel_shops(app)
	var session := ShopSession.new()
	session.owner = app.state
	session.campaign = app.campaign
	session.actors = app.world_actors
	session.place = app.state.place
	session.has_talk = bool(GameFieldTalk.is_original_field_talk_owner(app))
	session.talk_generation = app.field_talk_generation
	session.actor = app.field_talk_actor
	if stock_id >= 0:
		for candidate in app.database.data.shops:
			if candidate.id == stock_id:
				session.stock = candidate
				break
	app.shop_session = session
	return session


static func cancel_shops(app) -> void:
	if app.shop_session != null:
		# 菜单回调会读取商店状态，结束后释放商店保留的窗口与对话。
		app.shop_session.windows.clear()
		app.shop_session.greeting = null
	app.shop_session = null
	app.shop_actor_bounds.clear()


static func is_shop_ui_visible(app) -> bool:
	return owns_shop(app, app.shop_session) \
		and (app.mode == ScreenMode.MENU or app.mode == ScreenMode.DIALOGUE \
			or app.mode == ScreenMode.WAITING)


## _RtCall("game_shops","ApplyOriginalShopWindowBounds") 驱动）。
static func apply_shop_window_bounds(app) -> void:
	app.shop_actor_bounds.clear()
	if not is_shop_ui_visible(app):
		return
	if app.shop_session.purchase != null:
		app.shop_actor_bounds.append(app.shop_session.purchase.bounds(app.wide_canvas_width()))
	else:
		for window in app.shop_session.windows:
			app.shop_actor_bounds.append(window.panel_ref.actor_window_bounds)
	app.world_view.extra_actor_window_bounds = app.shop_actor_bounds


static func open_shop(app, id: int, supplies: bool) -> void:
	if id < 0:
		id = app.campaign.resolve_shop_index(app.state)
	var shop = begin_shop(app, id)
	if shop.stock == null:
		push_warning("No source shop for parent " + str(app.state.parent_place))
		cancel_shops(app)
		GameDialogue.pump_actions(app)
		return
	shop.supplies = supplies
	shop.greeting = app.dialogue
	if supplies:
		show_shop_services(app, shop)
	else:
		show_shop_stock(app, shop)


static func show_shop_services(app, shop) -> void:
	shop.windows.clear()
	shop.purchase = null
	app.dialogue = shop.greeting
	GameFieldTalk.remember_original_field_talk_body(app)
	shop_menu(app, shop, 0x1C, [
		MenuEntry.new(_ui(app, "buy", "购买"), func() -> void: show_shop_stock(app, shop, "请选择商品。")),
		MenuEntry.new(_ui(app, "sell", "出售"), func() -> void: show_shop_sellers(app, shop)),
	], func() -> void: finish_shop(app, shop, 0x048))


static func show_shop_feedback(app, text) -> void:
	# The list keeps input focus while the field dialogue frame displays the result.
	app.dialogue = DialoguePanel.new(text, -1, Callable(), app.text_formatter, false, Callable())
	app.dialogue.reveal_source_prefix(app.dialogue.current.length())
	GameFieldTalk.remember_original_field_talk_body(app)


static func open_shop_sale(app, id: int) -> void:
	if id < 0:
		id = app.campaign.resolve_shop_index(app.state)
	var shop = begin_shop(app, id)
	show_shop_sellers(app, shop)


static func shop_text(app, shop, id: int, completed: Callable, append: bool = true,
		wait: int = DialogueWaitRules.DialogueWait.AUTOMATIC, context = null) -> void:
	if not owns_shop(app, shop) or shop.completed:
		return
	var step: int = shop.step + 1
	shop.step = step
	var prefix := ""
	if append and app.dialogue != null:
		# Every service call here follows completion of D10D, its
		# menu, or its explicit D456. This body is fully printed.
		var previous: String = app.dialogue.current
		var rows: Array = previous.rstrip("\n").split("\n", true)
		var first: int = maxi(0, rows.size() - 3)
		prefix = "\n".join(rows.slice(first, rows.size()))
		if prefix.length() != 0:
			prefix += "\n"
	var source = app.database.dialogue(id)
	var visible: String = str(GameDialogue.format_rom_text(app, source, context if context != null else GameDialogue.create_rom_dialogue_context(app, id)))
	var layout = app.database.reference_field_layout(id, visible)
	var body_ref: Array[WeakRef] = [null]
	var next := func() -> void:
		if owns_shop(app, shop) and shop.step == step \
				and app.dialogue != null and app.dialogue == body_ref[0].get_ref():
			if completed.is_valid():
				completed.call()
	if app.menu != null:
		app.menu.retain_during_dialogue = true
		app.menu.retain_source_cursor()
	GameDialogue.say(app, prefix + (visible if layout == null else layout.text), -1, next, false, wait == DialogueWaitRules.DialogueWait.AUTOMATIC, wait)
	GameDialogue.configure_reference_field_dialogue(app, layout)
	if app.dialogue != null:
		body_ref[0] = weakref(app.dialogue)
		app.dialogue.reveal_source_prefix(prefix.length())


static func finish_shop(app, shop, id: int) -> void:
	# （GDScript 内联多行 lambda 只可作末位实参，语言限制，语义不变）。
	var done := func() -> void:
		shop.completed = true
		GameDialogue.pump_actions(app)
	var wait: int = DialogueWaitRules.DialogueWait.AUTOMATIC if shop.has_talk \
		else DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON
	shop_text(app, shop, id, done, true, wait)


static func shop_menu(app, shop, template: int, entries: Array, back: Callable,
		selection: int = 0):
	if not owns_shop(app, shop) or shop.completed:
		return null
	var step: int = shop.step + 1
	shop.step = step
	var panel_ref: Array[WeakRef] = [null]
	var guarded: Array = []
	for entry in entries:
		var captured = entry
		var guard := func() -> void:
			if owns_shop(app, shop) and shop.step == step \
					and app.menu != null and app.menu == panel_ref[0].get_ref():
				captured.selected.call()
		guarded.append(MenuEntry.new(entry.menu_label, guard))
	var previous = app.dialogue
	var back_guarded := func() -> void:
		if owns_shop(app, shop) and shop.step == step \
				and app.menu != null and app.menu == panel_ref[0].get_ref():
			if back.is_valid():
				back.call()
	GameMenus.show_menu(app, "", guarded, back_guarded)
	panel_ref[0] = weakref(app.menu)
	var panel = app.menu
	panel.selection = clampi(selection, 0, maxi(0, entries.size() - 1))
	var header = app.database.reference_menu_header(template)
	if header == null:
		push_error("Missing source shop menu " + ("%02X" % template))
		return null
	var x: int = ((128 + header[1] * 16) & 255) + 1
	var y: int = ((112 + header[0] * 16) & 255) + 1
	if template == 0x02:
		GameMenus.configure_confirmation_menu(app)
	else:
		var rows: int = mini(8, entries.size()) if template == 0x06 else entries.size()
		GameMenus.configure_menu(app, x, y, header[2] * 8 - 2, maxi(1, rows))
	panel.retain_during_dialogue = true
	panel.dialogue_backdrop = previous
	if bool(GameFieldTalk.is_original_field_talk_owner(app)):
		app.field_talk_last_menu = panel
	var window := ShopWindow.new()
	window.template = template
	window.panel_ref = panel
	for i in range(shop.windows.size() - 1, -1, -1):
		if shop.windows[i].template == template:
			shop.windows.remove_at(i)
	shop.windows.append(window)
	if shop.purchase != null:
		var purchase: ShopPurchaseView = shop.purchase
		panel.uses_wide_canvas = true
		panel.actor_window_override = func(_current) -> Rect2i: return purchase.bounds(app.wide_canvas_width())
		panel.content_draw = func(target, _painter, current: MenuPanel) -> void:
			purchase.draw(app, target, current, template, shop.stock_selection)
		return window
	var window_ref: WeakRef = weakref(window)
	panel.background_draw = func(target, painter) -> void:
		for retained in shop.windows:
			if retained == window_ref.get_ref():
				continue
			draw_shop_window(app, target, painter, retained)
		if app.mode == ScreenMode.MENU and previous != null:
			previous.draw(target, painter, app.clock)
	panel.content_draw = func(target, painter, _panel: MenuPanel) -> void:
		var active: ShopWindow = window_ref.get_ref()
		if active != null:
			draw_shop_window(app, target, painter, active)
	return window


static func refresh_shop_resources(app, shop) -> void:
	if not owns_shop(app, shop):
		return
	for i in range(shop.windows.size() - 1, -1, -1):  # RemoveAll(Template==0x18)
		if shop.windows[i].template == 0x18:
			shop.windows.remove_at(i)
	var header = app.database.reference_menu_header(0x18)
	if header == null:
		push_error("Missing source shop resource header18.")
		return
	var panel := MenuPanel.new("", [], Callable())
	panel.x = ((128 + header[1] * 16) & 255) + 1
	panel.y = ((112 + header[0] * 16) & 255) + 1
	panel.width = header[2] * 8 - 2
	panel.height = 30
	panel.show_cursor = false
	panel.fc_layout = true
	panel.source_menu = true
	var window := ShopWindow.new()
	window.template = 0x18
	window.panel_ref = panel
	window.gold = app.state.gold & 0xFFFFFF
	shop.windows.append(window)


static func show_shop_stock(app, shop, feedback = null) -> void:
	if not owns_shop(app, shop):
		return
	shop.windows.clear()
	if feedback != null:
		show_shop_feedback(app, feedback)
	refresh_shop_resources(app, shop)
	var entries: Array = []
	var items: Array = []
	for id in shop.stock.item_ids:
		var item = app.database.item(id)
		if item == null:
			continue
		var captured = item
		items.append(item)
		var row: int = entries.size()
		var choose := func() -> void:
			shop.stock_selection = row
			select_shop_stock(app, shop, captured)
		entries.append(MenuEntry.new(item.name, choose))
	var back := func() -> void:
		if shop.supplies:
			show_shop_services(app, shop)
		else:
			finish_shop(app, shop, 0x048)
	shop.purchase = ShopPurchaseView.new(items, GameMenus.field_members(app))
	shop_menu(app, shop, 0x1A, entries, back, shop.stock_selection)


static func select_shop_stock(app, shop, item) -> void:
	if not owns_shop(app, shop):
		return
	app.current_item = item.id
	if (app.state.gold & 0xFFFFFF) < (item.price & 0xFFFF):
		if app.audio_player != null:
			app.audio_player.effect(0x0C)
		show_shop_stock(app, shop, "金钱不足。")
		return
	if FieldInventoryRules.equipment_group(item.id) < 0:
		show_shop_recipients(app, shop, item)
		return
	# 购买和穿戴分成两步。确认前不扣钱，买完不选人也能保存在大背包。
	var amount: int = app.state.equipment_bag.count(item.id)
	show_shop_feedback(app, "大背包已有%d件，花%d金买入？" % [amount, item.price & 0xFFFF])
	shop_question(app, shop, buy_shop_item.bind(app, shop, item, null),
			show_shop_stock.bind(app, shop, "请选择商品。"))


static func show_shop_recipients(app, shop, item, feedback = null) -> void:
	var gear := FieldInventoryRules.equipment_group(item.id) >= 0
	var prompt: String = "已入大背包，选择武将装备或取消。" if gear else item.name + "交给谁？"
	show_shop_feedback(app, feedback if feedback != null else prompt)
	var entries: Array = []
	var selected: int = 0
	for member in shop.purchase.members:
		if member.id == shop.recipient_id:
			selected = entries.size()
		var pick := equip_purchase.bind(app, shop, item, member) if gear else buy_shop_item.bind(app, shop, item, member)
		entries.append(MenuEntry.new(str(GameMenus.field_name(app, member)), pick))
	var back := show_shop_stock.bind(app, shop, item.name + "已留在大背包。" if gear else "请选择商品。")
	shop_menu(app, shop, 0x0C, entries, back, selected)


static func buy_shop_item(app, shop, item, recipient) -> void:
	if not owns_shop(app, shop):
		return
	var gear := FieldInventoryRules.equipment_group(item.id) >= 0
	if not gear and (recipient == null or app.state.member_at_physical_slot(recipient.physical_slot) != recipient):
		return
	var price: int = item.price & 0xFFFF
	if (app.state.gold & 0xFFFFFF) < price:
		if app.audio_player != null:
			app.audio_player.effect(0x0C)
		show_shop_stock(app, shop, "金钱不足。")
		return
	if gear:
		app.state.give_item(item.id)
		app.state.gold -= price
		show_shop_recipients(app, shop, item)
		return
	shop.recipient_id = recipient.id
	var name: String = app.database.character(recipient.id).name
	if not recipient.add_item(item.id):
		show_shop_recipients(app, shop, item, name + "的道具已满。")
		return
	app.state.gold -= price
	show_shop_stock(app, shop, name + "收下了" + item.name + "。")


static func equip_purchase(app, shop, item, recipient) -> void:
	if not owns_shop(app, shop) or app.state.member_at_physical_slot(recipient.physical_slot) != recipient:
		return
	shop.recipient_id = recipient.id
	var name: String = app.database.character(recipient.id).name
	var at: int = app.state.equipment_bag.rfind(item.id)
	if at < 0:
		show_shop_stock(app, shop, "大背包中没有这件装备。")
	elif not recipient.toggle_equipment(OfficerInventory.SPARES + at):
		show_shop_recipients(app, shop, item, name + "无法装备，请换人或取消。")
	else:
		if recipient.id == app.state.strategist_id:
			app.recalculate_strategy_capacity()
		show_shop_stock(app, shop, name + "装备了" + item.name + "。")


static func shop_question(app, shop, yes: Callable, no: Callable) -> void:
	shop_menu(app, shop, 0x02, [
		MenuEntry.new(_ui(app, "yes", "是"), yes),
		MenuEntry.new("否", no),
	], no)


static func show_shop_sellers(app, shop, feedback: String = "", selection: int = 0) -> void:
	shop.windows.clear()
	shop.purchase = null
	show_shop_feedback(app, feedback if feedback != "" else "出售道具还是装备？")
	var back := show_shop_services.bind(app, shop) if shop.supplies else finish_shop.bind(app, shop, 0x048)
	shop_menu(app, shop, 0x1C, [
		MenuEntry.new("道具", _show_sale_list.bind(app, shop, false)),
		MenuEntry.new("装备", _show_sale_list.bind(app, shop, true)),
	], back, selection)


static func select_shop_seller(app, shop, seller) -> void:
	show_shop_sale_items(app, shop, seller)


static func show_shop_sale_items(app, shop, seller, selection: int = -1, feedback: String = "") -> void:
	_show_sale_list(app, shop, seller == null, selection, feedback, seller)


## 装备只列全队备用品。道具按持有人分行，同名道具也只扣所选武将的一件。
static func _show_sale_list(app, shop, gear: bool, selection: int = -1, feedback: String = "", seller = null) -> void:
	if not owns_shop(app, shop):
		return
	var entries := []
	var view := ShopPurchaseView.new([], [])
	view.sale_title = "装备" if gear else "道具"
	if gear:
		var quantities := {}
		for id in app.state.equipment_bag:
			quantities[id] = quantities.get(id, 0) + 1
		for id in quantities:
			var item = app.database.item(id)
			if item == null:
				continue
			view.items.append(item)
			view.sale_counts.append(quantities[id])
			entries.append(MenuEntry.new(item.name, quote_shop_sale.bind(app, shop, null, id)))
	else:
		for member in GameMenus.field_members(app):
			for at in member.item_indices():
				var item = app.database.item(member.entry_id(at))
				if item == null:
					continue
				if selection < 0 and member == seller:
					selection = entries.size()
				view.items.append(item)
				view.sale_counts.append(member.quantity(item.id))
				view.members.append(member)
				entries.append(MenuEntry.new(item.name, quote_shop_sale.bind(app, shop, member, at)))
	if entries.is_empty():
		show_shop_sellers(app, shop, feedback + "没有可出售的%s。" % view.sale_title, int(gear))
		return
	shop.windows.clear()
	shop.purchase = view
	var back := show_shop_sellers.bind(app, shop, "", int(gear))
	show_shop_feedback(app, feedback if feedback != "" else "请选择出售的%s。" % view.sale_title)
	shop_menu(app, shop, 0x06, entries, back, selection)


static func quote_shop_sale(app, shop, seller, index: int) -> void:
	if not owns_shop(app, shop) or shop.purchase == null or shop.purchase.sale_title == "":
		return
	var gear := seller == null
	var row: int = app.menu.selection
	var item = shop.purchase.items[row]
	var id: int = item.id
	if gear:
		if index != id or not app.state.equipment_bag.has(id):
			show_shop_sale_items(app, shop, seller, row)
			return
	elif shop.purchase.members[row] != seller or index < 0 or index >= OfficerInventory.WORN \
			or app.state.member_at_physical_slot(seller.physical_slot) != seller or seller.entry_id(index) != id:
		show_shop_sale_items(app, shop, seller, row)
		return
	var quote := ShopPurchaseView.sale_price(item)
	if quote <= 0:
		show_shop_sale_items(app, shop, seller, row, "店家不收购" + item.name + "。")
		return
	app.current_item = id
	shop.purchase.sale_row = row
	var yes := func() -> void:
		var sold := false
		if gear:
			sold = app.state.take_spare(id)
		elif app.state.member_at_physical_slot(seller.physical_slot) == seller:
			sold = app.state.remove_physical_item_at(seller.physical_slot, index, id)
		if not sold:
			show_shop_sale_items(app, shop, seller, row, "物品已变动，请重新选择。")
			return
		app.state.gold = mini(0xFFFFFF, app.state.gold + quote)
		show_shop_sale_items(app, shop, seller, row, "售出%s，获得%d金。" % [item.name, quote])
	show_shop_feedback(app, "以%d金卖出一件%s？" % [quote, item.name])
	shop_question(app, shop, yes, show_shop_sale_items.bind(app, shop, seller, row))


static func open_food_shop(app) -> void:
	show_food_stock(app, begin_shop(app, -1))


static func show_food_stock(app, shop, feedback = null) -> void:
	if feedback != null:
		show_shop_feedback(app, feedback)
	refresh_shop_resources(app, shop)
	var entries: Array = []
	for selection in 3:
		var chosen: int = selection
		var cost: int = CampaignRuntime.food_cost(selection)
		var amount: int = CampaignRuntime.food_amount(selection)
		entries.append(MenuEntry.new(str(amount) + _ui(app, "food", "粮") + "/" + str(cost) + _ui(app, "gold", "金"),
			func() -> void: buy_shop_food(app, shop, chosen)))
	shop_menu(app, shop, 0x19, entries, func() -> void: finish_shop(app, shop, 0x048),
		shop.stock_selection)


static func buy_shop_food(app, shop, selection: int) -> void:
	if not owns_shop(app, shop):
		return
	shop.stock_selection = selection
	var cost: int = CampaignRuntime.food_cost(selection)
	var amount: int = CampaignRuntime.food_amount(selection)
	if (app.state.gold & 0xFFFFFF) < cost:
		if app.audio_player != null:
			app.audio_player.effect(0x0C)
		show_food_stock(app, shop, "金钱不足。")
		return
	app.state.gold = ((app.state.gold & 0xFFFFFF) - cost) & 0xFFFFFF
	app.state.food = ((app.state.food & 0xFFFFFF) + amount) & 0xFFFFFF
	show_food_stock(app, shop, "已买入" + str(amount) + "兵粮。")


static func draw_shop_window(app, target, painter, window) -> void:
	if target is UiScene:
		target.use_section(&"Shop")
	var panel = window.panel_ref
	if window.template == 0x02:
		GameMenus.draw_reference_confirmation(app, target, panel, panel.visible_selection)
		return
	UiSkin.frame(target, Rect2i(panel.x, panel.y, panel.width, panel.height))
	if window.template == 0x18:
		var width: int = panel.width - 24
		UiSkin.text(target, "金", panel.x + 7, panel.y, 11, panel.height, 10,
			UiSkin.muted, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
		UiSkin.text(target, str(window.gold), panel.x + 18, panel.y, width, panel.height, 10,
			null, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER)
		return
	var first: int = (panel.selection >> 3) * 8 if window.template == 0x06 else 0
	var last: int = mini(first + 8, panel.entries.size()) if window.template == 0x06 else panel.entries.size()
	for row in range(first, last):
		var y: int = panel.y + 7 + (row - first) * 16
		var label: String = panel.entries[row].menu_label
		var row_width: int = panel.width - 22
		@warning_ignore("integer_division")
		var size: int = mini(11, row_width / maxi(1, label.length()))
		UiSkin.choice_row(target, label, Rect2i(panel.x + 2, y, panel.width - 4, 16),
			size, panel.visible_selection == row)


static func _ui(app, key: String, fallback: String) -> String:
	return str(GameMenus.ui(app, key, fallback))
