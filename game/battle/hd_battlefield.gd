class_name HdBattlefield
extends HdField
## 使用地图的正交相机和日光。地平线、墙面有实际高度，阵位和读数保持原来的 UI 坐标。

const HORIZONS := [27, 26, 33, 26, 34, 33, 34, 30]
const BATTLE_SHADER := preload("res://game/battle/battlefield.gdshader")
var terrain := -1
var _foot_count := 0


func _ready() -> void:
	atmosphere.particles.set_shader_parameter("battle", true)
	landscape = ShaderMaterial.new()
	landscape.shader = BATTLE_SHADER
	ground.material_override = landscape
	scenery.material_override = landscape
	camera.rotation.x = -_pitch
	camera.attributes = camera.attributes.duplicate()
	camera.attributes.dof_blur_amount = 0.055


func show_ground(kind: int, panorama: Texture2D, dimensions: Vector2i, snowfall := 0.0) -> void:
	_foot_count = 0
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	atmosphere.battle(kind, snowfall)
	var pixels := dimensions * StitchedMap.DETAIL
	if terrain == kind and pixels == size:
		return
	terrain = kind
	frame_ground(pixels, Vector2.ZERO)
	var span := Vector2(dimensions) / TILE
	var horizon: int = HORIZONS[kind]
	var high := horizon / TILE
	var shape := HdScenery.new()
	shape.strip(HdScenery.Surface.WALL, Rect2(0, 0, span.x, high), high * 0.88, 0.03)
	scenery.mesh = shape.finish()
	landscape.set_shader_parameter("panorama", panorama)
	landscape.set_shader_parameter("terrain", kind)
	landscape.set_shader_parameter("horizon", float(horizon))
	var pass_trim := BattleBackdrop.PASS_WALL_TRIM if kind == BattleBackdrop.BackdropTerrain.MOUNTAIN_PASS else 0
	landscape.set_shader_parameter("trim", Vector2(BattleBackdrop.PASS_WALL_Y, pass_trim))
	var sun: DirectionalLight3D = $Stage/Sun
	sun.light_energy = 0.74 if kind == BattleBackdrop.BackdropTerrain.CAVE else 1.08
	sun.light_color = Color(0.63,0.78,1.0) if kind == BattleBackdrop.BackdropTerrain.CAVE else Color(1,0.89,0.76)


func contact(point: Vector2, fallen: bool) -> void:
	if _foot_count == _contacts.size():
		var shade := MeshInstance3D.new()
		shade.mesh = $Stage/Contact.mesh
		shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		$Stage/Actors.add_child(shade)
		_contacts.append(shade)
	var shadow := _contacts[_foot_count]
	_foot_count += 1
	shadow.position = HdScenery.on_land(point / TILE) + Vector3(0.16, 0.10, 0.012)
	shadow.scale = Vector3(1.21, 1, 0.85) if fallen else Vector3.ONE
	shadow.show()


func finish_frame() -> void:
	for i in range(_foot_count, _contacts.size()):
		_contacts[i].hide()
