## 对所有正文做带动态姓名、数值的分页检查，同时保留原脚本的事件和等待。
extends SceneTree

var errors := 0


func _check(ok: bool, id: int, reason: String) -> void:
	if not ok:
		errors += 1
		push_error("%03X %s" % [id, reason])


func _calls(source) -> Array:
	var result := []
	for cb in source.callbacks:
		result.append([cb.kind, cb.bank, cb.address, cb.index])
	return result


func _context(db: RomDatabase) -> RomTextContext:
	var ctx := RomTextContext.new()
	ctx.actor_id = 0xa8
	ctx.secondary_id = 0xa9
	ctx.speaker_id = 0xaa
	ctx.target_id = 0x88
	ctx.acquired_item_id = 0x2c
	ctx.item_id = 0x2c
	ctx.previous_item_id = 0x2c
	ctx.tactic_id = db.battle_tactics[0].id
	ctx.amount = 123456
	ctx.experience_reward = 123456
	ctx.gold_reward = 234567
	ctx.food_reward = 345678
	ctx.inn_price = 5678
	ctx.remaining_experience = 1234567
	ctx.selection_index = 0
	ctx.talking_npc_local_x = 10
	ctx.name_table_value = "徐州"
	ctx.party_order = [0xa8, 0xa9, 0xaa, 255, 255, 255, 255]
	return ctx


func _check_waits(db: RomDatabase, fmt: RomTextFormatter, ctx: RomTextContext) -> void:
	var engine := BattleEngine.new(EncounterRules.build_party(db, 1, 2, [20261205]),
			EncounterRules.build_party(db, 1, 2, [77003]), 1337)
	engine.database = db
	var controller := BattleController.new(db, RomArt.new(db), engine, null, null, null)
	controller.text_speed_raw = 0
	controller.instant_text = true
	var sounds := [0]
	var finished := [0]
	controller.text_glyph_revealed = func(): sounds[0] += 1
	controller.show_message("我军\n出击！\f得胜！", -1, func(): finished[0] += 1)
	_check(controller.state.revealed_characters == controller.state.message.length()
			and controller.message_pages.size() == 1, 0, "instant first battle page")
	controller.continue_message()
	controller.reveal_glyphs()
	_check(controller.state.message == "得胜！" and controller.state.revealed_characters == 3
			and sounds[0] == 0 and finished[0] == 0, 0, "instant next battle page")
	controller.continue_message()
	_check(finished[0] == 1, 0, "battle still waits for confirmation")
	controller.show_reference_message(0x2c0, FieldTextLayout.from_revised("甲\f乙", true), -1, 1,
			DialogueWaitRules.DialogueWait.AUTOMATIC, func(): finished[0] += 1)
	controller.tick_with_source_buttons(1.0/60, -1, false, false, true, 0, 0x80)
	_check(controller.state.message == "甲", 0, "held confirm cannot skip first page")
	controller.tick(1.0/60, -1, true, false, true)
	_check(controller.state.message == "乙" and not controller.source_message_wait,
			0, "instant battle page advances on the input frame")
	controller.tick_with_source_buttons(1.0/60, -1, false, false, true, 0, 0x80)
	_check(finished[0] == 1, 0, "held confirm cannot dismiss the next page")
	controller.tick(1.0/60, -1, false, true, false)
	_check(finished[0] == 2 and not controller.uses_reference_message,
			0, "instant battle confirmation has no trailing wait")
	controller.append_source_level_up_message("历练提高", -1, 0, Callable())
	_check(controller.state.revealed_characters == controller.state.message.length(),
			0, "instant level-up text")
	for id in [0x2c0, 0x2c3, 0x2c4]:
		var text := fmt.format(db.dialogue(id), null, ctx)
		var layout: FieldTextLayout = db.reference_field_layout(id, text)
		controller.show_reference_message(id, layout, -1, 1, DialogueWaitRules.DialogueWait.AUTOMATIC, Callable())
		_check(controller.state.revealed_characters == text.length(), id, "instant scripted battle page")
		_check(controller.reference_final_wait == DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY
				and controller.reference_message_pages.is_empty() and controller.state.message == text,
				id, "battle wait must stay on the visible line")
	var question := fmt.format(db.dialogue(0x2ce), null, ctx)
	var field := {"dialogue": DialoguePanel.new(question, 0, Callable(), fmt, false, Callable(), true),
		"field_dialogue_wait": DialogueWaitRules.DialogueWait.AUTOMATIC, "menu": null}
	GameDialogue.configure_reference_field_dialogue(field, db.reference_field_layout(0x2ce, question))
	_check(not field.dialogue.automatic_completion and field.dialogue.is_last_page
			and field.field_dialogue_wait == DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY,
			0x2ce, "field wait must stay on the question")


func _initialize() -> void:
	var db := RomDatabase.load_game()
	var original: RomDatabase = RomDatabase.load_data()
	var ctx := _context(db)
	var fmt := RomTextFormatter.new(db)
	var font: Font = load(UiSkin.RESOURCE_PATH + "SourceHanSerifSC-Heavy.otf")
	var glyphs := {}
	var pages := 0
	var skipped := 0
	var waits := 0
	for id: int in original.reference_dialogue_raw:
		var before = original.dialogue(id)
		var after = db.dialogue(id)
		_check(_calls(before) == _calls(after), id, "callbacks changed")
		if before.text.strip_edges().is_empty():
			skipped += 1
			_check(before.text == after.text and not db.revised_dialogues.has(id), id, "script-only row")
			continue
		_check(db.revised_dialogues.has(id), id, "missing revision")
		var visible := fmt.format(after, null, ctx)
		_check(fmt.diagnostics.is_empty() and not visible.contains("<"), id, "unresolved placeholder")
		var layout: FieldTextLayout = db.reference_field_layout(id, visible)
		_check(layout.terminal_wait == before.text.ends_with("\f"), id, "terminal wait changed")
		waits += int(layout.terminal_wait)
		var panel := DialoguePanel.new(layout.text, ctx.speaker_id, Callable(), fmt, true, Callable())
		_check(layout.continue_pages.size() == panel.parts.size(), id, "page controls mismatch")
		var output := [panel.current] + panel.parts
		for page: String in output:
			pages += 1
			_check(not page.strip_edges().is_empty() and page.count("\n") < 3, id, "bad page " + page)
			for row in page.split("\n"):
				_check(row.length() <= 24 and not row.is_empty(), id, "bad line " + row)
				_check(not "，。！？、：；”’）》】".contains(row.left(1)), id, "orphan punctuation " + row)
				for glyph in row:
					if not glyphs.has(glyph):
						glyphs[glyph] = true
						_check(font.has_char(glyph.unicode_at(0)), id, "missing glyph " + glyph)
		if id == 0x2f6:
			_check(visible.begins_with("刘备、关羽、张飞\n"), id, "party list " + visible)
	_check(db.revised_dialogues.size() == 808 and skipped == 12, 0, "incomplete script")
	_check_waits(db, fmt, ctx)
	print("Dialogues=", db.revised_dialogues.size(), " script-only=", skipped, " pages=", pages,
			" glyphs=", glyphs.size(), " terminal waits=", waits, " errors=", errors)
	quit(1 if errors else 0)
