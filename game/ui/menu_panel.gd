class_name MenuPanel
extends RefCounted
## 菜单内容、光标和按键响应。几何尺寸使用逻辑像素。

var title: String = ""
var entries: Array = []
var back: Callable = Callable()
var selection: int = 0
var fc_layout: bool = false
var source_menu: bool = false
var show_cursor: bool = true
var source_cursor_retained: bool = false
var source_cursor_ticks: int = 0
var source_cursor_accumulator: float = 0.0
var retain_during_dialogue: bool = false
var uses_wide_canvas: bool = false
var dialogue_backdrop = null
var actor_window_override: Callable = Callable()
var background_draw: Callable = Callable()
var foreground_draw: Callable = Callable()
## 绘制时传入当前菜单，回调无需捕获菜单本身，避免引用循环。
var content_draw: Callable = Callable()
var selection_changed: Callable = Callable()
## 行内选项与纵向列表混排时，由页面决定每次移动的目标。
var move_target: Callable = Callable()
## 允许没有可选物品的装备页也响应左右换人。
var horizontal_action: Callable = Callable()
var wrap_selection: bool = true
var columns: int = 1
var text_left: int = 15
var text_top: int = 7
var column_width: int = 80
var x: int = 4
var y: int = 6
var width: int = 248
var height: int = 228
var visible_rows: int = 9
var row_height: int = 20

func _init(title: String, entries: Array, back: Callable) -> void:
	self.title = title
	self.entries = entries
	self.back = back

var actor_window_bounds: Rect2i:
	get:
		if actor_window_override.is_valid():
			return actor_window_override.call(self)
		return Rect2i(x - 1, y - 1, width + 2, height + 2)

var visible_selection: int:
	get:
		return selection if show_cursor and (not source_menu or source_cursor_retained or (source_cursor_ticks & 16) == 0) else -1

func tick_source_cursor(delta_time: float) -> void:
	if not source_menu or source_cursor_retained:
		return
	source_cursor_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
	var ticks := int(source_cursor_accumulator)
	source_cursor_accumulator -= float(ticks)
	source_cursor_ticks += ticks

func retain_source_cursor() -> void:
	source_cursor_retained = true

func move(delta: int, horizontal := false) -> void:
	if entries.size() != 0:
		var next: int = move_target.call(selection, delta, horizontal) if move_target.is_valid() else selection + delta
		if not wrap_selection and (next < 0 or next >= entries.size()):
			return
		selection = (next + entries.size()) % entries.size()
		if selection_changed.is_valid():
			selection_changed.call(selection)

func draw(screen, art: RomArt) -> void:
	if screen is UiScene and screen.section.name == &"DialogueBox":
		screen.use_section(&"Menu")
	if background_draw.is_valid():
		background_draw.call(screen, art)
	if content_draw.is_valid():
		content_draw.call(screen, art, self)
		if foreground_draw.is_valid():
			foreground_draw.call(screen, art)
		return
	if source_menu:
		UiSkin.frame(screen, Rect2i(self.x, self.y, width, height))
	elif fc_layout:
		# BattleView.DrawFrame；源实现即下行 RpgPanelStyle.Frame。
		RpgPanelStyle.frame(screen, self.x, self.y, width, height)
	else:
		screen.box(self.x, self.y, width, height)
	if not fc_layout:
		art.text(screen, title, self.x + 12, self.y + 8, null, width - 24)
	@warning_ignore("integer_division")
	var first: int = selection / visible_rows * visible_rows
	var top := self.y + text_top
	if source_menu and fc_layout:
		var rows := ceili(float(mini(entries.size() - first, visible_rows)) / columns)
		top = UiSkin.centered_rows_top(Rect2i(self.x, self.y, width, height), rows, row_height)
	for i in range(first, mini(first + visible_rows, entries.size())):
		var entry := i - first
		@warning_ignore("integer_division")
		var x: int = self.x + text_left + (entry % columns) * column_width if fc_layout else self.x + 20
		@warning_ignore("integer_division")
		var y: int = top + (entry / columns) * row_height if fc_layout else self.y + 34 + entry * row_height
		var max_width: int = mini(column_width - 8, self.x + width - 7 - x) if fc_layout else width - 28
		if source_menu:
			UiSkin.choice_row(screen, entries[i].menu_label,
				Rect2i(x - text_left + 2, y, max_width + text_left - 2, row_height),
				10, i == visible_selection)
			continue
		if show_cursor and i == selection:
			RpgPanelStyle.focus(screen, x - 10, y, max_width + 12, mini(16, row_height))
		if i == visible_selection:
			art.cursor(screen, x - (8 if fc_layout else 12), y + (8 if fc_layout else 5))
		var tint = RpgPanelStyle.accent if show_cursor and i == selection else null
		art.text(screen, entries[i].menu_label, x, y, tint, max_width)
	if not fc_layout and entries.size() > visible_rows:
		art.text(screen, str(selection + 1) + "/" + str(entries.size()), self.x + width - 68, self.y + height - 18, null, 64)
	if foreground_draw.is_valid():
		foreground_draw.call(screen, art)
