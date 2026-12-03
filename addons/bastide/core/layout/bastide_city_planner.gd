class_name BastideCityPlanner
extends RefCounted
## Plan d'une ville en terrasses à flanc de colline, tiré d'une seed : des paliers
## concentriques qui montent vers le palais, une grande rue qui grimpe tout droit
## (escaliers à chaque mur), des rues à plat le long de chaque palier et des
## venelles en escaliers ; le long des rues, des parcelles étroites et des maisons
## collées.
##
## La ville GRANDIT : chaque parcelle a une date de naissance (le cœur d'abord, près
## de la grande rue et du palais, puis vers les bords et vers le bas). `age` (0..1)
## dit jusqu'où elle s'est construite ; les maisons anciennes prennent des étages,
## les rues ne s'étendent que là où il y a des maisons, les parcelles encore vides
## sont des potagers ou des prés.
##
## Sortie : des records (mêmes clés que BastideBuildSite) en coordonnées monde,
## points en [x, y, z]. Pur calcul, sans nœud : utilisable pour générer des villes
## à la volée (civilisations par seed).

## Options (toutes facultatives) :
##   center: Vector2 (xz), base_y: float, style: String (chemin du style),
##   age: float (0..1), rings: int (paliers habités), radius: float (palier du bas),
##   step: float (hauteur d'un palier), front: float (angle de la porte, radians ;
##   0 = vers +z), id_seed: int (seeds des records).
static func plan(seed: int, opts := {}) -> Dictionary:
	var c: Vector2 = opts.get("center", Vector2.ZERO)
	var base_y: float = opts.get("base_y", 0.0)
	var style: String = opts.get("style", "")
	var age: float = clampf(float(opts.get("age", 1.0)), 0.0, 1.0)
	var n_rings: int = int(opts.get("rings", 4))
	var r0: float = float(opts.get("radius", 125.0)) * lerpf(0.92, 1.08, BastideRng.randf_at(seed, "r0"))
	var step: float = float(opts.get("step", 2.4))
	var front: float = float(opts.get("front", 0.0)) + BastideRng.signed_at(seed, "front") * 0.25
	# Largeur d'un palier : D au dos de la colline, D + S face à la porte.
	var d_back := 13.0 + BastideRng.randf_at(seed, "db") * 3.0
	var s_front := 10.0 + BastideRng.randf_at(seed, "sf") * 5.0
	var sid := int(opts.get("id_seed", seed * 1000))
	var p := {"seed": seed, "c": c, "front": front, "r0": r0, "d": d_back, "s": s_front, "rings": n_rings}
	var recs: Array = []
	var k_seed := [sid]
	var next_seed := func() -> int:
		k_seed[0] += 1
		return k_seed[0]

	# --- Paliers (k = 0 en bas ; le dernier porte le palais) ----------------------
	# Chaque palier monte en pente douce vers la colline (`slope` sur `reach` m) ; le
	# mur du palier suivant reprend un peu plus haut. Le sommet (palais) est plat.
	var levels: Array = []
	for k in n_rings + 1:
		var pts: Array = []
		for i in SAMPLES:
			var th := TAU * i / SAMPLES
			pts.append(_xyz(_ring_point(p, k, th)))
		var lv := base_y + step * (k + 1) + SLOPE * k
		levels.append(lv)
		var rec := {"kind": "plateau", "seed": next_seed.call(), "style": style, "closed": true,
			"level": lv, "points": pts}
		if k < n_rings:
			rec["slope"] = SLOPE
			rec["reach"] = SLOPE_REACH
		recs.append(rec)

	# --- Grande rue : de la porte au palais, en ligne droite (un escalier par mur) --
	# Chaque mur est franchi bien perpendiculairement (l'escalier du palier suit le
	# chemin) ; l'emprise de chaque escalier est gardée libre de maisons.
	var stairs: Array = []
	var gate_out := _at(p, front, _ring_r(p, 0, front) + 34.0)
	var top_edge := _ring_r(p, n_rings, front)
	var main_pts: Array = [_xyz(gate_out)]
	main_pts.append_array(_climb(p, front, n_rings, MAIN_W, stairs))
	main_pts.append(_xyz(_at(p, front, top_edge - 6.0)))
	recs.append({"kind": "path", "seed": next_seed.call(), "style": style, "width": MAIN_W, "points": main_pts})
	_corridors(main_pts, MAIN_W, stairs)

	# --- Venelles en escaliers, de part et d'autre de la grande rue -----------------
	var alleys: Array = [front]   # angles où les rangées de maisons s'interrompent
	var n_alleys := 2 + int(BastideRng.randf_at(seed, "na") * 2.0)
	for side in [-1.0, 1.0]:
		for j in n_alleys:
			var a: float = front + side * (0.55 + 0.75 * j + BastideRng.signed_at(seed, "al", j * 2 + int(side > 0)) * 0.12)
			if absf(angle_difference(a, front + PI)) < 0.5:
				continue
			alleys.append(a)
	# Une venelle n'existe que si la ville a grandi jusque-là.
	var used_alleys: Array = [front]
	for a: float in alleys.slice(1):
		var born := _birth(p, 1, a, 0.0)
		if born > age:
			continue
		used_alleys.append(a)
		var ap: Array = [_xyz(_at(p, a, _ring_r(p, 0, a) + 16.0))]
		ap.append_array(_climb(p, a, n_rings - 1, ALLEY_W, stairs))
		ap.append(_xyz(_at(p, a, _ring_r(p, n_rings, a) + 4.0)))   # au pied du sommet, hors de la pente du mur
		recs.append({"kind": "path", "seed": next_seed.call(), "style": style, "width": ALLEY_W, "points": ap})
		_corridors(ap, ALLEY_W, stairs)

	# --- Paliers habités : rue à plat et deux rangées de maisons collées -----------
	var houses := 0
	var gardens := 0
	var plaza_k := mini(1, n_rings - 1)
	for k in n_rings:
		var lots := _band_lots(p, k, used_alleys, plaza_k, stairs)
		var built: Array = []
		var arc := _arc(p, k)
		var green: Array = []
		for lot: Dictionary in lots:
			lot["birth"] = _birth(p, k, lot["th"], BastideRng.randf_at(seed, "lb", k * 1000 + int(lot["i"])))
			if absf(angle_difference(front, float(lot["th"]))) > arc:
				continue   # dos de la colline : la forêt
			if lot["birth"] > age:
				continue
			# Une parcelle sur huit environ reste un jardin avec son arbre : les
			# rangées respirent.
			if BastideRng.randf_at(seed, "jd", k * 1000 + int(lot["i"])) < GARDEN_SHARE:
				green.append(lot)
				continue
			built.append(lot)
		if built.is_empty():
			continue
		# La rue du palier ne couvre que l'étendue construite (elle s'allonge avec la ville).
		var th_min := INF
		var th_max := -INF
		for lot: Dictionary in built:
			var dth := angle_difference(front, float(lot["th"]))
			th_min = minf(th_min, dth - float(lot["dth"]))
			th_max = maxf(th_max, dth + float(lot["dth"]))
		var sp: Array = []
		var n_s := maxi(2, ceili((th_max - th_min) / 0.06))
		for i in n_s + 1:
			var th := front + lerpf(th_min, th_max, float(i) / n_s)
			sp.append(_xyz(_at(p, th, _street_r(p, k, th))))
		var plaza := k == plaza_k
		recs.append({"kind": "path", "seed": next_seed.call(), "style": style, "width": STREET_W, "points": sp})
		for lot: Dictionary in built:
			var mature := age - float(lot["birth"])
			# Les vieilles maisons du cœur prennent un étage, rarement deux.
			var r1 := BastideRng.randf_at(seed, "et", k * 1000 + int(lot["i"]))
			var floors := 1 + int(mature + r1 * 0.5 > 0.8) + int(mature + r1 * 0.3 > 1.0 and float(lot["w"]) > 7.5)
			if int(lot["row"]) == 1:
				floors = mini(floors, 2)   # côté vide : on garde la vue sur la vallée
			recs.append({"kind": "house", "seed": next_seed.call(), "style": style, "floors": floors,
				"shape": 0, "door": 0, "mitoyen": true, "points": lot["quad"]})
			houses += 1
		# Parcelles pas encore nées mais voisines de la ville : potagers.
		for lot: Dictionary in lots:
			if float(lot["birth"]) > age and float(lot["birth"]) < age + 0.18 and int(lot["row"]) == 0 \
					and BastideRng.randf_at(seed, "pg", k * 1000 + int(lot["i"])) < 0.5:
				recs.append({"kind": "farm", "seed": next_seed.call(), "style": style, "farm_kind": 0,
					"points": _shrink(lot["quad"], 0.6)})
				gardens += 1
		for lot: Dictionary in green:
			recs.append({"kind": "forest", "seed": next_seed.call(), "style": style,
				"forest_kind": [2, 4, 3][int(lot["i"]) % 3], "tree_scale": 0.5, "density": 0.7,
				"points": _shrink(lot["quad"], 0.8)})
		if plaza:
			recs.append(_plaza(p, k, style, next_seed.call()))
	# Dos de la colline : bois sur les paliers, au-delà de la ville.
	for k in n_rings:
		var arc := _arc(p, k)
		var pts_f: Array = []
		var a0 := front + arc + 0.06
		var a1 := front + TAU - arc - 0.06
		var n_f := 12
		for i in n_f + 1:
			var th := lerpf(a0, a1, float(i) / n_f)
			pts_f.append(_xyz(_at(p, th, _ring_r(p, k, th) - EDGE_OUT - 0.5)))
		for i in range(n_f, -1, -1):
			var th := lerpf(a0, a1, float(i) / n_f)
			pts_f.append(_xyz(_at(p, th, _ring_r(p, k + 1, th) + EDGE_IN + 1.0)))
		recs.append({"kind": "forest", "seed": next_seed.call(), "style": style,
			"forest_kind": 1 if k % 2 == 0 else 0, "tree_scale": 0.75, "density": 0.9, "points": pts_f})

	# --- Sommet : le palais, sa cour et son jardin --------------------------------
	recs.append_array(_summit(p, levels[n_rings], style, next_seed))
	return {"records": recs, "houses": houses, "gardens": gardens, "gate": _xyz(gate_out),
		"levels": levels, "top": levels[n_rings]}


