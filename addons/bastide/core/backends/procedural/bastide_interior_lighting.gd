@tool
class_name BastideInteriorLighting
extends RefCounted
## Éclairage chaleureux des intérieurs : lampes suspendues (chōchin de papier dans
## les maisons de bois, couronne de bougies dans celles de pierre) et foyer au
## rez-de-chaussée (irori creusé dans le plancher, ou foyer de pierre), avec leurs
## points de lumière.
##
## Ne pose que de la géométrie et des points : les vraies lumières (OmniLight3D sans
## ombre, une par lampe et une par foyer) sont créées par BastideInteriorHost et
## n'existent que lorsqu'on est dans la maison. Peu de lumières : 1 à 3 lampes par
## niveau selon sa longueur, un seul foyer.

const ROLE_LAMP := &"lamp"
const ROLE_EMBER := &"ember"
const ROLE_WOOD := BastideBuildingMesher.ROLE_WOOD
const ROLE_EARTH := &"earth"
## Longueur de pièce éclairée par une lampe.
const LAMP_SPAN := 6.5
## Le bas d'une lampe suspendue reste au-dessus de cette hauteur (on passe dessous).
const HEAD_ROOM := 1.85
const HEARTH_HALF := 0.48

static var _lamp_mat: StandardMaterial3D
static var _ember_mat: StandardMaterial3D
static var _mutex := Mutex.new()


## Matériaux des lampes (papier ou flamme) et des braises : émissifs, plus forts la nuit.
static func materials() -> Dictionary:
	_mutex.lock()
	if _lamp_mat == null:
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.roughness = 0.9
		m.emission_enabled = true
		m.emission = Color(1.0, 0.68, 0.38)
		m.emission_energy_multiplier = 1.4
		# Un peu de lumière traverse le papier : il reste lumineux vu de dos.
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_lamp_mat = m
		var e := StandardMaterial3D.new()
		e.vertex_color_use_as_albedo = true
		e.vertex_color_is_srgb = true
		e.roughness = 1.0
		e.emission_enabled = true
		e.emission = Color(1.0, 0.36, 0.12)
		e.emission_energy_multiplier = 2.2
		_ember_mat = e
		BastideGlow.register(_lamp_mat, 1.4, 2.4)
		BastideGlow.register(_ember_mat, 2.2, 3.0)
	_mutex.unlock()
	return {ROLE_LAMP: _lamp_mat, ROLE_EMBER: _ember_mat}


