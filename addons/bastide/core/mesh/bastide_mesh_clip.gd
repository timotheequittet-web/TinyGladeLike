@tool
class_name BastideMeshClip
extends RefCounted
## Retire d'un maillage tout ce qui entre dans des volumes donnés (prismes
## verticaux : un contour au sol et une hauteur). Sert aux maisons collées : le
## débord de toit ou l'auvent d'un volume ne traverse plus le mur de son voisin.
## Les triangles à cheval sont découpés proprement (couleurs, normales et UV
## interpolées) ; le reste du maillage est inchangé. Fonction pure, tout thread.

## Un prisme : {"poly": PackedVector2Array (plan x, z), "top": float (y)}.


static func subtract_prisms(mesh: ArrayMesh, prisms: Array) -> ArrayMesh:
	if mesh == null or prisms.is_empty():
		return mesh
	# Prismes convexes (un contour en L est découpé en morceaux convexes).
	var convex: Array = []
	for pr: Dictionary in prisms:
		var poly: PackedVector2Array = pr["poly"]
		if poly.size() < 3:
			continue
		if Geometry2D.is_polygon_clockwise(poly):
			poly.reverse()
		for piece: PackedVector2Array in Geometry2D.decompose_polygon_in_convex(poly):
			if Geometry2D.is_polygon_clockwise(piece):
				piece.reverse()
			convex.append(_planes(piece, float(pr["top"])))
	if convex.is_empty():
		return mesh
	var out := ArrayMesh.new()
	var cpu: Array = []
	var removed := 0
	for s in mesh.get_surface_count():
		var arr := BastideDrape.surface_arrays(mesh, s)
		var res := _clip_surface(arr, convex)
		removed += int(res[1])
		var na: Array = res[0]
		if (na[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(s), na)
		var o := out.get_surface_count() - 1
		out.surface_set_material(o, mesh.surface_get_material(s))
		out.surface_set_name(o, mesh.surface_get_name(s))
		cpu.append(na)
	if removed == 0:
		return mesh
	out.set_meta(BastideDrape.CPU_ARRAYS, cpu)
	out.set_meta(&"bastide_clipped", removed)
	return out


## Plans d'un prisme convexe (contour dans le sens direct) : [normale, d], dedans si n·p <= d.
static func _planes(poly: PackedVector2Array, top: float) -> Dictionary:
	var planes: Array = []
	var box := Rect2(poly[0], Vector2.ZERO)
	# Sens direct dans le plan (x, z) : la normale extérieure d'une arête (a→b) est (dz, -dx).
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		box = box.expand(b)
		var e := (b - a).normalized()
		var n := Vector3(e.y, 0.0, -e.x)
		# Vérifie que la normale sort bien (le centre est dedans).
		var c := Vector2.ZERO
		for q in poly:
			c += q / poly.size()
		if n.dot(Vector3(c.x, 0, c.y) - Vector3(a.x, 0, a.y)) > 0.0:
			n = -n
		planes.append([n, n.dot(Vector3(a.x, 0.0, a.y))])
	planes.append([Vector3.UP, top])
	return {"planes": planes, "box": box, "top": top}


## Découpe une surface (triangles non indexés). Renvoie [tableaux, triangles touchés].
static func _clip_surface(arr: Array, convex: Array) -> Array:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] is PackedVector3Array else PackedVector3Array()
	var col: PackedColorArray = arr[Mesh.ARRAY_COLOR] if arr[Mesh.ARRAY_COLOR] is PackedColorArray else PackedColorArray()
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] is PackedVector2Array else PackedVector2Array()
	var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2] if arr[Mesh.ARRAY_TEX_UV2] is PackedVector2Array else PackedVector2Array()
	var has_n := nrm.size() == v.size()
	var has_c := col.size() == v.size()
	var has_uv := uv.size() == v.size()
	var has_uv2 := uv2.size() == v.size()
	var ov := PackedVector3Array()
	var on := PackedVector3Array()
	var oc := PackedColorArray()
	var ouv := PackedVector2Array()
	var ouv2 := PackedVector2Array()
	var touched := 0
	var t := 0
	while t + 2 < v.size():
		var poly: Array = []
		for k in 3:
			var i := t + k
			poly.append({"p": v[i], "n": nrm[i] if has_n else Vector3.UP, "c": col[i] if has_c else Color.WHITE,
				"uv": uv[i] if has_uv else Vector2.ZERO, "uv2": uv2[i] if has_uv2 else Vector2.ZERO})
		t += 3
		var pieces: Array = [poly]
		for cv: Dictionary in convex:
			var next: Array = []
			for pc: Array in pieces:
				if not _may_touch(pc, cv):
					next.append(pc)
					continue
				var rest := pc
				var outside: Array = []
				for pl: Array in cv["planes"]:
					var o := _clip(rest, pl[0], pl[1], false)
					if o.size() >= 3:
						outside.append(o)
					rest = _clip(rest, pl[0], pl[1], true)
					if rest.size() < 3:
						break
				if rest.size() >= 3:
					touched += 1
					next.append_array(outside)
				else:
					next.append(pc)
			pieces = next
		for pc: Array in pieces:
			for k in range(1, pc.size() - 1):
				for q: Dictionary in [pc[0], pc[k], pc[k + 1]]:
					ov.append(q["p"])
					on.append(q["n"])
					oc.append(q["c"])
					ouv.append(q["uv"])
					ouv2.append(q["uv2"])
	var na := arr.duplicate()
	na[Mesh.ARRAY_VERTEX] = ov
	if has_n:
		na[Mesh.ARRAY_NORMAL] = on
	if has_c:
		na[Mesh.ARRAY_COLOR] = oc
	if has_uv:
		na[Mesh.ARRAY_TEX_UV] = ouv
	if has_uv2:
		na[Mesh.ARRAY_TEX_UV2] = ouv2
	return [na, touched]


static func _may_touch(pc: Array, cv: Dictionary) -> bool:
	var box: Rect2 = cv["box"]
	var lo_y := INF
	var r := Rect2((pc[0]["p"] as Vector3).x, (pc[0]["p"] as Vector3).z, 0, 0)
	for q: Dictionary in pc:
		var p: Vector3 = q["p"]
		r = r.expand(Vector2(p.x, p.z))
		lo_y = minf(lo_y, p.y)
	return lo_y < float(cv["top"]) and r.intersects(box)


## Sutherland-Hodgman sur un plan : garde le côté dedans (n·p <= d) ou dehors.
static func _clip(poly: Array, n: Vector3, d: float, keep_inside: bool) -> Array:
	var out: Array = []
	var sgn := 1.0 if keep_inside else -1.0
	for i in poly.size():
		var a: Dictionary = poly[i]
		var b: Dictionary = poly[(i + 1) % poly.size()]
		var da := sgn * (n.dot(a["p"]) - d)
		var db := sgn * (n.dot(b["p"]) - d)
		if da <= 0.0:
			out.append(a)
		if (da < 0.0 and db > 0.0) or (da > 0.0 and db < 0.0):
			var f := da / (da - db)
			out.append({"p": (a["p"] as Vector3).lerp(b["p"], f),
				"n": (a["n"] as Vector3).lerp(b["n"], f).normalized(),
				"c": (a["c"] as Color).lerp(b["c"], f),
				"uv": (a["uv"] as Vector2).lerp(b["uv"], f),
				"uv2": (a["uv2"] as Vector2).lerp(b["uv2"], f)})
	return out