const SAMPLES := 64
## Pente d'un palier habité : il monte de SLOPE m sur SLOPE_REACH m depuis son mur.
const SLOPE := 3.4
const SLOPE_REACH := 22.0
const MAIN_W := 6.0
const STREET_W := 4.0
const ALLEY_W := 2.6
## Bord libre devant un mur de soutènement (parapet, haut de l'escalier) et au pied
## du mur du palier du dessus.
const EDGE_OUT := 2.4
const EDGE_IN := 1.6


## Rayon du palier k dans la direction th (depuis le centre de la ville) : plus
## large face à la porte, festonné par un bruit propre à la seed et au palier.
static func _ring_r(p: Dictionary, k: int, th: float) -> float:
	var f := (1.0 + cos(angle_difference(float(p["front"]), th))) * 0.5
	var r: float = float(p["r0"]) - k * float(p["d"]) - k * float(p["s"]) * f
	var u := th / TAU * 6.0
	# Festons : une ondulation ample commune à tous les paliers (la colline n'est pas
	# un cône) et une plus fine propre à chaque mur.
	var wob := (BastideRng.noise1(int(p["seed"]), "hill", u * 1.0, 6) - 0.5) * 0.30
	wob += (BastideRng.noise1(int(p["seed"]) + k * 31, "ring", u * 2.5, 15) - 0.5) * 0.06
	wob += (BastideRng.noise1(int(p["seed"]) + k * 37, "ring2", u * 7.0, 42) - 0.5) * 0.03
	# La colline s'avance vers la porte (plan en goutte, pas en cible).
	wob += 0.10 * cos(angle_difference(float(p["front"]), th))
	return r * (1.0 + wob)


