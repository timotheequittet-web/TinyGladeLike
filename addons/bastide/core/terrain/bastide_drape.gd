@tool
class_name BastideDrape
extends RefCounted
## Pose sur le relief une génération faite à plat (sol à y = 0).
##
## - FOLLOW : chaque sommet monte de la hauteur du sol sous lui. Murets, clôtures,
##   chemins, massifs et forêts épousent la pente (les poteaux restent verticaux :
##   seul y change).
## - RIGID : la structure reste d'aplomb, posée sur le point le plus haut de son
##   assise ; les sommets du pied (y ≈ 0) descendent jusqu'au sol, ce qui étire la
##   première assise en soubassement côté pente. Maisons, terrasses, torii.
##
## Fonctions pures, sur n'importe quel thread.

enum Mode { NONE, FOLLOW, RIGID }
## Interne : RIGID d'une structure qui s'est déjà posée elle-même sur le sol (stats
## « rigid_lift », voir BastideTerraceMesher) : montée d'un bloc, sans étirer le pied.
const _LIFT_ONLY := 3

## Méta d'un ArrayMesh : ses tableaux de sommets gardés côté processeur (un Array
## par surface). Sans elle, il faut relire le maillage au serveur de rendu, ce qui
## n'est possible sans blocage que sur le thread principal.
const CPU_ARRAYS := &"bastide_cpu_arrays"

## Sommets considérés comme le pied de la structure.
const FOOT := 0.05
## Le pied s'enfonce un peu sous le sol : jamais de jour entre la pierre et l'herbe.
const SINK := 0.08
## Descente du pied au-delà de laquelle on parle de soubassement (m).
const SOCLE_MARK := 0.2


## Vrai si la pose peut se faire sur n'importe quel thread (maillage gardé côté processeur).
static func cpu_ready(result: BastideBuildResult) -> bool:
	return result != null and (result.mesh == null or _has_cpu(result.mesh))


static func _has_cpu(mesh: ArrayMesh) -> bool:
	return mesh.has_meta(CPU_ARRAYS) and (mesh.get_meta(CPU_ARRAYS) as Array).size() == mesh.get_surface_count()


## Tableaux d'une surface, sans relecture au serveur de rendu quand c'est possible.
static func surface_arrays(mesh: ArrayMesh, s: int) -> Array:
	if _has_cpu(mesh):
		return ((mesh.get_meta(CPU_ARRAYS) as Array)[s] as Array).duplicate()
	return mesh.surface_get_arrays(s)


## `xf` : repère local du nœud → monde. Retourne la hauteur de pose (RIGID) ou 0.
## `min_lift` (RIGID) : hauteur de pose minimale, pour qu'un engawa s'aligne sur sa maison.
static func apply(result: BastideBuildResult, field: BastideHeightField, xf: Transform3D, mode: int, min_lift := -INF) -> float:
	if result == null or field == null or mode == Mode.NONE:
		return 0.0
	var inv := xf.affine_inverse()
	var lift := 0.0
	if mode == Mode.RIGID:
		if result.stats.has("rigid_lift"):
			lift = float(result.stats["rigid_lift"])
			mode = _LIFT_ONLY
		else:
			lift = maxf(_rigid_lift(result, field, xf), min_lift)
	var zones := _zones(result.anchors.get("rigid_zones", []), field, xf) if mode == Mode.FOLLOW else []
	var steps := _steps(result.anchors.get("steps", {}), field, xf) if mode == Mode.FOLLOW else {}
	if result.mesh:
		result.mesh = _mesh(result.mesh, field, xf, inv, mode, lift, zones, steps)
	result.collision_faces = _points(result.collision_faces, field, xf, inv, mode, lift, zones, steps)
	# Points de vie (fumées, lumières) : posés comme le reste.
	for key in ["smoke", "lights"]:
		if result.anchors.get(key) is PackedVector3Array:
			result.anchors[key] = _points(result.anchors[key], field, xf, inv, mode, lift, zones, steps)
	for g: Dictionary in result.instances:
		var out: Array = []
		for t: Transform3D in g["transforms"]:
			var w := xf * t.origin
			var dy := lift if mode != Mode.FOLLOW else field.height(w.x, w.z)
			var nt := t
			nt.origin = inv * (w + Vector3(0, dy, 0))
			out.append(nt)
		g["transforms"] = out
	for t: Dictionary in result.trunks:
		var w := xf * (t["pos"] as Vector3)
		var dy := lift if mode != Mode.FOLLOW else field.height(w.x, w.z)
		t["pos"] = inv * (w + Vector3(0, dy, 0))
	result.stats["terrain_lift"] = snappedf(lift, 0.01)
	return lift


