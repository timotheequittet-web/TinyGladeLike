@tool
class_name BastidePlateauShape
extends RefCounted
## Palier : un contour fermé devient un plateau plat à la hauteur `level`, tenu par
## un haut mur de soutènement en pierre (fruit, couronnement). Un chemin qui passe le
## bord reçoit un grand escalier taillé dans le mur, avec ses lanternes.
##
## Fonctions pures (n'importe quel thread). Les paliers s'empilent : le pied du mur
## descend jusqu'au sol tel qu'il est autour (y compris un palier plus bas).

## Hauteur d'une marche et giron (m).
const RISE := 0.19
const RUN := 0.34
## Épaisseur du mur au sommet, et fruit (recul du parement par mètre de hauteur).
const THICK := 0.95
const BATTER := 0.16
## Couronnement : hauteur au-dessus du plateau.
const CAP := 0.24
## Au-delà de cette hauteur de mur, le couronnement devient un garde-corps.
const GUARD_DROP := 2.2
const GUARD_H := 0.85
const GUARD_THICK := 0.42
## En deçà, pas d'escalier : le chemin descend tout seul.
const MIN_DROP := 0.45
## Biais maximal d'un escalier par rapport au mur (degrés) : il suit le chemin.
const STAIR_SKEW := 35.0
## En deçà de cet écart (degrés) avec la perpendiculaire au mur, l'escalier est droit.
const STAIR_SNAP := 14.0
## Escalier monumental (demi-largeur au moins MONUMENTAL, chemin large) : un repos
## toutes les LAND_EVERY marches, parapets plus épais et plus hauts.
const MONUMENTAL := 1.8
const LAND_EVERY := 12
const LAND := 1.6


## Contour adouci (les angles du tracé sont arrondis), sens direct.
static func outline(points: PackedVector3Array) -> PackedVector2Array:
	var sm := BastideStroke.smooth(points, true, 2, 0.22, 0.9)
	var rs := BastideStroke.resample(sm, 1.0, true)
	var out := PackedVector2Array()
	for p in rs:
		out.append(Vector2(p.x, p.z))
	if out.size() >= 3 and out[0].distance_to(out[out.size() - 1]) < 0.3:
		out.remove_at(out.size() - 1)
	return BastidePolygon.ensure_direct(out)


## Relief à poser : chaque sommet du terrain dans le contour prend la hauteur `level`.
## `poly` : contour en monde (xz).
## `slope` : le palier n'est pas plat, il monte de `slope` m en s'éloignant du bord
## (sur `reach` m, en douceur) : une ville à flanc de colline, rues et maisons sur la
## pente, le mur gardant sa hauteur `level` tout le long du bord.
static func carve(poly: PackedVector2Array, level: float, base: BastideHeightField, slope := 0.0, reach := 20.0) -> Dictionary:
	if poly.size() < 3 or base == null:
		return {}
	var box := Rect2(poly[0], Vector2.ZERO)
	for q in poly:
		box = box.expand(q)
	var area := box.grow(base.cell)
	var i0 := maxi(0, floori((area.position.x - base.origin.x) / base.cell))
	var j0 := maxi(0, floori((area.position.y - base.origin.y) / base.cell))
	var i1 := mini(base.width - 1, ceili((area.end.x - base.origin.x) / base.cell))
	var j1 := mini(base.depth - 1, ceili((area.end.y - base.origin.y) / base.cell))
	var w := maxi(0, i1 - i0 + 1)
	var d := maxi(0, j1 - j0 + 1)
	var heights := PackedFloat32Array()
	heights.resize(w * d)
	for jj in d:
		for ii in w:
			var p := base.origin + Vector2(i0 + ii, j0 + jj) * base.cell
			heights[jj * w + ii] = level if Geometry2D.is_point_in_polygon(p, poly) else NAN
	if slope != 0.0 and reach > 0.0:
		var dist := _inner_distance(heights, w, d, base.cell)
		for k in heights.size():
			if not is_nan(heights[k]):
				# Plat le long du bord : le haut des escaliers et le chemin de ronde
				# arrivent au niveau du sol, sans marche de terre derrière.
				var u := clampf((dist[k] - FLAT_EDGE) / maxf(reach - FLAT_EDGE, 1.0), 0.0, 1.0)
				heights[k] = level + slope * u * u * (3.0 - 2.0 * u)
	var r := Rect2(base.origin + Vector2(i0, j0) * base.cell, Vector2(w, d) * base.cell)
	return {"type": "plateau", "level": level, "i0": i0, "j0": j0, "w": w, "d": d, "heights": heights,
		"rect": r.grow(base.cell * 2.0)}