static func _ring_point(p: Dictionary, k: int, th: float) -> Vector2:
	return _at(p, th, _ring_r(p, k, th))


static func _at(p: Dictionary, th: float, r: float) -> Vector2:
	return (p["c"] as Vector2) + Vector2(sin(th), cos(th)) * r


static func _xyz(v: Vector2) -> Array:
	return [v.x, 0.0, v.y]


## Profondeurs des deux rangées d'un palier (côté colline = 0, côté vallée = 1)
## et rayon de sa rue, dans la direction th.
static func _band(p: Dictionary, k: int, th: float) -> Dictionary:
	var r_out := _ring_r(p, k, th) - EDGE_OUT
	var r_in := _ring_r(p, k + 1, th) + EDGE_IN
	var usable := maxf(r_out - r_in - STREET_W, 0.0)
	# Tout varie en continu avec la largeur du palier (sinon la rue ferait des
	# sauts) : une seule rangée côté colline sur un palier étroit, deux sur un large.
	var share := lerpf(0.5, 1.0, smoothstep(5.0, 7.0, usable)) * lerpf(1.0, 0.55, smoothstep(13.0, 17.0, usable))
	var d_in := minf(11.0, usable * share)
	var d_out := minf(10.0, usable - d_in)
	var r_street := r_in + d_in + STREET_W * 0.5
	return {"r_in": r_in, "r_out": r_out, "d_in": d_in, "d_out": d_out, "r_street": r_street}


