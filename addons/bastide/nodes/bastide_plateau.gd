@tool
@icon("res://addons/bastide/editor/icons/bastide_wall.svg")
class_name BastidePlateau
extends BastideStructure
## Palier tracé dans le contour fermé de sa courbe : le relief devient un plateau plat
## à la hauteur `level`, tenu par un mur de soutènement en pierre. Les paliers
## s'empilent (une ville en terrasses) ; un chemin qui passe le bord reçoit un grand
## escalier taillé dans le mur (voir BastidePlateauShape).
## En jeu : set_footprint() avec le contour, `level` en hauteur monde.

## Hauteur du plateau (monde). NAN : 3 m au-dessus du sol moyen autour, fixée au
## premier calcul.
@export var level := NAN:
	set(value):
		level = value
		queue_rebuild()

## Pente du palier : il monte de `slope` m vers l'intérieur, sur `slope_reach` m
## (0 : plat). Le mur garde sa hauteur `level` au bord.
@export var slope := 0.0:
	set(value):
		slope = value
		queue_rebuild()
@export var slope_reach := 20.0:
	set(value):
		slope_reach = value
		queue_rebuild()

var _points_override := PackedVector3Array()
var _use_override := false
var _carve_key := 0


## Il voit les chemins (escaliers) ; jardin, clôtures et massifs le voient comme un mur.
func context_level() -> int:
	return LEVEL_WALL


func uses_context() -> bool:
	return true


func terrain_mode() -> int:
	return BastideDrape.Mode.NONE


func _default_curve() -> Curve3D:
	var c := Curve3D.new()
	for p in [Vector3(-7, 0, -5), Vector3(7, 0, -5), Vector3(7, 0, 5), Vector3(-7, 0, 5)]:
		c.add_point(p)
	c.closed = true
	return c


func set_footprint(points: PackedVector3Array) -> void:
	_points_override = points
	_use_override = true
	queue_rebuild()


func get_points() -> PackedVector3Array:
	if _use_override:
		return _points_override
	var out := PackedVector3Array()
	if curve:
		for i in curve.point_count:
			out.append(curve.get_point_position(i))
	return out


## Contour adouci, en monde.
func world_outline() -> PackedVector2Array:
	var xf := Transform3D(global_transform.basis.orthonormalized(), global_transform.origin) if is_inside_tree() else Transform3D.IDENTITY
	var w := PackedVector3Array()
	for p in get_points():
		w.append(xf * p)
	return BastidePlateauShape.outline(w) if w.size() >= 3 else PackedVector2Array()


func _make_job() -> Callable:
	var poly := world_outline()
	var terrain := BastideTerrain.find(self)
	var field := terrain.field if terrain else null
	if is_nan(level) and poly.size() >= 3 and field:
		level = BastidePlateauShape.auto_level(poly, field)
	var lv := level if not is_nan(level) else 3.0
	var st := get_effective_style()
	var s := seed
	var col := generate_collision
	var xf := Transform3D(global_transform.basis.orthonormalized(), global_transform.origin) if is_inside_tree() else Transform3D.IDENTITY
	var paths: Array = []
	var ctx := gather_context()
	for p: Dictionary in ctx.paths:
		var pts := PackedVector3Array()
		for q: Vector3 in p["points"]:
			pts.append(xf * q)
		paths.append({"points": pts, "width": p.get("width", 1.5)})
	var base := terrain.base_field if terrain else null
	var sl := slope
	var sr := slope_reach
	return func() -> BastideBuildResult:
		if poly.size() < 3 or field == null:
			return BastideBuildResult.new()
		var r := BastidePlateauShape.build(poly, lv, xf, field, st, s, paths, col)
		r.anchors["carve"] = BastidePlateauShape.carve(poly, lv, base, sl, sr)
		r.anchors["level"] = lv
		return r


func _apply(result: BastideBuildResult) -> void:
	super(result)
	var terrain := BastideTerrain.find(self)
	if terrain == null:
		return
	if _carve_key == 0:
		_carve_key = get_instance_id()
	var carve: Variant = result.anchors.get("carve") if result else null
	if carve == null or (carve as Dictionary).is_empty() or not context_enabled and mesh_transparency > 0.0:
		terrain.clear_carve(_carve_key)
		return
	terrain.set_carve(_carve_key, carve)


func _exit_tree() -> void:
	var terrain := BastideTerrain.find(self)
	if terrain and _carve_key != 0:
		terrain.clear_carve(_carve_key)
	super()


## Pour les voisins : un mur fermé (le jardin ne plante pas dedans), avec sa hauteur.
func describe() -> Dictionary:
	var poly := world_outline()
	if poly.size() < 3:
		return {}
	var lv := level if not is_nan(level) else 0.0
	var pts := PackedVector3Array()
	for q in poly:
		pts.append(Vector3(q.x, 0.0, q.y))   # à plat : les voisins se posent eux-mêmes sur le relief
	return {"kind": "wall", "points": pts, "closed": true, "thickness": BastidePlateauShape.INNER * 2.0, "plateau": true, "level": lv}
