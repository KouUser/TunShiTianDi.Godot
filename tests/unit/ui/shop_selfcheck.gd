# 运行：Godot --headless --path <proj> -s res://tests/unit/ui/shop_selfcheck.gd
#
# partyTrail/textFormatter/RomArt=真件；兄弟批已落地模块（game_dialogue/
# game_menus/game_field_talk/game_field_tactics/game_transitions/game_officer_
# sheet(本批)）经 FakeApp._RtCall 的 load 路径命中真身；game_field_overview
# GameApplication.gd RTB2 区块。
#
# 断言面（任务书强制项）：
# 1. 商店列表条目数 == json（Data.shops itemIds）数；买一件后 gold 与背包槽
#    位变化精确到 int（(gold-(price&0xFFFF))&0xFFFFFF / inventory[empty]=id）。
# 2. 粮店：FoodCost/FoodAmount 精确差值（&0xFFFFFF 环绕）。
# 3. 编队：NewGame formation==[0xA8,0xA9,0xAA]、MapFormationId==Scatter、
#    显示序=MenuOrder∩(deployed|KnowsFormation)、Selection=当前阵槽位、
#    强制多阵场景验证槽位偏移；geometry 17/17/78/(n+1)/2。
# 4. 名册：主菜单 4 条目与 RosterKey/Label 对位；240 人 reserve 全 30 页
#    逐行标签=OfficerName(name,dead)（dead=GeneralState==0xE0）；翻页回绕。
# 5. 武将表：ShowOfficerSheet→Statistics 态；Confirm/Down/Up/Cancel 位行为；
#    左右循环切换精确到 reserve 环序；back 回调回名册页+Selection。
extends "res://tests/unit/self_check.gd"

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const GameStateScript := preload("res://game/state/game_state.gd")
const CampaignRuntimeScript := preload("res://game/story/campaign_runtime.gd")
const RomArtScript := preload("res://game/rendering/rom_art.gd")
const RomTextFormatterScript := preload("res://game/ui/rom_text_formatter.gd")
const PartyTrailScript := preload("res://game/state/party_trail.gd")
const NostalgicUiScript := preload("res://game/ui/ui_skin.gd")
const ShopsMod := preload("res://game/ui/game_shops.gd")
const FormationMod := preload("res://game/battle/game_formation.gd")
const RosterMod := preload("res://game/ui/game_roster.gd")
const SheetMod := preload("res://game/ui/game_officer_sheet.gd")

var _finished := false


func _guard_quit() -> void:
	if not _finished:
		printerr("SMOKE RTB2 ABORTED (mid-script runtime error)")
		quit(1)


class FakeAudio extends RefCounted:
	var effect_calls: Array = []
	func effect(id: int) -> void:
		effect_calls.append(id)