static func _street_r(p: Dictionary, k: int, th: float) -> float:
	return float(_band(p, k, th)["r_street"])


## Parcelles le long de la rue du palier k : façades de 5 à 9 m, collées, coupées
## au droit des venelles et de la grande rue (et de la place).
static func _band_lots(p: Dictionary, k: int, alleys: Array, plaza_k: int, stairs: Array = []) -> Array:
	var seed: int = p["seed"]
	var front: float = p["front"]
	var lots: Array = []
	var i := 0
	for row in 2:
		var th := front + PI   # on part du dos de la colline, tout autour
		var end := th + TAU
		var guard := 0
		while th < end and guard < 400:
			guard += 1
			var bd := _band(p, k, th)
			var depth: float = bd["d_in"] if row == 0 else bd["d_out"]
			var r_face: float = bd["r_street"] + (-STREET_W * 0.5 if row == 0 else STREET_W * 0.5)
			var w := lerpf(5.0, 9.0, BastideRng.randf_at(seed, "lw", k * 5000 + row * 2500 + i))
			var dth := w / maxf(r_face, 8.0)
			var mid := th + dth * 0.5
			# Trous : venelles, grande rue (plus large), place du marché.
			var blocked := false
			# (venelles et grande rue : couloirs dans `stairs` ; ici, la place)
			if k == plaza_k and absf(angle_difference(front, mid)) * r_face < PLAZA_HALF + w * 0.5:
				blocked = true
			if blocked or depth < 6.0:
				th += 1.0 / maxf(r_face, 8.0)   # avance d'un mètre
				continue
			# Chaque coin suit la rue et le palier à son angle (façades collées à la rue,
			# arrières au mur) ; profondeur un peu variable : arrières dentelés.
			var jit := (BastideRng.randf_at(seed, "ld", k * 5000 + row * 2500 + i) - 0.5) * 1.6
			var corner := func(t: float, back: bool) -> Vector2:
				var b := _band(p, k, t)
				var face: float = b["r_street"] + (-STREET_W * 0.5 if row == 0 else STREET_W * 0.5)
				if not back:
					return _at(p, t, face)
				var dp: float = minf(depth, b["d_in"] if row == 0 else b["d_out"]) - absf(jit)
				return _at(p, t, face - dp if row == 0 else face + dp)
			var a0: Vector2 = corner.call(th, false)
			var a1: Vector2 = corner.call(th + dth, false)
			var b1: Vector2 = corner.call(th + dth, true)
			var b0: Vector2 = corner.call(th, true)
			if a0.distance_to(b0) < 5.5 or a1.distance_to(b1) < 5.5:
				th += 1.0 / maxf(r_face, 8.0)
				continue
			var hit := false
			for st: PackedVector2Array in stairs:
				if not Geometry2D.intersect_polygons(PackedVector2Array([a0, a1, b1, b0]), st).is_empty():
					hit = true
					break
			if hit:
				th += 1.0 / maxf(r_face, 8.0)
				continue
			lots.append({"quad": _quad(a0, a1, b1, b0), "th": wrapf(mid, -PI, PI), "dth": dth * 0.5,
				"w": w, "row": row, "i": i})
			th += dth
			i += 1
	return lots


