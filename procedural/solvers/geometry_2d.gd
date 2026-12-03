class_name WorldGeometry2D
extends RefCounted
## Petits calculs 2D (plan x, z) partagés par les solveurs.


## Points où une polyligne en croise une autre : [{"point", "a_index", "b_index"}].
static func polyline_crossings(a: PackedVector2Array, b: PackedVector2Array, b_closed := false) -> Array:
	var out: Array = []
	var nb := b.size() if b_closed else b.size() - 1
	for i in a.size() - 1:
		for j in nb:
			var hit: Variant = Geometry2D.segment_intersects_segment(a[i], a[i + 1], b[j], b[(j + 1) % b.size()])
			if hit != null:
				out.append({"point": hit as Vector2, "a_index": i, "b_index": j})
	return out


## Premier contact d'une polyligne avec un contour fermé (façade touchée) :
## {"point", "edge"} ou {} si elle ne le touche pas.
static func first_contact(path: PackedVector2Array, outline: PackedVector2Array) -> Dictionary:
	var hits := polyline_crossings(path, outline, true)
	if hits.is_empty():
		# Un chemin qui s'arrête juste devant la façade la touche quand même.
		for k in [path.size() - 1, 0]:
			var p: Vector2 = path[k]
			var best := -1
			var bd := INF
			for j in outline.size():
				var q := Geometry2D.get_closest_point_to_segment(p, outline[j], outline[(j + 1) % outline.size()])
				var d := p.distance_to(q)
				if d < bd:
					bd = d
					best = j
			if bd < 1.6:
				return {"point": p, "edge": best}
		return {}
	return {"point": hits[0]["point"], "edge": hits[0]["b_index"]}


## Deux contours fermés se touchent-ils (chevauchement ou contact à `margin` près) ?
static func outlines_touch(a: PackedVector2Array, b: PackedVector2Array, margin := 0.15) -> bool:
	if not Geometry2D.intersect_polygons(a, b).is_empty():
		return true
	for p in a:
		for j in b.size():
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, b[j], b[(j + 1) % b.size()])) <= margin:
				return true
	for p in b:
		for j in a.size():
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a[j], a[(j + 1) % a.size()])) <= margin:
				return true
	return false


## Points (x, z) → points du chantier [[x, 0, z], …].
static func to_site(points: PackedVector2Array) -> Array:
	var out: Array = []
	for p in points:
		out.append([p.x, 0.0, p.y])
	return out


## Graine stable tirée d'un identifiant.
static func seed_of(id: String) -> int:
	return int(hash(id) & 0xffff) + 1
