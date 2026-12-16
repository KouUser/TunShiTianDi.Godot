class_name CanvasReference
extends RefCounted

const MapReference := preload("res://tests/reference/map_reference.gd")
## 仅供测试使用。保留固定分辨率的对照图，以检测相机偏移、图块和站位回归。
## 游戏和导出包均不依赖这个模块。

var screen := PixelScreen.new()
var extended_world: PixelScreen
var current: PixelScreen


static func of(app: GameApplication) -> CanvasReference:
	if not app.has_meta(&"reference_canvas"):
		app.set_meta(&"reference_canvas", CanvasReference.new())
	return app.get_meta(&"reference_canvas")


func render(app: GameApplication) -> PixelScreen:
	app.prepare_field_windows()
	var width := app.hud_width()
	if width == 256:
		current = screen
	elif current == null or current.canvas_width != width:
		current = PixelScreen.new(width, true)
	current.clear(Color8(0, 0, 0, 255))
	if app.mode == ScreenMode.ENDING:
		ending(app)
		return current
	if app.records_active:
		GameRecords.draw_original_records(app, current)
	elif app.mode == ScreenMode.TITLE:
		draw_title(app.title_view, current, app.title_clock.frame, app.title_accumulator)
	elif app.mode == ScreenMode.OPENING:
		draw_original_new_game_opening(app, current)
	elif app.mode == ScreenMode.STATISTICS:
		GameOfficerSheet.draw_officer_sheet(app, current)
	elif app.viewing_battle_officer():
		GameOfficerSheet.draw_selected_enemy(app, current)
	elif app.battle != null and (app.mode == ScreenMode.BATTLE or app.battle_menu_active):
		app.battle_controller.draw(current)
	elif app.opening_oath_scene:
		draw_oath_illustration(app, current)
	elif app.uses_extended_world() and app.mode != ScreenMode.TRANSITION:
		var step := clampf(app.movement, 0.0, 1.0) if app.moving else 1.0
		draw_world(app.world_view, current, app.state, app.visual_x, app.visual_y, app.clock, step, app.moving)
		var wide := app.wide_canvas_width()
		if extended_world == null or extended_world.canvas_width != wide:
			extended_world = PixelScreen.new(wide)
		extended_world.clear(Color8(0, 0, 0, 255))
		draw_world(app.world_view, extended_world, app.state, app.visual_x, app.visual_y, app.clock, step, app.moving)
	app.draw_overlay(current)
	current.present()
	return current


func ending(app: GameApplication) -> void:
	var stage = GameEnding.ending_stage(app)
	if stage.black:
		return
	if stage.content == "Prelude":
		draw_world(app.world_view, current, app.state, app.visual_x, app.visual_y, app.clock, 1.0, false)
		if app.ending_prelude_menu != null and app.ending_prelude_menu.retain_during_dialogue:
			app.ending_prelude_menu.draw(current, app.art)
		if app.ending_prelude_dialogue != null:
			app.ending_prelude_dialogue.draw(current, app.art, app.clock)
	elif stage.content == "Map":
		draw_world(app.world_view, current, app.ending_render_state, GameEnding.ending_visual_x(app),
				GameEnding.ending_visual_y(app), GameEnding.ending_water_clock(app), 1.0, false, false,
				true, app.ending_render_state.place == 0)
		GameEnding.collect_ending_actors(app, current.canvas_width)
		for pose in app.ending_actors:
			app.art.world_character(current, pose.id, pose.direction, pose.animation, pose.x, pose.y, pose.flip_x)
	elif stage.content == "Card":
		draw_credits(current, stage.card, app.art, app.ending_logo_card)
	current.apply_brightness(GameEnding.ending_brightness(app))


