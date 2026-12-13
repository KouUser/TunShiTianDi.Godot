class_name SceneCapture
extends RefCounted
## 每张快照只绘制一次。保留 SubViewport 的纹理直到最后一段转场用完它。
## 和实时帧共享关卡、动画、字体等资源，快照中的控件与相机各自独立。

var viewport: SubViewport
var width: int
var ratio: float


func _init(app: GameApplication, canvas_width: int, transparent := false) -> void:
	width = canvas_width
	var window := GameDisplay.render_size()
	var display := GameDisplay.frame_rect(window.x, window.y)
	ratio = display.size.y / 240.0
	viewport = SubViewport.new()
	viewport.name = "FrozenFrame"
	viewport.transparent_bg = transparent
	viewport.size = Vector2i(roundi(canvas_width * ratio), roundi(240 * ratio))
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	app.transition_scene.add_child(viewport)
	viewport.canvas_transform = Transform2D(0.0, (Vector2(viewport.size) - Vector2(window)) * 0.5)
	if not transparent:
		var fill := ColorRect.new()
		fill.name = "Black"
		fill.color = Color.BLACK
		fill.position = -viewport.canvas_transform.origin
		fill.size = viewport.size
		viewport.add_child(fill)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(viewport) and not viewport.is_queued_for_deletion():
		viewport.queue_free()


func texture() -> Texture2D:
	return viewport.get_texture()


func render_world(app: GameApplication, include_party: bool) -> void:
	var world: WorldScene = load("res://game/world/world.tscn").instantiate()
	world.use_stitched_maps = app.world_scene.use_stitched_maps
	viewport.add_child(world)
	world.setup(app.world_view, app.world_scene.backdrop)
	world.render(app.state, app.visual_x, app.visual_y, app.clock,
			clampf(app.movement, 0.0, 1.0) if app.moving else 1.0,
			app.moving, width, include_party)
	world.set_native_active(true)
	world.freeze_frame()


func render_actors(app: GameApplication) -> void:
	var poses := []
	app.world_view.collect_actors(width, app.state, app.visual_x, app.visual_y,
			clampf(app.movement, 0.0, 1.0) if app.moving else 1.0, poses, ratio)
	var root := Node2D.new()
	root.name = "Actors"
	viewport.add_child(root)
	GameDisplay.apply_canvas_layout(root, width, true)
	for pose in poses:
		var actor := WorldScene.ACTOR_SCENE.instantiate() as FieldActor
		root.add_child(actor)
		var id := clampi(pose.id, 0, BattleCharacterArt.CHARACTER_COUNT - 1)
		actor.set_world_actor(app.art.characters.entries[id], pose)
		actor.position = Vector2(pose.x + 8, pose.y + 8)


func render_game(app: GameApplication, retain_opacity: bool, background_only := false) -> void:
	app.prepare_field_windows()
	if app.mode == ScreenMode.TITLE and not app.records_active:
		var title: TitleScene = load("res://game/title/title.tscn").instantiate()
		viewport.add_child(title)
		title.present(app.title_view, app.title_clock.frame, app.title_accumulator)
		return
	if app.uses_extended_world():
		render_world(app, not (background_only or app.capture_world_background_only))
		if background_only:
			return
	var page := app.hud_section()
	var battle: BattleScene
	if page == &"BattleHud":
		battle = load("res://game/battle/battle.tscn").instantiate()
		viewport.add_child(battle)
		battle.setup()
		battle.set_native_active(true)
	if app.mode == ScreenMode.OPENING or app.opening_oath_scene:
		var opening: OpeningScene = load("res://game/title/opening.tscn").instantiate()
		viewport.add_child(opening)
		opening.setup(app)
		opening.set_native_active(true)
		var window := GameDisplay.render_size()
		opening.present(GameDisplay.frame_rect(window.x, window.y).position, ratio, app.opening_oath_scene)
	var hud: UiScene = load("res://game/ui/ui_scene.tscn").instantiate()
	viewport.add_child(hud)
	hud.frozen = not retain_opacity
	if retain_opacity:
		hud._windows = app.ui_scene._windows.duplicate()
	app.update_hud(hud, battle, background_only)
	if battle != null and battle.has_backdrop and battle.terrain_image.visible:
		battle.battlefield.render_target_update_mode = SubViewport.UPDATE_ONCE
