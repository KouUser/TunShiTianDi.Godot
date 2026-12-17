extends RefCounted
class_name RomTextFormatter

const TOKEN_PATTERN := "<(?<code>[0-9A-F]{2})(?::(?<arg>[0-9A-F]+))?>|<END>"

static var _token_regex: RegEx = null

var database = null
var diagnostics: Array = []  # 元素: RomTextDiagnostic


static func _token() -> RegEx:
	if _token_regex == null:
		_token_regex = RegEx.new()
		var err := _token_regex.compile(TOKEN_PATTERN)
		if err != OK:
			push_error("Failed to compile RomTextFormatter token pattern.")
			_token_regex = null
	return _token_regex


func _init(db) -> void:
	if db == null:
		push_error("ArgumentNullException: database")
	database = db


static func is_formatting_helper(address: int) -> bool:
	match address:
		0x8262, 0xD59F, 0xD6F3, 0xD565, \
		0xD549, 0x99D8, 0x9A38, 0x9A61, \
		0x91B1, 0x9F24, 0xD58A, \
		0xB445, 0xB449, 0xB44D, 0xB451, \
		0xB455, 0xB459, 0xB45D: return true
		0x9000, 0xA1D0, 0xA1D4: return true
	return false


func format(source, state, context = null) -> String:
	if source == null:
		push_error("ArgumentNullException: source")
		return ""
	diagnostics.clear()
	if context == null:
		context = RomTextContext.new()
	var active = context
	var regex := _token()
	if regex == null:
		return ""
	var text: String = ("" if source.text == null else source.text).replace("\r", "")
	if state is GameState and source.id >= 0x080:
		text = NpcDialogue.text_for(source.id, state, text)
	var out := ""
	var pos := 0
	while pos < text.length():
		var m := regex.search(text, pos)
		if m == null:
			break
		out += text.substr(pos, m.get_start() - pos)
		out += _replace_token(source, m, state, active)
		pos = m.get_end()
	out += text.substr(pos)
	# 结局只念在队武将的名字，空席不产生多余的顿号。
	if source.id == 0x2F6 and database is RomDatabase and database.revised_dialogues.has(source.id):
		var heading := out.get_slice("\n", 0)
		var names := heading.split(" ", false)
		var list := "、".join(names)
		if list.length() > 22:
			list = "、".join(names.slice(0, 4)) + "、\n" + "、".join(names.slice(4))
		out = ("" if list.is_empty() else list + "\n") + out.substr(heading.length() + 1)
	return out


func _replace_token(source, m: RegExMatch, state, active) -> String:
	if m.get_string() == "<END>":
		return ""
	var code: String = m.get_string("code")
	var arg: String = m.get_string("arg")
	if code == "FF" or code == "FE": return ""
	if code == "FA" or code == "FB": return "\n"
	if code == "FC" or code == "FD": return "\f"
	if code == "0A": return " "  # original single8px blank tile
	if code == "F1" and arg.length() == 2: return item(source, m.get_string(), parse(arg), "F1 immediate item ID")
	if code == "F2" and arg.length() == 2: return character(source, m.get_string(), parse(arg), "F2 immediate character ID")
	match code:
		"F3": return item(source, m.get_string(), active.item_id, "F3 needs itemId ($4D).")
		"F4": return character(source, m.get_string(), active.target_id, "F4 needs targetId ($4B).")
		"F5": return character(source, m.get_string(), active.actor_id, "F5 needs actorId ($4A), independent of portrait speaker.")
		"F6": return character(source, m.get_string(), active.secondary_id, "F6 needs secondaryId ($4C).")
		"F7": return character(source, m.get_string(), active.speaker_id, "F7 needs speakerId ($72 -> $05F0).")
	if (code == "F8" or code == "F9") and arg.length() == 4:
		# Extracted token bytes are stored little-endian. High-bit-clear
		# targets address bank0D; e.g.241F denotes CPU9F24, not1F24.
		var address := parse(arg.substr(0, 2)) | parse(arg.substr(2, 2)) << 8 | 0x8000
		if code == "F8" and is_formatting_helper(address):
			return helper(source, m.get_string(), address, state, active)
		if declared_callback(source, 0xF8 if code == "F8" else 0xF9, address):
			return ""
		return unknown(source, m.get_string(), "Callback is not declared by the extracted dialogue; retained for diagnosis.")
	return unknown(source, m.get_string(), "Unrecognized text control; original token retained.")


