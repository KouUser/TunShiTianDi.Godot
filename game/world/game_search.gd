extends RefCounted
class_name GameSearch

const DUNJIA_TILE := Vector2i(489, 18)  # 水镜先生家东墙青瓮左侧
const LUOYANG_RUINS := LuoyangRuins.PLACE
const FAQIU_SEAL_TILE := Vector2i(479, 235)  # 旧皇宫北面两池之间的小路尽头
const CampaignFlags := CampaignContracts.CampaignFlags


class SearchTransaction extends RefCounted:
	var owner = null
	var place: int = 0
	var x: int = 0
	var y: int = 0
	var leader: int = 0
	var item: int = 0
	var flag_key: int = 0
	var hidden: bool = false
	var pending: bool = false
	var committed: bool = false
	var amount = null  # int? 已入包的搜索货币数额
	var description := ""


static func search(app) -> void:
	search_at(app, app.state.x, app.state.y)


static func try_interact_with_quest_item(app) -> bool:
	var item: int = CampaignKeyEvents.nearby_quest_item(app.state)
	if item < 0:
		return false
	if item == 0x22:
		var facing = app.facing_tile()
		var npc = app.navigation.npc_at(app.state.place, facing[0], facing[1])
		if npc == null or npc.general_id != 0xD7:
			return false
	var holder = null
	for member in app.state.party:
		if app.state.is_alive(member) and member.inventory.has(item):
			holder = member
			break
	if holder == null:
		for member in app.state.party:
			if member.inventory.has(item):
				holder = member
				break
	# 编成所和剧情离队都会保留原槽行囊，仍可在指定地点使用其中的剧情道具。
	if holder == null:
		for storage in app.state.vacant_slots:
			if storage.inventory.has(item):
				holder = storage
				break
	var lock_site: bool = item == 0x23 or item == 0x18
	if holder == null and item != 0x23:
		return false

	var use := func() -> void:
		app.return_to_world()
		var index: int = holder.inventory.find(item)
		if index < 0 or CampaignKeyEvents.nearby_quest_item(app.state) != item:
			return
		app.current_item = item
		app.queue_actions(app.campaign.resolve_field_item(
				item, app.state, holder.physical_slot, index))
		if app.field_quake_phase == GameFieldQuake.FieldQuakePhase.FRESH_AB:
			app.begin_confirmed_field_quake()

	var ask := func() -> void:
		if holder == null:
			app.return_to_world()
			return
		app.say("是否使用" + app.database.item(item).name + "？", -1,
			func() -> void: app.show_field_confirmation(app.dialogue, use, app.return_to_world),
			false, true)

	if lock_site:
		if item == 0x23:
			app.state.set_flag(CampaignContracts.CampaignFlags.story_bit(0x0C), true)
		app.say_reference_field(0x30C, RomTextContext.new(), -1, ask,
			DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON)
	else:
		ask.call()
	return true


static func can_find_dunjia(state, x: int, y: int) -> bool:
	return state.place == CampaignRuntime.SHUI_JING_HOME and Vector2i(x, y) == DUNJIA_TILE \
		and state.flag(CampaignFlags.DUNJIA_CLUE) and not state.flag(CampaignFlags.DUNJIA_FOUND)


static func can_find_faqiu_seal(state, x: int, y: int) -> bool:
	return state.place == LUOYANG_RUINS and Vector2i(x, y) == FAQIU_SEAL_TILE \
		and not state.flag(CampaignFlags.FAQIU_SEAL_FOUND)


static func has_search_tile(app, x: int, y: int, include_hidden: bool) -> bool:
	var chest = ChestMapRules.find_at(app.state.place, x, y)
	if chest != null:
		return not app.state.flag(ChestMapRules.flag_key(app.state.place, chest.slot))
	if not include_hidden or TimeRiftMap.contains(app.state.place) or CaoCaoTomb.contains(app.state.place):
		return false
	if can_find_dunjia(app.state, x, y) or can_find_faqiu_seal(app.state, x, y) \
			or GuanYuHealing.can_find_bag(app.state, x, y):
		return true
	var hidden = ChestMapRules.find_hidden_at(x, y)
	return hidden != null and not app.state.flag(ChestMapRules.hidden_flag_key(hidden.slot))


