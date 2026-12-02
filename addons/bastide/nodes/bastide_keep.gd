@tool
@icon("res://addons/bastide/editor/icons/bastide_torii.svg")
class_name BastideKeep
extends BastideStructure
## Donjon de château (tenshu) : le repère d'une capitale, visible de loin.
##
## Premier point de la courbe : centre ; second point (facultatif) : vers où regarde
## la façade principale. En jeu : set_points([centre, façade]).

@export_range(2, 7, 1) var storeys := 5:
	set(value):
		storeys = value
		queue_rebuild()

var _points_override := PackedVector3Array()
var _use_override := false


func context_level() -> int:
	return LEVEL_PATH


func _default_curve() -> Curve3D:
	var c := Curve3D.new()
	c.add_point(Vector3.ZERO)
	c.add_point(Vector3(0, 0, 6))
	return c


func set_points(points: PackedVector3Array) -> void:
	_points_override = points
	_use_override = true
	queue_rebuild()


func get_points() -> PackedVector3Array:
	if _use_override:
		return _points_override
	var out := PackedVector3Array()
	if curve:
		for i in mini(curve.point_count, 2):
			out.append(curve.get_point_position(i))
	return out


func _make_job() -> Callable:
	var pts := get_points()
	var st := get_effective_style()
	var s := seed
	var col := generate_collision
	var n := storeys
	return func() -> BastideBuildResult:
		if pts.is_empty():
			return BastideBuildResult.new()
		var facing := (pts[1] - pts[0]) if pts.size() > 1 else Vector3.BACK
		return BastideKeepMesher.build(pts[0], facing, n, s, st, col)


func describe() -> Dictionary:
	var pts := get_points()
	if pts.is_empty():
		return {}
	var half := 10.5
	var c := pts[0]
	var fp := PackedVector3Array([c + Vector3(-half, 0, -half), c + Vector3(half, 0, -half),
		c + Vector3(half, 0, half), c + Vector3(-half, 0, half)])
	return {"kind": "terrace", "footprint": _to_world(fp), "doors": [], "height": 0.8}


func terrain_mode() -> int:
	return BastideDrape.Mode.RIGID