## Escaliers d'un chemin qui monte tout droit dans la direction th, du bas de la
## ville jusqu'au mur k_last compris : à chaque mur, le chemin arrive dans l'axe de
## la normale au mur (sur STAIR_RUN m en bas, LANDING m en haut), et l'emprise de
## l'escalier, élargie de STAIR_MARGIN, va dans `stairs` (rectangle, monde xz).
static func _climb(p: Dictionary, th: float, k_last: int, width: float, stairs: Array) -> Array:
	var pts: Array = []
	for k in k_last + 1:
		var x := _ring_point(p, k, th)
		var n := _normal_out(p, k, th)
		var run := STAIR_RUN
		if k > 0:
			run = minf(STAIR_RUN, _ring_r(p, k - 1, th) - _ring_r(p, k, th) - EDGE_OUT - 1.0)
		pts.append(_xyz(x - n * run))
		pts.append(_xyz(x + n * LANDING))
		var t := Vector2(-n.y, n.x) * (width * 0.5 + 0.7 + STAIR_MARGIN)
		var lo := x - n * (STAIR_RUN + 0.5)
		var hi := x + n * (LANDING + 0.5)
		stairs.append(PackedVector2Array([lo - t, lo + t, hi + t, hi - t]))
	return pts


## Couloirs libres le long d'un chemin (largeur + jour de chaque côté) : aucune
## maison n'y empiète, un passant y circule toujours.
static func _corridors(pts: Array, width: float, out: Array) -> void:
	var hw := width * 0.5 + 0.6
	for i in range(pts.size() - 1):
		var a := Vector2(pts[i][0], pts[i][2])
		var b := Vector2(pts[i + 1][0], pts[i + 1][2])
		if a.distance_to(b) < 0.01:
			continue
		var d := (b - a).normalized()
		var t := Vector2(-d.y, d.x) * hw
		a -= d * hw
		b += d * hw
		out.append(PackedVector2Array([a - t, b - t, b + t, a + t]))


## Normale du mur du palier k vers l'extérieur (vers le bas), dans la direction th.
static func _normal_out(p: Dictionary, k: int, th: float) -> Vector2:
	var e := 0.01
	var tg := _ring_point(p, k, th + e) - _ring_point(p, k, th - e)
	var n := Vector2(tg.y, -tg.x).normalized()
	var radial := _ring_point(p, k, th) - (p["c"] as Vector2)
	return n if n.dot(radial) > 0.0 else -n


const STAIR_RUN := 11.0
const LANDING := 2.5
## Jour laissé entre un escalier (parapets compris) et les maisons voisines.
const STAIR_MARGIN := 1.2


## Quadrilatère, arête 0 = la façade sur rue (porte), sens de rotation habituel.
static func _quad(a0: Vector2, a1: Vector2, b1: Vector2, b0: Vector2) -> Array:
	var pts := [a0, a1, b1, b0]
	var area := 0.0
	for j in 4:
		var u: Vector2 = pts[j]
		var v: Vector2 = pts[(j + 1) % 4]
		area += u.x * v.y - v.x * u.y
	if area < 0.0:
		pts = [a1, a0, b0, b1]
	return pts.map(func(v: Vector2) -> Array: return _xyz(v))


static func _shrink(quad: Array, m: float) -> Array:
	var cen := Vector2.ZERO
	for q: Array in quad:
		cen += Vector2(q[0], q[2])
	cen /= quad.size()
	return quad.map(func(q: Array) -> Array:
		var v := Vector2(q[0], q[2])
		return _xyz(v + (cen - v).normalized() * m))


## Date de naissance d'une parcelle : le cœur (près de la grande rue, en haut)
## d'abord, puis les bords du palier et les paliers du bas ; un peu de hasard.
static func _birth(p: Dictionary, k: int, th: float, rnd: float) -> float:
	var n_rings: int = p["rings"]
	var side := absf(angle_difference(float(p["front"]), th)) / PI
	var low := float(n_rings - 1 - k) / maxf(n_rings - 1, 1)
	return clampf(side * 0.55 + low * 0.25 + rnd * 0.2, 0.0, 1.0)


const PLAZA_HALF := 22.0
const GARDEN_SHARE := 0.12


## Demi-angle habité du palier k (autour de la grande rue) : la ville s'étale en
## éventail face à la porte, le dos de la colline reste boisé ; un peu de hasard.
static func _arc(p: Dictionary, k: int) -> float:
	return PI * (0.52 + 0.1 * BastideRng.signed_at(int(p["seed"]), "arc", k) + 0.05 * k)

## Place du marché : là où la grande rue croise la rue d'un palier, un grand pavage.
static func _plaza(p: Dictionary, k: int, style: String, seed: int) -> Dictionary:
	var front: float = p["front"]
	var bd := _band(p, k, front)
	var r_mid := (float(bd["r_in"]) + float(bd["r_out"])) * 0.5
	var half := PLAZA_HALF / r_mid
	var pts: Array = []
	for i in 7:
		var th := front + lerpf(-half, half, i / 6.0)
		pts.append(_xyz(_at(p, th, r_mid)))
	var w := float(bd["r_out"]) - float(bd["r_in"]) - 1.0
	return {"kind": "path", "seed": seed, "style": style, "width": w, "points": pts}


