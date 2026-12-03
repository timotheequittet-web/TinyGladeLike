class_name BuildingSolver
extends RefCounted
## Passe 2 — Volumes bâtis. Chaque volume devient une maison du chantier ; les
## volumes qui se touchent sont reliés par l'accrochage existant (porte entre eux,
## pas de fenêtre sur la face collée). Un volume bas collé à un plus haut est
## marqué annexe en appentis (LEAN_TO) quand son toit est AUTO.
## Le socle en pierre à sommet horizontal et le pied enterré sont faits par la pose
## d'aplomb (BastideDrape RIGID) des maisons.

const JP := "res://addons/bastide/styles/presets/japanese_wood.tres"


static func solve(volumes: Array, report: Dictionary) -> Array:
	var out: Array = []
	var roofs := {}
	for v: WorldRecords.BuildingVolumeRecord in volumes:
		roofs[v.id] = _resolve_roof(v, volumes)
	for v: WorldRecords.BuildingVolumeRecord in volumes:
		if v.shape == WorldRecords.ShapeType.CYLINDER:
			push_warning("BuildingSolver : volume rond « %s » pas encore géré, posé en tour carrée" % v.id)
		var rec := {"kind": "house", "seed": WorldGeometry2D.seed_of(v.id), "style": JP, "floors": v.floors,
			"points": WorldGeometry2D.to_site(_outline(v)), "_volume": v.id, "_roof": roofs[v.id]}
		out.append(rec)
	report["roofs"] = roofs
	return out


## Contour au sol (un cylindre est approché par son carré englobant).
static func _outline(v: WorldRecords.BuildingVolumeRecord) -> PackedVector2Array:
	if v.shape == WorldRecords.ShapeType.CYLINDER:
		var r := WorldRecords.BuildingVolumeRecord.new(v.id, v.position, Vector2(v.size.x, v.size.x) * 2.0, v.floors)
		r.rotation_y = v.rotation_y
		return r.corners()
	return v.corners()


## Toit déduit : un volume bas qui touche un volume plus haut devient un appentis.
static func _resolve_roof(v: WorldRecords.BuildingVolumeRecord, volumes: Array) -> int:
	if v.roof_style != WorldRecords.RoofType.AUTO:
		return v.roof_style
	for o: WorldRecords.BuildingVolumeRecord in volumes:
		if o != v and o.floors > v.floors and WorldGeometry2D.outlines_touch(_outline(v), _outline(o)):
			return WorldRecords.RoofType.LEAN_TO
	return WorldRecords.RoofType.AUTO
