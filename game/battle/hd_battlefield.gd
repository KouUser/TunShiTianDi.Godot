class_name HdBattlefield
extends HdField
## 沿用地图的光照，阵位和读数保持原来的 UI 坐标。

# 光照和景深的地面基准，对应 bake_fc2_battle.cjs 中 TOP + 24。关隘加高只调整墙身。
const HORIZONS := [35, 36, 33, 34, 36, 36, 36, 34]
const BATTLE_SHADER := preload("res://game/battle/canvas_battlefield.gdshader")
const PANORAMA_MOTION := preload("res://assets/resources/Rom/Battle/PanoramaMotion.png")
var terrain := -1
var _snowfall := 0.0
var _foot_count := 0


func _ready() -> void:
	atmosphere.particles.set_shader_parameter("battle", true)
	landscape = ShaderMaterial.new()
	landscape.shader = BATTLE_SHADER
	landscape.set_shader_parameter("cloud_noise", CLOUD_NOISE)
	landscape.set_shader_parameter("panorama_motion", PANORAMA_MOTION)
	canvas.ground.material = landscape


func show_ground(kind: int, panorama: Texture2D, dimensions: Vector2i, snowfall := 0.0) -> void:
	_foot_count = 0
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	atmosphere.battle(kind, snowfall)
	if terrain != kind or _snowfall != snowfall:
		_snowfall = snowfall
		landscape.set_shader_parameter("snow", 0.0 if kind == BattleBackdrop.BackdropTerrain.CAVE else clampf(snowfall, 0.0, 1.0))
		landscape.set_shader_parameter("beam_strength", atmosphere.beam_strength())
		var sunlight := 1.0 - 0.55 * clampf(snowfall, 0.0, 1.0)
		if kind == BattleBackdrop.BackdropTerrain.CAVE:
			sunlight = 0.0
		elif kind == BattleBackdrop.BackdropTerrain.FOREST:
			sunlight *= 0.65
		landscape.set_shader_parameter("cloud_strength", sunlight)
	var pixels := dimensions * StitchedMap.DETAIL
	if terrain == kind and pixels == size:
		return
	terrain = kind
	frame_ground(pixels, false)
	var horizon: int = HORIZONS[kind]
	landscape.set_shader_parameter("panorama", panorama)
	landscape.set_shader_parameter("terrain", kind)
	landscape.set_shader_parameter("horizon", float(horizon))
	focus.set_shader_parameter("horizon", float(horizon))


func contact(point: Vector2, fallen: bool) -> void:
	canvas.contact(_foot_count, point, fallen)
	_foot_count += 1


func finish_frame() -> void:
	canvas.hide_unused(_foot_count)
