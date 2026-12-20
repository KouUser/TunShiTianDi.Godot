class_name RecordPanel
extends MenuPanel
## 三个档位共用同一页。只在翻页或完成写入时取一次快照，绘制时不读盘。

const ROW_HEIGHT := 69
const MAX_WIDTH := 352
const HIGHLIGHT := Color8(75, 59, 34, 210)
const RULE := Color8(163, 147, 118, 148)
const DIM := Color8(0, 0, 0, 148)

var slots: Array = []
var question := ""
var focus_slot := 0


func _init(heading: String, on_back: Callable) -> void:
	super(heading, [], on_back)
	uses_wide_canvas = true
	fc_layout = true
	source_menu = true


static func duration(seconds: float) -> String:
	if seconds < 0:
		return "--:--:--"
	var total := floori(seconds)
	return "%02d:%02d:%02d" % [floori(total / 3600.0), floori(total / 60.0) % 60, total % 60]


static func local_date(stamp: int) -> String:
	if stamp <= 0:
		return ""
	var local := stamp + int(Time.get_time_zone_from_system()["bias"]) * 60
	return Time.get_datetime_string_from_unix_time(local, true).left(16)


static func location(database, state) -> String:
	if state.rift_stage > 0:
		if TimeRiftMap.SITE_NAMES.has(state.place):
			var site: int = state.parent_place if state.place == TimeRiftMap.ROOMS else state.place
			return "%d·%s" % [state.rift_stage, TimeRiftMap.SITE_NAMES[site]]
		return "%d·%s" % [state.rift_stage, TimeRiftMap.NAMES[state.rift_stage]]
	if state.campaign_cleared:
		return "时空已破" if state.rift_clears > 0 else "通关·洛阳" if state.place == 81 else "已通关"
	var place = database.place(state.place)
	if place != null and not place.name.is_empty() and place.name.length() <= 5:
		return place.name
	if place != null and place.category == 2:
		return "洞窟"
	# 通用民房、记录所等室内地图共用编号，城名取进入该房间时的返回点。
	for i in range(state.returns.size() - 1, -1, -1):
		var parent = database.place(state.returns[i].place)
		if parent != null and parent.id != 0 and not parent.name.is_empty() and parent.name.length() <= 5:
			return parent.name
	return "室内" if state.place < 6 else ""


static func snapshot(database, info) -> Dictionary:
	var row := {"slot": info.slot, "kind": info.kind, "empty_text": "存档为空"}
	match info.kind:
		RecordRules.RecordSlotKind.UNREADABLE:
			row.empty_text = "无法读取，原文件已保留"
		RecordRules.RecordSlotKind.ESTABLISHED_UNSTARTED:
			row.empty_text = "尚未开始游戏"
		RecordRules.RecordSlotKind.STARTED:
			var state = info.state
			row.level = state.level
			row.location = location(database, state)
			row.date = local_date(info.saved_at)
			row.duration = duration(state.play_seconds)
			row.values = [str(state.experience), str(state.food), str(state.gold), row.duration]
			row.party = []
			for id in state.formation:
				var officer = database.character(id)
				row.party.append([id, officer.name if officer != null else ""])
	return row


func draw(screen, art: RomArt) -> void:
	if slots.is_empty():
		_draw_main(screen)
	else:
		_draw_slots(screen, art)
	if not question.is_empty():
		_draw_question(screen)


func _draw_main(screen) -> void:
	if not question.is_empty():
		return
	var board := Rect2i(75, 112, 106, 16 + 21 * entries.size())
	UiSkin.frame(screen, board)
	for i in entries.size():
		var line := Rect2i(board.position.x + 5, board.position.y + 8 + 21 * i, board.size.x - 10, 21)
		UiSkin.choice_row(screen, entries[i].menu_label, line, 12, selection == i, true)