static func search_at(app, x: int, y: int) -> void:
	cancel_search(app)
	app.search_dialogue_ids.clear()
	app.state.migrate_legacy_search_progress(app.database)
	var leader: int = app.state.formation[0]
	for general_id in app.state.formation:
		var member = app.state.member(general_id)
		if app.state.is_alive(member):
			leader = general_id
			break
	var transaction := SearchTransaction.new()
	transaction.owner = app.state
	transaction.place = app.state.place
	transaction.x = x
	transaction.y = y
	transaction.leader = leader
	app.search_transaction = transaction
	app.menu = null
	search_say(app, 0x002, func() -> void: search_delay(app, func() -> void: find_search_target(app)))


static func search_delay(app, completed: Callable) -> void:
	# 同一页接着往下写时，不播放按键音也不插入确认延迟。
	if app.search_transaction != null and not app.search_transaction.description.is_empty():
		completed.call()
		return
	app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.CONFIRM))
	if GameplaySettings.instant_dialogue():
		completed.call()
		return
	app.search_delay_accumulator = 0
	app.search_delay_frames = DialogueWaitRules.CONFIRMATION_FRAMES
	app.search_after_delay = completed


static func update_search_delay(app, delta_time: float) -> bool:
	if app.search_transaction != null and app.search_transaction.owner != app.state:
		cancel_search(app)
	if app.search_delay_frames > 0:
		app.search_delay_accumulator += minf(delta_time, 0.25) * 60
		var ticks: int = floori(app.search_delay_accumulator)
		app.search_delay_accumulator -= ticks
		app.search_delay_frames -= ticks
		if app.search_delay_frames <= 0:
			app.search_delay_frames = 0
			var completed = app.search_after_delay
			app.search_after_delay = null
			if completed != null and completed.is_valid():
				completed.call()
		return true
	return false


static func cancel_search(app) -> void:
	app.search_transaction = null
	app.search_after_delay = null
	app.search_delay_frames = 0
	app.search_delay_accumulator = 0
	app.search_final_acknowledge = false


static func finish_search(app) -> void:
	cancel_search(app)
	app.return_to_world()


static func search_text_context(app, old_item: int = -1, owner = null) -> RomTextContext:
	var transaction = app.search_transaction
	var context := RomTextContext.new()
	context.actor_id = transaction.leader if owner == null else owner.id
	context.secondary_id = transaction.leader
	context.item_id = old_item if old_item >= 0 else transaction.item
	context.previous_item_id = transaction.item
	context.acquired_item_id = transaction.item
	context.acquired_amount = transaction.amount
	return context


static func search_say(app, id: int, completed: Callable, automatic: bool = false,
		final: bool = false, context: RomTextContext = null) -> void:
	app.search_final_acknowledge = final
	app.search_dialogue_ids.append(id)
	var transaction: SearchTransaction = app.search_transaction
	var join: bool = id in [0x002, 0x003, 0x004, 0x006, 0x007, 0x008, 0x30C] \
		and app.database.revised_dialogues.has(id)
	var found_chest := join and id == 0x004
	if join and not found_chest:
		automatic = not final
	var wait: int = DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON if final \
		else DialogueWaitRules.DialogueWait.FRESH_AB if found_chest \
		else DialogueWaitRules.DialogueWait.AUTOMATIC if automatic \
		else DialogueWaitRules.DialogueWait.LEGACY
	app.say_reference_field(id, context if context != null else search_text_context(app), -1,
		completed, wait, automatic)
	if join:
		_continue_description(transaction, app.dialogue)
	if found_chest:
		# 第一页到“发现了一个宝箱！”为止。确认后才结算，所得或空箱另起一页。
		transaction.description = ""
	if app.dialogue != null and not final and not automatic:
		app.dialogue.source_final_held_confirmation = true