# 菜单和对话的回调会引用宿主。由场景树统一释放，避免循环持有整份数据库。
class FakeApp extends Node:
	var mode: int = 0
	var database = null
	var art = null
	var text_formatter = null
	var campaign = null
	var world_actors = null
	var party_trail = null
	var world_view = null
	var audio_player = null
	var state = null
	var menu = null
	var dialogue = null
	var battle = null
	var battle_controller = null
	var opening_oath_scene: bool = false
	var speaker_id: int = -1
	var current_item: int = 0
	var clock: float = 0.0
	var repeat_at: float = 0.0
	var field_overview_menu = null
	var CONFIRM_BUTTON: int = 0x80
	var CANCEL_BUTTON: int = 0x40
	var START_BUTTON: int = 0x10
	var story_queue: Array = []
	var unhandled_callbacks: Dictionary = {}
	var wait_remaining: float = 0.0
	var wait_interrupt: int = 0
	var wait_complete: int = 0
	var story_actions_completed: Callable = Callable()
	var field_dialogue_wait: int = 0
	var field_dialogue_delay_frames: int = 0
	var field_dialogue_delay_accumulator: float = 0.0
	var field_prompt_ticks: int = 0
	var field_prompt_accumulator: float = 0.0
	var field_talk_phase: int = 0
	var field_talk_owner = null
	var field_talk_campaign = null
	var field_talk_actors = null
	var field_talk_actor = null
	var field_talk_caller = null
	var field_talk_last_menu = null
	var field_talk_caller_retained: bool = false
	var field_talk_body = null
	var field_talk_actions = null
	var field_talk_key_completed: Callable = Callable()
	var field_talk_redraw_completed: Callable = Callable()
	var field_talk_generation: int = 0
	var field_talk_pending: int = 0
	var field_talk_place: int = 0
	var field_talk_body_key_completed: Callable = Callable()
	var field_talk_body_key_delay: int = 0
	var field_talk_body_key_accumulator: float = 0.0
	var field_talk_body_wait: int = 0
	var field_talk_body_deadline: int = 0
	var field_talk_body_late_completed: Callable = Callable()
	var field_talk_transferred = null
	var text_speed_raw: int = 2
	var held_dialogue_buttons: int = 0
	var fresh_dialogue_buttons: int = 0
	var frame_elapsed: float = 1.0 / 60.0
	# ── RTB2 分部字段（GameApplication.gd RTB2 区块同表）──
	var shop_session = null
	var shop_actor_bounds: Array = []
	var roster_completed = null
	var roster_operation: int = 0
	var roster_main_menu = null
	var statistics_officer: int = 0
	var statistics_reserve: bool = false
	var statistics_back: Callable = Callable()
	var return_to_world_calls: int = 0
	func return_to_world() -> void:
		return_to_world_calls += 1
	func reset_world_visuals(_initial_formation: bool = false) -> void:
		pass
	func wide_canvas_width() -> int:
		return 256  # 本体桥替身（真身经 game_transitions，依赖渲染面字段）
	func recalculate_strategy_capacity() -> void:
		GameProgression.recalculate_strategy_capacity(self)
	func complete_roster_officer() -> void:
		GameRoster.complete_roster_officer(self)


func _make_app(db) -> FakeApp:
	var app := FakeApp.new()
	root.add_child(app)
	app.database = db
	app.state = GameStateScript.new_game(true)
	app.campaign = CampaignRuntimeScript.new(db)
	app.art = RomArtScript.new(db)
	app.text_formatter = RomTextFormatterScript.new(db)
	app.party_trail = PartyTrailScript.new()
	app.audio_player = FakeAudio.new()
	return app


func _check_shop_footer(app: FakeApp, description: String, message: String) -> void:
	var screen := PixelScreen.new()
	screen.rasterize = false
	app.menu.draw(screen, app.art)
	var detail_y := -1
	var prompt_y := -1
	for cmd in screen.commands:
		if cmd.text == description:
			detail_y = cmd.y
		if cmd.text.contains(message):
			prompt_y = cmd.y
	_ok(detail_y >= 0 and prompt_y > detail_y, description + " 在提示「" + message + "」上方")


func _check_city_pills(db) -> void:
	var app := _make_app(db)
	# 道具店共用室内地图，按柜台坐标和进门前的城镇查货单。
	app.state.place = 1
	app.state.x = 120
	var recipient = app.state.party[0]
	var expected := {"冀州": 0x38, "长沙": 0x38, "汝南": 0x38,
			"南阳": 0x71, "成都": 0x71, "建业": 0x71}
	var bought := 0
	for place in db.data.places:
		if place.category not in [5, 6]:
			continue
		app.state.returns.back().place = place.id
		var stock_id: int = app.campaign.resolve_shop_index(app.state)
		if stock_id <= 0:
			continue
		ShopsMod.open_shop(app, -1, true)
		app.menu.entries[0].selected.call()
		var stock: Array = app.shop_session.stock.item_ids
		var pills := stock.filter(func(id): return id in [0x35, 0x36, 0x37, 0x38, 0x71])
		var wanted: int = expected.get(place.name, 0)
		_ok(pills == ([wanted] if wanted else []), "%s道具店限售丹药 %s" % [place.name, pills])
		if wanted and stock.has(wanted):
			var row := stock.find(wanted)
			var count: int = recipient.quantity(wanted)
			app.state.gold = 1000 if wanted == 0x38 else 1500
			app.menu.entries[row].selected.call()
			app.menu.entries[0].selected.call()
			_ok(app.state.gold == 0 and recipient.quantity(wanted) == count + 1
					and app.menu.selection == row, place.name + "购买扣款、入包并返回原商品")
			bought += 1
		ShopsMod.cancel_shops(app)
		app.menu = null
	_ok(bought == expected.size(), "六城道具店均能买到对应的丹药")