## Hauteur de pose d'une structure rigide : le plus haut point du sol sous son pied.
static func _rigid_lift(result: BastideBuildResult, field: BastideHeightField, xf: Transform3D) -> float:
	var best := -INF
	var any := false
	if result.mesh:
		for s in result.mesh.get_surface_count():
			var v: PackedVector3Array = surface_arrays(result.mesh, s)[Mesh.ARRAY_VERTEX]
			for p in v:
				if p.y < FOOT:
					var w := xf * p
					best = maxf(best, field.height(w.x, w.z))
					any = true
	if not any:
		var w := xf.origin
		return field.height(w.x, w.z)
	return best


## Zones rigides d'une structure qui suit le sol (tours, portes d'un rempart) :
## rectangles orientés (repère local) → repère monde, avec la hauteur de pose de
## chacun (le plus haut point du sol dessous).
static func _zones(src: Array, field: BastideHeightField, xf: Transform3D) -> Array:
	var out: Array = []
	for z: Dictionary in src:
		var c: Vector3 = xf * (z["c"] as Vector3)
		var u3: Vector3 = xf.basis * (z["u"] as Vector3)
		var u := Vector2(u3.x, u3.z).normalized()
		if u == Vector2.ZERO:
			continue
		var v := Vector2(-u.y, u.x)
		var hu: float = z["hu"]
		var hv: float = z["hv"]
		var h := -INF
		for a in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			for b in [-1.0, 0.0, 1.0]:
				var q: Vector2 = Vector2(c.x, c.z) + u * (float(a) * hu * 0.7) + v * (float(b) * hv * 0.5)
				h = maxf(h, field.height(q.x, q.y))
		out.append({"c": Vector2(c.x, c.z), "u": u, "v": v, "hu": hu, "hv": hv, "h": h})
	return out


## Paliers d'un muret (anchor « steps », voir BastideWallMesher) : la hauteur de
## pose de chaque palier (le point le plus bas du sol sous lui : le palier ne
## flotte jamais, il s'enterre un peu côté haut) et une grille des stations pour
## retrouver vite le palier d'un sommet.
const STEP_CELL := 2.0
## Profondeur du pied d'un palier sous le point le plus bas de son sol (m).
const STEP_FOOT := 1.0
## Bas des assises d'un mur généré à plat (BastideWallLayout.footing).
const FOOTING_LOW := -0.25


static func _steps(src: Dictionary, field: BastideHeightField, xf: Transform3D) -> Dictionary:
	if src.is_empty():
		return {}
	var count: int = src["count"]
	var h := PackedFloat32Array()
	h.resize(count)
	h.fill(INF)
	var probes: PackedVector3Array = src["probes"]
	var pg: PackedInt32Array = src["probe_group"]
	for i in probes.size():
		var w := xf * probes[i]
		var k := clampi(pg[i], 0, count - 1)
		h[k] = minf(h[k], field.height(w.x, w.z))
	var st := PackedVector2Array()
	var grid := {}
	var stations: PackedVector3Array = src["stations"]
	for i in stations.size():
		var w := xf * stations[i]
		var q := Vector2(w.x, w.z)
		st.append(q)
		var key := Vector2i(floori(q.x / STEP_CELL), floori(q.y / STEP_CELL))
		if not grid.has(key):
			grid[key] = PackedInt32Array()
		(grid[key] as PackedInt32Array).append(i)
	for k in count:
		if h[k] == INF:
			h[k] = 0.0
	# Piliers des redans : posés sur le plus haut des deux paliers, pied sous le plus bas.
	var pil: Array = []
	for pl: Dictionary in src.get("pillars", []):
		var w := xf * (pl["pos"] as Vector3)
		var ha := h[clampi(int(pl["a"]), 0, count - 1)]
		var hb := h[clampi(int(pl["b"]), 0, count - 1)]
		pil.append({"q": Vector2(w.x, w.z), "top": maxf(ha, hb), "low": minf(ha, hb)})
	return {"h": h, "st": st, "group": src["group"], "grid": grid, "pillars": pil}


## Pilier de redan le plus proche d'un point (monde, plan XZ).
static func _step_pillar(q: Vector2, steps: Dictionary) -> Dictionary:
	var best := {}
	var bd := INF
	for pl: Dictionary in steps.get("pillars", []):
		var d := q.distance_squared_to(pl["q"])
		if d < bd:
			bd = d
			best = pl
	return best