## 调查、开箱、入包仍按各自的时点执行，已显示的文字不会重新打字。
static func _continue_description(transaction: SearchTransaction, panel: DialoguePanel) -> void:
	if panel == null or not panel.is_last_page:
		return
	var prefix := transaction.description
	if not prefix.is_empty():
		var text := prefix + panel.current
		var lines := FieldTextLayout.wrap_chinese(text, 30)
		if lines.size() > 3:
			lines = FieldTextLayout.wrap_chinese(text.replace("\n", ""), 30)
		# 长物品名或满包提示确实放不下时保留整句，不能覆盖尚未确认的上文。
		if lines.size() > 3:
			panel.parts.push_front(panel.current)
			if panel.source_page_continuations != null:
				panel.source_page_continuations.push_front(false)
			panel.current = prefix
		else:
			panel.current = "\n".join(lines)
		panel.reveal_source_prefix(prefix.length())
	transaction.description = panel.current if panel.is_last_page else panel.parts.back()


static func search_final(app, id: int) -> void:
	app.menu = null
	search_say(app, id, func() -> void: finish_search(app), false, true)


static func chest_reward_item(place: int, chest) -> int:
	match [place, chest.slot, chest.item_id]:
		[0x29, 5, 0x43]:  # Spare spear in the cave route near Chang'an.
			return SupplementalItems.CAMPING_TENT
		[0x2F, 5, 0x6D]:  # Second helmet of this type in the late maze.
			return SupplementalItems.CAMPING_TENT
		[0x2C, 3, 0x59]:  # Common leather armor.
			return SupplementalItems.TACTICS_PILL
		[0x2D, 1, 0x28]:  # A travel talisman remains in the adjoining cave.
			return SupplementalItems.TACTICS_PILL
		[0x2B, 6, 0x44]:  # Two other halberds remain in the cave.
			return 0x38  # Existing critical-hit pill.
		_:
			return chest.item_id


static func find_search_target(app) -> void:
	var transaction = app.search_transaction
	var chest = ChestMapRules.find_at(transaction.place, transaction.x, transaction.y)
	if chest != null:
		transaction.flag_key = ChestMapRules.flag_key(transaction.place, chest.slot)
		if app.state.flag(transaction.flag_key):
			search_final(app, 0x003)
			return
		transaction.item = chest_reward_item(transaction.place, chest)
		# The original sets 6600 and refreshes the chest BEFORE 004.
		app.state.set_flag(transaction.flag_key, true)
		app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.TREASURE_OPENED))
		search_say(app, 0x004, func() -> void: search_delay(app, func() -> void: commit_search_payload(app)))
		return
	if TimeRiftMap.contains(transaction.place) or CaoCaoTomb.contains(transaction.place):
		search_final(app, 0x003)
		return
	if can_find_dunjia(app.state, transaction.x, transaction.y):
		_commit_hidden_equipment(app, OfficerLoot.DUNJIA_BOOK, CampaignFlags.DUNJIA_FOUND)
		return
	if can_find_faqiu_seal(app.state, transaction.x, transaction.y):
		_commit_hidden_equipment(app, OfficerLoot.FAQIU_SEAL, CampaignFlags.FAQIU_SEAL_FOUND)
		return
	if GuanYuHealing.can_find_bag(app.state, transaction.x, transaction.y):
		# 随剧情保管，避免满包、寄存或出售造成药囊丢失。
		app.state.set_flag(CampaignFlags.HUA_TUO_BAG_FOUND, true)
		app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.TREASURE_OPENED))
		app.say("找到了华佗的药囊！\n快送回零陵城西墙外的民宅吧。", -1,
			func() -> void: finish_search(app))
		_continue_description(transaction, app.dialogue)
		return
	var hidden = ChestMapRules.find_hidden_at(transaction.x, transaction.y)
	if hidden == null:
		search_final(app, 0x003)
		return
	transaction.hidden = true
	transaction.item = hidden.item_id
	transaction.flag_key = ChestMapRules.hidden_flag_key(hidden.slot)
	if app.state.flag(transaction.flag_key):
		search_final(app, 0x003)
		return
	app.state.set_flag(transaction.flag_key, true)
	if transaction.item == 0xFF:
		app.state.set_flag(transaction.flag_key, false)
		app.state.set_flag(CampaignContracts.CampaignFlags.story_bit(0x0C), true)
		search_final(app, 0x30C)
		return
	commit_search_payload(app)