func helper(source, token: String, address: int, state, context) -> String:
	match address:
		0x9000:
			if context.selection_index != null and context.selection_index >= 0 and context.selection_index <= 8:
				return str(context.selection_index + 1)
			return unknown(source, token, "$9000 needs a verified ordinal selection0..8.")
		0xA1D0, 0xA1D4:
			var local_x: int = context.talking_npc_local_x if context.talking_npc_local_x != null else -1
			if local_x < 0:
				return unknown(source, token, "Song brother name needs the current NPC's localX.")
			return character(source, token, 0x0A if local_x == (10 if address == 0xA1D0 else 11) else 0x0B, "Unknown Song brother.")
		0x8262:
			var acquired: int = context.acquired_item_id if context.acquired_item_id >= 0 else context.item_id
			if acquired >= 1 and acquired <= 12:
				if context.acquired_amount == null:
					return unknown(source, token, "$8262 currency needs an already committed acquiredAmount; formatting never advances random state or awards loot.")
				return item(source, token, acquired, "Unknown acquired currency.") + \
					number(source, token, context.acquired_amount, "Invalid acquired currency amount.")
			return item(source, token, acquired, "$8262 acquired item needs acquiredItemId or itemId; inventory mutation belongs to the caller.")
		0xD59F: return item(source, token, context.previous_item_id, "$D59F needs previousItemId ($6E); it is distinct from F3 current item.")
		0xD565:
			var tactic_row = database.tactic(context.tactic_id)
			return tactic_row.name if tactic_row != null else unknown(source, token, "$D565 needs tacticId ($4D).")
		0xD549:
			var target := character(source, token, context.target_id, "$D549 needs targetId ($4B).")
			return target if target == token else target + (" " if context.target_id >= 8 else "")
		0xD6F3:
			var value = context.amount
			if value == null and (source.id == 0x52 or source.id == 0x6A):
				value = context.price
			return number(source, token, value, "$D6F3 needs the current amount (or the sale/service price for dialogue052/06A).")
		0x99D8: return number(source, token, context.experience_reward, "Experience reward context is missing; rewards must not be recomputed or awarded twice.")
		0x9A38: return number(source, token, context.gold_reward, "Gold reward context is missing.")
		0x9A61: return number(source, token, context.food_reward, "Food reward context is missing.")
		0x91B1:
			if context.inn_price != null:
				return number(source, token, context.inn_price, "Invalid inn price.")
			if state != null and state.parent_place >= 0x50 and state.parent_place < 0x80:
				var prices = table("innPriceByParentPlace")
				if prices != null and state.parent_place < prices.size():
					return number(source, token, int(prices[state.parent_place]) * state.party_count, "Invalid original inn price.")
			return unknown(source, token, "$91B1 needs innPrice or a valid parent-city stack and party count.")
		0x9F24:
			if context.remaining_experience != null:
				return number(source, token, context.remaining_experience, "Invalid remaining experience.")
			if state != null:
				return number(source, token, Progression.remaining_experience(state.level, state.experience, state.campaign_cleared), "Invalid remaining experience.")
			return unknown(source, token, "$9F24 requires the current level and total experience.")
		0xD58A:
			if context.name_table_value != null:
				return context.name_table_value
			return unknown(source, token, "$D58A requires a verified bank0C name-table value; analyst place labels are not substituted.")
		_:
			@warning_ignore("integer_division")
			var slot: int = (address - 0xB445) / 4
			var order = context.party_order
			if order == null and state != null:
				order = state.formation.duplicate()
			if order == null:
				return unknown(source, token, "Ending list needs the seven-slot party order.")
			if slot >= order.size() or order[slot] < 0 or order[slot] == 0xFF:
				return ""
			return character(source, token, order[slot], "Ending party slot references an unknown character.")