## Pose lampes et foyer ; rend { lights, hearths, light_range }.
static func build(mb: BastideMeshBuilder, col: BastideBuildResult, il: BastideInteriorLayout,
		layout: BastideBuildingLayout, pal: Dictionary, axis: Vector2) -> Dictionary:
	var lights := PackedVector3Array()
	var hearths := PackedVector3Array()
	var c := BastidePolygon.centroid(il.inner)
	var lo := INF
	var hi := -INF
	for p in il.inner:
		var t := (p - c).dot(axis)
		lo = minf(lo, t)
		hi = maxf(hi, t)
	var length := hi - lo
	var count := clampi(ceili(length / LAMP_SPAN), 1, 3)

	var hearth := Vector2.INF
	if not il.levels.is_empty():
		for t: float in [0.0, -1.6, 1.6, -3.0, 3.0]:
			var p := c + axis * t
			if _free(il, il.levels[0], p, HEARTH_HALF + 0.55):
				hearth = p
				break
	if hearth != Vector2.INF:
		var lv0: BastideInteriorLayout.Level = il.levels[0]
		_hearth(mb, col, il, layout, lv0, hearth, pal)
		hearths.append(Vector3(hearth.x, lv0.y + 0.35, hearth.y))

	for lv: BastideInteriorLayout.Level in il.levels:
		var placed := 0
		for i in count:
			var t := lerpf(lo, hi, (i + 0.5) / count)
			var p := Vector2.INF
			for shift: float in [0.0, -1.0, 1.0, -2.0, 2.0]:
				var q := c + axis * (t + shift)
				if lv.index == 0 and hearth != Vector2.INF and q.distance_to(hearth) < 1.3:
					continue
				if _free(il, lv, q, 0.35):
					p = q
					break
			if p == Vector2.INF:
				continue
			var ceil_y := lv.ceiling_y if is_finite(lv.ceiling_y) else _underside(layout, p)
			var room := ceil_y - lv.y
			if room < 1.4:
				continue
			# Assez de hauteur : lampe suspendue au-dessus des têtes ; sinon lampe posée (andon).
			if room >= HEAD_ROOM + 0.42:
				# Plafond bas : la lampe remonte contre lui (cordon court).
				var cy := minf(ceil_y - 0.3, maxf(lv.y + HEAD_ROOM + 0.24, minf(ceil_y - 0.6, lv.y + 2.35)))
				if il.timber:
					_chochin(mb, Vector3(p.x, cy, p.y), ceil_y, pal)
				else:
					_candle_ring(mb, Vector3(p.x, cy - 0.1, p.y), ceil_y, pal)
				lights.append(Vector3(p.x, cy - 0.2, p.y))
			else:
				# Plafond trop bas pour suspendre : lampe posée, rangée contre un mur.
				var q := _against_wall(il, lv, p, axis)
				_andon(mb, col, Vector3(q.x, lv.y, q.y), axis, pal)
				lights.append(Vector3(q.x, lv.y + 0.95, q.y))
			placed += 1
		if placed == 0 and not (lv.index == 0 and hearth != Vector2.INF):
			# Toujours au moins une lumière par niveau, même sans lampe visible.
			var h := minf(2.0, ((lv.ceiling_y if is_finite(lv.ceiling_y) else lv.y + 2.6) - lv.y) * 0.8)
			lights.append(Vector3(c.x, lv.y + h, c.y))
	return {"lights": lights, "hearths": hearths, "light_range": clampf(length / count * 0.9 + 3.0, 6.0, 10.0)}


## Un carré de demi-côté r autour de p tient-il sur le plancher libre du niveau ?
static func _free(il: BastideInteriorLayout, lv: BastideInteriorLayout.Level, p: Vector2, r: float) -> bool:
	var pts := [p, p + Vector2(r, r), p + Vector2(-r, r), p + Vector2(r, -r), p + Vector2(-r, -r)]
	for q: Vector2 in pts:
		if not il.contains(q):
			return false
		for h: PackedVector2Array in lv.holes:
			if Geometry2D.is_point_in_polygon(q, h):
				return false
		if lv.index == 0 and il.genkan.size() >= 3 and Geometry2D.is_point_in_polygon(q, _grow(il.genkan, 0.4)):
			return false
	for fl: BastideInteriorLayout.Flight in il.flights:
		if fl.from_level != lv.index:
			continue
		var rect := fl.rect(0.5, 0.9, 0.0)
		for q: Vector2 in pts:
			if Geometry2D.is_point_in_polygon(q, rect):
				return false
		if Geometry2D.is_point_in_polygon(fl.at(fl.run() * 0.5, fl.width * 0.5), PackedVector2Array([pts[1], pts[2], pts[4], pts[3]])):
			return false
	return true


## Glisse p en travers de la pièce jusqu'au mur du fond (la lampe ne gêne pas le passage).
static func _against_wall(il: BastideInteriorLayout, lv: BastideInteriorLayout.Level, p: Vector2, axis: Vector2) -> Vector2:
	var side := Vector2(-axis.y, axis.x)
	# Vers le mur opposé à la porte, pour ne pas barrer l'entrée.
	if il.door.has("pos") and side.dot(p - (il.door["pos"] as Vector2)) < 0.0:
		side = -side
	var q := p
	var d := 0.0
	while d < 12.0 and _free(il, lv, q + side * 0.25, 0.3):
		q += side * 0.25
		d += 0.25
	return q


