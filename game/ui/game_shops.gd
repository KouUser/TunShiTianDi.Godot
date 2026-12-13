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
	var windows: Array = []


class ShopWindow extends RefCounted:
	var template: int = 0
	var gold: int = 0
	var panel_ref = null
	var stock = null
	var recipient_item = null
	var sale_owner = null
	var sale_indices: Array = []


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
			if app.mode == ScreenMode.MENU:
				draw_shop_details(app, target, active)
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
	for i in range(shop.windows.size() - 1, -1, -1):  # RemoveAll(Template==0x0C)
		if shop.windows[i].template == 0x0C:
			shop.windows.remove_at(i)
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
	var stock = shop_menu(app, shop, 0x1A, entries, back, shop.stock_selection)
	if stock != null:
		stock.stock = items


static func select_shop_stock(app, shop, item) -> void:
	if not owns_shop(app, shop):
		return
	app.current_item = item.id
	if (app.state.gold & 0xFFFFFF) < (item.price & 0xFFFF):
		if app.audio_player != null:
			app.audio_player.effect(0x0C)
		show_shop_stock(app, shop, "金钱不足。")
		return
	show_shop_recipients(app, shop, item)


static func show_shop_recipients(app, shop, item, feedback = null) -> void:
	show_shop_feedback(app, feedback if feedback != null else item.name + "交给谁？")
	var entries: Array = []
	var selected: int = 0
	for member in GameMenus.field_members(app):
		var recipient = member
		if member.id == shop.recipient_id:
			selected = entries.size()
		var pick := func() -> void:
			buy_shop_item(app, shop, item, recipient)
		entries.append(MenuEntry.new(str(GameMenus.field_name(app, member)), pick))
	var back := func() -> void:
		show_shop_stock(app, shop, "请选择商品。")
	var recipients = shop_menu(app, shop, 0x0C, entries, back, selected)
	if recipients != null:
		recipients.recipient_item = item


static func buy_shop_item(app, shop, item, recipient) -> void:
	if not owns_shop(app, shop) or app.state.member_at_physical_slot(recipient.physical_slot) != recipient:
		return
	shop.recipient_id = recipient.id
	var name: String = app.database.character(recipient.id).name
	var price: int = item.price & 0xFFFF
	if (app.state.gold & 0xFFFFFF) < price:
		if app.audio_player != null:
			app.audio_player.effect(0x0C)
		show_shop_stock(app, shop, "金钱不足。")
		return
	if not recipient.add_item(item.id):
		show_shop_recipients(app, shop, item, name + "的背包已满。")
		return
	app.state.gold = ((app.state.gold & 0xFFFFFF) - price) & 0xFFFFFF
	show_shop_stock(app, shop, name + "收下了" + item.name + "。")


static func shop_question(app, shop, yes: Callable, no: Callable) -> void:
	shop_menu(app, shop, 0x02, [
		MenuEntry.new(_ui(app, "yes", "是"), yes),
		MenuEntry.new("否", no),
	], no)


static func show_shop_sellers(app, shop) -> void:
	var ask := func() -> void:
		refresh_shop_resources(app, shop)
		var entries: Array = []
		for member in GameMenus.field_members(app):
			var seller = member
			var pick := func() -> void: select_shop_seller(app, shop, seller)
			entries.append(MenuEntry.new(str(GameMenus.field_name(app, member)), pick))
		var back := func() -> void: finish_shop(app, shop, 0x048)
		shop_menu(app, shop, 0x03, entries, back)
	shop_text(app, shop, 0x04F, ask)


static func select_shop_seller(app, shop, seller) -> void:
	if not owns_shop(app, shop):
		return
	if seller.item_indices().is_empty() and seller.gear_indices().is_empty():
		if app.audio_player != null:
			app.audio_player.effect(0x0C)
		var context := RomTextContext.new()
		context.actor_id = seller.id
		var retry := func() -> void:
			show_shop_sellers(app, shop)
		shop_text(app, shop, 0x051, retry, true,
			DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY, context)
		return
	show_shop_sale_items(app, shop, seller)


static func show_shop_sale_items(app, shop, seller) -> void:
	var ask := func() -> void:
		var entries: Array = []
		var indices: Array = seller.item_indices() + seller.gear_indices()
		for index in indices:
			var chosen: int = index
			var pick := func() -> void: quote_shop_sale(app, shop, seller, chosen)
			entries.append(MenuEntry.new(FieldMenuView.entry_label(app.database, seller, index), pick))
		var back := func() -> void: finish_shop(app, shop, 0x048)
		var sale = shop_menu(app, shop, 0x06, entries, back)
		if sale != null:
			sale.sale_owner = seller
			sale.sale_indices = indices
	shop_text(app, shop, 0x050, ask)