## Sommet : grande salle du palais face à la grande rue, deux ailes, cour pavée,
## étang et bosquet derrière.
static func _summit(p: Dictionary, y: float, style: String, next_seed: Callable) -> Array:
	var front: float = p["front"]
	var n_rings: int = p["rings"]
	var c: Vector2 = p["c"]
	var r_front := _ring_r(p, n_rings, front)
	var r_back := _ring_r(p, n_rings, front + PI)
	# Axe de la colline : de la porte vers le dos.
	var fwd := Vector2(sin(front), cos(front))
	var right := Vector2(fwd.y, -fwd.x)
	var mid := c + fwd * (r_front - r_back) * 0.5
	var depth := r_front + r_back
	var out: Array = []
	var rect := func(cx: float, cz: float, hw: float, hd: float) -> Array:
		# cx le long de `right`, cz le long de `fwd` (vers la porte).
		var o := mid + right * cx + fwd * cz
		return _quad(o - right * hw + fwd * hd, o + right * hw + fwd * hd, o + right * hw - fwd * hd, o - right * hw - fwd * hd)
	var hall_z := depth * 0.06
	out.append({"kind": "house", "seed": next_seed.call(), "style": style, "floors": 2, "shape": 1, "door": 0,
		"points": rect.call(0.0, hall_z, 15.0, 9.0)})
	for s in [-1.0, 1.0]:
		out.append({"kind": "house", "seed": next_seed.call(), "style": style, "floors": 2, "shape": 1, "door": 0,
			"points": rect.call(s * 27.0, hall_z + 6.0, 7.0, 11.0)})
	# Cour pavée entre la grande rue et la salle.
	# Elle s'arrête bien avant le bord : large de 20 m, ses coins passaient par-dessus
	# le mur courbe du sommet et coulaient sur la pente à côté de l'escalier.
	var court: Array = [_xyz(mid + fwd * (hall_z + 10.0)), _xyz(mid + fwd * maxf(depth * 0.5 - 10.0, hall_z + 12.0))]
	out.append({"kind": "path", "seed": next_seed.call(), "style": style, "width": 20.0, "points": court})
	# Allée devant les ailes, qui rejoint la cour.
	var wz := hall_z + 6.0 + 11.0 + 2.2
	# Ses bouts restent à 5 m du mur du sommet (courbe) : sinon le pavé coule sur la
	# pente, à côté de l'escalier.
	var inside := func(q: Vector2) -> Vector2:
		for it in 12:
			var d := q - c
			var th := atan2(d.x, d.y)
			if d.length() <= _ring_r(p, n_rings, th) - 5.0:
				break
			q = q.lerp(mid + fwd * wz, 0.15)
		return q
	out.append({"kind": "path", "seed": next_seed.call(), "style": style, "width": 3.6,
		"points": [_xyz(inside.call(mid - right * 31.0 + fwd * wz)), _xyz(mid + fwd * wz), _xyz(inside.call(mid + right * 31.0 + fwd * wz))]})
	# Jardin derrière : étang et pins.
	var pc := mid - fwd * (depth * 0.22)
	var pond: Array = []
	for i in 9:
		var a := TAU * i / 9.0
		var rr := 9.0 * (1.0 + BastideRng.signed_at(int(p["seed"]), "pd", i) * 0.25)
		pond.append(_xyz(pc + right * cos(a) * rr * 1.4 + fwd * sin(a) * rr))
	out.append({"kind": "pond", "seed": next_seed.call(), "style": style, "closed": true, "pond_kind": 0, "points": pond})
	var gb := mid - fwd * (depth * 0.36)
	out.append({"kind": "forest", "seed": next_seed.call(), "style": style, "forest_kind": 5, "tree_scale": 0.6, "density": 0.8,
		"points": [_xyz(gb - right * 26.0 - fwd * 6.0), _xyz(gb + right * 26.0 - fwd * 6.0), _xyz(gb + right * 26.0 + fwd * 4.0), _xyz(gb - right * 26.0 + fwd * 4.0)]})
	return out