## Distance (m) de chaque case intérieure (non NAN) au bord, par chanfrein 3-4 en
## deux passes : rapide même pour un palier de 300 m.
static func _inner_distance(heights: PackedFloat32Array, w: int, d: int, cell: float) -> PackedFloat32Array:
	var big := 1.0e9
	var dist := PackedFloat32Array()
	dist.resize(w * d)
	for k in heights.size():
		dist[k] = 0.0 if is_nan(heights[k]) else big
	var a := 1.0
	var b := 1.4142
	for j in d:
		for i in w:
			var k := j * w + i
			if dist[k] == 0.0:
				continue
			var m := dist[k]
			if i > 0: m = minf(m, dist[k - 1] + a)
			if j > 0:
				m = minf(m, dist[k - w] + a)
				if i > 0: m = minf(m, dist[k - w - 1] + b)
				if i < w - 1: m = minf(m, dist[k - w + 1] + b)
			if i == 0 or j == 0 or i == w - 1 or j == d - 1:
				m = minf(m, 1.0)
			dist[k] = m
	for j in range(d - 1, -1, -1):
		for i in range(w - 1, -1, -1):
			var k := j * w + i
			if dist[k] == 0.0:
				continue
			var m := dist[k]
			if i < w - 1: m = minf(m, dist[k + 1] + a)
			if j < d - 1:
				m = minf(m, dist[k + w] + a)
				if i < w - 1: m = minf(m, dist[k + w + 1] + b)
				if i > 0: m = minf(m, dist[k + w - 1] + b)
			dist[k] = m
	for k in dist.size():
		dist[k] *= cell
	return dist


## Hauteur proposée pour un nouveau palier : `rise` au-dessus du sol moyen autour.
static func auto_level(poly: PackedVector2Array, field: BastideHeightField, rise := 3.0) -> float:
	if field == null or poly.size() < 3:
		return rise
	var sum := 0.0
	var n := 0
	for i in poly.size():
		var o := poly[i] - BastidePolygon.miter(poly, i, 2.0) * 2.0
		sum += field.height(o.x, o.y)
		n += 1
	return snappedf(sum / n + rise, 0.5)