static func draw_world(view: WorldView, screen: PixelScreen, state, visual_x: float, visual_y: float, clock: float,
		step_progress: float, moving: bool = false, draw_actors: bool = true,
		draw_map: bool = true, fill_uncovered: bool = false) -> void:
	var category: int = view.navigation.category(state.place)
	var has_shore_art: bool = view.art.uses_lousang_art(state.place, category)
	screen.draw_layer = "Map"
	var opened_chests: int = ChestMapRules.opened_mask(state, state.place)
	@warning_ignore("integer_division")
	var side_tiles_pixels: int = (screen.canvas_width - GameDisplay.LOGICAL_WIDTH) / 2
	var camera_x: int = roundi(visual_x - WorldVisualRules.CAMERA_ANCHOR_X) - side_tiles_pixels
	var camera_y: int = roundi(visual_y - WorldVisualRules.CAMERA_ANCHOR_Y)
	# ROM records reserve sixteen rows; the original D7B1 scroll/move
	# routine skips storage row fifteen. Draw in continuous 15-row space.
	var first_x: int = floori(camera_x / 16.0)
	var first_y: int = floori(camera_y / 16.0)
	var reference = view.get_meta(&"map_reference", null) if view.has_meta(&"map_reference") else null
	if reference == null:
		reference = MapReference.new(view.database)
		view.set_meta(&"map_reference", reference)
	var scenery_map: PlaceMap = reference.map_for(state.place, category)
	var frame: int = int(clock * 60.0)
	if draw_map:
		for row in range(0, 17):
			@warning_ignore("integer_division")
			for column in range(0, (screen.canvas_width + 15) / 16 + 1):
				var x: int = first_x + column
				var continuous_y: int = first_y + row
				var y: int = ViewportRules.continuous_tile_y_to_encoded_tile_y(continuous_y)
				var draw_x: int = x * 16 - camera_x - screen.center_offset_x
				var draw_y: int = continuous_y * 16 - camera_y
				var block: int = view.database.rom_block_at(x, y, category, state.map_variants, state.place, opened_chests) \
					if fill_uncovered else \
					view.database.block_at(x, y, category, state.map_variants, state.place, opened_chests)
				var soil_offset: int = -1
				if scenery_map != null and not fill_uncovered:
					var resolved: Array = reference.cell(scenery_map, x, y, state, opened_chests)
					if resolved[0] != -1:
						block = resolved[0]
					soil_offset = resolved[1]
				var shore: int = 0
				if has_shore_art and WorldVisualRules.water_mask(category, block) == 15:
					shore = view.shore_edges(state, x, continuous_y, category, opened_chests)
				view.art.map_block(screen, block, category, draw_x, draw_y, frame, state.place, shore)
				if soil_offset >= 0:
					_blit_tent_soil(view, reference.catalog, screen, soil_offset, draw_x + soil_offset, draw_y)
	if not draw_actors:
		return
	view.collect_actors(screen.canvas_width, state, visual_x, visual_y, step_progress, view.actor_draws)
	for actor in view.actor_draws:
		var draw_x2: int = actor.x - screen.center_offset_x
		if actor.bed:
			view.art.bed_character(screen, actor.id, draw_x2, actor.y)
		else:
			view.art.world_character(screen, actor.id, actor.direction, actor.animation, draw_x2, actor.y, actor.flip_x)



static func _blit_tent_soil(view: WorldView, catalog: MapCatalog, screen: PixelScreen, soil_offset: int, draw_x: int, draw_y: int) -> void:
	var strip: Dictionary = catalog.tent_soil_strip(soil_offset)
	var block: int = int(strip["block"])
	var image: PixelImage = view.art.maps[int(strip["category"])]
	if image == null:
		return
	@warning_ignore("integer_division")
	screen.blit(image, (block & 15) * 16 + int(strip["x"]), (block >> 4) * 16,
			int(strip["width"]), 16, draw_x, draw_y)

static func draw_title(view: TitleView, target: PixelScreen, frame: int, subframe: float = 0.0) -> void:
	target.draw_layer = "Opening"
	if view.data == null or view._card == null:
		return
	var time: float = frame + subframe
	# Keep the cleared black viewport until the first title scanline.
	if frame < 20:
		return
	if frame <= 147:
		@warning_ignore("integer_division")
		var stage: int = mini(31, (frame - 20) / 4)
		for part in view._scan[stage]:
			blit_tv(target, view._card, part.source_x, part.source_y, part.width,
				mini(part.height, 96 - part.source_y), part.x, part.y, false,
				TitleView.scan_exit.brightness_at(time))
		return
	if frame <= 227:
		var caption: float = TitleView.caption_reveal.brightness_at(time)
		blit_tv(target, view._card, 0, 0, 256, 80, 0, 0, false, TitleView.logo_reveal.brightness_at(time))
		blit_tv(target, view._card, 0, 80, 256, 16, 0, 80, false, caption)
		draw_title_labels(target, caption)
		return
	if frame <= view.data.attract_start_frame:
		blit_tv(target, view._card, 0, 0, 256, 96, 0, 0, false)
		draw_title_labels(target, 1.0)
		return
	var page: int = -1
	for candidate in view.data.groups:
		if frame >= candidate.start_frame:
			page = candidate.index
	var exit: TitleView.IntroFade = view.data.global_fades[page + 1]
	var brightness: float = ScreenFade.new(exit.start_frame, exit.end_frame - exit.start_frame, true).brightness_at(time)
	if page < 0:
		blit_tv(target, view._card, 0, 0, 256, 96, 0, 0, false, brightness)
	else:
		var group: TitleView.IntroGroup = view.data.groups[page]
		if frame < group.display_frame:
			return
		var shift: int = 0 if group.slide_frame < 0 else maxi(0, 248 - (frame - group.slide_frame) * 8)
		for slot in group.portraits.size():
			var x: int = 192 - shift if slot == 1 else 16 + shift
			blit_tv(target, view._art.character_portrait(group.portraits[slot]), 0, 0, 48, 48,
				x, 32 + slot * 64, slot == 1, brightness)
	for row in view.data.text_rows:
		if row.page != page or frame < row.fade_frame + 1:
			continue
		var reveal: float = 1.0 if row.palette_group == 1 else ScreenFade.new(row.fade_frame, 20, false).brightness_at(time)
		var color := TitleView.text_color(reveal * brightness)
		for glyph in row.glyphs:
			if not glyph.space and frame >= glyph.load_frame + 1:
				view._art.reference_glyph(target, glyph.code, glyph.x, glyph.y, color)