static func _grow(poly: PackedVector2Array, d: float) -> PackedVector2Array:
	var out := Geometry2D.offset_polygon(poly, d)
	return out[0] if not out.is_empty() else poly


static func _underside(layout: BastideBuildingLayout, p: Vector2) -> float:
	var h := layout.roof.height_at(p) - layout.roof.thickness if layout.roof else INF
	return maxf(layout.eave_y, h) if is_finite(h) else layout.eave_y


# --- Lampes ------------------------------------------------------------------------------

## Lanterne de papier (chōchin) : corps bombé à côtes, chapeaux de bois, cordon.
static func _chochin(mb: BastideMeshBuilder, center: Vector3, ceil_y: float, pal: Dictionary) -> void:
	var paper: Color = Color(1.0, 0.93, 0.8)
	var wood: Color = pal["timber"].darkened(0.25)
	var h := 0.46
	var sides := 10
	var rows := 6
	var prof := func(k: float) -> float: return 0.1 + 0.09 * sin(PI * k)
	for r in rows:
		var k0 := float(r) / rows
		var k1 := float(r + 1) / rows
		var y0 := center.y - h * 0.5 + h * k0
		var y1 := center.y - h * 0.5 + h * k1
		var r0: float = prof.call(k0)
		var r1: float = prof.call(k1)
		# Côtes de bambou : une bande un peu plus sombre à chaque rang.
		var tone := paper.darkened(0.06) if r % 2 == 0 else paper
		for s in sides:
			var a0 := TAU * s / sides
			var a1 := TAU * (s + 1) / sides
			var d0 := Vector3(cos(a0), 0, sin(a0))
			var d1 := Vector3(cos(a1), 0, sin(a1))
			mb.add_quad(ROLE_LAMP, center + Vector3(0, y0 - center.y, 0) + d1 * r0, center + Vector3(0, y0 - center.y, 0) + d0 * r0,
				center + Vector3(0, y1 - center.y, 0) + d0 * r1, center + Vector3(0, y1 - center.y, 0) + d1 * r1,
				(d0 + d1).normalized(), tone, tone, tone, tone)
	for cap: float in [-1.0, 1.0]:
		var cy := center.y + cap * (h * 0.5 + 0.02)
		_disc_block(mb, ROLE_WOOD, Vector3(center.x, cy, center.z), 0.105, 0.045, wood)
	_cord(mb, Vector3(center.x, center.y + h * 0.5 + 0.04, center.z), ceil_y, wood.darkened(0.3))


## Couronne de bois à quatre bougies (maisons de pierre).
static func _candle_ring(mb: BastideMeshBuilder, center: Vector3, ceil_y: float, pal: Dictionary) -> void:
	var wood: Color = pal["timber"].darkened(0.1)
	var r := 0.42
	var corners: Array = []
	for i in 4:
		var a := TAU * i / 4.0 + PI * 0.25
		corners.append(center + Vector3(cos(a), 0, sin(a)) * r)
	for i in 4:
		_beam(mb, corners[i], corners[(i + 1) % 4], 0.07, wood)
	for p: Vector3 in corners:
		_disc_block(mb, ROLE_WOOD, p + Vector3(0, 0.045, 0), 0.05, 0.02, wood.darkened(0.2))
		_disc_block(mb, ROLE_LAMP, p + Vector3(0, 0.13, 0), 0.028, 0.15, Color(0.98, 0.94, 0.84))
		_disc_block(mb, ROLE_EMBER, p + Vector3(0, 0.235, 0), 0.014, 0.05, Color(1.0, 0.8, 0.45))
		# Chaînette vers le crochet central.
		_beam(mb, p + Vector3(0, 0.03, 0), center + Vector3(0, 0.7, 0), 0.014, wood.darkened(0.45))
	_cord(mb, center + Vector3(0, 0.7, 0), ceil_y, wood.darkened(0.45))