## Mur de soutènement et escaliers. `poly` : contour en monde ; `xf` : repère local du
## nœud → monde (le maillage est rendu en local) ; `field` : relief actuel ;
## `paths` : chemins du voisinage, en monde [{points: PackedVector3Array, width}].
static func build(poly: PackedVector2Array, level: float, xf: Transform3D, field: BastideHeightField,
		style: BastideStyle, seed: int, paths: Array, with_collision: bool) -> BastideBuildResult:
	var res := BastideBuildResult.new()
	var n := poly.size()
	if n < 3 or field == null:
		return res
	var inv := xf.affine_inverse()
	var L := func(x: float, y: float, z: float) -> Vector3: return inv * Vector3(x, y, z)
	var ws := style.get_wall_style()
	var stone := Color(ws.stone_color.darkened(0.12), 0.0)
	var stone_alt := Color(ws.stone_color_alt.darkened(0.1), 0.0)
	var cap_col := Color(ws.stone_color.lightened(0.04), 1.0)
	var mortar := ws.mortar_color
	var mb := BastideMeshBuilder.new()
	var coll: BastideBuildResult = res if with_collision else null

	# Escaliers d'abord : ils ouvrent le mur.
	var stairs := _find_stairs(poly, level, field, paths)
	var gap := PackedByteArray()
	gap.resize(n)
	for s: Dictionary in stairs:
		# Le mur s'ouvre sur toute la largeur de l'escalier et de ses limons ; les
		# limons s'élargissent jusqu'aux bouts du mur, pour ne laisser aucun creux.
		var mg := _margin(float(s["hw"]))
		var reach := float(s["hw"]) + mg
		for i in n:
			var a: Vector2 = poly[i] - s["x"]
			var b: Vector2 = poly[(i + 1) % n] - s["x"]
			var ta := a.dot(s["t"])
			var tb := b.dot(s["t"])
			if absf(a.dot(s["n"])) > 2.0 and absf(b.dot(s["n"])) > 2.0:
				continue
			if minf(ta, tb) < float(s["hw"]) + mg and maxf(ta, tb) > -float(s["hw"]) - mg:
				gap[i] = 1
				reach = maxf(reach, maxf(absf(ta), absf(tb)) + 0.1)
		s["cheek"] = reach

	# Sommets du mur : intérieur, sommet extérieur, pied (avec le fruit).
	var top := PackedFloat32Array()
	var foot := PackedFloat32Array()
	var outer := PackedVector2Array()
	var base := PackedVector2Array()
	var inner := PackedVector2Array()
	var cope := PackedVector2Array()
	top.resize(n)
	foot.resize(n)
	for i in n:
		var m := BastidePolygon.miter(poly, i, 2.0)   # vers l'intérieur
		var o := poly[i] - m * THICK
		var far := poly[i] - m * (THICK + 1.6)
		var g := minf(field.height(o.x, o.y), field.height(far.x, far.y))
		var t := maxf(level, field.height(far.x, far.y) + 0.05)
		top[i] = t
		foot[i] = minf(g, t) - 0.35
		outer.append(o)
		base.append(poly[i] - m * (THICK + BATTER * maxf(t - foot[i], 0.0)))
		inner.append(poly[i] + m * INNER)
		cope.append(poly[i] + m * 0.12)
	for i in n:
		if gap[i] == 1:
			continue
		var j := (i + 1) % n
		var mid := (poly[i] + poly[j]) * 0.5
		var out_n := -BastidePolygon.inward_normal(poly, i)
		var col := stone if BastideRng.randf_at(seed, "pan", i) > 0.4 else stone_alt
		# Parement : appareillage dessiné par le shader (alpha 0), légère inclinaison.
		mb.add_quad(ROLE_STONE, L.call(outer[i].x, top[i], outer[i].y), L.call(outer[j].x, top[j], outer[j].y),
				L.call(base[j].x, foot[j], base[j].y), L.call(base[i].x, foot[i], base[i].y),
				inv.basis * Vector3(out_n.x, 0.15, out_n.y), col, col, col, col)
		# Dessus du mur (sous le couronnement), et retour intérieur si le sol monte au-delà.
		mb.add_quad(ROLE_STONE, L.call(cope[i].x, top[i] - 0.02, cope[i].y), L.call(cope[j].x, top[j] - 0.02, cope[j].y),
				L.call(outer[j].x, top[j], outer[j].y), L.call(outer[i].x, top[i], outer[i].y),
				inv.basis * Vector3.UP, Color(col, 1.0), Color(col, 1.0), Color(col, 1.0), Color(col, 1.0))
		# Chemin de ronde dallé côté palier : il couvre la bande où le relief (mailles
		# d'1 m) redescend vers le mur, pour qu'aucune fente ne s'ouvre au bord.
		var slab := Color(cap_col.darkened(0.1 + BastideRng.randf_at(seed, "dalle", i) * 0.08), 1.0)
		var sk: Array = []
		for yy in [level - 0.6, minf(top[i], top[j]) + 0.03]:
			for q: Vector2 in [inner[i] + (inner[j] - inner[i]) * 0.015, inner[j] - (inner[j] - inner[i]) * 0.015,
					cope[j] + (cope[i] - cope[j]) * 0.015, cope[i] + (cope[j] - cope[i]) * 0.015]:
				sk.append(L.call(q.x, yy, q.y))
		mb.add_block(ROLE_STONE, sk, 0.03, 0.006, slab, mortar)
		if top[i] > level + 0.1 or top[j] > level + 0.1:
			mb.add_quad(ROLE_STONE, L.call(inner[i].x, level - 0.3, inner[i].y), L.call(inner[j].x, level - 0.3, inner[j].y),
					L.call(inner[j].x, top[j], inner[j].y), L.call(inner[i].x, top[i], inner[i].y),
					inv.basis * Vector3(-out_n.x, 0.0, -out_n.y), col, col, col, col)
		# Couronnement : grandes pierres taillées, un peu de travers. Au-dessus d'un
		# vrai à-pic, c'est un garde-corps : muret de pierre au bord, coiffé d'une dalle.
		var ct := maxf(top[i], top[j])
		var jit := BastideRng.signed_at(seed, "chaperon", i) * 0.03
		var tint := BastideRng.signed_at(seed, "teinte", i) * 0.06
		var cc := cap_col.lightened(tint) if tint > 0.0 else cap_col.darkened(-tint)
		var drop := minf(top[i] - foot[i], top[j] - foot[j])
		var kk: Array = []
		if drop > GUARD_DROP:
			var oi := outer[i] + (outer[j] - outer[i]) * 0.01 - out_n * 0.06
			var oj := outer[j] + (outer[i] - outer[j]) * 0.01 - out_n * 0.06
			var ii := oi - out_n * GUARD_THICK
			var ij := oj - out_n * GUARD_THICK
			if ws.cap_roof:
				# Style à petits toits : muret blanc enduit coiffé d'un chaperon de tuiles sombres.
				var wht := Color(0.9, 0.88, 0.82, 1.0)
				var tile := Color(ws.cap_color, 1.0)
				var wy := ct + GUARD_H - 0.22
				for yy in [ct - 0.06, wy]:
					for q: Vector2 in [ii + out_n * 0.08, ij + out_n * 0.08, oj - out_n * 0.04, oi - out_n * 0.04]:
						kk.append(L.call(q.x, yy, q.y))
				mb.add_block(ROLE_STONE, kk, 0.01, 0.0, wht, wht.darkened(0.08))
				var ck2: Array = []
				for yy in [wy, wy + 0.12]:
					for q: Vector2 in [ii - out_n * 0.1, ij - out_n * 0.1, oj + out_n * 0.12, oi + out_n * 0.12]:
						ck2.append(L.call(q.x, yy, q.y))
				mb.add_block(ROLE_STONE, ck2, 0.0, 0.0, tile, tile.darkened(0.2), true)
				var mid_i := (ii + oi) * 0.5
				var mid_j := (ij + oj) * 0.5
				var rk: Array = []
				for yy in [wy + 0.12, wy + 0.24]:
					for q: Vector2 in [mid_i - out_n * 0.09, mid_j - out_n * 0.09, mid_j + out_n * 0.09, mid_i + out_n * 0.09]:
						rk.append(L.call(q.x, yy, q.y))
				mb.add_block(ROLE_STONE, rk, 0.03, 0.0, tile.darkened(0.08), tile.darkened(0.25))
			else:
				for yy in [ct - 0.06, ct + GUARD_H - 0.1 + jit]:
					for q: Vector2 in [ii, ij, oj, oi]:
						kk.append(L.call(q.x, yy, q.y))
				mb.add_block(ROLE_STONE, kk, 0.03, 0.01, cc.darkened(0.06), mortar)
				var ck2: Array = []
				for yy in [ct + GUARD_H - 0.1 + jit, ct + GUARD_H + jit]:
					for q: Vector2 in [ii - out_n * 0.05, ij - out_n * 0.05, oj + out_n * 0.05, oi + out_n * 0.05]:
						ck2.append(L.call(q.x, yy, q.y))
				mb.add_block(ROLE_STONE, ck2, 0.02, 0.006, cc.lightened(0.05), mortar, true)
		else:
			for yy in [ct - 0.06, ct + CAP + jit]:
				for q: Vector2 in [cope[i] + (cope[j] - cope[i]) * 0.02, cope[j] - (cope[j] - cope[i]) * 0.02,
						outer[j] + (outer[i] - outer[j]) * 0.02 - out_n * 0.06, outer[i] + (outer[j] - outer[i]) * 0.02 - out_n * 0.06]:
					kk.append(L.call(q.x, yy, q.y))
			mb.add_block(ROLE_STONE, kk, 0.035, 0.012, cc, mortar)
		if coll:
			var ck: Array = []
			for yy in [minf(foot[i], foot[j]), ct + (GUARD_H if drop > GUARD_DROP else CAP)]:
				for q: Vector2 in [inner[i], inner[j], base[j], base[i]]:
					ck.append(L.call(q.x, yy, q.y))
			coll.add_box(ck)
		# Lierre qui retombe ici et là du couronnement.
		if BastideRng.randf_at(seed, "lierre", i) < 0.22 and top[i] - foot[i] > 1.5:
			_ivy(mb, L, outer[i].lerp(outer[j], 0.5), out_n, ct, minf(top[i] - foot[i] - 0.4, 1.2 + BastideRng.randf_at(seed, "lierre_h", i) * 2.0), seed + i)

	for s: Dictionary in stairs:
		_stair(mb, L, inv, s, level, stone, cap_col, mortar, seed, coll, field)
	res.mesh = mb.commit({ROLE_STONE: style.get_material(), ROLE_LEAF: style.get_foliage_material(),
		ROLE_PAPER: style.get_paper_material()})
	# Murs pleins : une ombre simplifiée suffit (pas d'intérieur à percer).
	res.shadow_share = 0.3
	res.anchors["stairs"] = stairs.size()
	var sl: Array = []
	for st: Dictionary in stairs:
		sl.append({"x": st["x"], "n": st["n"], "hw": st["hw"], "count": st["count"], "ground": st["ground"]})
	res.anchors["stair_list"] = sl
	var lights := PackedVector3Array()
	for s: Dictionary in stairs:
		for p: Vector3 in s.get("lanterns", []):
			lights.append(inv * p)
	res.anchors["lights"] = lights
	res.stats = {"segments": n, "stairs": stairs.size(), "triangles": mb.triangle_count}
	return res


