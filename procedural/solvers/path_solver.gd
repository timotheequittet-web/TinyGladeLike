class_name PathSolver
extends RefCounted
## Passe 3 — Chemins. Le ruban (pas japonais, gravier) épouse le relief tout seul
## (BastidePath). Ici on calcule les vraies intersections 2D : chemin × mur
## (où ouvrir un portail) et chemin × façade (où mettre la porte).

const JP := "res://addons/bastide/styles/presets/japanese_wood.tres"


static func solve(paths: Array, walls: Array, houses: Array, report: Dictionary) -> Array:
	var out: Array = []
	var wall_hits: Array = []
	var doors: Array = []
	for p: WorldRecords.PathSplineRecord in paths:
		if p.surface != WorldRecords.PathSurface.STEPPING_STONES:
			push_warning("PathSolver : surface %d pas encore gérée, pas japonais à la place" % p.surface)
		out.append({"kind": "path", "seed": WorldGeometry2D.seed_of(p.id), "style": JP, "width": p.width,
			"points": WorldGeometry2D.to_site(p.points)})
		for w: WorldRecords.WallSplineRecord in walls:
			for h: Dictionary in WorldGeometry2D.polyline_crossings(p.points, w.points, w.closed):
				wall_hits.append({"path": p.id, "wall": w.id, "point": h["point"]})
		# Porte : la façade que le chemin touche, sur le volume le plus haut touché.
		var best := {}
		for rec: Dictionary in houses:
			var outline := PackedVector2Array()
			for q: Array in rec["points"]:
				outline.append(Vector2(q[0], q[2]))
			var c := WorldGeometry2D.first_contact(p.points, outline)
			if not c.is_empty() and (best.is_empty() or int(rec["floors"]) > int(best["rec"]["floors"])):
				best = {"rec": rec, "contact": c}
		if not best.is_empty():
			var rec: Dictionary = best["rec"]
			var e: int = best["contact"]["edge"]
			var pts: Array = rec["points"]
			var a := Vector2(pts[e][0], pts[e][2])
			var b := Vector2(pts[(e + 1) % pts.size()][0], pts[(e + 1) % pts.size()][2])
			var cp: Vector2 = best["contact"]["point"]
			var t := clampf((cp - a).dot(b - a) / maxf((b - a).length_squared(), 1e-6), 0.15, 0.85)
			rec["door"] = e
			rec["door_at"] = t
			var centre := Vector2.ZERO
			for q: Array in pts:
				centre += Vector2(q[0], q[2]) / pts.size()
			var door := a.lerp(b, t)
			var outward := (b - a).orthogonal().normalized()
			if outward.dot(door - centre) < 0.0:
				outward = -outward
			doors.append({"path": p.id, "volume": rec["_volume"], "edge": e, "at": t, "point": door,
				"outward": outward})
	report["wall_crossings"] = wall_hits
	report["doors"] = doors
	return out