func _check_purchases(db) -> void:
	var app := _make_app(db)
	app.state.gold = 5000
	var recipient = app.state.member(0xA9)
	var old_armor: int = recipient.armor
	ShopsMod.open_shop(app, 4, false)
	var armor = app.shop_session.purchase.items[3]
	var description := ItemDetails.equipment_description(armor)
	app.menu.selection = 3
	_check_shop_footer(app, description, "请选择商品")
	app.menu.entries[3].selected.call()
	_check_shop_footer(app, description, "大背包已有")
	app.menu.entries[1].selected.call()
	_ok(app.state.gold == 5000 and app.state.equipment_bag.is_empty(), "取消购买不扣款不入袋")
	app.menu.entries[3].selected.call()
	var buy: Callable = app.menu.entries[0].selected
	buy.call()
	buy.call()
	_check_shop_footer(app, description, "已入大背包")
	_ok(app.state.gold == 5000 - armor.price and recipient.armor == old_armor
			and app.state.equipment_bag == [armor.id], "购买只收一次款，无需指定持有人")
	app.menu.entries[1].selected.call()
	_ok(recipient.armor == armor.id and app.state.equipment_bag == [old_armor]
			and app.menu.selection == 3, "立即穿戴，旧甲回到大背包并返回原商品")
	for i in 2:
		app.menu.entries[3].selected.call()
		app.menu.entries[0].selected.call()
		app.menu.back.call()
	_ok(app.state.equipment_bag.count(armor.id) == 2 and app.state.gold == 5000 - 3 * armor.price,
		"取消穿戴保留新装备，不重复扣款")
	ShopsMod.open_shop(app, 5, true)
	app.menu.entries[0].selected.call()
	var medicine = app.shop_session.purchase.items[0]
	_check_shop_footer(app, ItemDetails.inventory_description(medicine), "请选择商品")
	app.menu.entries[0].selected.call()
	app.menu.entries[1].selected.call()
	_ok(recipient.quantity(medicine.id) == 1 and app.menu.entries[0].menu_label == medicine.name,
		"道具入包后直接回到商品列表")
	# 从商品退回服务选择，出售只列全队备用，按原价四分之三逐件结算。
	app.menu.back.call()
	app.menu.entries[1].selected.call()
	var options := []
	for entry in app.menu.entries:
		options.append(entry.menu_label)
	_ok(app.dialogue.current == "出售道具还是装备？" and options == ["道具", "装备"],
			"出售分类「%s」%s" % [app.dialogue.current, options])
	app.menu.entries[1].selected.call()
	_ok(app.menu.entries.size() == 2 and app.shop_session.purchase.sale_title == "装备"
			and app.shop_session.purchase.sale_counts == [1, 2], "装备栏含备用防具，已穿戴同款不计入可售数量")
	var before_sale: int = app.state.gold
	app.menu.selection = 1
	app.menu.entries[1].selected.call()
	_check_shop_footer(app, description, "卖出一件")
	app.menu.back.call()
	_ok(app.state.gold == before_sale and app.state.equipment_bag.count(armor.id) == 2, "取消报价保留库存")
	app.menu.entries[1].selected.call()
	var sell: Callable = app.menu.entries[0].selected
	sell.call()
	sell.call()
	_ok(app.state.gold == before_sale + ((armor.price * 3) >> 2) and app.state.equipment_bag.count(armor.id) == 1
			and recipient.armor == armor.id, "售卖一次只扣一件，重复回调无效，身上同款保留")
	app.menu.back.call()
	_ok(app.menu.selection == 1, "从装备清单返回仍选中装备")
	app.state.party[0].add_item(medicine.id)
	recipient.add_item(medicine.id)
	recipient.add_item(0x1D)
	app.menu.entries[0].selected.call()
	_ok(app.menu.entries.size() == 3 and app.shop_session.purchase.sale_counts == [1, 2, 1]
			and app.shop_session.purchase.members == [app.state.party[0], recipient, recipient],
			"直接列出道具，同款按持有人分行")
	var cash: int = app.state.gold
	app.menu.selection = 2
	app.menu.entries[2].selected.call()
	_ok(app.state.gold == cash and recipient.quantity(0x1D) == 1 and app.menu.entries.size() == 3, "剧情物品受保护")
	app.menu.selection = 1
	app.menu.entries[1].selected.call()
	app.menu.entries[0].selected.call()
	_ok(recipient.quantity(medicine.id) == 1 and app.state.party[0].quantity(medicine.id) == 1
			and app.state.gold == cash + ((medicine.price * 3) >> 2), "道具只扣所选武将一件")
	app.menu.back.call()
	app.state.equipment_bag.clear()
	app.menu.entries[1].selected.call()
	_ok(app.dialogue.current == "没有可出售的装备。" and app.menu.selection == 1, "没有备用装备时简短提示并保留选择")
	ShopsMod.cancel_shops(app)
	app.menu = null