## Bande plate (m) le long du bord d'un palier en pente.
const FLAT_EDGE := 3.5

## Largeur du chemin de ronde côté palier (couvre une maille de relief en diagonale).
const INNER := 1.45

const ROLE_STONE := &"stone"
const ROLE_LEAF := &"leaf"
const ROLE_PAPER := &"paper"


## Là où un chemin franchit le bord : point de passage, sens de la descente, largeur.
static func _find_stairs(poly: PackedVector2Array, level: float, field: BastideHeightField, paths: Array) -> Array:
	var out: Array = []
	for p: Dictionary in paths:
		var pts: PackedVector3Array = p.get("points", PackedVector3Array())
		var hw := float(p.get("width", 1.5)) * 0.5 + 0.25
		for k in range(pts.size() - 1):
			var a := Vector2(pts[k].x, pts[k].z)
			var b := Vector2(pts[k + 1].x, pts[k + 1].z)
			var ina := Geometry2D.is_point_in_polygon(a, poly)
			if ina == Geometry2D.is_point_in_polygon(b, poly):
				continue
			# Arête du contour franchie.
			for i in poly.size():
				var c := poly[i]
				var d := poly[(i + 1) % poly.size()]
				var x: Variant = Geometry2D.segment_intersects_segment(a, b, c, d)
				if x == null:
					continue
				# L'escalier descend dans le sens du chemin (vers l'extérieur), pour
				# que le chemin arrive bien dans l'axe des marches ; au plus 35° de
				# biais par rapport au mur, au-delà le mur ne s'ouvrirait plus net.
				var wall_n := -BastidePolygon.inward_normal(poly, i)
				# Sens du chemin pris sur une corde de ±5 m (pas sur un petit segment qui
				# ondule) ; presque perpendiculaire au mur : exactement perpendiculaire.
				var chord := _chord(pts, k, x, 5.0)
				var nn := chord if ina else -chord
				# Un chemin qui tourne juste après le mur (rue qui repart en biais en
				# haut) donnerait un escalier de travers : le tronçon tout proche du
				# mur, s'il est droit, décide.
				var close := _chord(pts, k, x, 1.5)
				var nc := close if ina else -close
				if nn.dot(wall_n) > cos(deg_to_rad(STAIR_SNAP)) or nc.dot(wall_n) > cos(deg_to_rad(STAIR_SNAP)):
					nn = wall_n
				var cos_max := cos(deg_to_rad(STAIR_SKEW))
				if nn.dot(wall_n) < cos_max:
					var side := signf(wall_n.cross(nn))
					nn = wall_n.rotated(side * deg_to_rad(STAIR_SKEW))
				var t := Vector2(-nn.y, nn.x)
				var g := 0.0
				var count := 0
				var x2: Vector2 = x
				var drop := 0.0
				for it in 3:
					var reach := THICK + 0.6 + _offset(count, count, hw)
					var q := x2 + nn * reach
					g = field.height(q.x, q.y)
					drop = level - g
					if drop < MIN_DROP:
						count = 0
						break
					count = ceili(drop / RISE)
				if count <= 1:
					continue
				# Deux chemins qui franchissent le mur côte à côte : un seul escalier,
				# élargi pour les deux (pas deux volées séparées par un pilier).
				var dup := false
				for s: Dictionary in out:
					var dx: Vector2 = x2 - (s["x"] as Vector2)
					if absf(dx.dot(s["n"])) < 2.5 and absf(dx.dot(s["t"])) < hw + float(s["hw"]) + 2.0 * _margin(hw) + 1.5:
						dup = true
						var o := dx.dot(s["t"])
						var lo := minf(-float(s["hw"]), o - hw)
						var hi := maxf(float(s["hw"]), o + hw)
						s["x"] = (s["x"] as Vector2) + (s["t"] as Vector2) * (lo + hi) * 0.5
						s["hw"] = (hi - lo) * 0.5
						s["count"] = maxi(int(s["count"]), count)
						s["ground"] = minf(float(s["ground"]), g)
					elif dx.length() < hw * 2.0 + 1.0:
						dup = true
				if not dup:
					out.append({"x": x2, "n": nn, "t": t, "hw": hw, "ground": g, "count": count})
	return out