static func _commit_hidden_equipment(app, item: int, flag_key: int) -> void:
	var transaction: SearchTransaction = app.search_transaction
	transaction.hidden = true
	transaction.item = item
	transaction.flag_key = flag_key
	commit_search_payload(app)


static func commit_search_payload(app) -> void:
	var transaction = app.search_transaction
	if transaction == null or transaction.committed:
		return
	app.current_item = transaction.item
	var kind: int = ChestMapRules.classify_payload(transaction.item, transaction.hidden)
	match kind:
		ChestMapRules.SearchPayloadKind.EMPTY:
			search_final(app, 0x005)
			return
		ChestMapRules.SearchPayloadKind.CURRENCY:
			var advanced: Array = RandomRules.advance(app.state.random_seed)
			app.state.random_seed = advanced[0]
			var award: Array = ChestMapRules.try_currency_award(transaction.item, advanced[1])
			if not award[0]:
				push_error("Invalid original search currency payload.")
				return
			transaction.amount = award[1]
			if award[2]:
				app.state.food = (app.state.food + award[1]) & 0xFFFFFF
			else:
				app.state.gold = (app.state.gold + award[1]) & 0xFFFFFF
			transaction.committed = true
		ChestMapRules.SearchPayloadKind.SHARED_KEY_ITEM:
			transaction.committed = app.state.try_give_shared_item(transaction.item)
		ChestMapRules.SearchPayloadKind.CHARACTER_ITEM:
			transaction.committed = app.state.try_give_search_character_item(transaction.item)
		ChestMapRules.SearchPayloadKind.EQUIPMENT:
			# 扩展装备直接进全队大背包，入包成功后再记为已找到。
			transaction.committed = app.state.give_item(transaction.item)
			if transaction.committed:
				app.state.set_flag(transaction.flag_key, true)
		_:
			# 0D..0F and negative non-FF synthetic entries have no valid
			# natural loot record. Do not turn machine-code bytes into items.
			app.state.set_flag(transaction.flag_key, false)
			push_warning("Unsupported original search payload " + ("%02X" % transaction.item))
			search_final(app, 0x003)
			return
	transaction.pending = not transaction.committed
	var message: int = 0x24E if (not transaction.hidden and transaction.item == 0x50) \
		else 0x007 if transaction.hidden else 0x006
	if transaction.pending:
		search_say(app, message, func() -> void: search_delay(app, func() -> void: show_search_full_prompt(app)))
	else:
		search_final(app, message)


static func show_search_full_prompt(app) -> void:
	search_say(app, 0x008, func() -> void: show_search_discard_choice(app), true)


static func draw_search_prompt(app, target, painter: RomArt) -> void:
	if app.dialogue == null:
		return
	var previous: String = target.draw_layer
	target.draw_layer = "Dialogue"
	app.dialogue.draw(target, painter, app.clock)
	target.draw_layer = previous


static func show_search_discard_choice(app) -> void:
	app.show_menu("", [
		MenuEntry.new(app.ui("yes", "是"), func() -> void: show_search_discard_owner_prompt(app)),
		MenuEntry.new("否", func() -> void: decline_search_award(app)),
	], func() -> void: decline_search_award(app))
	app.configure_confirmation_menu()
	app.menu.dialogue_backdrop = app.dialogue
	app.menu.background_draw = func(target, painter) -> void: draw_search_prompt(app, target, painter)