static func draw_title_labels(target, brightness: float) -> void:
	var color := TitleView.text_color(brightness)
	var left := 8
	var width := GameDisplay.LOGICAL_WIDTH - left * 2
	UiSkin.text(target, "按 J 开始", left, 124, width, 20, 13, color, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
	UiSkin.text(target, "© 本宫企划／集英社", left, 174, width, 15, 9, color, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
	UiSkin.text(target, "© CAPCOM 1989", left, 200, width, 15, 9, color, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)


static func blit_tv(target, image: PixelImage, sx: int, sy: int, width: int,
		height: int, x: int, y: int, flip: bool, brightness: float = 1.0) -> void:
	var left: int = maxi(8, x)
	var right: int = mini(248, x + width)
	var top: int = maxi(8, y)
	var bottom: int = mini(232, y + height)
	if right <= left or bottom <= top:
		return
	var source_x: int = sx + (width - (right - x) if flip else left - x)
	target.blit(image, source_x, sy + top - y, right - left, bottom - top, left, top, flip, ScreenFade.tint(brightness))

static func draw_original_new_game_opening(app, target) -> void:
	var phase: int = OpeningRules.phase_at(app.new_game_opening_frame)
	target.draw_layer = "Opening"
	if phase == OpeningRules.OpeningPhase.OATH:
		draw_oath_illustration(app, target)
		return
	if phase != OpeningRules.OpeningPhase.HEROES:
		return
	for slot in range(2, -1, -1):
		var pose: Array = OpeningRules.get_pose(app.new_game_opening_frame, slot)
		@warning_ignore("unused_variable")
		var _ok: bool = pose[0]
		app.art.character(target, 0xA8 + slot, pose[3], pose[4], pose[1], pose[2], pose[5])


static func draw_oath_illustration(app, target) -> void:
	target.blit(app.art.opening_oath, 0, 0, GameDisplay.LOGICAL_WIDTH, 144, 0, 0)

static func draw_credits(screen, card: int, art: RomArt, logo_card: PixelImage) -> void:
	if card < EndingCredits.STAFF.size():
		var staff: Array = EndingCredits.STAFF[card]
		center(screen, staff[0], 128, 42, 228, 23, 15)
		var officers: Array = staff[1]
		for i in officers.size():
			var middle: int = 128 if officers.size() == 1 else 68 + i * 120
			art.portrait_bounds(screen, officers[i], Rect2i(middle - 28, 77, 56, 56), i == 1)
		center(screen, EndingCredits.AUTHOR, 128, 148, 226, 18, 11)
		return
	if card == EndingCredits.STAFF.size():
		center(screen, "制作人", 128, 79, 232, 23, 15)
		center(screen, EndingCredits.AUTHOR, 128, 122, 226, 23, 14)
		return

	screen.blit(logo_card, 76, 96, 104, 16, 76, 96)
	center(screen, "感谢你一路相伴，", 128, 145, 232, 20, 12)
	center(screen, "玩到最后！", 128, 167, 232, 20, 12)


static func center(screen, text: String, center_x: int, y: int, width: int, height: int, font_size: int) -> void:
	@warning_ignore("integer_division")
	UiSkin.text(screen, text, center_x - width / 2, y, width, height, font_size,
		UiSkin.untinted, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