static func _stair(mb: BastideMeshBuilder, L: Callable, inv: Transform3D, s: Dictionary, level: float,
		stone: Color, cap_col: Color, mortar: Color, seed: int, coll: BastideBuildResult, field: BastideHeightField = null) -> void:
	var x: Vector2 = s["x"]
	var nn: Vector2 = s["n"]
	var t: Vector2 = s["t"]
	var hw: float = s["hw"]
	var count: int = s["count"]
	var g: float = s["ground"]
	var rise := (level - g) / count
	var start := -0.1
	var lanterns := PackedVector3Array()
	var low := g - 0.4
	for k in range(1, count + 1):
		var y := level - rise * k
		var a := start + _offset(k - 1, count, hw)
		var b := start + _offset(k, count, hw) + 0.04
		var tread := Color(cap_col.darkened(0.04 + BastideRng.randf_at(seed, "marche", k) * 0.08), 1.0)
		var kk: Array = []
		for yy in [low, y]:
			for q: Vector2 in [x - t * hw + nn * a, x + t * hw + nn * a, x + t * hw + nn * b, x - t * hw + nn * b]:
				kk.append(L.call(q.x, yy, q.y))
		mb.add_block(ROLE_STONE, kk, 0.025, 0.008, tread, mortar)
		if coll:
			coll.add_box(kk)
		# Limons : murets de pierre de part et d'autre, en gradins.
		for side in [-1.0, 1.0]:
			var e0: Vector2 = x + t * side * hw
			var e1: Vector2 = x + t * side * float(s.get("cheek", hw + _margin(hw)))
			var ck: Array = []
			var para := 0.5 if hw < MONUMENTAL else 1.0
			var cy := maxf(y + para, level + CAP) if a < THICK else y + para
			# Le relief descend du palier en pente raide de part et d'autre : le limon
			# le recouvre, sinon on voit la terre (et ses rochers) au bord des marches.
			if field:
				var hi := -INF
				for q: Vector2 in [e1 + nn * a, e1 + nn * b, e1 + t * side * 0.7 + nn * a, e1 + t * side * 0.7 + nn * b]:
					hi = maxf(hi, field.height(q.x, q.y))
				cy = maxf(cy, minf(hi + 0.15, level + CAP))
			for yy in [low, cy]:
				for q: Vector2 in [e0 + nn * a, e1 + nn * a, e1 + nn * b, e0 + nn * b]:
					ck.append(L.call(q.x, yy, q.y))
			mb.add_block(ROLE_STONE, ck, 0.03, 0.01, stone, mortar)
			if coll:
				coll.add_box(ck)
	# Culées : un massif de pierre de chaque côté du haut de l'escalier, contre le
	# bout du mur. Le relief passe du palier au sol d'en bas sur une maille (1,5 m) :
	# sans elles, cette pente de terre (et ses rochers) se voit au bord des marches,
	# surtout quand le mur est courbe.
	var cw0 := float(s.get("cheek", hw + _margin(hw)))
	for side in [-1.0, 1.0]:
		var e1: Vector2 = x + t * side * cw0
		var e2: Vector2 = x + t * side * (cw0 + 1.0)
		var bk: Array = []
		for yy in [low, level + CAP]:
			for q: Vector2 in [e1 - nn * INNER, e2 - nn * INNER, e2 + nn * (THICK + 1.3), e1 + nn * (THICK + 1.3)]:
				bk.append(L.call(q.x, yy, q.y))
		mb.add_block(ROLE_STONE, bk, 0.03, 0.01, stone, mortar)
		if coll:
			coll.add_box(bk)
	# Palier dallé en haut des marches, jusqu'au chemin de ronde : pas de creux derrière.
	var cw := float(s.get("cheek", hw + _margin(hw)))
	var lk: Array = []
	for yy in [level - 0.6, level + 0.03]:
		for q: Vector2 in [x - t * cw - nn * INNER, x + t * cw - nn * INNER, x + t * cw + nn * (start + 0.02), x - t * cw + nn * (start + 0.02)]:
			lk.append(L.call(q.x, yy, q.y))
	mb.add_block(ROLE_STONE, lk, 0.03, 0.006, Color(cap_col.darkened(0.08), 1.0), mortar)
	if coll:
		coll.add_box(lk)
	# Deux lanternes de pierre au pied, une de chaque côté.
	var foot_d := start + _offset(count, count, hw) + 0.55
	for side in [-1.0, 1.0]:
		var c: Vector2 = x + nn * foot_d + t * side * (hw + 0.2)
		var gy := g
		_lantern(mb, L, c, gy, cap_col, mortar)
		lanterns.append(Vector3(c.x, gy + 1.0, c.y))
		if coll:
			var ck: Array = []
			for yy in [gy, gy + 1.2]:
				for q: Vector2 in [c + Vector2(-0.2, -0.2), c + Vector2(0.2, -0.2), c + Vector2(0.2, 0.2), c + Vector2(-0.2, 0.2)]:
					ck.append(L.call(q.x, yy, q.y))
			coll.add_box(ck)
	s["lanterns"] = lanterns