static func decline_search_award(app) -> void:
	var transaction = app.search_transaction
	transaction.pending = false
	# Only this transaction's tentative discovery is rolled back.
	app.state.set_flag(transaction.flag_key, false)
	app.menu = null
	search_say(app, 0x01D, func() -> void: finish_search(app), false, true,
		search_text_context(app, transaction.item))


static func show_search_discard_owner_prompt(app) -> void:
	app.menu = null
	search_say(app, 0x01E, func() -> void: show_search_discard_owners(app), true)


static func show_search_discard_owners(app) -> void:
	var entries: Array = []
	for member in app.field_members():
		var owner = member
		entries.append(MenuEntry.new(app.database.character(owner.id).name,
			func() -> void: show_search_discard_item_prompt(app, owner)))
	app.show_menu("", entries, func() -> void: decline_search_award(app))
	app.configure_menu(17, 17, 78, maxi(1, entries.size()))
	app.menu.dialogue_backdrop = app.dialogue
	app.menu.background_draw = func(target, painter) -> void: draw_search_prompt(app, target, painter)


static func show_search_discard_item_prompt(app, owner) -> void:
	app.menu = null
	search_say(app, 0x01F, func() -> void: show_search_discard_items(app, owner), true)


static func show_search_discard_items(app, owner) -> void:
	var entries: Array = []
	var names: Array = FieldMenuView.inventory_labels(app.database, owner)
	for i in range(8):
		var index: int = i
		entries.append(MenuEntry.new(names[i], func() -> void: replace_search_item(app, owner, index)))
	app.show_menu("", entries, func() -> void: show_search_discard_owner_prompt(app))
	app.configure_menu(97, 17, 94, 8)
	app.menu.dialogue_backdrop = app.dialogue
	var background := func(target, painter) -> void:
		draw_search_prompt(app, target, painter)
		FieldMenuView.window(target, painter, app.field_names(app.field_members()),
			17, 17, 78, app.state.formation.size())
	app.menu.background_draw = background


static func replace_search_item(app, owner, index: int, discard_stack: bool = false) -> void:
	var old_item: int = OfficerLoot.inventory_id(owner.inventory[index]) if index < owner.inventory.size() else 0
	if not ChestMapRules.can_discard_for_pending_award(old_item):
		app.menu = null
		search_say(app, 0x012, func() -> void: show_search_discard_item_prompt(app, owner),
			true, false, search_text_context(app, old_item, owner))
		return
	if owner.quantity(old_item) > 1 and not discard_stack:
		var label := FieldMenuView.entry_label(app.database, owner, index)
		app.show_menu("", [
			MenuEntry.new("丢弃全部 " + label, func(): replace_search_item(app, owner, index, true)),
			MenuEntry.new("取消", func(): show_search_discard_items(app, owner)),
		], func(): show_search_discard_items(app, owner))
		app.configure_menu(49, 65, 158, 2)
		app.menu.selection = 1
		return
	owner.item_counts.erase(str(old_item))
	owner.remove_inventory_at(index)
	owner.add_item(app.search_transaction.item)
	app.search_transaction.pending = false
	app.search_transaction.committed = true
	app.menu = null
	search_say(app, 0x020 if app.state.is_alive(owner) else 0x021,
		func() -> void: finish_search(app), false, true, search_text_context(app, old_item, owner))



static func validation_search_dialogue_ids(app) -> Array:
	return app.search_dialogue_ids.duplicate()


static func validation_search_delay_frames(app) -> int:
	return app.search_delay_frames


static func validation_has_search_transaction(app) -> bool:
	return app.search_transaction != null


static func validation_search_dialogue_id(app) -> int:
	return -1 if app.search_dialogue_ids.is_empty() \
		else app.search_dialogue_ids[app.search_dialogue_ids.size() - 1]


static func validation_search_finish_typing_only(app) -> void:
	if app.mode == ScreenMode.DIALOGUE and app.dialogue != null:
		app.dialogue.complete_typing_for_validation()


static func validation_search_menu_back(app) -> void:
	if app.mode == ScreenMode.MENU and app.menu != null and app.menu.back.is_valid():
		app.menu.back.call()
