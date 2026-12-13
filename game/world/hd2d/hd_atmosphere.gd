class_name HdAtmosphere
extends Node3D
## 正交相机前的环境层。粒子在一批四边形上运动，光束和粒子都先于人物绘制。

enum Kind { CLEAR, SNOW, PETALS, DUST, CITY, COAST, BREEZE }

## 每 400 × 240 个原图像素的粒子数，顺序与 Kind 一致。
const COUNTS := [0, 52, 12, 24, 16, 14, 9]
const TERRAIN := BattleBackdrop.BackdropTerrain

@onready var drift: MultiMeshInstance3D = $Drift
@onready var shafts: MeshInstance3D = $Sunbeams
@onready var particles: ShaderMaterial = drift.material_override
@onready var rays: ShaderMaterial = shafts.material_override

var kind := Kind.CLEAR
var strength := 0.0
var _extent := Vector2i.ZERO


func clear() -> void:
	_select(Kind.CLEAR)


## 雪线按队伍附近实际铺出的地块判定，城门、桥梁、河岸处保留周边的雪。
func field(layout: PlaceTerrain, blocks: Dictionary[Vector2i, int], cell: Vector2i) -> void:
	var place := layout.place_id
	if place in MapSceneryRules.SNOW_TOWNS or place in [40, 104]:
		# 广宗山道和常山关分别使用大地图、营寨图集。
		_select(Kind.SNOW)
	elif layout.category == 0:
		var snow := 0
		for y in range(cell.y - 2, cell.y + 3):
			for x in range(cell.x - 2, cell.x + 3):
				if blocks.get(Vector2i(x, y), -1) in WorldVisualRules.SNOW_LAND:
					snow += 1
		_select(Kind.SNOW, smoothstep(1.0, 14.0, snow))
	elif place == PlaceMap.LOU_SANG_PLACE:
		_select(Kind.PETALS)
	elif layout.category == 5:
		_select(Kind.CITY)
	elif layout.category == 4 and place not in TerrainPage.TENT_ROOMS:
		_select(Kind.DUST)
	else:
		_select(Kind.CLEAR)


## 雪原遇敌沿用开战处的降雪，不改变用于判定计策的战场地形。
func battle(terrain: int, snowfall: float) -> void:
	if terrain == TERRAIN.CAVE:
		_select(Kind.CLEAR)
	elif snowfall > 0.0:
		_select(Kind.SNOW, snowfall * 0.72)
	else:
		match terrain:
			TERRAIN.WATER:
				_select(Kind.COAST)
			TERRAIN.FOREST:
				_select(Kind.BREEZE)
			TERRAIN.CITY:
				_select(Kind.CITY, 0.68)
			TERRAIN.FORTIFIED_CAMP, TERRAIN.MOUNTAIN_PASS, TERRAIN.HILLS:
				_select(Kind.DUST, 0.75)
			_:
				_select(Kind.CLEAR)


func _select(effect: Kind, weight := 1.0) -> void:
	if weight <= 0.0:
		effect = Kind.CLEAR
	if effect == Kind.CLEAR:
		weight = 0.0
	if kind == effect and strength == weight:
		return
	kind = effect
	strength = weight
	visible = kind != Kind.CLEAR
	shafts.visible = kind in [Kind.CITY, Kind.COAST]
	particles.set_shader_parameter("kind", kind)
	particles.set_shader_parameter("strength", strength)
	if shafts.visible:
		rays.set_shader_parameter("coast", kind == Kind.COAST)
		rays.set_shader_parameter("strength", strength)
	_update_count()


func resize(extent: Vector2i) -> void:
	if extent == _extent:
		return
	_extent = extent
	particles.set_shader_parameter("extent", Vector2(extent))
	rays.set_shader_parameter("aspect", float(extent.x) / extent.y)
	shafts.scale = Vector3(extent.x, extent.y, 1.0) / HdField.TILE
	_update_count()


func _update_count() -> void:
	var count := roundi(COUNTS[kind] * _extent.x * _extent.y / (400.0 * 240.0))
	var batch := drift.multimesh
	if count > batch.instance_count:
		batch.instance_count = count
		for i in count:
			batch.set_instance_transform(i, Transform3D.IDENTITY)
	batch.visible_instance_count = count


## 实景和过门快照使用同一时钟与镜头原点，独立战场使用着色器时间。
func scroll(origin: Vector2, clock: float) -> void:
	if kind == Kind.CLEAR:
		return
	particles.set_shader_parameter("origin", origin)
	particles.set_shader_parameter("seconds", clock)
	if shafts.visible:
		rays.set_shader_parameter("offset", (origin.x - origin.y * 0.55) / _extent.y)
		rays.set_shader_parameter("seconds", clock)