static func _lantern(mb: BastideMeshBuilder, L: Callable, c: Vector2, gy: float, col: Color, mortar: Color) -> void:
	var parts := [[0.2, gy - 0.1, gy + 0.12], [0.08, gy + 0.12, gy + 0.78], [0.18, gy + 0.78, gy + 0.84]]
	for p: Array in parts:
		var r: float = p[0]
		var kk: Array = []
		for yy in [p[1], p[2]]:
			for q: Vector2 in [c + Vector2(-r, -r), c + Vector2(r, -r), c + Vector2(r, r), c + Vector2(-r, r)]:
				kk.append(L.call(q.x, yy, q.y))
		mb.add_block(ROLE_STONE, kk, 0.02, 0.006, col, mortar)
	var lk: Array = []
	for yy in [gy + 0.84, gy + 1.08]:
		for q: Vector2 in [c + Vector2(-0.12, -0.12), c + Vector2(0.12, -0.12), c + Vector2(0.12, 0.12), c + Vector2(-0.12, 0.12)]:
			lk.append(L.call(q.x, yy, q.y))
	mb.add_block(ROLE_PAPER, lk, 0.01, 0.0, Color(1.0, 0.86, 0.6), Color(0.6, 0.42, 0.25))
	var rk: Array = []
	for yy in [gy + 1.08, gy + 1.2]:
		for q: Vector2 in [c + Vector2(-0.24, -0.24), c + Vector2(0.24, -0.24), c + Vector2(0.24, 0.24), c + Vector2(-0.24, 0.24)]:
			rk.append(L.call(q.x, yy, q.y))
	mb.add_block(ROLE_STONE, rk, 0.05, 0.02, col.darkened(0.05), mortar)