## Lampe posée (andon) : cadre de bois, papier, petits pieds. Collision basse.
static func _andon(mb: BastideMeshBuilder, col: BastideBuildResult, base: Vector3, axis: Vector2, pal: Dictionary) -> void:
	var wood: Color = pal["timber"].darkened(0.2)
	var u := Vector3(axis.x, 0, axis.y) * 0.17
	var v := Vector3(-axis.y, 0, axis.x) * 0.17
	var y0 := base.y + 0.12
	var y1 := base.y + 0.72
	var k := [base - u - v, base + u - v, base + u + v, base - u + v]
	var box: Array = []
	for p: Vector3 in k:
		box.append(Vector3(p.x, y0, p.z))
	for p: Vector3 in k:
		box.append(Vector3(p.x, y1, p.z))
	mb.add_block(ROLE_LAMP, box, 0.0, 0.0, Color(1.0, 0.92, 0.78), Color(1.0, 0.92, 0.78), true)
	for p: Vector3 in k:
		var o := (p - base) * 1.08
		_beam(mb, base + o, base + o + Vector3(0, 0.76, 0), 0.035, wood)
	col.add_box([base - u - v, base + u - v, base + u + v, base - u + v,
		base - u - v + Vector3(0, 0.76, 0), base + u - v + Vector3(0, 0.76, 0), base + u + v + Vector3(0, 0.76, 0), base - u + v + Vector3(0, 0.76, 0)])


# --- Foyer -------------------------------------------------------------------------------

## Foyer au rez-de-chaussée : irori (cadre de bois affleurant, cendre, braises,
## bouilloire au crochet) dans les maisons de bois ; foyer de pierre ailleurs.
static func _hearth(mb: BastideMeshBuilder, col: BastideBuildResult, il: BastideInteriorLayout,
		layout: BastideBuildingLayout, lv: BastideInteriorLayout.Level, p: Vector2, pal: Dictionary) -> void:
	var y := lv.y
	var r := HEARTH_HALF
	var frame: Color = pal["timber"].darkened(0.15) if il.timber else pal["stone"]
	var rim := 0.035 if il.timber else 0.16
	var w := 0.1 if il.timber else 0.18
	var role := ROLE_WOOD if il.timber else ROLE_EARTH
	# Cadre : quatre pièces autour de la cendre.
	for i in 4:
		var a := TAU * i / 4.0
		var d := Vector2(cos(a), sin(a))
		var t := Vector2(-d.y, d.x)
		var q := PackedVector2Array([p + d * (r - w) - t * r, p + d * r - t * r, p + d * r + t * r, p + d * (r - w) + t * r])
		_prism(mb, role, BastidePolygon.ensure_direct(q), y - 0.02, y + rim, frame.lightened(0.05), frame)
	var ash := PackedVector2Array([p + Vector2(-r + w, -r + w), p + Vector2(r - w, -r + w), p + Vector2(r - w, r - w), p + Vector2(-r + w, r - w)])
	_flat(mb, ROLE_EARTH, BastidePolygon.ensure_direct(ash), y + 0.012, Vector3.UP, Color(0.36, 0.34, 0.32))
	# Braises et bûches croisées.
	var rng := RandomNumberGenerator.new()
	rng.seed = layout.seed * 7 + 3
	for i in 11:
		var o := Vector2(rng.randf_range(-0.14, 0.14), rng.randf_range(-0.14, 0.14))
		var s := rng.randf_range(0.03, 0.05)
		_disc_block(mb, ROLE_EMBER, Vector3(p.x + o.x, y + 0.02 + s * 0.5, p.y + o.y), s, s, Color(1.0, 0.55 + rng.randf() * 0.2, 0.3))
	for i in 3:
		var a := rng.randf() * TAU
		var d := Vector3(cos(a), 0, sin(a)) * 0.2
		var mid := Vector3(p.x, y + 0.06, p.y)
		_beam(mb, mid - d * 0.7, mid + d * 0.7 + Vector3(0, 0.03, 0), 0.035, Color(0.22, 0.15, 0.1))
	if il.timber:
		# Crochet (jizai-kagi) et bouilloire de fonte.
		var ceil_y := lv.ceiling_y if is_finite(lv.ceiling_y) else _underside(layout, p)
		var kettle := Vector3(p.x, y + 0.42, p.y)
		_disc_block(mb, ROLE_EARTH, kettle, 0.11, 0.13, Color(0.17, 0.16, 0.15))
		_disc_block(mb, ROLE_EARTH, kettle + Vector3(0, 0.1, 0), 0.06, 0.04, Color(0.2, 0.19, 0.18))
		_cord(mb, kettle + Vector3(0, 0.12, 0), ceil_y, Color(0.3, 0.22, 0.14), 0.03)
	else:
		col.add_box([Vector3(p.x - r, y, p.y - r), Vector3(p.x + r, y, p.y - r), Vector3(p.x + r, y, p.y + r), Vector3(p.x - r, y, p.y + r),
			Vector3(p.x - r, y + rim, p.y - r), Vector3(p.x + r, y + rim, p.y - r), Vector3(p.x + r, y + rim, p.y + r), Vector3(p.x - r, y + rim, p.y + r)])


