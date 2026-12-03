@tool
@icon("res://addons/bastide/editor/icons/bastide_torii.svg")
class_name BastideStatue
extends BastideStructure
## Statue monumentale sur socle (gardien de pierre, ou modèle .glb d'une civilisation).
##
## Premier point de la courbe : centre du socle ; second point (facultatif) : vers où
## la statue regarde. En jeu : set_points([centre, regard]).
##
## Mode kit : dépose des .glb (Meshy, Blender…) dans
##   res://addons/bastide/kit/statues/<civilisation>/
## puis règle `civilisation` ; `variant` choisit le modèle (ordre alphabétique).
## Sans modèle, un gardien procédural sert de remplaçant.

## Hauteur de la figure seule (m), socle non compris.
@export_range(2.0, 40.0, 0.1, "suffix:m") var height := 9.0:
	set(value):
		height = value
		queue_rebuild()
## Dossier de kit (sous kit/statues/) : une série de statues par civilisation.
@export var civilisation := "":
	set(value):
		civilisation = value
		queue_rebuild()
@export var variant := 0:
	set(value):
		variant = value
		queue_rebuild()

var _points_override := PackedVector3Array()
var _use_override := false


func context_level() -> int:
	return LEVEL_PATH


func _default_curve() -> Curve3D:
	var c := Curve3D.new()
	c.add_point(Vector3.ZERO)
	c.add_point(Vector3(0, 0, 4))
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
	var h := height
	var civ := civilisation
	var v := variant
	return func() -> BastideBuildResult:
		if pts.is_empty():
			return BastideBuildResult.new()
		var facing := (pts[1] - pts[0]) if pts.size() > 1 else Vector3.BACK
		return BastideStatueMesher.build(pts[0], facing, h, s, st, civ, v, col)


func describe() -> Dictionary:
	var pts := get_points()
	if pts.is_empty():
		return {}
	var half := float(last_anchors.get("half", clampf(height * 0.26, 1.0, 7.0) * 1.25)) + 0.3
	var c := pts[0]
	var fp := PackedVector3Array([c + Vector3(-half, 0, -half), c + Vector3(half, 0, -half),
		c + Vector3(half, 0, half), c + Vector3(-half, 0, half)])
	# Vu par le décor comme une terrasse de pierre : les plantes et l'herbe l'évitent.
	return {"kind": "terrace", "footprint": _to_world(fp), "doors": [], "height": 0.8}


func terrain_mode() -> int:
	return BastideDrape.Mode.RIGID