static func quote_shop_sale(app, shop, seller, index: int) -> void:
	if not owns_shop(app, shop) or app.state.member_at_physical_slot(seller.physical_slot) != seller:
		return
	var stored: int = seller.entry_id(index)
	var id: int = OfficerLoot.inventory_id(stored)
	if id < 0x28:
		var back := func() -> void: show_shop_sale_items(app, shop, seller)
		shop_text(app, shop, 0x064, back, true,
			DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY)
		return
	var item = app.database.item(id)
	if item == null:
		push_error("Unknown source sale item " + ("%02X" % id))
		return
	var expected: int = seller.entry_raw(index)
	var quote: int = ((item.price & 0xFFFF) * 0xC0) >> 8
	app.current_item = id
	var context := RomTextContext.new()
	context.actor_id = seller.id
	context.item_id = id
	context.amount = quote
	context.price = quote
	var yes := func() -> void:
		if not owns_shop(app, shop) or app.state.member_at_physical_slot(seller.physical_slot) != seller:
			return
		#8F35 pays out, removes the exact physical slot, then D5FE/8D70.
		#The source never chooses another owner's identical item.
		if not app.state.remove_physical_item_at(seller.physical_slot, index, expected):
			return
		app.state.gold = ((app.state.gold & 0xFFFFFF) + quote) & 0xFFFFFF
		refresh_shop_resources(app, shop)
		shop_sale_again(app, shop, 0x053)
	var no := func() -> void: shop_sale_again(app, shop, 0x054)
	var ask := func() -> void: shop_question(app, shop, yes, no)
	shop_text(app, shop, 0x052, ask, true,
		DialogueWaitRules.DialogueWait.AUTOMATIC, context)


static func shop_sale_again(app, shop, id: int) -> void:
	var again := func() -> void: show_shop_sellers(app, shop)
	var done := func() -> void: finish_shop(app, shop, 0x055)
	var ask := func() -> void: shop_question(app, shop, again, done)
	shop_text(app, shop, id, ask)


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


static func draw_shop_details(app, target, window) -> void:
	var at: int = window.panel_ref.selection
	if at < 0:
		return
	var item = null
	var owner = null
	var remove := false
	if window.template == 0x1A and window.stock != null and at < window.stock.size():
		item = window.stock[at]
	elif window.recipient_item != null:
		var members := GameMenus.field_members(app)
		if at < members.size():
			item = window.recipient_item
			owner = members[at]
	elif window.sale_owner != null and at < window.sale_indices.size():
		var index: int = window.sale_indices[at]
		item = app.database.item(window.sale_owner.entry_id(index))
		remove = window.sale_owner.worn_entry(index)
		owner = window.sale_owner if remove else null
	if item == null:
		return
	var group := FieldInventoryRules.equipment_group(item.id)
	var first: String = item.name + "　" + ItemDetails.gear_power(item)
	var second := ItemDetails.weapon_effect(item)
	if group == 0:
		first = WeaponRules.item_label(item.id) + "类　" + first
	if group < 0:
		first = " ".join(ItemDetails.effects(item.id))
	elif owner != null and group == 0 and not remove and not owner.can_equip(item.id):
		second = "%s只能装备%s类武器" % [GameMenus.field_name(app, owner), WeaponRules.officer_label(owner.id)]
	elif owner != null and group < 4:
		var before := BattleLoadout.equipment_totals(app.database, owner)
		var after := BattleLoadout.equipment_totals(app.database, owner, group, 0 if remove else item.id)
		var what := "卸下后" if remove else "装备后"
		second = "%s 攻击%d(%s) 防御%d(%s)" % [what, after.x, ItemDetails.change_label(after.x - before.x),
				after.y, ItemDetails.change_label(after.y - before.y)]
	var lines := [first] if second == "" else [first, second]
	var box := Rect2i(1, 181 - 8 - lines.size() * 14, 254, 8 + lines.size() * 14)
	if box.position.y < window.panel_ref.y + window.panel_ref.height:
		lines = [first + "  " + second]
		box = Rect2i(1, 160, 254, 22)
	UiSkin.frame(target, box)
	for i in lines.size():
		var size := mini(10, 238 / maxi(1, lines[i].length()))
		UiSkin.text(target, lines[i], box.position.x + 8, box.position.y + 4 + i * 14, 238, 14,
				size, null, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)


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
		if window.template == 0x1A and window.stock != null and row < window.stock.size():
			var item = window.stock[row]
			var power := ItemDetails.gear_power(item)
			UiSkin.choice_row(target, item.name, Rect2i(panel.x + 2, y, 93 if power == "" else 53, 16),
				11, panel.visible_selection == row)
			if power != "":
				UiSkin.text(target, power, panel.x + 53, y, 40, 16, 8, UiSkin.muted,
						HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER)
			UiSkin.text(target, str(item.price & 0xFFFF), panel.x + 95, y,
				panel.width - 102, 16, 11, null, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER)
		else:
			var label: String = panel.entries[row].menu_label
			var row_width: int = panel.width - 22
			@warning_ignore("integer_division")
			var size: int = mini(11, row_width / maxi(1, label.length()))
			UiSkin.choice_row(target, label, Rect2i(panel.x + 2, y, panel.width - 4, 16),
				size, panel.visible_selection == row)


static func _ui(app, key: String, fallback: String) -> String:
	return str(GameMenus.ui(app, key, fallback))