# --- Petites formes ----------------------------------------------------------------------

static func _cord(mb: BastideMeshBuilder, from: Vector3, ceil_y: float, c: Color, size := 0.016) -> void:
	if ceil_y > from.y + 0.02 and is_finite(ceil_y):
		_beam(mb, from, Vector3(from.x, ceil_y + 0.02, from.z), size, c)


## Petit cylindre à 8 pans centré sur p.
static func _disc_block(mb: BastideMeshBuilder, role: StringName, p: Vector3, radius: float, height: float, c: Color) -> void:
	var ring := PackedVector2Array()
	for i in 8:
		var a := TAU * i / 8.0
		ring.append(Vector2(p.x + cos(a) * radius, p.z + sin(a) * radius))
	_prism(mb, role, ring, p.y - height * 0.5, p.y + height * 0.5, c.lightened(0.04), c, true)


static func _prism(mb: BastideMeshBuilder, role: StringName, poly: PackedVector2Array, y0: float, y1: float,
		c_top: Color, c_side: Color, bottom := false) -> void:
	_flat(mb, role, poly, y1, Vector3.UP, c_top)
	if bottom:
		_flat(mb, role, poly, y0, Vector3.DOWN, c_side.darkened(0.2))
	var center := BastidePolygon.centroid(poly)
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var mid := (a + b) * 0.5 - center
		mb.add_quad(role, Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y),
			Vector3(mid.x, 0, mid.y), c_side.darkened(0.1), c_side.darkened(0.1), c_side, c_side)


static func _flat(mb: BastideMeshBuilder, role: StringName, poly: PackedVector2Array, y: float, hint: Vector3, c: Color) -> void:
	var idx := Geometry2D.triangulate_polygon(poly)
	for t in range(0, idx.size(), 3):
		var a := poly[idx[t]]
		var b := poly[idx[t + 1]]
		var d := poly[idx[t + 2]]
		mb.add_tri(role, Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), Vector3(d.x, y, d.y), hint, c, c, c)


static func _beam(mb: BastideMeshBuilder, p0: Vector3, p1: Vector3, size: float, c: Color) -> void:
	var axis := p1 - p0
	if axis.length() < 1e-4:
		return
	var ref := Vector3.UP if absf(axis.normalized().y) < 0.9 else Vector3.RIGHT
	var u := axis.cross(ref).normalized() * size * 0.5
	var v := axis.cross(u).normalized() * size * 0.5
	var k := [p0 - u - v, p0 + u - v, p0 + u + v, p0 - u + v, p1 - u - v, p1 + u - v, p1 + u + v, p1 - u + v]
	mb.add_block(ROLE_WOOD, k, 0.0, 0.0, c, c, true)