## Hauteur de pose du palier le plus proche d'un point (monde, plan XZ).
static func _step_height(q: Vector2, steps: Dictionary) -> float:
	var st: PackedVector2Array = steps["st"]
	var grid: Dictionary = steps["grid"]
	var c := Vector2i(floori(q.x / STEP_CELL), floori(q.y / STEP_CELL))
	var best := -1
	var bd := INF
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			var cell = grid.get(c + Vector2i(dx, dz))
			if cell == null:
				continue
			for i: int in cell:
				var d := q.distance_squared_to(st[i])
				if d < bd:
					bd = d
					best = i
	if best < 0:
		for i in st.size():
			var d := q.distance_squared_to(st[i])
			if d < bd:
				bd = d
				best = i
	if best < 0:
		return 0.0
	return (steps["h"] as PackedFloat32Array)[(steps["group"] as PackedInt32Array)[best]]


## Fondu des zones rigides : 1 dedans, 0 à ZONE_BLEND au-delà du bord.
const ZONE_BLEND := 1.5


static func _move(p: Vector3, field: BastideHeightField, xf: Transform3D, inv: Transform3D, mode: int, lift: float,
		zones: Array = [], steps: Dictionary = {}, pillar := false) -> Vector3:
	var w := xf * p
	var g := field.height(w.x, w.z)
	if pillar and not steps.is_empty():
		var pl := _step_pillar(Vector2(w.x, w.z), steps)
		if not pl.is_empty():
			w.y += float(pl["top"])
			if p.y < FOOT:
				w.y = minf(w.y, (xf * p).y - p.y + float(pl["low"]) - STEP_FOOT)
			return inv * w
	if not steps.is_empty():
		# Muret en paliers : tout le palier à une seule hauteur, d'aplomb, posé sur
		# le point le plus bas de son sol ; le pied s'enfonce de STEP_FOOT sous ce point.
		var hs := _step_height(Vector2(w.x, w.z), steps)
		w.y += hs
		if p.y < FOOT:
			w.y = minf(w.y, (xf * p).y - p.y + hs - STEP_FOOT + maxf(p.y - FOOTING_LOW, 0.0))
	elif mode == Mode.FOLLOW:
		# Dans une zone rigide, la structure garde une seule hauteur de pose ; son
		# pied, lui, descend toujours jusqu'au sol.
		if p.y >= FOOT:
			for z: Dictionary in zones:
				var q := Vector2(w.x, w.z) - (z["c"] as Vector2)
				var da := absf(q.dot(z["u"])) - float(z["hu"])
				var db := absf(q.dot(z["v"])) - float(z["hv"])
				var d := Vector2(maxf(da, 0.0), maxf(db, 0.0)).length()
				if d < ZONE_BLEND:
					g = lerpf(g, z["h"], 1.0 - smoothstep(0.0, ZONE_BLEND, d))
					break
		w.y += g
	else:
		w.y += lift
		if p.y < FOOT and mode == Mode.RIGID:
			# Le pied descend jusqu'au sol (soubassement), sans jamais remonter.
			w.y = minf(w.y, g - SINK + p.y)
	return inv * w


static func _points(pts: PackedVector3Array, field: BastideHeightField, xf: Transform3D, inv: Transform3D, mode: int, lift: float,
		zones: Array = [], steps: Dictionary = {}, pillar := false) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(pts.size())
	for i in pts.size():
		out[i] = _move(pts[i], field, xf, inv, mode, lift, zones, steps, pillar)
	return out