func _draw_slots(screen, art: RomArt) -> void:
	var w := mini(MAX_WIDTH, screen.canvas_width - 8)
	var left := (256 - w) >> 1
	screen.fill(-screen.center_offset_x, 0, screen.canvas_width, 240, DIM)
	UiSkin.frame(screen, Rect2i(left, 3, w, 234))
	var accent := RpgPanelStyle.accent
	_text(screen, title, left, 7, w, 15, 11, accent, HORIZONTAL_ALIGNMENT_CENTER)
	for sign_x in [left + 14, 170]:
		screen.fill(sign_x, 14, (w >> 1) - 56, 1, RULE)
	var chosen := focus_slot if focus_slot > 0 else selection + 1
	for i in slots.size():
		var row: Dictionary = slots[i]
		var top := 23 + i * ROW_HEIGHT
		var selected: bool = int(row.slot) == chosen
		if selected:
			screen.fill(left + 5, top, w - 10, ROW_HEIGHT - 2, HIGHLIGHT)
			UiSkin.get_right_cursor(screen, Rect2i(left + 9, top + 29, 6, 10))
		if i > 0:
			screen.fill(left + 12, top - 2, w - 24, 1, RULE)
		var ink: Color = accent if selected else UiSkin.white
		var x0 := left + 20
		var span := w - 31
		if row.kind != RecordRules.RecordSlotKind.STARTED:
			_text(screen, "存档 %d" % row.slot, x0, top + 24, 44, 18, 10, ink)
			_text(screen, row.empty_text, x0 + 45, top + 24, span - 52, 18, 10, UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)
			continue
		_text(screen, "存档 %d" % row.slot, x0, top, 40, 14, 10, ink)
		_text(screen, "等级 %d" % row.level, x0 + 44, top, 43, 14, 9)
		_text(screen, row.location, x0 + 89, top, span - 170, 14, 9, UiSkin.muted)
		_text(screen, row.date, x0 + span - 85, top, 85, 14, 9, UiSkin.muted, HORIZONTAL_ALIGNMENT_RIGHT)
		_draw_party(screen, art, row.party, x0, top, span)
		_draw_values(screen, row.values, x0, top + 53, span)


static func _draw_party(screen, art: RomArt, members: Array, left: int, top: int, span: int) -> void:
	var count := mini(members.size(), 7)
	var step := mini(44, floori(span / 7.0))
	var start := left - ((step - 28) >> 1)
	for i in count:
		var member: Array = members[i]
		var x0 := start + step * i
		var box := Rect2i(left + step * i, top + 14, 28, 28)
		UiSkin.scaled_portrait(screen, art, member[0], box, true)
		_text(screen, member[1], x0, top + 42, step, 11, 8, UiSkin.white, HORIZONTAL_ALIGNMENT_CENTER)


static func _draw_values(screen, values: Array, left: int, top: int, span: int) -> void:
	var labels := ["经验", "兵粮", "金钱", "用时"]
	var size := 9 if span >= 270 else 8
	for i in labels.size():
		var x0 := left + ((span * i) >> 2)
		var width0 := (span >> 2) - (2 if i < 3 else 0)
		_text(screen, labels[i], x0, top, 2 * size + 1, 13, size, RpgPanelStyle.accent)
		_text(screen, values[i], x0 + size * 2 + 3, top, width0 - size * 2 - 3, 13, size)


func _draw_question(screen) -> void:
	screen.fill(-screen.center_offset_x, 0, screen.canvas_width, 240, DIM)
	var lines := question.split("\n")
	var h := 20 + lines.size() * 15 + entries.size() * 17
	var top := (240 - h) >> 1
	screen.fill(27, top + 2, 202, h - 4, Color.BLACK)
	UiSkin.frame(screen, Rect2i(25, top, 206, h))
	for i in lines.size():
		_text(screen, lines[i], 32, top + 8 + i * 15, 192, 15, 10, RpgPanelStyle.accent, HORIZONTAL_ALIGNMENT_CENTER)
	for i in entries.size():
		var line := Rect2i(90, top + 11 + lines.size() * 15 + 17 * i, 76, 17)
		UiSkin.choice_row(screen, entries[i].menu_label, line, 10, selection == i, true)


static func _text(screen, caption: String, x0: int, y0: int, w: int, h: int, size: int,
		ink = null, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	UiSkin.text(screen, caption, x0, y0, w, h, size, ink, align, VERTICAL_ALIGNMENT_CENTER)