## Rideau de lierre qui retombe du haut du mur : petites feuilles en losanges.
static func _ivy(mb: BastideMeshBuilder, L: Callable, at: Vector2, out_n: Vector2, top: float, length: float, seed: int) -> void:
	var t := Vector2(-out_n.y, out_n.x)
	var leaf := Color(0.27, 0.38, 0.16)
	var count := int(length * 14.0)
	for k in count:
		var u := BastideRng.randf_at(seed, "lierre_u", k)
		var dy := length * pow(BastideRng.randf_at(seed, "lierre_y", k), 0.7)
		var spread := 0.9 * (1.0 - dy / maxf(length, 0.01) * 0.6)
		var c := at + t * (u - 0.5) * 2.0 * spread + out_n * (0.04 + dy * BATTER)
		var y := top - dy
		var s := 0.07 + BastideRng.randf_at(seed, "lierre_s", k) * 0.05
		var col := leaf.lightened(BastideRng.randf_at(seed, "lierre_c", k) * 0.2)
		var p0: Vector3 = L.call(c.x, y + s, c.y)
		var p1: Vector3 = L.call(c.x + t.x * s, y, c.y + t.y * s)
		var p2: Vector3 = L.call(c.x, y - s, c.y)
		var p3: Vector3 = L.call(c.x - t.x * s, y, c.y - t.y * s)
		var nrm := Vector3(out_n.x, 0.3, out_n.y).normalized()
		mb.add_tri_2s(ROLE_LEAF, p0, p1, p2, nrm, col, col, col.darkened(0.1))
		mb.add_tri_2s(ROLE_LEAF, p0, p2, p3, nrm, col, col.darkened(0.1), col)