static func _mesh(src: ArrayMesh, field: BastideHeightField, xf: Transform3D, inv: Transform3D, mode: int, lift: float,
		zones: Array = [], steps: Dictionary = {}) -> ArrayMesh:
	var out := ArrayMesh.new()
	var cpu: Array = []
	for s in src.get_surface_count():
		var arr := surface_arrays(src, s)
		# Surface vide ou illisible : on la laisse de côté plutôt que d'échouer.
		if arr.size() <= Mesh.ARRAY_VERTEX or not (arr[Mesh.ARRAY_VERTEX] is PackedVector3Array):
			continue
		var before: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		# Surfaces des piliers de redan : posées d'un bloc (voir BastideWallMesher).
		var pillar := src.surface_get_name(s).begins_with("step_pillar")
		var after := _points(before, field, xf, inv, mode, lift, zones, steps, pillar)
		arr[Mesh.ARRAY_VERTEX] = after
		# Soubassement : les sommets du pied descendus jusqu'au sol sont marqués
		# (alpha de couleur à 0) pour que le shader pierre y dessine un appareillage de
		# pierres sèches au lieu d'un pan étiré.
		if mode == Mode.RIGID and steps.is_empty() and arr[Mesh.ARRAY_COLOR] is PackedColorArray:
			var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
			if cols.size() == before.size():
				for i in before.size():
					if before[i].y >= FOOT:
						continue
					if (before[i].y + lift) - after[i].y > SOCLE_MARK:
						cols[i].a = 0.0
				arr[Mesh.ARRAY_COLOR] = cols
		# Les canaux CUSTOM (vent, ombre…) gardent leur format : sans lui, leurs octets
		# seraient relus de travers et tout le maillage avec.
		var fmt := src.surface_get_format(s)
		var flags := 0
		for c in 4:
			var shift: int = Mesh.ARRAY_FORMAT_CUSTOM_BASE + c * Mesh.ARRAY_FORMAT_CUSTOM_BITS
			flags |= fmt & (Mesh.ARRAY_FORMAT_CUSTOM_MASK << shift)
		out.add_surface_from_arrays(src.surface_get_primitive_type(s), arr, [], {}, flags)
		cpu.append(arr)
		var o := out.get_surface_count() - 1
		out.surface_set_material(o, src.surface_get_material(s))
		out.surface_set_name(o, src.surface_get_name(s))
	out.custom_aabb = AABB()
	if cpu.size() == out.get_surface_count():
		out.set_meta(CPU_ARRAYS, cpu)
	return out


## Retire ce qui finirait sous l'eau d'un étang (gravier d'un chemin qui traverse :
## l'étang y pose un pont). Triangles dont les trois sommets sont noyés.
static func clip_water(result: BastideBuildResult, field: BastideHeightField, xf: Transform3D) -> int:
	if result == null or field == null or field.waters.is_empty():
		return 0
	var removed := 0
	if result.mesh:
		var out := ArrayMesh.new()
		for s in result.mesh.get_surface_count():
			var arr := surface_arrays(result.mesh, s)
			if arr.size() <= Mesh.ARRAY_VERTEX or not (arr[Mesh.ARRAY_VERTEX] is PackedVector3Array) \
					or arr[Mesh.ARRAY_INDEX] != null or result.mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				out.add_surface_from_arrays(result.mesh.surface_get_primitive_type(s), arr)
				out.surface_set_material(out.get_surface_count() - 1, result.mesh.surface_get_material(s))
				out.surface_set_name(out.get_surface_count() - 1, result.mesh.surface_get_name(s))
				continue
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var keep := PackedInt32Array()
			for i in range(0, v.size() - 2, 3):
				if _drowned(xf * v[i], field) and _drowned(xf * v[i + 1], field) and _drowned(xf * v[i + 2], field):
					removed += 1
					continue
				keep.append(i)
			if keep.size() * 3 == v.size():
				out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			elif keep.is_empty():
				continue
			else:
				var na := []
				na.resize(Mesh.ARRAY_MAX)
				for a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
					if arr[a] == null:
						continue
					var src = arr[a]
					var dst = src.duplicate()
					dst.resize(keep.size() * 3)
					var k := 0
					for i in keep:
						dst[k] = src[i]; dst[k + 1] = src[i + 1]; dst[k + 2] = src[i + 2]
						k += 3
					na[a] = dst
				out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, na)
			out.surface_set_material(out.get_surface_count() - 1, result.mesh.surface_get_material(s))
			out.surface_set_name(out.get_surface_count() - 1, result.mesh.surface_get_name(s))
		result.mesh = out
	var faces := result.collision_faces
	if not faces.is_empty():
		var kept := PackedVector3Array()
		for i in range(0, faces.size() - 2, 3):
			if _drowned(xf * faces[i], field) and _drowned(xf * faces[i + 1], field) and _drowned(xf * faces[i + 2], field):
				continue
			kept.append(faces[i]); kept.append(faces[i + 1]); kept.append(faces[i + 2])
		result.collision_faces = kept
	result.stats["under_water"] = removed
	return removed


static func _drowned(w: Vector3, field: BastideHeightField) -> bool:
	var l := field.water_level(w.x, w.z)
	return l > -INF and w.y < l - 0.02