func _initialize() -> void:
	call_deferred("_guard_quit")
	var db = RomDatabaseScript.load_data()
	if db == null:
		printerr("FATAL: RomDatabase.Load() null")
		quit(1)
		return
	var shops_table: Array = db.data.shops
	print("── RTB2 selfcheck ── database ok, shops=", shops_table.size())

	# ═══ 1) 编队：NewGame 基线 ═══
	var app := _make_app(db)
	_ok(app.state.formation == [0xA8, 0xA9, 0xAA],
		"formation NewGame == [0xA8,0xA9,0xAA] got=" + str(app.state.formation))
	_ok(app.state.map_formation_id == FormationRules.FormationId.SCATTER,
		"MapFormationId default == Scatter")
	app.state.strategist_id = 0xA8
	FormationMod.show_field_formations(app)
	var base_expected: Array = []
	for id in FormationRules.MENU_ORDER:
		if id == FormationRules.FormationId.SCATTER \
				or SanguowaiTactics.knows_formation(app.state.strategist_id, app.state.level, id):
			base_expected.append(id)
	var got_labels: Array = []
	for entry in app.menu.entries:
		got_labels.append(entry.menu_label)
	_ok(got_labels == base_expected.map(func(i): return FormationRules.name(i)),
		"formation base display-order == MenuOrder filtered, n=" + str(got_labels.size()))
	_ok(app.menu.x == 17 and app.menu.y == 17 and app.menu.width == 78,
		"formation geometry 17/17/78")
	@warning_ignore("integer_division")
	_ok(app.menu.visible_rows == (base_expected.size() + 1) / 2, "formation VisibleRows==(n+1)/2")
	_ok(app.menu.selection == base_expected.find(FormationRules.FormationId.SCATTER),
		"formation base Selection == Scatter slot")
	# present_field_skills 直连：面板接线（columns/wrap + 绘制闭包就绪）；
	# 行数据经 GameFormation.skill_row 直测（与 entries 同一循环追加，顺序同构）。
	_ok(app.field_overview_menu == app.menu and app.menu.columns == 2 \
			and app.menu.wrap_selection == false and app.menu.content_draw is Callable,
			"formation panel wired: columns=2, wrap=false, content_draw set")
	var base_rows: Array = []
	for id in base_expected:
		base_rows.append(GameFormation.skill_row(app, id, id == app.state.map_formation_id))
	_ok(base_rows == [[FormationRules.cost(FormationRules.FormationId.SCATTER), true]],
			"formation skill rows == [[Cost(Scatter),true]]")

	# ═══ 2) 编队：强制多阵场景（当前阵不在首槽）═══
	# HasValidMapFormation 要求 mapFormationSlots=5 个互异且 ⊆ formation 的
	# 成员 id → 扩编到 5 人（NewGame 默认 3 人无法承载有效阵）。
	var extra_ids: Array = []
	for ch in db.data.characters:
		if extra_ids.size() >= 2:
			break
		var cid: int = ch.id
		if cid != 0xA8 and cid != 0xA9 and cid != 0xAA \
				and not app.state.formation.has(cid) and not app.state.party.any(
					func(m): return m.id == cid):
			extra_ids.append(cid)
	if extra_ids.size() == 2:
		for extra_idx in 2:
			var extra_m = GameStateScript.PartyMember.new()
			extra_m.id = extra_ids[extra_idx]
			extra_m.soldiers = 100
			extra_m.maximum_soldiers = 100
			extra_m.physical_slot = 3 + extra_idx
			extra_m.inventory = []
			app.state.party.append(extra_m)
			app.state.formation.append(extra_ids[extra_idx])
	var forced = null
	for candidate in [0xA8, 0xA9, 0xAA, 0x01, 0x02]:
		for lvl in [50, 40, 30, 25, 20, 15, 10, 7, 5, 3, 2]:
			for fid in FormationRules.MENU_ORDER:
				if fid == FormationRules.FormationId.SCATTER or not FormationRules.can_carry(fid) \
						or not FormationRules.is_known(fid):
					continue
				if not SanguowaiTactics.knows_formation(candidate, lvl, fid):
					continue
				var preview: Array = []
				for probe in FormationRules.MENU_ORDER:
					if probe == fid or SanguowaiTactics.knows_formation(candidate, lvl, probe):
						preview.append(probe)
				if preview.size() >= 2 and preview.find(fid) >= 1:
					forced = [candidate, lvl, fid]
			if forced != null:
				break
		if forced != null:
			break
	if forced == null:
		_ok(false, "formation forced-scenario candidate found")
	else:
		app.state.strategist_id = forced[0]
		app.state.level = forced[1]
		app.state.map_formation = forced[2]
		app.state.map_formation_roster = app.state.formation.duplicate()
		app.state._map_formation_slots = app.state.formation.duplicate()
		_ok(app.state.map_formation_id == forced[2],
			"formation forced MapFormationId valid got=" + str(app.state.map_formation_id))
		var forced_expected: Array = []
		for id in FormationRules.MENU_ORDER:
			if id == forced[2] \
					or SanguowaiTactics.knows_formation(forced[0], forced[1], id):
				forced_expected.append(id)
		FormationMod.show_field_formations(app)
		got_labels = []
		for entry in app.menu.entries:
			got_labels.append(entry.menu_label)
		_ok(got_labels == forced_expected.map(func(i): return FormationRules.name(i)),
			"formation forced display-order == MenuOrder filtered, n=" + str(forced_expected.size()))
		_ok(app.menu.selection == forced_expected.find(forced[2]) and app.menu.selection >= 1,
			"formation Selection slot shifted to current got=" + str(app.menu.selection))
		@warning_ignore("integer_division")
		_ok(app.menu.visible_rows == (forced_expected.size() + 1) / 2,
			"formation forced VisibleRows==(n+1)/2")
		var sel: int = forced_expected.find(forced[2])
		var s_idx: int = forced_expected.find(FormationRules.FormationId.SCATTER)
		var skills: Array = []
		for id in forced_expected:
			skills.append(GameFormation.skill_row(app, id, id == forced[2]))
		_ok(skills[sel] == [FormationRules.cost(forced[2]), true] \
				and (s_idx < 0 or skills[s_idx][1] == true),
			"formation skills enabled: deployed true (Scatter-if-listed true)")
		# 错误分支矩阵（逐 id 与模块分支序独立重导对拍）
		var mismatch: int = 0
		var strategist = GameFieldTactics.field_strategist(app)
		var living: int = app.state.active_party().size()
		for id in FormationRules.MENU_ORDER:
			var expected = null
			if strategist == null:
				expected = "须任命军师"
			elif app.state.map_formation_id == id:
				expected = "此阵已生效"
			elif not FormationRules.can_carry(id):
				expected = "只能在战中布阵"
			elif id == FormationRules.FormationId.SCATTER:
				expected = null
			elif not SanguowaiTactics.knows_formation(app.state.strategist_id, app.state.level, id):
				expected = "尚未习得此阵"
			elif living != FormationRules.SLOT_COUNT:
				expected = "需五员存活武将"
			elif int(GameFieldTactics.field_tactic_points(app, strategist)) \
					< FormationRules.cost(id):
				expected = "计谋值不足"
			if FormationMod.field_formation_error(app, id) != expected:
				mismatch += 1
		_ok(mismatch == 0, "formation FieldFormationError matrix matches branch order")

	# ═══ 3) 商店 ═══
	var shop = null
	for candidate in shops_table:
		if candidate.item_ids.size() > 0:
			shop = candidate
			break
	if shop == null:
		_ok(false, "json shop with items found")
	else:
		var resolvable: int = 0
		for item_id in shop.item_ids:
			if db.item(item_id) != null:
				resolvable += 1
		_ok(resolvable == shop.item_ids.size(),
			"json shop items all resolvable (%d/%d)" % [resolvable, shop.item_ids.size()])
		var app2 := _make_app(db)
		var session = ShopsMod.begin_shop(app2, shop.id)
		_ok(app2.shop_session == session and session.stock == shop,
			"shop session ownership + stock wired")
		ShopsMod.show_shop_stock(app2, session)
		var stock_labels: Array = []
		var stock_menu = null
		for window in session.windows:
			if window.template == 0x1A:
				stock_menu = window.panel_ref
		_ok(stock_menu != null and stock_menu.entries.size() == shop.item_ids.size(),
			"shop list entries == json itemIds count (%d)" % shop.item_ids.size())
		for entry in stock_menu.entries:
			stock_labels.append(entry.menu_label)
		var name_expected: Array = []
		for item_id in shop.item_ids:
			name_expected.append(db.item(item_id).name)
		_ok(stock_labels == name_expected, "shop entry labels == item names")
		var res_window = null
		for window in session.windows:
			if window.template == 0x18:
				res_window = window
		_ok(res_window != null and res_window.gold == (app2.state.gold & 0xFFFFFF)
				and res_window.panel_ref.height == 30, "商店余额只需一行金")
		var totals_screen := PixelScreen.new()
		totals_screen.rasterize = false
		ShopsMod.draw_shop_window(app2, totals_screen, null, res_window)
		var balances: Array = []
		for cmd in totals_screen.commands:
			if cmd.text != "":
				balances.append(cmd.text)
		_ok(balances == ["金", str(res_window.gold)], "商店余额不重复显示兵粮")
		# 购买一件 → 金/背包精确变化
		app2.state.gold = 50000
		var target_item = db.item(shop.item_ids[0])
		var recipient = app2.state.member(0xA8)
		var is_gear := FieldInventoryRules.equipment_group(target_item.id) >= 0
		var before: int = recipient.equipment_bag.count(target_item.id) if is_gear else recipient.quantity(target_item.id)
		ShopsMod.select_shop_stock(app2, session, target_item)
		if is_gear:
			app2.menu.entries[0].selected.call()
		var recipient_menu = null
		for window in session.windows:
			if window.template == 0x0C:
				recipient_menu = window.panel_ref
		var recip_labels: Array = []
		if recipient_menu != null:
			for entry in recipient_menu.entries:
				recip_labels.append(entry.menu_label)
		var recip_expected: Array = []
		for mid in app2.state.formation:
			var mch = db.character(mid)
			recip_expected.append(NostalgicUiScript.officer_name(
				mch.name if mch != null else "", not app2.state.is_alive(app2.state.member(mid))))
		_ok(recip_labels == recip_expected and recip_expected.size() == 3,
			"shop recipients == 3 field members, labels==FieldName, got=" + str(recip_labels))
		var price: int = target_item.price & 0xFFFF
		if is_gear:
			recipient_menu.back.call()
		else:
			recipient_menu.entries[0].selected.call()
			_ok(session.recipient_id == 0xA8, "shop recipient recorded")
		_ok(app2.state.gold == (50000 - price) & 0xFFFFFF,
			"shop gold exact: %d - %d(&0xFFFF) &0xFFFFFF got=%d" % [50000, target_item.price, app2.state.gold])
		var after: int = recipient.equipment_bag.count(target_item.id) if is_gear else recipient.quantity(target_item.id)
		_ok(after == before + 1 and recipient.valid_inventory(), "购买后对应物品增加一个")
		# 金不足：0 金再点同商品 → 音效 0x0C + 无变化
		app2.state.gold = 0
		ShopsMod.show_shop_stock(app2, session)
		for window in session.windows:
			if window.template == 0x1A:
				stock_menu = window.panel_ref
		stock_menu.entries[0].selected.call()
		_ok(app2.state.gold == 0 and app2.audio_player.effect_calls.has(0x0C),
			"shop insufficient gold: no change + effect 0x0C")
		_ok(app2.current_item == target_item.id, "shop currentItem recorded before gate")
		# 粮店：条目文本 + 精确差值
		var food_gold_before: int = 40000
		var food_before: int = app2.state.food
		ShopsMod.open_food_shop(app2)
		var food_menu = null
		for window in app2.shop_session.windows:
			if window.template == 0x19:
				food_menu = window.panel_ref
		_ok(food_menu != null and food_menu.entries.size() == 3, "food shop 3 packs")
		var food_ok: bool = true
		for pack in 3:
			var expect: String = str(CampaignRuntimeScript.food_amount(pack)) \
				+ db.ui("food", "粮") + "/" + str(CampaignRuntimeScript.food_cost(pack)) \
				+ db.ui("gold", "金")
			if food_menu.entries[pack].menu_label != expect:
				food_ok = false
		_ok(food_ok, "food labels == amount粮/cost金 verbatim format")
		app2.state.gold = food_gold_before
		var cost1: int = CampaignRuntimeScript.food_cost(1)
		var amount1: int = CampaignRuntimeScript.food_amount(1)
		ShopsMod.buy_shop_food(app2, app2.shop_session, 1)
		_ok(app2.state.gold == (food_gold_before - cost1) & 0xFFFFFF \
				and app2.state.food == (food_before + amount1) & 0xFFFFFF,
			"food buy exact deltas gold-%d food+%d" % [cost1, amount1])
		_ok(ShopsMod.owns_shop(app2, app2.shop_session),
			"shop session still owned after purchases")
		ShopsMod.cancel_shops(app2)
		_ok(app2.shop_session == null and app2.shop_actor_bounds.is_empty(),
			"shop cancel clears session+bounds")

	_check_purchases(db)
	_check_city_pills(db)

	# ═══ 4) 名册 ═══
	var app3 := _make_app(db)
	var reserve_ids: Array = []
	for ch in db.data.characters:
		reserve_ids.append(ch.id)
	reserve_ids.sort()
	# ROM 全部武将（含三位出战 id：reserve 页仅做显示抽样，Join 门禁不在本
	# 面内，display 路径对 id 无排他）截 240。
	if reserve_ids.size() > 240:
		reserve_ids.resize(240)
	_ok(reserve_ids.size() == 240, "roster reserve filled 240 distinct officers got=" + str(reserve_ids.size()))
	app3.state.reserve = reserve_ids.duplicate()
	_ok(RosterMod.roster_key(null, RosterOperation.VIEW) == "roster_view" \
			and RosterMod.roster_key(null, RosterOperation.JOIN) == "roster_join" \
			and RosterMod.roster_key(null, RosterOperation.LEAVE) == "roster_leave" \
			and RosterMod.roster_key(null, RosterOperation.DISMISS) == "roster_dismiss",
		"RosterKey 4-key mapping")
	RosterMod.show_roster_officer(app3, Callable())
	var main_labels: Array = []
	for entry in app3.menu.entries:
		main_labels.append(entry.menu_label)
	var main_expected: Array = []
	for op in 4:
		main_expected.append(db.ui(RosterMod.roster_key(null, op), RosterMenuRules.label(op)))
	_ok(main_labels == main_expected and main_labels.size() == 4,
		"roster main == [查看,加入,离队,解雇] via Ui, got=" + str(main_labels))
	_ok(app3.roster_main_menu == app3.menu and app3.menu.x == 177 and app3.menu.y == 145 \
			and app3.menu.width == 62 and app3.menu.visible_rows == 4,
		"roster main geometry 177/145/62/4")
	_ok(app3.roster_completed == app3.return_to_world, "roster default completion == ReturnToWorld")
	# 240 人全 30 页逐行标签抽样
	var row_mismatch: int = 0
	var pages_checked: int = 0
	for page in 30:
		var count: int = app3.state.reserve.size()
		var members: int = RosterMenuRules.member_rows(count, page)
		var rows: int = RosterMenuRules.rows(count, page)
		RosterMod.show_roster_reserve_page(app3, page, false)
		if app3.menu.entries.size() != rows or members != mini(8, count - page * 8):
			row_mismatch += 1
			continue
		for row in members:
			var rid: int = app3.state.reserve[page * 8 + row]
			var ch = db.character(rid)
			var dead: bool = app3.state.general_state(rid, ch) == RosterRules.DEAD_RESERVE_STATE
			var expected_label: String = NostalgicUiScript.officer_name(
				ch.name if ch != null else "", dead)
			if app3.menu.entries[row].menu_label != expected_label:
				row_mismatch += 1
		if RosterMenuRules.has_page_arrow(count) \
				and app3.menu.entries[rows - 1].menu_label != "":
			row_mismatch += 1
		pages_checked += 1
	_ok(pages_checked == 30 and row_mismatch == 0,
		"roster 240-profile sampling across 30 pages exact (mismatches=%d)" % row_mismatch)
	_ok(RosterMenuRules.next_page(240, 29) == 0, "roster NextPage wraps to 0 at last page")
	RosterMod.show_roster_reserve_page(app3, 29, true)
	_ok(app3.menu.selection == app3.menu.entries.size() - 1, "roster selectArrow lands on last row")
	_ok(app3.menu.uses_wide_canvas == true, "roster list uses wide canvas")
	# 查看 → 武将表 → back 回名册页
	var view_id: int = app3.state.reserve[137]
	app3.roster_operation = RosterOperation.VIEW
	RosterMod.select_roster_reserve(app3, 137)
	_ok(app3.mode == ScreenMode.STATISTICS and app3.statistics_officer == view_id \
			and app3.statistics_reserve == true and app3.statistics_back.is_valid(),
		"roster view → officer sheet (Statistics, id, reserve, back)")
	app3.statistics_back.call()
	@warning_ignore("integer_division")
	_ok(app3.menu != null and app3.menu.selection == 137 % 8 \
			and app3.state.reserve.find(app3.statistics_officer) / 8 == 17,
		"officer sheet back → roster page 17 selection 1")
	# 武将表输入行为（backCalls 用 holder 数组：lambda 按值捕获，§决策）
	var back_box: Array = [0]
	var record_back := func() -> void:
		back_box[0] += 1
	SheetMod.show_officer_sheet(app3, view_id, true, record_back)
	_ok(app3.mode == ScreenMode.STATISTICS and app3.statistics_officer == view_id \
			and app3.menu == null and app3.dialogue == null,
		"ShowOfficerSheet state reset")
	SheetMod.update_officer_sheet(app3, app3.CONFIRM_BUTTON)
	SheetMod.update_officer_sheet(app3, FieldInputRules.DOWN)
	SheetMod.update_officer_sheet(app3, FieldInputRules.UP)
	_ok(app3.mode == ScreenMode.STATISTICS and app3.statistics_officer == view_id and back_box[0] == 0,
		"属性和课程同页，确认和上下键不翻页")
	SheetMod.update_officer_sheet(app3, app3.CANCEL_BUTTON)
	_ok(back_box[0] == 1, "officer sheet Cancel invokes back")
	SheetMod.update_officer_sheet(app3, FieldInputRules.LEFT)
	_ok(app3.statistics_officer == app3.state.reserve[136],
		"officer sheet Left → reserve[136]")
	SheetMod.update_officer_sheet(app3, FieldInputRules.RIGHT)
	SheetMod.update_officer_sheet(app3, FieldInputRules.RIGHT)
	_ok(app3.statistics_officer == app3.state.reserve[138],
		"officer sheet Right×2 → reserve[138]")
	# 加入前置链（0 金 0 编队不改；仅验证菜单链结构）
	var app4 := _make_app(db)
	app4.state.reserve = reserve_ids.duplicate()
	RosterMod.show_roster_officer(app4, Callable())
	RosterMod.begin_roster_operation(app4, RosterOperation.JOIN)
	_ok(app4.roster_operation == RosterOperation.JOIN and app4.dialogue != null,
		"roster Join operation recorded + prompt dialogue")
	RosterMod.show_roster_leave_members(app4)
	_ok(app4.menu != null and app4.menu.entries.size() == 3 \
			and app4.menu.x == 17 and app4.menu.y == 17 and app4.menu.width == 78,
		"roster leave members == 3 field members, geometry 17/17/78")
	RosterMod.complete_roster_officer(app4)
	_ok(app4.menu == null and app4.dialogue == null and app4.roster_completed == null \
			and app4.roster_main_menu == null and app4.return_to_world_calls == 1,
		"roster completion: clears menu/dialogue + invokes default ReturnToWorld")

	print("── RTB2 selfcheck done, fails=", _fails, " ──")
	_finished = true
	if _fails == 0:
		print("SMOKE RTB2 OK")
	else:
		printerr("SMOKE RTB2 FAILED (", _fails, ")")
	quit(0 if _fails == 0 else 1)