## Marge des limons de part et d'autre des marches (parapets épais si monumental).
static func _margin(hw: float) -> float:
	return 0.42 if hw < MONUMENTAL else 0.85


## Distance horizontale parcourue après `k` marches (repos compris).
static func _offset(k: int, count: int, hw: float) -> float:
	var d := k * RUN
	if hw >= MONUMENTAL:
		d += floori(maxi(mini(k, count - 1), 0) / float(LAND_EVERY)) * LAND
	return d


## Direction (xz) d'une polyligne autour du point `at` du segment k : de `reach`
## mètres avant à `reach` mètres après (sens des indices croissants).
static func _chord(pts: PackedVector3Array, k: int, at: Vector2, reach: float) -> Vector2:
	var back := at
	var acc := 0.0
	var prev := at
	var i := k
	while i >= 0 and acc < reach:
		var q := Vector2(pts[i].x, pts[i].z)
		acc += prev.distance_to(q)
		prev = q
		back = q
		i -= 1
	var fwd := at
	acc = 0.0
	prev = at
	i = k + 1
	while i < pts.size() and acc < reach:
		var q := Vector2(pts[i].x, pts[i].z)
		acc += prev.distance_to(q)
		prev = q
		fwd = q
		i += 1
	var d := fwd - back
	return d.normalized() if d.length() > 1e-4 else Vector2(pts[k + 1].x - pts[k].x, pts[k + 1].z - pts[k].z).normalized()
