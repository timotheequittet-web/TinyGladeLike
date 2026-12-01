class_name BastideFireflies
extends Node3D
## Lucioles du soir : elles s'allument au crépuscule (BastideGlow.night) au-dessus
## des étangs, le long de leurs rives, et un peu autour des maisons. Une seule
## MultiMesh sans ombre ; la dérive et le clignotement sont calculés dans le shader.
## Placées de nouveau seulement quand une construction change.

const SHADER := preload("res://addons/bastide/shaders/bastide_firefly.gdshader")

@export var site: BastideBuildSite
## Lucioles par mètre de rive d'étang.
@export var per_shore_meter := 1.4
## Lucioles autour de chaque maison.
@export var per_house := 8
@export var max_count := 420
@export var size := 0.11

var _mm: MultiMeshInstance3D
var _mat: ShaderMaterial
var _rng := RandomNumberGenerator.new()
var _timer := 1.0
var _signature := ""


func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size) * 2.0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	_mm = MultiMeshInstance3D.new()
	_mm.multimesh = mm
	_mm.material_override = _mat
	_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mm.visible = false
	add_child(_mm)
	if site:
		site.structure_added.connect(_dirty.unbind(1))
		site.structure_changed.connect(_dirty.unbind(1))
		site.structure_removed.connect(_dirty.unbind(1))


func _dirty() -> void:
	_timer = minf(_timer, 0.6)


func _process(delta: float) -> void:
	# Elles n'apparaissent qu'à la nuit tombante (et pas sans cycle jour/nuit).
	var s := smoothstep(0.35, 0.85, BastideGlow.night) if BastideGlow.cycle else 0.0
	_mat.set_shader_parameter(&"strength", s)
	_mm.visible = s > 0.01 and _mm.multimesh.instance_count > 0
	_timer -= delta
	if _timer <= 0.0:
		_timer = 2.0
		_scan()


func _scan() -> void:
	if site == null:
		return
	var spots: Array = []   # [Vector3 base, float rayon de dérive]
	var sig := ""
	for id in site.ids():
		var node := site.node_of(id)
		if node == null or node.curve == null:
			continue
		var pond := node is BastidePond
		var house := node is BastideBuilding
		if not pond and not house:
			continue
		sig += "%d:%s;" % [id, node.global_transform.origin]
		var pts := node.curve.get_baked_points() if pond else PackedVector3Array()
		if pond and pts.size() >= 3:
			var xf := node.global_transform
			var c := Vector3.ZERO
			for p in pts:
				c += p
			c /= pts.size()
			var length := 0.0
			for i in pts.size():
				length += pts[i].distance_to(pts[(i + 1) % pts.size()])
			var n := int(length * per_shore_meter)
			for i in n:
				var p := pts[_rng.randi() % pts.size()]
				# Surtout au-dessus de l'eau près de la rive, quelques-unes au large.
				var k := _rng.randf_range(0.15, 1.15) if _rng.randf() < 0.8 else _rng.randf_range(0.2, 0.7)
				spots.append([xf * c.lerp(p, k), _rng.randf_range(0.5, 1.4)])
		elif house:
			var o := node.global_transform.origin
			var c2 := Vector3.ZERO
			var bp := node.curve.get_baked_points()
			for p in bp:
				c2 += p
			if bp.size() > 0:
				o = node.global_transform * (c2 / bp.size())
			for i in per_house:
				var a := _rng.randf() * TAU
				var r := _rng.randf_range(5.0, 11.0)
				spots.append([o + Vector3(cos(a) * r, 0.0, sin(a) * r), _rng.randf_range(0.8, 2.0)])
	if sig == _signature:
		return
	_signature = sig
	_rng.seed = hash(sig)
	spots.shuffle()
	var count := mini(spots.size(), max_count)
	var mm := _mm.multimesh
	mm.instance_count = count
	var field := BastideTerrain.field_for(self)
	for i in count:
		var p: Vector3 = spots[i][0]
		var ground := field.height(p.x, p.z) if field else p.y
		p.y = maxf(ground, p.y) + _rng.randf_range(0.4, 1.6)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p))
		mm.set_instance_custom_data(i, Color(_rng.randf(), _rng.randf_range(0.25, 0.6),
			_rng.randf_range(0.7, 1.9), spots[i][1]))
	_mm.custom_aabb = mm.get_aabb().grow(3.0)