static func declared_callback(source, kind: int, address: int) -> bool:
	if source.callbacks != null:
		for callback in source.callbacks:
			if callback.kind == kind and callback.address == address:
				return true
	return false


static func parse(hex: String) -> int:
	return hex.hex_to_int()


func character(source, token: String, id: int, reason: String) -> String:
	var value = null if id < 0 else database.character(id)
	return value.name if value != null and not value.name.is_empty() else unknown(source, token, reason)


func item(source, token: String, id: int, reason: String) -> String:
	var value = null if id < 0 else database.item(OfficerLoot.inventory_id(id))
	return value.name if value != null and not value.name.is_empty() else unknown(source, token, reason)


func number(source, token: String, value, reason: String) -> String:
	return str(value) if value != null and value >= 0 else unknown(source, token, reason)


func unknown(source, token: String, reason: String) -> String:
	var diagnostic := RomTextDiagnostic.new()
	diagnostic.dialogue_id = source.id
	diagnostic.token = token
	diagnostic.reason = reason
	diagnostics.append(diagnostic)
	return token


func table(name: String):
	if database.data.extra_tables != null:
		for table in database.data.extra_tables:
			if table.name == name:
				return table.values
	return null


## Original bitmap advances; no system-font measuring or fixed character count.
func advance(unicode: int) -> int:
	if unicode == 32:  # ' '
		return 8
	if unicode == 0x3000:  # 全角空格
		return 16
	var glyph = database.glyph(unicode)
	if glyph == null and unicode >= 33 and unicode <= 126:  # '!'..'~' 全角回退
		glyph = database.glyph(unicode + 0xFEE0)
	return 16 if glyph == null else glyph.advance


func measure(text) -> int:
	var maximum := 0
	var width := 0
	var source: String = "" if text == null else text
	for index in source.length():
		var unicode: int = source.unicode_at(index)
		if unicode == 10 or unicode == 12:  # '\n' '\f'
			maximum = maxi(maximum, width)
			width = 0
		else:
			width += advance(unicode)
	return maxi(maximum, width)


func wrap_text(text, maximum_width: int) -> Array:
	if maximum_width < 16:
		push_error("ArgumentOutOfRangeException: maximumWidth")
		return []
	var lines: Array = []
	var line := ""
	var width := 0
	var source: String = "" if text == null else text
	for index in source.length():
		var unicode: int = source.unicode_at(index)
		if unicode == 10:  # '\n'
			lines.append(line)
			line = ""
			width = 0
			continue
		var advance := self.advance(unicode)
		if width + advance > maximum_width and line != "":
			lines.append(line)
			line = ""
			width = 0
		line += source[index]
		width += advance
	# A terminal newline positions the caret, it does not add an empty page.
	if line != "" or lines.is_empty():
		lines.append(line)
	return lines


func paginate_portrait(text, has_portrait: bool) -> Array:
	return paginate(text, 168 if has_portrait else 226, 4)


func paginate(text, maximum_width: int, lines_per_page: int = 4) -> Array:
	if lines_per_page < 1:
		push_error("ArgumentOutOfRangeException: linesPerPage")
		return []
	var pages: Array = []
	var text_value: String = "" if text == null else text
	var parts := text_value.split("\f")
	for part in parts:
		var lines: Array = wrap_text(part, maximum_width)
		var first := 0
		while first < lines.size():
			pages.append("\n".join(lines.slice(first, first + mini(lines_per_page, lines.size() - first))))
			first += lines_per_page
	return pages
