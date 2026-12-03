@tool
class_name BastideWallMesher
extends RefCounted
## Backend procédural : WallLayout → BuildResult (mesh + collisions).
## Ne prend aucune décision de « quoi » construire : tout vient du plan.

const EndKind := BastideWallLayout.EndKind
const ROLE_BODY := &"body"
const ROLE_ROOF := &"roof"
const ROLE_WOOD := &"wood"
## Piliers des redans : surfaces à part, que la pose sur le relief cale d'un bloc
## sur le plus haut des deux paliers qu'ils séparent (voir BastideDrape).
const ROLE_STEP_BODY := &"step_pillar_body"
const ROLE_STEP_ROOF := &"step_pillar_roof"
const SINK := 0.03


static func build(layout: BastideWallLayout, style: BastideStyle, with_collision := true) -> BastideBuildResult:
	var result := BastideBuildResult.new()
	var ws := style.get_wall_style()
	var mb := BastideMeshBuilder.new()
	var col := result

	var mortar := ws.mortar_color
	var _t := Time.get_ticks_usec()
	var timings := {}
	var runs_by_index := {}
	for run in layout.runs:
		runs_by_index[run.index] = run

	timings["setup"] = Time.get_ticks_usec() - _t; _t = Time.get_ticks_usec()
	# --- Fond de mur (joints) : caché derrière les pierres, il bouche tout interstice ---
	for run in layout.runs:
		_add_backing(mb, layout, run, mortar)
		if with_collision:
			_add_run_collision(col, layout, run)

	timings["backing"] = Time.get_ticks_usec() - _t; _t = Time.get_ticks_usec()
	# --- Pierres des parements ---
	var js := ws.stone_bevel * 0.6   # retrait aléatoire maximal des coins (joints irréguliers)
	for si in layout.stones.size():
		var st: Dictionary = layout.stones[si]
		var run: BastideWallLayout.Run = runs_by_index[st.run]
		var side: float = st.side
		var s0: float = st.s0
		var s1: float = st.s1
		var y0: float = st.y0
		var sk := BastideRng.key(layout.seed, "stone_shape", si)
		# Repères aux deux bouts de la pierre, calculés une seule fois.
		var pa := run.pos_at(s0)
		var pb := run.pos_at(s1)
		var oa := run.off_at(s0) * side
		var ob := run.off_at(s1) * side
		var inv := js / maxf(s1 - s0, 1e-4)
		var u0 := BastideRng.unit(sk + 0) * inv
		var u1 := 1.0 - BastideRng.unit(sk + 2) * inv
		var u2 := 1.0 - BastideRng.unit(sk + 4) * inv
		var u3 := BastideRng.unit(sk + 6) * inv
		var c := [
			_fp(layout, pa, pb, oa, ob, u0, y0 + js * BastideRng.unit(sk + 1)),
			_fp(layout, pa, pb, oa, ob, u1, y0 + js * BastideRng.unit(sk + 3)),
			_fp(layout, pa, pb, oa, ob, u2, float(st.y1b) - js * BastideRng.unit(sk + 5)),
			_fp(layout, pa, pb, oa, ob, u3, float(st.y1a) - js * BastideRng.unit(sk + 7)),
		]
		var relief := Vector4(0.55 + BastideRng.unit(sk + 8) * 0.9, 0.55 + BastideRng.unit(sk + 9) * 0.9,
			0.55 + BastideRng.unit(sk + 10) * 0.9, 0.55 + BastideRng.unit(sk + 11) * 0.9)
		var hint := oa + ob
		var color := _stone_color(ws, st.tint, st.alt, st.quoin)
		var bevel := ws.stone_bevel * (0.8 + BastideRng.unit(sk + 12) * 0.6)
		mb.add_pillow_quad(ROLE_BODY, c, hint, bevel, st.bulge, color, mortar.lerp(color, 0.3), relief)

	timings["stones"] = Time.get_ticks_usec() - _t; _t = Time.get_ticks_usec()
	# --- Bouts de murs ouverts sans pilier ---
	for run in layout.runs:
		if run.start_kind == EndKind.OPEN:
			_add_end_cap(mb, layout, run, run.s0, -run.dir_at(run.s0), ws)
		if run.end_kind == EndKind.OPEN:
			_add_end_cap(mb, layout, run, run.s1, run.dir_at(run.s1), ws)

	timings["caps"] = Time.get_ticks_usec() - _t; _t = Time.get_ticks_usec()
	# --- Chaperon ---
	for cp in layout.coping:
		var run: BastideWallLayout.Run = runs_by_index[cp.run]
		var s0: float = cp.s0
		var s1: float = cp.s1
		var hw := layout.half_top + layout.coping_overhang
		var b0 := layout.height_at(s0) - SINK
		var b1 := layout.height_at(s1) - SINK
		var t: float = cp.thickness + SINK
		var dy: float = cp.dy
		var k := [
			layout.lateral_point(run, s0, b0, -hw), layout.lateral_point(run, s1, b1, -hw),
			layout.lateral_point(run, s1, b1, hw), layout.lateral_point(run, s0, b0, hw),
			layout.lateral_point(run, s0, b0 + t + dy, -hw), layout.lateral_point(run, s1, b1 + t + dy, -hw),
			layout.lateral_point(run, s1, b1 + t + dy, hw), layout.lateral_point(run, s0, b0 + t + dy, hw),
		]
		var color := ws.quoin_color.darkened(0.04 + absf(dy) * 4.0)
		mb.add_block(ROLE_BODY, k, 0.035, 0.008, color, mortar.lerp(color, 0.45), true)

	timings["coping"] = Time.get_ticks_usec() - _t; _t = Time.get_ticks_usec()
	# --- Merlons (deux pierres empilées chacun) ---
	var crown_base := layout.coping_thickness - 0.02
	for i in layout.merlons.size():
		var me: Dictionary = layout.merlons[i]
		var run: BastideWallLayout.Run = runs_by_index[me.run]
		var s0: float = me.s0
		var s1: float = me.s1
		var b0 := layout.height_at(s0) + crown_base
		var b1 := layout.height_at(s1) + crown_base
		var top := maxf(b0, b1) + float(me.height)
		var mid := lerpf(minf(b0, b1), top, 0.5 + BastideRng.signed_at(layout.seed, "merlon_split", i) * 0.08)
		var d: float = me.depth
		for part in 2:
			var ya0 := b0 if part == 0 else mid
			var ya1 := b1 if part == 0 else mid
			var yb := mid if part == 0 else top
			var dd := d * (1.0 + BastideRng.signed_at(layout.seed, "merlon_d", i * 2 + part) * 0.03)
			var k := [
				layout.lateral_point(run, s0, ya0, -dd), layout.lateral_point(run, s1, ya1, -dd),
				layout.lateral_point(run, s1, ya1, dd), layout.lateral_point(run, s0, ya0, dd),
				layout.lateral_point(run, s0, yb, -dd), layout.lateral_point(run, s1, yb, -dd),
				layout.lateral_point(run, s1, yb, dd), layout.lateral_point(run, s0, yb, dd),
			]
			var color := _stone_color(ws, BastideRng.signed_at(layout.seed, "merlon_tint", i * 2 + part),
				BastideRng.randf_at(layout.seed, "merlon_alt", i * 2 + part), false)
			mb.add_block(ROLE_BODY, k, 0.045, 0.018, color, mortar.lerp(color, 0.3))
		if with_collision:
			_box_faces(col, [
				layout.lateral_point(run, s0, b0, -d), layout.lateral_point(run, s1, b1, -d),
				layout.lateral_point(run, s1, b1, d), layout.lateral_point(run, s0, b0, d),
				layout.lateral_point(run, s0, top, -d), layout.lateral_point(run, s1, top, -d),
				layout.lateral_point(run, s1, top, d), layout.lateral_point(run, s0, top, d),
			])

	timings["merlons"] = Time.get_ticks_usec() - _t; _t = Time.get_ticks_usec()
	# --- Piliers ---
	# Rempart monumental (haut mur de pierre) : tours carrées crénelées aux angles et
	# aux bouts, porterie à deux tours au-dessus de chaque portail.
	var fortress := is_fortress(layout, ws) or layout.castle
	# Zones rigides (tours et portes de château) : sur le relief, elles restent
	# d'aplomb au lieu d'épouser le sol comme le mur (voir BastideDrape).
	var zones: Array = []
	var tower := func(base: Vector3, dir: Vector3, key: int) -> void:
		if layout.castle:
			_yagura(mb, col, layout, base, dir, key, ws, with_collision, style)
			var fw := Vector3(dir.x, 0, dir.z).normalized() if Vector2(dir.x, dir.z).length() > 0.01 else Vector3.FORWARD
			var ext := clampf(layout.height * 0.27, 2.6, 4.0) * 1.05 + (layout.half_base - layout.half_top) + 1.6
			zones.append({"c": base, "u": BastidePolyline.right_of(fw), "hu": ext, "hv": ext})
		else:
			_tower(mb, col, layout, base, dir, key, ws, with_collision)
	for pi in layout.pillars.size():
		var pl: Dictionary = layout.pillars[pi]
		if fortress and not pl.get("gate", false):
			tower.call(pl.pos, pl.dir, pi)
		elif pl.get("step", false):
			_step_pillar(mb, layout, pl, pi, ws)
		elif not fortress:
			_add_pillar(mb, col, layout, pl, pi, ws, with_collision)
	if fortress:
		for ci in layout.corners.size():
			var co: Dictionary = layout.corners[ci]
			if not co.get("pillar", false) and float(co.angle_deg) >= TOWER_MIN_TURN:
				tower.call(co.pos, co.get("dir", Vector3.FORWARD), 500 + ci)
		for gi in layout.gates.size():
			if layout.castle:
				var gg: Dictionary = layout.gates[gi]
				_castle_gate(mb, col, layout, gg, gi, ws, with_collision, style)
				zones.append({"c": ((gg.a as Vector3) + (gg.b as Vector3)) * 0.5, "u": gg.dir,
					"hu": float(gg.width) * 0.5 + 4.2, "hv": layout.half_base + 3.0})
			else:
				_gatehouse(mb, col, layout, layout.gates[gi], gi, ws, with_collision)
		# Tours de flanquement le long des grands pans, loin des portes et des angles.
		var taken: Array = []
		for pl: Dictionary in layout.pillars:
			taken.append(float(pl.s))
		for co: Dictionary in layout.corners:
			if float(co.angle_deg) >= TOWER_MIN_TURN:
				taken.append(float(co.s))
		for g: Dictionary in layout.gates:
			taken.append((float(g.s0) + float(g.s1)) * 0.5)
		var spacing := TOWER_SPACING * (1.25 if layout.castle else 1.0)
		for run: BastideWallLayout.Run in layout.runs:
			var n := floori(run.length() / spacing)
			for i in n:
				var sv := run.s0 + run.length() * (i + 0.5) / n
				var near := false
				for t: float in taken:
					if absf(t - sv) < spacing * 0.45:
						near = true
				if near:
					continue
				taken.append(sv)
				var p0 := layout.lateral_point(run, maxf(sv - 0.5, run.s0), 0.0, 0.0)
				var p1 := layout.lateral_point(run, minf(sv + 0.5, run.s1), 0.0, 0.0)
				tower.call(layout.lateral_point(run, sv, 0.0, 0.0), p1 - p0, 700 + run.index * 50 + i)

	timings["pillars"] = Time.get_ticks_usec() - _t; _t = Time.get_ticks_usec()
	# --- Petit toit de tuiles ---
	if layout.cap_roof:
		for run in layout.runs:
			_cap_roof(mb, layout, run, ws)
	timings["cap"] = Time.get_ticks_usec() - _t; _t = Time.get_ticks_usec()
	# --- Portails (là où un chemin traverse le mur) ---
	for gi in layout.gates.size():
		var g: Dictionary = layout.gates[gi]
		match int(g.kind):
			BastideWallStyle.GateKind.ROOFED:
				if not layout.castle:
					_roofed_gate(mb, col, layout, g, gi, ws, with_collision)
			BastideWallStyle.GateKind.ARCH:
				if g.arch and not fortress:
					_arch_gate(mb, col, layout, g, gi, ws, with_collision)
	timings["gates"] = Time.get_ticks_usec() - _t; _t = Time.get_ticks_usec()
	result.mesh = mb.commit({
		ROLE_BODY: style.get_material(),
		ROLE_ROOF: style.get_roof_material(),
		ROLE_WOOD: style.get_wood_material(),
		ROLE_STEP_BODY: style.get_material(),
		ROLE_STEP_ROOF: style.get_roof_material(),
	})
	timings["commit"] = Time.get_ticks_usec() - _t
	result.stats = {
		"stones": layout.stones.size(),
		"merlons": layout.merlons.size(),
		"pillars": layout.pillars.size(),
		"runs": layout.runs.size(),
		"gates": layout.gates.size(),
		"triangles": mb.triangle_count,
		"length_m": snappedf(layout.length, 0.01),
		"timings_us": timings,
	}
	if not zones.is_empty():
		result.anchors["rigid_zones"] = zones
	if layout.stepped:
		result.anchors["steps"] = _steps_anchor(layout)
	return result


## Paliers du muret pour la pose sur le relief (BastideDrape) : les stations de
## chaque tronçon avec leur palier, et les points du sol à garder sous le pied
## (portails, piliers). Chaque palier sera posé à une seule hauteur.
static func _steps_anchor(layout: BastideWallLayout) -> Dictionary:
	var stations := PackedVector3Array()
	var group := PackedInt32Array()
	var probes := PackedVector3Array()
	var probe_group := PackedInt32Array()
	for run in layout.runs:
		var gi := BastideWallGenerator.step_of(layout, (run.s0 + run.s1) * 0.5)
		for i in run.s.size():
			stations.append(run.pos[i])
			group.append(gi)
			for side in [-1.0, 1.0]:
				probes.append(run.pos[i] + run.off[i] * layout.half_base * side)
				probe_group.append(gi)
	for g: Dictionary in layout.gates:
		var gi := BastideWallGenerator.step_of(layout, (float(g.s0) + float(g.s1)) * 0.5)
		for p: Vector3 in [g.a, g.b, ((g.a as Vector3) + (g.b as Vector3)) * 0.5]:
			probes.append(p)
			probe_group.append(gi)
	var pillars: Array = []
	for pl: Dictionary in layout.pillars:
		if pl.get("step", false):
			# Pilier de redan : il appartient aux deux paliers qui l'encadrent.
			var sv: float = pl.s
			pillars.append({"pos": pl.pos, "a": BastideWallGenerator.step_of(layout, sv - 0.05),
				"b": BastideWallGenerator.step_of(layout, sv + 0.05)})
			continue
		probes.append(pl.pos)
		probe_group.append(BastideWallGenerator.step_of(layout, float(pl.s)))
	return {"pillars": pillars, "stations": stations, "group": group, "probes": probes, "probe_group": probe_group,
		"count": maxi(layout.step_cuts.size() + (0 if layout.closed else 1), 1)}


## Petit toit de tuiles rondes à deux pentes le long d'un tronçon : côtes en
## travers de chaque pente, faîtage maçonné, dessous et planches de rive en bois.
static func _cap_roof(mb: BastideMeshBuilder, layout: BastideWallLayout, run: BastideWallLayout.Run,
		ws: BastideWallStyle) -> void:
	var ho := layout.top_half() + layout.cap_overhang
	var rise := ho * layout.cap_tan
	var under := ws.cap_wood_color
	var tile := ws.cap_color
	var channel := tile.darkened(0.22)
	var lift := 0.05
	# Points du toit à l'abscisse s : faîte, et égout de chaque côté.
	var ridge := func(sv: float) -> Vector3:
		return layout.lateral_point(run, sv, layout.height_at(sv) + lift + rise, 0.0)
	var eave := func(sv: float, side: float) -> Vector3:
		return layout.lateral_point(run, sv, layout.height_at(sv) + lift, side * ho)
	for i in run.s.size() - 1:
		var sa := run.s[i]
		var sb := run.s[i + 1]
		var ra: Vector3 = ridge.call(sa)
		var rb: Vector3 = ridge.call(sb)
		for side in [-1.0, 1.0]:
			var ea: Vector3 = eave.call(sa, side)
			var eb: Vector3 = eave.call(sb, side)
			var hint: Vector3 = run.off[i] * side + Vector3.UP
			mb.add_quad(ROLE_ROOF, ra, rb, eb, ea, hint, channel, channel, channel.darkened(0.1), channel.darkened(0.1))
			# Dessous (planche horizontale jusqu'au mur) et planche d'égout.
			var da := ea - Vector3(0, 0.07, 0)
			var db := eb - Vector3(0, 0.07, 0)
			var wa := layout.lateral_point(run, sa, layout.height_at(sa) + lift - 0.07, side * layout.top_half() * 0.9)
			var wb := layout.lateral_point(run, sb, layout.height_at(sb) + lift - 0.07, side * layout.top_half() * 0.9)
			mb.add_quad(ROLE_WOOD, da, db, wb, wa, Vector3.DOWN, under, under, under.darkened(0.2), under.darkened(0.2))
			mb.add_quad(ROLE_WOOD, ea, eb, db, da, run.off[i] * side, under, under, under, under)
		BastideRoofMesher.stacked_ridge(mb, ra, rb, layout.cap_tan, tile.darkened(0.08), 0.13, 0.11, false)
	# Côtes de tuiles rondes en travers des pentes (même profil que les toits).
	var w := ws.cap_tile_width
	var count := maxi(1, floori(run.length() / w))
	var rw := w * BastideRoofMesher.RIB_HALF
	var h := w * BastideRoofMesher.RIB_HEIGHT
	var s_start := run.s0 + (run.length() - count * w) * 0.5 + w * 0.5
	var knots := [-rw, -rw * BastideRoofMesher.RIB_TOP, rw * BastideRoofMesher.RIB_TOP, rw]
	for k in count:
		var sc := s_start + k * w
		var tint := BastideRng.signed_at(layout.seed, "cap_tile", BastideRng.combine(run.index, k)) * 0.06
		var c := tile.lightened(tint) if tint > 0.0 else tile.darkened(-tint)
		var dark := c.darkened(0.12)
		for side in [-1.0, 1.0]:
			var rc: Vector3 = ridge.call(sc)
			var ec: Vector3 = eave.call(sc, side)
			var along := ((ridge.call(sc + rw) as Vector3) - (ridge.call(sc - rw) as Vector3)).normalized()
			var nrm := along.cross(ec - rc).normalized()
			if nrm.y < 0.0:
				nrm = -nrm
			var rs: Array = []
			var es: Array = []
			for kn: float in knots:
				var u := BastideRoofMesher.rib_profile(absf(kn), rw)
				rs.append((ridge.call(sc + kn) as Vector3) + nrm * h * u)
				es.append((eave.call(sc + kn, side) as Vector3) + nrm * h * u)
			for part in 3:
				var col := c if part == 1 else dark
				mb.add_quad(ROLE_ROOF, rs[part], es[part], es[part + 1], rs[part + 1], nrm + along * float(part - 1),
					col, col, col, col)
			var cap := c.lightened(0.1)
			mb.add_quad(ROLE_ROOF, es[0], es[1], es[2], es[3], ec - rc, cap, cap, cap, cap)
	# Pignons du petit toit aux bouts ouverts.
	for end in 2:
		var kind: int = run.start_kind if end == 0 else run.end_kind
		var gate: bool = run.start_gate if end == 0 else run.end_gate
		if kind != EndKind.OPEN or gate:
			continue
		var sv: float = run.s0 if end == 0 else run.s1
		var outward: Vector3 = -run.dir_at(sv) if end == 0 else run.dir_at(sv)
		var r: Vector3 = ridge.call(sv)
		var l: Vector3 = eave.call(sv, -1.0)
		var rr: Vector3 = eave.call(sv, 1.0)
		mb.add_tri(ROLE_WOOD, l - Vector3(0, 0.07, 0), rr - Vector3(0, 0.07, 0), r, outward, under, under, under.lightened(0.1))


## Point d'une face entre deux repères (u = 0 → début de la pierre, 1 → fin).
static func _fp(layout: BastideWallLayout, pa: Vector3, pb: Vector3, oa: Vector3, ob: Vector3, u: float, y: float) -> Vector3:
	return pa.lerp(pb, u) + oa.lerp(ob, u) * layout.half_thickness_at(y) + Vector3(0.0, y, 0.0)


static func _stone_color(ws: BastideWallStyle, tint: float, alt: float, quoin: bool) -> Color:
	var base := ws.quoin_color if quoin else ws.stone_color.lerp(ws.stone_color_alt, alt)
	var v := tint * ws.color_variance * (0.6 if quoin else 1.0)
	return base.lightened(v) if v > 0.0 else base.darkened(-v)


static func _add_backing(mb: BastideMeshBuilder, layout: BastideWallLayout, run: BastideWallLayout.Run, mortar: Color) -> void:
	var y0 := layout.footing
	var py := layout.plaster_from
	var plaster := layout.plaster_color
	if layout.castle:
		_castle_backing(mb, layout, run, mortar)
		return
	for i in run.s.size() - 1:
		var sa := run.s[i]
		var sb := run.s[i + 1]
		var ha := layout.height_at(sa) - 0.02
		var hb := layout.height_at(sb) - 0.02
		for side in [-1.0, 1.0]:
			var hint: Vector3 = run.off[i] * side
			if is_finite(py):
				# Joints du soubassement, puis enduit affleurant jusqu'au sommet.
				mb.add_quad(ROLE_BODY,
					layout.face_point(run, sa, y0, side, -0.03), layout.face_point(run, sb, y0, side, -0.03),
					layout.face_point(run, sb, py, side, -0.03), layout.face_point(run, sa, py, side, -0.03),
					hint, mortar, mortar, mortar, mortar)
				var low := plaster.darkened(0.12)
				mb.add_quad(ROLE_BODY,
					layout.face_point(run, sa, py, side), layout.face_point(run, sb, py, side),
					layout.face_point(run, sb, hb, side), layout.face_point(run, sa, ha, side),
					hint, low, low, plaster, plaster)
				continue
			mb.add_quad(ROLE_BODY,
				layout.face_point(run, sa, y0, side, -0.03), layout.face_point(run, sb, y0, side, -0.03),
				layout.face_point(run, sb, hb, side, -0.03), layout.face_point(run, sa, ha, side, -0.03),
				hint, mortar, mortar, mortar, mortar)
		var extra := 0.0 if is_finite(py) else -0.03
		var top := plaster if is_finite(py) else mortar
		mb.add_quad(ROLE_BODY,
			layout.face_point(run, sa, ha, -1.0, extra), layout.face_point(run, sb, hb, -1.0, extra),
			layout.face_point(run, sb, hb, 1.0, extra), layout.face_point(run, sa, ha, 1.0, extra),
			Vector3.UP, top, top, top, top)


static func _add_end_cap(mb: BastideMeshBuilder, layout: BastideWallLayout, run: BastideWallLayout.Run,
		sv: float, outward: Vector3, ws: BastideWallStyle) -> void:
	var h := layout.height_at(sv)
	for row in layout.courses.size() - 1:
		var y0: float = layout.courses[row]
		if y0 >= h - 0.05:
			break
		var y1 := minf(layout.courses[row + 1], h)
		var c := [
			layout.face_point(run, sv, y0, -1.0), layout.face_point(run, sv, y0, 1.0),
			layout.face_point(run, sv, y1, 1.0), layout.face_point(run, sv, y1, -1.0),
		]
		var color := ws.quoin_color.darkened(BastideRng.randf_at(layout.seed, "cap", row) * 0.08)
		mb.add_pillow_quad(ROLE_BODY, c, outward, ws.stone_bevel, 0.03, color, ws.mortar_color.lerp(color, 0.3))
	# Corps enduit : le bout est enduit au-dessus du soubassement.
	var py := layout.plaster_from + (0.03 if layout.castle else 0.0)
	if is_finite(py) and h > py:
		var p := layout.plaster_color
		mb.add_quad(ROLE_BODY, layout.face_point(run, sv, py, -1.0), layout.face_point(run, sv, py, 1.0),
			layout.face_point(run, sv, h - 0.02, 1.0), layout.face_point(run, sv, h - 0.02, -1.0),
			outward, p.darkened(0.12), p.darkened(0.12), p, p)


## Pilier d'un redan : socle de pierre, fût enduit, petit toit de tuiles à quatre
## pans dont l'égout passe 15 cm au-dessus du faîte du palier le plus haut et qui
## couvre la tranche des petits toits des deux paliers. Construit à plat ; la pose
## sur le relief le met d'un bloc à la hauteur du palier haut.
static func _step_pillar(mb: BastideMeshBuilder, layout: BastideWallLayout, p: Dictionary, pi: int,
		ws: BastideWallStyle) -> void:
	var base: Vector3 = p.pos
	var fwd: Vector3 = (p.dir as Vector3).normalized()
	var right := BastidePolyline.right_of(fwd)
	var half: float = float(p.width) * 0.5
	var wall_top := layout.height
	if layout.cap_roof:
		wall_top += 0.05 + (layout.top_half() + layout.cap_overhang) * layout.cap_tan
	else:
		wall_top += layout.coping_thickness
	var eave_y := wall_top + 0.15
	var box := func(hh: float, ya: float, yb: float) -> Array:
		return [
			base + (-fwd - right) * hh + Vector3(0, ya, 0), base + (fwd - right) * hh + Vector3(0, ya, 0),
			base + (fwd + right) * hh + Vector3(0, ya, 0), base + (-fwd + right) * hh + Vector3(0, ya, 0),
			base + (-fwd - right) * hh + Vector3(0, yb, 0), base + (fwd - right) * hh + Vector3(0, yb, 0),
			base + (fwd + right) * hh + Vector3(0, yb, 0), base + (-fwd + right) * hh + Vector3(0, yb, 0),
		]
	var stone := ws.quoin_color.darkened(BastideRng.randf_at(layout.seed, "step_pillar", pi) * 0.06)
	var mortar := ws.mortar_color
	var plinth := layout.plaster_from if is_finite(layout.plaster_from) else eave_y - 0.12
	plinth = clampf(plinth, layout.footing + 0.2, eave_y - 0.12)
	mb.add_block(ROLE_STEP_BODY, box.call(half + 0.02, layout.footing, plinth), 0.03, 0.01, stone, mortar.lerp(stone, 0.4))
	if plinth < eave_y - 0.12:
		var pc := layout.plaster_color if is_finite(layout.plaster_from) else stone
		mb.add_block(ROLE_STEP_BODY, box.call(half, plinth, eave_y), 0.0, 0.0, pc, pc.darkened(0.1))
	# Petit toit à quatre pans : il déborde du fût et couvre les petits toits voisins.
	var ho := maxf(half + 0.15, layout.top_half() + layout.cap_overhang + 0.06)
	var rise := ho * maxf(layout.cap_tan, 0.45)
	var tile := ws.cap_color
	var under := ws.cap_wood_color
	var apex := base + Vector3(0, eave_y + rise, 0)
	var ring := [base + (-fwd - right) * ho, base + (fwd - right) * ho, base + (fwd + right) * ho, base + (-fwd + right) * ho]
	for i in 4:
		var a: Vector3 = ring[i] + Vector3(0, eave_y, 0)
		var b: Vector3 = ring[(i + 1) % 4] + Vector3(0, eave_y, 0)
		var shade := tile.darkened(0.06 * (i % 2))
		mb.add_tri(ROLE_STEP_ROOF, b, a, apex, (a + b) * 0.5 - base, shade, shade, tile.lightened(0.05))
	# Dessous du débord, en bois, et bourrelet d'égout.
	var r0: Vector3 = ring[0] + Vector3(0, eave_y, 0)
	var r1: Vector3 = ring[1] + Vector3(0, eave_y, 0)
	var r2: Vector3 = ring[2] + Vector3(0, eave_y, 0)
	var r3: Vector3 = ring[3] + Vector3(0, eave_y, 0)
	mb.add_quad(ROLE_STEP_BODY, r0, r1, r2, r3, Vector3.DOWN, under, under, under, under)
	mb.add_block(ROLE_STEP_ROOF, box.call(ho + 0.02, eave_y - 0.05, eave_y + 0.01), 0.0, 0.0, tile.darkened(0.15), tile.darkened(0.2))


static func _add_pillar(mb: BastideMeshBuilder, col: BastideBuildResult, layout: BastideWallLayout,
		p: Dictionary, pi: int, ws: BastideWallStyle, with_collision: bool) -> void:
	var base: Vector3 = p.pos
	var fwd: Vector3 = p.dir
	var right := BastidePolyline.right_of(fwd)
	var w: float = p.width
	var top: float = p.top
	var cap_t := 0.16
	var body_top := top - cap_t
	var mortar := ws.mortar_color
	var y := layout.footing
	var row := 0
	var corners_at := func(half: float, ya: float, yb: float, shift: Vector3) -> Array:
		var o := base + shift
		return [
			o + (-fwd - right) * half + Vector3(0, ya, 0), o + (fwd - right) * half + Vector3(0, ya, 0),
			o + (fwd + right) * half + Vector3(0, ya, 0), o + (-fwd + right) * half + Vector3(0, ya, 0),
			o + (-fwd - right) * half + Vector3(0, yb, 0), o + (fwd - right) * half + Vector3(0, yb, 0),
			o + (fwd + right) * half + Vector3(0, yb, 0), o + (-fwd + right) * half + Vector3(0, yb, 0),
		]
	while y < body_top - 0.05:
		var key := BastideRng.combine(pi, row)
		var hgt := ws.course_height * 1.35 * BastideRng.randf_range_at(layout.seed, "pillar_course", key, 0.85, 1.15)
		var y1 := minf(y + hgt, body_top)
		if body_top - y1 < 0.12:
			y1 = body_top
		var half := w * 0.5 * (1.0 + BastideRng.signed_at(layout.seed, "pillar_w", key) * 0.025)
		var shift := (fwd * BastideRng.signed_at(layout.seed, "pillar_x", key) + right * BastideRng.signed_at(layout.seed, "pillar_z", key)) * 0.012
		var color := _stone_color(ws, BastideRng.signed_at(layout.seed, "pillar_tint", key), 0.0, true)
		mb.add_block(ROLE_BODY, corners_at.call(half, y, y1, shift), ws.stone_bevel, 0.02, color, mortar.lerp(color, 0.35))
		y = y1
		row += 1
	# Couronnement : dalle débordante puis petite pyramide.
	var slab_half := w * 0.5 + 0.08
	var cap_color := ws.quoin_color.lightened(0.04)
	mb.add_block(ROLE_BODY, corners_at.call(slab_half, body_top, top, Vector3.ZERO), 0.035, 0.008, cap_color, mortar.lerp(cap_color, 0.45), true)
	if p.get("arch", false):
		# Pilier de portail : l'arc prend appui sur la dalle, pas de pyramide.
		if with_collision:
			_box_faces(col, corners_at.call(w * 0.5, layout.footing, top, Vector3.ZERO))
		return
	var apex := base + Vector3(0, top + w * 0.32, 0)
	var ring: Array = (corners_at.call(slab_half - 0.04, top, top, Vector3.ZERO) as Array).slice(0, 4)
	for i in 4:
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		var mid := (a + b) * 0.5
		var hint := (mid - base) * Vector3(1, 0, 1) + Vector3.UP * 0.5
		mb.add_tri(ROLE_BODY, a, b, apex, hint, cap_color.darkened(0.1), cap_color.darkened(0.1), cap_color)
	if with_collision:
		_box_faces(col, corners_at.call(w * 0.5, layout.footing, top, Vector3.ZERO))


static func _add_run_collision(col: BastideBuildResult, layout: BastideWallLayout, run: BastideWallLayout.Run) -> void:
	var y0 := layout.footing
	if layout.castle:
		# Soubassement en trapèze (pied large), puis mur blanc et son petit toit.
		var st := layout.stone_top
		var hb := layout.half_base
		var ht := layout.half_top
		var hd := layout.dobei_half + layout.coping_overhang
		var step := maxi(1, roundi(2.0 / maxf(run.length() / maxf(run.s.size() - 1, 1), 0.05)))
		var i := 0
		while i < run.s.size() - 1:
			var sa := run.s[i]
			var sb := run.s[mini(i + step, run.s.size() - 1)]
			var ta := layout.height_at(sa) + layout.coping_thickness
			var tb := layout.height_at(sb) + layout.coping_thickness
			_box_faces(col, [
				layout.lateral_point(run, sa, y0, -hb), layout.lateral_point(run, sb, y0, -hb),
				layout.lateral_point(run, sb, y0, hb), layout.lateral_point(run, sa, y0, hb),
				layout.lateral_point(run, sa, st, -ht), layout.lateral_point(run, sb, st, -ht),
				layout.lateral_point(run, sb, st, ht), layout.lateral_point(run, sa, st, ht),
			])
			_box_faces(col, [
				layout.lateral_point(run, sa, st, -hd), layout.lateral_point(run, sb, st, -hd),
				layout.lateral_point(run, sb, st, hd), layout.lateral_point(run, sa, st, hd),
				layout.lateral_point(run, sa, ta, -hd), layout.lateral_point(run, sb, tb, -hd),
				layout.lateral_point(run, sb, tb, hd), layout.lateral_point(run, sa, ta, hd),
			])
			i += step
		return
	var hw := layout.half_top + layout.coping_overhang
	for i in run.s.size() - 1:
		var sa := run.s[i]
		var sb := run.s[i + 1]
		var ta := layout.height_at(sa) + layout.coping_thickness
		var tb := layout.height_at(sb) + layout.coping_thickness
		_box_faces(col, [
			layout.lateral_point(run, sa, y0, -hw), layout.lateral_point(run, sb, y0, -hw),
			layout.lateral_point(run, sb, y0, hw), layout.lateral_point(run, sa, y0, hw),
			layout.lateral_point(run, sa, ta, -hw), layout.lateral_point(run, sb, tb, -hw),
			layout.lateral_point(run, sb, tb, hw), layout.lateral_point(run, sa, ta, hw),
		])


## Ajoute un bloc à 8 coins aux faces de collision.
static func _box_faces(col: BastideBuildResult, k: Array) -> void:
	col.add_box(k)


# --- Portails ----------------------------------------------------------------------

## Repère d'un portail : point au sol à l'abscisse u (le long du mur, 0 = milieu),
## au décalage v (en travers) et à la hauteur y.
static func _gate_point(g: Dictionary, u: float, v: float, y: float) -> Vector3:
	var c: Vector3 = ((g.a as Vector3) + (g.b as Vector3)) * 0.5
	return c + (g.dir as Vector3) * u + (g.right as Vector3) * v + Vector3(0.0, y, 0.0)


## Bloc droit dans le repère du portail : u0..u1 le long, v0..v1 en travers, y0..y1.
static func _gate_box(g: Dictionary, u0: float, u1: float, v0: float, v1: float, y0: float, y1: float) -> Array:
	return [
		_gate_point(g, u0, v0, y0), _gate_point(g, u1, v0, y0), _gate_point(g, u1, v1, y0), _gate_point(g, u0, v1, y0),
		_gate_point(g, u0, v0, y1), _gate_point(g, u1, v0, y1), _gate_point(g, u1, v1, y1), _gate_point(g, u0, v1, y1),
	]


## Portail couvert (style japonais) : deux poteaux de bois sur pierres, poutre de
## liaison, petit toit de tuiles rondes à deux pentes un peu plus haut et plus
## large que celui du mur, vantaux de planches ouverts contre le mur ; le passage reste libre.
static func _roofed_gate(mb: BastideMeshBuilder, col: BastideBuildResult, layout: BastideWallLayout,
		g: Dictionary, gi: int, ws: BastideWallStyle, with_collision: bool) -> void:
	var w: float = g.width
	var half := w * 0.5
	var wood := ws.gate_wood_color
	var key := BastideRng.key(layout.seed, "gate", gi)
	var ps := 0.1  # demi-section des poteaux
	var pu := half - ps - 0.02
	var wall_h: float = g.wall_h
	var post_h := maxf(wall_h + 0.62, 2.3)
	var stone := ws.quoin_color
	var mortar := ws.mortar_color
	for e in [-1.0, 1.0]:
		var u: float = e * pu
		var tint := BastideRng.signed_at(layout.seed, "gate_post", gi * 2 + int(e > 0.0)) * 0.05
		var c := wood.lightened(tint) if tint > 0.0 else wood.darkened(-tint)
		# Pierre d'assise, puis poteau.
		mb.add_block(ROLE_BODY, _gate_box(g, u - 0.19, u + 0.19, -0.19, 0.19, -0.06, 0.1), 0.04, 0.02,
				stone.darkened(0.05), mortar.lerp(stone, 0.4))
		mb.add_block(ROLE_WOOD, _gate_box(g, u - ps, u + ps, -ps, ps, 0.08, post_h + 0.02), 0.0, 0.0, c, c.darkened(0.1))
		if with_collision:
			col.add_box(_gate_box(g, u - ps, u + ps, -ps, ps, 0.0, post_h))
	# Poutre haute (entre les poteaux, dépasse un peu) et traverse plus bas.
	var beam := wood.darkened(0.08)
	mb.add_block(ROLE_WOOD, _gate_box(g, -pu - 0.24, pu + 0.24, -0.08, 0.08, post_h - 0.3, post_h - 0.1), 0.0, 0.0, beam, beam)
	mb.add_block(ROLE_WOOD, _gate_box(g, -pu + ps, pu - ps, -0.05, 0.05, post_h - 0.62, post_h - 0.5), 0.0, 0.0, beam, beam)
	# Deux sablières en travers, sur les poteaux, qui portent le toit.
	var ho := layout.half_top + layout.cap_overhang + 0.14
	var eave_y := post_h + 0.03
	for e in [-1.0, 1.0]:
		var u: float = e * pu
		mb.add_block(ROLE_WOOD, _gate_box(g, u - 0.07, u + 0.07, -ho + 0.12, ho - 0.12, post_h - 0.1, eave_y), 0.0, 0.0, beam, beam)
	# Toit : faîtage dans l'axe du mur, débordant au-dessus des petits toits du mur.
	var reach := half + 0.5
	var tan_p := layout.cap_tan * 1.08
	var rise := ho * tan_p
	var ridge := func(u: float) -> Vector3: return _gate_point(g, u, 0.0, eave_y + rise)
	var eave := func(u: float, side: float) -> Vector3: return _gate_point(g, u, side * ho, eave_y)
	_tiled_gable(mb, ridge, eave, -reach, reach, ws, key, tan_p, g.right, true, true)
	if with_collision:
		col.add_box(_gate_box(g, -reach, reach, -ho, ho, eave_y - 0.08, eave_y + rise))
	# Pas de seuil en travers : le chemin passe librement, au niveau du sol.
	# Vantaux de planches, grands ouverts contre le mur, d'un côté tiré par la seed.
	if ws.gate_leaves:
		var side := 1.0 if BastideRng.unit(BastideRng.combine(key, 3)) < 0.5 else -1.0
		var leaf_w := pu - ps - 0.04
		var leaf_top := post_h - 0.66
		var face := layout.half_top + 0.06
		var light := wood.lightened(0.12)
		for e in [-1.0, 1.0]:
			var hu: float = e * (pu - ps - 0.02)
			var open := deg_to_rad(96.0 + BastideRng.signed_at(layout.seed, "gate_leaf", gi * 2 + int(e > 0.0)) * 5.0)
			# Direction du vantail fermé (vers le milieu), puis ouvert de `open` vers `side`.
			var du: float = -e * cos(open)
			var dv := side * sin(open)
			var nu := -dv
			var nv := du
			var leaf_pt := func(along: float, thick: float, y: float) -> Vector3:
				return _gate_point(g, hu + du * along + nu * thick, side * face + dv * along + nv * thick, y)
			var planks := maxi(3, roundi(leaf_w / 0.17))
			for k in planks:
				var a0 := float(k) / planks * leaf_w
				var a1 := float(k + 1) / planks * leaf_w - 0.012
				var tint := BastideRng.signed_at(layout.seed, "gate_plank", BastideRng.combine(gi, k + int(e > 0.0) * 50)) * 0.05
				var pc := light.lightened(tint) if tint > 0.0 else light.darkened(-tint)
				var top := leaf_top + BastideRng.signed_at(layout.seed, "gate_plank_h", BastideRng.combine(gi, k)) * 0.015
				var pts: Array = []
				for yy in [0.12, top]:
					for q in [[a0, -0.022], [a1, -0.022], [a1, 0.022], [a0, 0.022]]:
						pts.append(leaf_pt.call(q[0], q[1], yy))
				mb.add_block(ROLE_WOOD, pts, 0.0, 0.0, pc, pc.darkened(0.15))
			# Deux traverses horizontales, sur les deux faces.
			for yb in [0.38, leaf_top - 0.32]:
				for tside in [-1.0, 1.0]:
					var pts2: Array = []
					for yy in [yb, yb + 0.09]:
						for q in [[0.02, 0.022], [leaf_w - 0.02, 0.022], [leaf_w - 0.02, 0.05], [0.02, 0.05]]:
							pts2.append(leaf_pt.call(q[0], q[1] * tside, yy))
					mb.add_block(ROLE_WOOD, pts2, 0.0, 0.0, beam, beam)


## Petit toit de tuiles rondes à deux pentes entre les abscisses u0 et u1, donné par
## deux fonctions : ridge(u) (faîte) et eave(u, côté) (égout). Côtes de tuiles en
## travers des pentes, faîtage maçonné, dessous et planches de rive en bois,
## pignons de bois aux bouts demandés.
static func _tiled_gable(mb: BastideMeshBuilder, ridge: Callable, eave: Callable, u0: float, u1: float,
		ws: BastideWallStyle, key: int, tan_p: float, across: Vector3, gable0: bool, gable1: bool) -> void:
	var under := ws.cap_wood_color
	var tile := ws.cap_color
	var channel := tile.darkened(0.22)
	var steps := maxi(1, ceili((u1 - u0) / 0.5))
	for i in steps:
		var sa := lerpf(u0, u1, float(i) / steps)
		var sb := lerpf(u0, u1, float(i + 1) / steps)
		var ra: Vector3 = ridge.call(sa)
		var rb: Vector3 = ridge.call(sb)
		for side in [-1.0, 1.0]:
			var ea: Vector3 = eave.call(sa, side)
			var eb: Vector3 = eave.call(sb, side)
			mb.add_quad(ROLE_ROOF, ra, rb, eb, ea, across * side + Vector3.UP, channel, channel, channel.darkened(0.1), channel.darkened(0.1))
			var da := ea - Vector3(0, 0.08, 0)
			var db := eb - Vector3(0, 0.08, 0)
			var wa := ra.lerp(ea, 0.85) - Vector3(0, 0.08, 0)
			var wb := rb.lerp(eb, 0.85) - Vector3(0, 0.08, 0)
			mb.add_quad(ROLE_WOOD, da, db, wb, wa, Vector3.DOWN, under, under, under.darkened(0.25), under.darkened(0.25))
			mb.add_quad(ROLE_WOOD, ea, eb, db, da, across * side, under, under, under, under)
		BastideRoofMesher.stacked_ridge(mb, ra, rb, tan_p, tile.darkened(0.08), 0.15, 0.13, false)
	var w := ws.cap_tile_width
	var count := maxi(1, floori((u1 - u0) / w))
	var rw := w * BastideRoofMesher.RIB_HALF
	var h := w * BastideRoofMesher.RIB_HEIGHT
	var s_start := u0 + ((u1 - u0) - count * w) * 0.5 + w * 0.5
	var knots := [-rw, -rw * BastideRoofMesher.RIB_TOP, rw * BastideRoofMesher.RIB_TOP, rw]
	for k in count:
		var sc := s_start + k * w
		var tint := BastideRng.unit(BastideRng.combine(key, 100 + k)) * 0.12 - 0.06
		var c := tile.lightened(tint) if tint > 0.0 else tile.darkened(-tint)
		var dark := c.darkened(0.12)
		for side in [-1.0, 1.0]:
			var rc: Vector3 = ridge.call(sc)
			var ec: Vector3 = eave.call(sc, side)
			var along := ((ridge.call(sc + rw) as Vector3) - (ridge.call(sc - rw) as Vector3)).normalized()
			var nrm := along.cross(ec - rc).normalized()
			if nrm.y < 0.0:
				nrm = -nrm
			var rs: Array = []
			var es: Array = []
			for kn: float in knots:
				var u := BastideRoofMesher.rib_profile(absf(kn), rw)
				rs.append((ridge.call(sc + kn) as Vector3) + nrm * h * u)
				es.append((eave.call(sc + kn, side) as Vector3) + nrm * h * u)
			for part in 3:
				var cc := c if part == 1 else dark
				mb.add_quad(ROLE_ROOF, rs[part], es[part], es[part + 1], rs[part + 1], nrm + along * float(part - 1), cc, cc, cc, cc)
			var cap := c.lightened(0.1)
			mb.add_quad(ROLE_ROOF, es[0], es[1], es[2], es[3], ec - rc, cap, cap, cap, cap)
	# Pignons de bois et tuiles d'about (onigawara) aux bouts.
	for end in 2:
		if (end == 0 and not gable0) or (end == 1 and not gable1):
			continue
		var sv := u0 if end == 0 else u1
		var outward: Vector3 = ((ridge.call(u0) as Vector3) - (ridge.call(u1) as Vector3)).normalized()
		if end == 1:
			outward = -outward
		var r: Vector3 = ridge.call(sv)
		var l: Vector3 = eave.call(sv, -1.0)
		var rr: Vector3 = eave.call(sv, 1.0)
		var face := under.lightened(0.06)
		mb.add_tri(ROLE_WOOD, l - Vector3(0, 0.08, 0), rr - Vector3(0, 0.08, 0), r, outward, face, face, face.lightened(0.1))
		# Planches de rive (hafu) sur les deux rampants.
		for side_pt: Vector3 in [l, rr]:
			var a0 := side_pt + outward * 0.03 - Vector3(0, 0.1, 0)
			var a1 := r + outward * 0.03 - Vector3(0, 0.02, 0)
			var up := Vector3(0, 0.09, 0)
			mb.add_quad(ROLE_WOOD, a0, a1, a1 + up, a0 + up, outward, under.darkened(0.2), under.darkened(0.2), under, under)
		var oni := tile.darkened(0.12)
		var top := r + Vector3(0, 0.15, 0)
		var k := [top + outward * 0.02 - across * 0.09 - Vector3(0, 0.12, 0), top + outward * 0.02 + across * 0.09 - Vector3(0, 0.12, 0),
			top - outward * 0.18 + across * 0.09 - Vector3(0, 0.12, 0), top - outward * 0.18 - across * 0.09 - Vector3(0, 0.12, 0),
			top + outward * 0.04 - across * 0.11 + Vector3(0, 0.1, 0), top + outward * 0.04 + across * 0.11 + Vector3(0, 0.1, 0),
			top - outward * 0.18 + across * 0.11 + Vector3(0, 0.08, 0), top - outward * 0.18 - across * 0.11 + Vector3(0, 0.08, 0)]
		mb.add_block(ROLE_ROOF, k, 0.025, 0.01, oni, oni.darkened(0.1))


## Arc de pierre (style médiéval) entre les deux piliers du portail : claveaux en
## nombre impair, clé un peu plus grande et plus claire au sommet.
static func _arch_gate(mb: BastideMeshBuilder, col: BastideBuildResult, layout: BastideWallLayout,
		g: Dictionary, gi: int, ws: BastideWallStyle, with_collision: bool) -> void:
	var w: float = g.width
	var radius := w * 0.5
	var pw: float = g.pillar_w
	# L'arc naît sur la dalle des piliers (la plus haute des deux).
	var spring := 0.0
	for p: Dictionary in layout.pillars:
		if p.get("gate", false) and (absf(float(p.s) - (float(g.s0) - pw * 0.5)) < 0.05 or absf(float(p.s) - (float(g.s1) + pw * 0.5)) < 0.05):
			spring = maxf(spring, float(p.top))
	if spring <= 0.0:
		spring = float(g.wall_h) + 0.9
	var ring := 0.42
	var depth := layout.half_top + 0.05
	var count := maxi(5, roundi(PI * (radius + ring * 0.5) / 0.38))
	if count % 2 == 0:
		count += 1
	var mortar := ws.mortar_color
	var gap := 0.012
	for i in count:
		var f0 := PI - PI * i / count
		var f1 := PI - PI * (i + 1) / count
		var key_stone := i == count / 2
		var r1 := radius + ring + (0.1 if key_stone else BastideRng.randf_at(layout.seed, "voussoir", gi * 64 + i) * 0.05)
		var d0 := depth + (0.03 if key_stone else 0.0)
		var pts: Array = []
		for v in [-d0, d0]:
			for q in [[f0, radius], [f1, radius], [f1, r1], [f0, r1]]:
				var f: float = q[0] + (-gap if q[0] == f0 else gap) / maxf(q[1], 0.1) * (1.0 if f0 > f1 else -1.0)
				var rr: float = q[1]
				pts.append(_gate_point(g, cos(f) * rr, v, spring + sin(f) * rr))
		var tint := BastideRng.signed_at(layout.seed, "voussoir_t", gi * 64 + i)
		var c := _stone_color(ws, tint, 0.0, true)
		if key_stone:
			c = c.lightened(0.06)
		mb.add_block(ROLE_BODY, pts, ws.stone_bevel * 0.8, 0.02, c, mortar.lerp(c, 0.35))
		if with_collision:
			col.add_box(pts)


# --- Rempart monumental ------------------------------------------------------------

## Au-delà de cette hauteur, un mur de pierre devient un rempart (tours, porterie).
const FORTRESS_HEIGHT := 6.0
## Angle minimal (degrés) d'un coude pour y dresser une tour.
const TOWER_MIN_TURN := 18.0
## Écart entre deux tours de flanquement le long d'un pan droit (m).
const TOWER_SPACING := 34.0


static func is_fortress(layout: BastideWallLayout, ws: BastideWallStyle) -> bool:
	return layout.height >= FORTRESS_HEIGHT and ws.effective_gate_kind() != BastideWallStyle.GateKind.ROOFED


## Demi-côté et hauteur d'une tour pour un mur de hauteur h.
static func tower_size(h: float) -> Vector2:
	return Vector2(clampf(h * 0.27, 1.8, 4.0), h + clampf(h * 0.32, 2.4, 5.0))


## Tour carrée en assises de pierre : léger fruit, cordon, mâchicoulis en
## encorbellement et créneaux tout autour, quelques archères.
static func _tower(mb: BastideMeshBuilder, col: BastideBuildResult, layout: BastideWallLayout, base: Vector3,
		fwd: Vector3, key: int, ws: BastideWallStyle, with_collision: bool, top_override := -1.0) -> void:
	fwd = Vector3(fwd.x, 0, fwd.z).normalized() if Vector2(fwd.x, fwd.z).length() > 0.01 else Vector3.FORWARD
	var right := BastidePolyline.right_of(fwd)
	var sz := tower_size(layout.height)
	var half := sz.x * (1.0 + BastideRng.signed_at(layout.seed, "tour_w", key) * 0.05)
	var top := (top_override if top_override > 0.0 else sz.y) + BastideRng.signed_at(layout.seed, "tour_h", key) * 0.4
	var mortar := ws.mortar_color
	var box := func(h0: float, h1: float, y0: float, y1: float, sh := Vector3.ZERO) -> Array:
		var o := base + sh
		return [
			o + (-fwd - right) * h0 + Vector3(0, y0, 0), o + (fwd - right) * h0 + Vector3(0, y0, 0),
			o + (fwd + right) * h0 + Vector3(0, y0, 0), o + (-fwd + right) * h0 + Vector3(0, y0, 0),
			o + (-fwd - right) * h1 + Vector3(0, y1, 0), o + (fwd - right) * h1 + Vector3(0, y1, 0),
			o + (fwd + right) * h1 + Vector3(0, y1, 0), o + (-fwd + right) * h1 + Vector3(0, y1, 0),
		]
	# Fût : assises hautes, fruit de 4 % (le pied est plus large que le haut).
	var body_top := top - 1.5
	var y := layout.footing
	var row := 0
	var course := ws.course_height * 1.6
	while y < body_top - 0.05:
		var k := BastideRng.combine(key, row)
		var y1 := minf(y + course * BastideRng.randf_range_at(layout.seed, "tour_course", k, 0.85, 1.15), body_top)
		if body_top - y1 < 0.15:
			y1 = body_top
		var h0 := half * (1.0 + 0.04 * (1.0 - y / body_top))
		var h1 := half * (1.0 + 0.04 * (1.0 - y1 / body_top))
		var sh := (fwd * BastideRng.signed_at(layout.seed, "tour_x", k) + right * BastideRng.signed_at(layout.seed, "tour_z", k)) * 0.015
		var c := _stone_color(ws, BastideRng.signed_at(layout.seed, "tour_tint", k), BastideRng.randf_at(layout.seed, "tour_alt", k) * 0.6, false)
		mb.add_block(ROLE_BODY, box.call(h0, h1, y, y1, sh), ws.stone_bevel, 0.02, c, mortar.lerp(c, 0.35))
		y = y1
		row += 1
	# Archères : fentes sombres sur les quatre faces, aux deux tiers.
	var slit := Color(0.07, 0.065, 0.06)
	for yy: float in [body_top * 0.45, body_top * 0.75]:
		for face in 4:
			var n: Vector3 = [fwd, right, -fwd, -right][face]
			var t := n.cross(Vector3.UP)
			var o := base + n * (half * 1.02 + 0.01)
			mb.add_quad(ROLE_BODY, o - t * 0.12 + Vector3(0, yy - 0.7, 0), o + t * 0.12 + Vector3(0, yy - 0.7, 0),
					o + t * 0.12 + Vector3(0, yy + 0.7, 0), o - t * 0.12 + Vector3(0, yy + 0.7, 0), n, slit, slit, slit, slit)
	# Encorbellement (mâchicoulis) : dalle débordante sur consoles.
	var cap := ws.quoin_color.lightened(0.03)
	var over := half + 0.45
	mb.add_block(ROLE_BODY, box.call(half + 0.05, over, body_top, body_top + 0.55), 0.04, 0.01, cap.darkened(0.08), mortar.lerp(cap, 0.4))
	mb.add_block(ROLE_BODY, box.call(over, over, body_top + 0.55, body_top + 0.85), 0.03, 0.008, cap, mortar.lerp(cap, 0.45), true)
	# Parapet crénelé au-dessus.
	var py := body_top + 0.85
	var side := over * 2.0
	var n_m := maxi(2, int(side / 1.1))
	var step := side / n_m
	for face in 4:
		var n: Vector3 = [fwd, right, -fwd, -right][face]
		var t := n.cross(Vector3.UP)
		for i in n_m:
			if i % 2 == 1:
				continue
			var u0 := -over + i * step + 0.04
			var u1 := u0 + step - 0.08
			var hgt := 0.9 + BastideRng.signed_at(layout.seed, "tour_merlon", key * 64 + face * 16 + i) * 0.06
			var k := []
			for yy in [py, py + hgt]:
				for q in [[u0, over - 0.38], [u1, over - 0.38], [u1, over], [u0, over]]:
					k.append(base + t * float(q[0]) + n * float(q[1]) + Vector3(0, yy, 0))
			var c := _stone_color(ws, BastideRng.signed_at(layout.seed, "tour_mt", key * 64 + face * 16 + i), 0.3, false)
			mb.add_block(ROLE_BODY, k, 0.04, 0.015, c, mortar.lerp(c, 0.3))
		# Parapet bas continu entre les merlons.
		var k2 := []
		for yy in [py, py + 0.45]:
			for q in [[-over, over - 0.38], [over, over - 0.38], [over, over], [-over, over]]:
				k2.append(base + t * float(q[0]) + n * float(q[1]) + Vector3(0, yy, 0))
		mb.add_block(ROLE_BODY, k2, 0.03, 0.01, cap.darkened(0.04), mortar.lerp(cap, 0.4))
	if with_collision:
		_box_faces(col, box.call(half, half, layout.footing, py + 0.45))


## Porterie : deux tours de part et d'autre du passage, reliées par un corps de garde
## au-dessus de la voûte (arc de pierre), crénelé.
static func _gatehouse(mb: BastideMeshBuilder, col: BastideBuildResult, layout: BastideWallLayout, g: Dictionary,
		gi: int, ws: BastideWallStyle, with_collision: bool) -> void:
	var w: float = g.width
	var sz := tower_size(layout.height)
	var half_t := sz.x * 1.05
	var top := sz.y + 1.2
	var mortar := ws.mortar_color
	for e: float in [-1.0, 1.0]:
		var u := e * (w * 0.5 + half_t)
		_tower(mb, col, layout, _gate_point(g, u, 0.0, 0.0), g.dir, 900 + gi * 2 + int(e > 0.0), ws, with_collision, top)
	# Voûte en plein cintre au travers du rempart (épaisseur des tours).
	var radius := w * 0.5
	var spring := clampf(layout.height * 0.42, 2.8, layout.height - radius - 1.0)
	spring = maxf(spring, 2.6)
	var depth := half_t
	var ring := 0.55
	var count := maxi(7, roundi(PI * (radius + ring * 0.5) / 0.5))
	if count % 2 == 0:
		count += 1
	for i in count:
		var f0 := PI - PI * i / count
		var f1 := PI - PI * (i + 1) / count
		var key_stone := i == count / 2
		var r1 := radius + ring + (0.14 if key_stone else 0.0)
		var pts: Array = []
		for v in [-depth - 0.06, depth + 0.06]:
			for q in [[f0 - 0.004, radius], [f1 + 0.004, radius], [f1 + 0.004, r1], [f0 - 0.004, r1]]:
				pts.append(_gate_point(g, cos(float(q[0])) * float(q[1]), v, spring + sin(float(q[0])) * float(q[1])))
		var c := ws.quoin_color.darkened(0.02 + BastideRng.randf_at(layout.seed, "porte_vous", gi * 64 + i) * 0.08)
		# Le dessous (intrados) se voit depuis le passage : il est dessiné.
		mb.add_block(ROLE_BODY, [pts[0], pts[1], pts[5], pts[4], pts[3], pts[2], pts[6], pts[7]], 0.03, 0.01, c, mortar, true)
	# Maçonnerie au-dessus de la voûte jusqu'au chemin de ronde (tympan plein),
	# découpée en tranches qui suivent l'arc.
	var body_top := layout.height + 1.4
	var slices := 12
	for i in slices:
		var u0 := -radius - ring + (2.0 * (radius + ring)) * i / slices
		var u1 := -radius - ring + (2.0 * (radius + ring)) * (i + 1) / slices
		var um := (u0 + u1) * 0.5
		var ya := spring + sqrt(maxf((radius + ring) * (radius + ring) - um * um, 0.0)) - 0.12
		var c := _stone_color(ws, BastideRng.signed_at(layout.seed, "porte_tymp", gi * 64 + i), 0.4, false)
		mb.add_block(ROLE_BODY, _gate_box(g, u0, u1, -depth, depth, ya, body_top), 0.03, 0.012, c, mortar.lerp(c, 0.35))
	# Jambages entre la voûte et les tours (sous la naissance de l'arc).
	for e: float in [-1.0, 1.0]:
		var ua := e * radius
		var ub := e * (radius + ring + 0.02)
		var c := ws.quoin_color.darkened(0.05)
		mb.add_block(ROLE_BODY, _gate_box(g, minf(ua, ub), maxf(ua, ub), -depth, depth, layout.footing, spring), 0.03, 0.01, c, mortar)
		if with_collision:
			_box_faces(col, _gate_box(g, minf(ua, ub), maxf(ua, ub), -depth, depth, layout.footing, spring))
	# Corps de garde crénelé posé sur la voûte, entre les deux tours.
	var span := w * 0.5 + 0.1
	mb.add_block(ROLE_BODY, _gate_box(g, -span, span, -depth - 0.35, depth + 0.35, body_top, body_top + 0.5), 0.04, 0.01,
			ws.quoin_color.darkened(0.06), mortar)
	var n_m := maxi(3, int(2.0 * span / 1.1))
	var step := 2.0 * span / n_m
	for e: float in [-1.0, 1.0]:
		for i in n_m:
			if i % 2 == 1:
				continue
			var u0 := -span + i * step + 0.04
			var c := _stone_color(ws, BastideRng.signed_at(layout.seed, "porte_m", gi * 64 + i * 2 + int(e > 0.0)), 0.3, false)
			mb.add_block(ROLE_BODY, _gate_box(g, u0, u0 + step - 0.08, e * (depth + 0.35) - 0.19, e * (depth + 0.35) + 0.19,
					body_top + 0.5, body_top + 1.4), 0.04, 0.015, c, mortar.lerp(c, 0.3))
	if with_collision:
		_box_faces(col, _gate_box(g, -radius - ring, radius + ring, -depth, depth, spring + radius, body_top + 0.5))


# --- Château japonais -----------------------------------------------------------------

const CASTLE_BOARD := Color(0.17, 0.14, 0.12)
const CASTLE_IRON := Color(0.11, 0.11, 0.12)


## Fond du rempart de château : joints sombres assise par assise (le profil en éventail
## est courbe, un seul quad passerait devant les pierres), corniche de pierre au
## sommet du soubassement, mur blanc (dobei) percé de meurtrières (sama).
static func _castle_backing(mb: BastideMeshBuilder, layout: BastideWallLayout, run: BastideWallLayout.Run, mortar: Color) -> void:
	var py := layout.stone_top
	var plaster := layout.plaster_color
	var rows := layout.courses
	var nseg := run.s.size() - 1
	var step := maxi(1, roundi(1.0 / maxf(run.length() / maxf(nseg, 1), 0.05)))
	var i := 0
	while i < nseg:
		var sa := run.s[i]
		var sb := run.s[mini(i + step, nseg)]
		var ha := layout.height_at(sa) - 0.02
		var hb := layout.height_at(sb) - 0.02
		var hint_i := mini(i, run.off.size() - 1)
		for side in [-1.0, 1.0]:
			var hint: Vector3 = run.off[hint_i] * side
			for r in rows.size() - 1:
				var y0: float = rows[r]
				var y1: float = minf(rows[r + 1], py)
				mb.add_quad(ROLE_BODY,
					layout.face_point(run, sa, y0, side, -0.05), layout.face_point(run, sb, y0, side, -0.05),
					layout.face_point(run, sb, y1, side, -0.05), layout.face_point(run, sa, y1, side, -0.05),
					hint, mortar, mortar, mortar, mortar)
			var low := plaster.darkened(0.1)
			mb.add_quad(ROLE_BODY,
				layout.face_point(run, sa, py + 0.03, side), layout.face_point(run, sb, py + 0.03, side),
				layout.face_point(run, sb, hb, side), layout.face_point(run, sa, ha, side),
				hint, low, low, plaster, plaster)
		mb.add_quad(ROLE_BODY,
			layout.face_point(run, sa, ha, -1.0), layout.face_point(run, sb, hb, -1.0),
			layout.face_point(run, sb, hb, 1.0), layout.face_point(run, sa, ha, 1.0),
			Vector3.UP, plaster, plaster, plaster, plaster)
		i += step
	# Corniche de pierre (le dessus du soubassement), en dalles de ~2 m.
	var hw := layout.half_top + 0.1
	var n := maxi(1, roundi(run.length() / 2.0))
	for k in n:
		var s0 := lerpf(run.s0, run.s1, float(k) / n)
		var s1 := lerpf(run.s0, run.s1, float(k + 1) / n)
		var c := Color(0.52, 0.51, 0.48).darkened(BastideRng.randf_at(layout.seed, "corniche", run.index * 512 + k) * 0.08)
		mb.add_block(ROLE_BODY, [
			layout.lateral_point(run, s0, py - 0.1, -hw), layout.lateral_point(run, s1, py - 0.1, -hw),
			layout.lateral_point(run, s1, py - 0.1, hw), layout.lateral_point(run, s0, py - 0.1, hw),
			layout.lateral_point(run, s0, py + 0.12, -hw), layout.lateral_point(run, s1, py + 0.12, -hw),
			layout.lateral_point(run, s1, py + 0.12, hw), layout.lateral_point(run, s0, py + 0.12, hw),
		], 0.03, 0.008, c, mortar.lerp(c, 0.4))
	# Meurtrières : carrées et triangulaires en alternance, sur les deux faces.
	var count := floori(run.length() / 2.4)
	var dark := Color(0.08, 0.075, 0.07)
	for k in count:
		var sc := run.s0 + run.length() * (k + 0.5) / maxi(count, 1)
		var yb := py + 0.6
		for side in [-1.0, 1.0]:
			var hint: Vector3 = run.off_at(sc) * side
			var a := layout.face_point(run, sc - 0.14, yb, side, 0.012)
			var b := layout.face_point(run, sc + 0.14, yb, side, 0.012)
			if k % 2 == 0:
				mb.add_quad(ROLE_BODY, a, b, b + Vector3(0, 0.28, 0), a + Vector3(0, 0.28, 0), hint, dark, dark, dark, dark)
			else:
				mb.add_tri(ROLE_BODY, a, b, (a + b) * 0.5 + Vector3(0, 0.3, 0), hint, dark, dark, dark)


## Corps de bâtiment de château : bas en planches sombres (shitami), haut enduit blanc.
## o : centre au sol ; au, av : axes ; hu, hv : demi-dimensions ; frac : part des planches.
static func _castle_box(mb: BastideMeshBuilder, o: Vector3, au: Vector3, av: Vector3, hu: float, hv: float,
		y0: float, y1: float, frac: float, white: Color, mortar: Color) -> void:
	var box := func(eu: float, ev: float, ya: float, yb: float) -> Array:
		var k := []
		for yy in [ya, yb]:
			for q in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
				k.append(o + au * (float(q[0]) * eu) + av * (float(q[1]) * ev) + Vector3(0, yy, 0))
		return k
	var ym := lerpf(y0, y1, frac)
	mb.add_block(ROLE_BODY, box.call(hu, hv, ym - 0.02, y1), 0.02, 0.0, white, white.darkened(0.08))
	if frac > 0.0:
		mb.add_block(ROLE_WOOD, box.call(hu + 0.03, hv + 0.03, y0, ym), 0.0, 0.0, CASTLE_BOARD, CASTLE_BOARD.darkened(0.2))
		# Lignes des planches (clin), un peu en saillie.
		var lines := maxi(1, floori((ym - y0) / 0.42))
		var line := CASTLE_BOARD.darkened(0.35)
		for li in lines:
			var yy := y0 + (ym - y0) * (li + 0.5) / lines
			for f in 4:
				var n: Vector3 = [au, av, -au, -av][f]
				var t: Vector3 = [av, -au, -av, au][f]
				var e: float = hu if f % 2 == 0 else hv
				var ext: float = hv if f % 2 == 0 else hu
				var c0 := o + n * (e + 0.045) - t * ext + Vector3(0, yy, 0)
				var c1 := o + n * (e + 0.045) + t * ext + Vector3(0, yy, 0)
				mb.add_quad(ROLE_WOOD, c0, c1, c1 + Vector3(0, 0.035, 0), c0 + Vector3(0, 0.035, 0), n, line, line, line, line)
	# Bandeau blanc au sommet (poutre enduite).
	mb.add_block(ROLE_BODY, box.call(hu + 0.05, hv + 0.05, y1 - 0.22, y1), 0.015, 0.0, white.lightened(0.03), mortar.lerp(white, 0.6))


## Fenêtre à barreaux de bois (renji-mado) sur une face de normale n.
static func _castle_window(mb: BastideMeshBuilder, c: Vector3, n: Vector3, w: float, h: float) -> void:
	var t := n.cross(Vector3.UP).normalized()
	var dark := Color(0.06, 0.055, 0.05)
	var o := c + n * 0.03
	mb.add_quad(ROLE_BODY, o - t * w * 0.5 - Vector3(0, h * 0.5, 0), o + t * w * 0.5 - Vector3(0, h * 0.5, 0),
		o + t * w * 0.5 + Vector3(0, h * 0.5, 0), o - t * w * 0.5 + Vector3(0, h * 0.5, 0), n, dark, dark, dark, dark)
	var bar := Color(0.3, 0.24, 0.18)
	var bars := maxi(2, roundi(w / 0.18))
	for i in bars:
		var u := -w * 0.5 + w * (i + 0.5) / bars
		var b0 := o + n * 0.03 + t * (u - 0.025) - Vector3(0, h * 0.5, 0)
		mb.add_quad(ROLE_WOOD, b0, b0 + t * 0.05, b0 + t * 0.05 + Vector3(0, h, 0), b0 + Vector3(0, h, 0), n, bar, bar, bar, bar)
	# Appui et linteau blancs en saillie.
	var sill := Color(0.9, 0.89, 0.85)
	for yy in [-h * 0.5 - 0.1, h * 0.5]:
		var a := o - t * (w * 0.5 + 0.08) + Vector3(0, yy, 0)
		var b := o + t * (w * 0.5 + 0.08) + Vector3(0, yy, 0)
		mb.add_block(ROLE_BODY, [a, b, b + n * 0.1, a + n * 0.1, a + Vector3(0, 0.1, 0), b + Vector3(0, 0.1, 0),
			b + n * 0.1 + Vector3(0, 0.1, 0), a + n * 0.1 + Vector3(0, 0.1, 0)], 0.0, 0.0, sill, sill.darkened(0.1))


## Fenêtres réparties sur une face (longueur 2·ext, à la hauteur y).
static func _castle_windows(mb: BastideMeshBuilder, o: Vector3, n: Vector3, e: float, ext: float, y: float,
		w: float, h: float, spacing: float) -> void:
	var t := n.cross(Vector3.UP).normalized()
	var count := maxi(1, floori(2.0 * ext / spacing))
	for i in count:
		var u := -ext + 2.0 * ext * (i + 0.5) / count
		_castle_window(mb, o + n * e + t * u + Vector3(0, y, 0), n, w, h)


## Tour d'angle de château (yagura) : bastion carré de gros blocs au profil en
## éventail, puis deux étages blancs à bas de planches sombres, auvent de tuiles
## tout autour du premier, toit à pignons au-dessus du second.
static func _yagura(mb: BastideMeshBuilder, col: BastideBuildResult, layout: BastideWallLayout, base: Vector3,
		fwd: Vector3, key: int, ws: BastideWallStyle, with_collision: bool, style: BastideStyle) -> void:
	fwd = Vector3(fwd.x, 0, fwd.z).normalized() if Vector2(fwd.x, fwd.z).length() > 0.01 else Vector3.FORWARD
	var right := BastidePolyline.right_of(fwd)
	var H := layout.height
	var st := layout.stone_top
	var s := clampf(H * 0.27, 2.6, 4.0) * (1.0 + BastideRng.signed_at(layout.seed, "yag_w", key) * 0.05)
	var flare := layout.half_base - layout.half_top
	var mortar := ws.mortar_color
	castle_bastion(mb, layout.seed, key, base, fwd, s, s, flare, layout.footing, st, layout.stone_scale, ws)
	var faces: Array = [fwd, right, -fwd, -right]
	# Premier étage.
	var white := layout.plaster_color
	var tan_p := layout.cap_tan * 1.3
	var a1 := s - 0.25
	var f1 := clampf(H * 0.27, 2.6, 3.4)
	var y1b := st + 0.14
	var e := y1b + f1
	_castle_box(mb, base, right, fwd, a1, a1, y1b, e, 0.42, white, mortar)
	for n: Vector3 in faces:
		_castle_windows(mb, base, n, a1 + 0.02, a1 * 0.75, y1b + f1 * 0.68, 0.9, 0.55, 2.2)
	# Auvent de tuiles tout autour, jusqu'au pied du second étage.
	var a2 := a1 * 0.72
	castle_roof(mb, null, style, base, right, fwd, a1, a1, e, BastideRoofStyle.RoofType.HIP, 1.1, 30.0, BastideRng.combine(key, 70))
	var skirt_top := e + style.get_roof_style().thickness + (a1 - a2) * tan(deg_to_rad(30.0)) + 0.2
	# Second étage et toit à pignons (faîtage le long de `right`).
	var f2 := f1 * 0.8
	var y2 := skirt_top - 0.25
	var top := y2 + f2
	_castle_box(mb, base, right, fwd, a2, a2, y2, top, 0.0, white, mortar)
	for n: Vector3 in faces:
		_castle_windows(mb, base, n, a2 + 0.02, a2 * 0.6, y2 + f2 * 0.55, 0.8, 0.5, 2.0)
	# Toit à croupes et pignon, faîtage le long de `right` (plan à peine allongé).
	castle_roof(mb, null, style, base, right, fwd, a2 * 1.12, a2, top, BastideRoofStyle.RoofType.IRIMOYA, 1.3, 33.0,
		BastideRng.combine(key, 77))
	var rise := a2 * tan(deg_to_rad(33.0)) + 0.5
	if with_collision:
		var k0 := []
		for yy in [layout.footing, st]:
			var h := s + (flare if yy < st * 0.5 else 0.0)
			for q in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
				k0.append(base + right * (float(q[0]) * h) + fwd * (float(q[1]) * h) + Vector3(0, yy, 0))
		_box_faces(col, k0)
		var k := []
		for yy in [st, top + rise]:
			for q in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
				k.append(base + right * (float(q[0]) * a1) + fwd * (float(q[1]) * a1) + Vector3(0, yy, 0))
		_box_faces(col, k)


## Sous-face plate d'un toit (demi-dimensions hu × hv autour de base, juste sous l'égout).
static func castle_soffit(mb: BastideMeshBuilder, base: Vector3, au: Vector3, av: Vector3, hu: float, hv: float,
		eave_y: float, ws: BastideWallStyle) -> void:
	var k := []
	for yy in [eave_y - 0.16, eave_y - 0.04]:
		for q in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
			k.append(base + au * (float(q[0]) * hu) + av * (float(q[1]) * hv) + Vector3(0, yy, 0))
	mb.add_block(ROLE_WOOD, k, 0.0, 0.0, ws.cap_wood_color, ws.cap_wood_color.darkened(0.25), true)


## Bastion rectangulaire de gros blocs (ishigaki) au profil en éventail : demi-côtés
## su (le long de `right`) et sv (le long de `fwd`) au sommet, `flare` de plus au pied.
## Assises de pierres bombées, joints sombres derrière, corniche au sommet.
static func castle_bastion(mb: BastideMeshBuilder, seed: int, key: int, base: Vector3, fwd: Vector3,
		su: float, sv: float, flare: float, y_foot: float, y_top: float, stone_scale: float, ws: BastideWallStyle) -> void:
	var right := BastidePolyline.right_of(fwd)
	var mortar := ws.mortar_color
	var grow := func(y: float) -> float:
		return flare * pow(1.0 - clampf((y - y_foot) / maxf(y_top - y_foot, 0.01), 0.0, 1.0), BastideWallLayout.CASTLE_CURVE)
	# Faces : normale, tangente, demi-étendue le long de la tangente, demi-profondeur.
	var faces: Array = [[fwd, sv, su], [right, su, sv], [-fwd, sv, su], [-right, su, sv]]
	var ring := func(y: float, inset: float) -> Array:
		var g: float = grow.call(y) - inset
		return [base + (-fwd * (sv + g)) - right * (su + g) + Vector3(0, y, 0), base + fwd * (sv + g) - right * (su + g) + Vector3(0, y, 0),
			base + fwd * (sv + g) + right * (su + g) + Vector3(0, y, 0), base - fwd * (sv + g) + right * (su + g) + Vector3(0, y, 0)]
	var ch := ws.course_height * stone_scale
	var rows := maxi(2, roundi((y_top - y_foot) / ch))
	var lmin := ws.stone_length_min * stone_scale
	var lmax := ws.stone_length_max * stone_scale
	for r in rows:
		var y0 := lerpf(y_foot, y_top, float(r) / rows)
		var y1 := lerpf(y_foot, y_top, float(r + 1) / rows)
		mb.add_block(ROLE_BODY, (ring.call(y0, 0.05) as Array) + (ring.call(y1, 0.05) as Array), 0.0, 0.0, mortar, mortar)
		var gm: float = grow.call((y0 + y1) * 0.5)
		for fi in 4:
			var n: Vector3 = faces[fi][0]
			var dn: float = faces[fi][1]
			var ext: float = faces[fi][2]
			var t := n.cross(Vector3.UP)
			var w := 2.0 * (ext + gm)
			var sk := BastideRng.combine(BastideRng.combine(key, fi), r)
			# Chaînage d'angle : pierres longues et courtes en alternance.
			var first := lmax * 1.1 if (r + fi) % 2 == 0 else lmin * 1.1
			var lens := BastideDistributor.split_lengths(seed, "yag_st", sk, w, lmin, lmax, first)
			var acc := 0.0
			for li in lens.size():
				var a0 := acc / w
				acc += lens[li]
				var a1 := acc / w
				var c := []
				for q in [[a0, y0], [a1, y0], [a1, y1], [a0, y1]]:
					var g: float = grow.call(float(q[1]))
					var he := ext + g
					c.append(base + n * (dn + g) + t * (lerpf(-he, he, float(q[0]))) + Vector3(0, float(q[1]), 0))
				var k2 := BastideRng.combine(sk, li)
				var quoin := li == 0 or li == lens.size() - 1
				var color := _stone_color(ws, BastideRng.signed_at(seed, "yag_tint", k2), BastideRng.randf_at(seed, "yag_alt", k2), quoin)
				mb.add_pillow_quad(ROLE_BODY, c, n, ws.stone_bevel * 1.5,
					BastideRng.randf_range_at(seed, "yag_bulge", k2, ws.stone_bulge_min, ws.stone_bulge_max) * 1.6,
					color, mortar.lerp(color, 0.3))
	var cor := Color(0.52, 0.51, 0.48)
	mb.add_block(ROLE_BODY, (ring.call(y_top - 0.1, -0.12) as Array) + (ring.call(y_top + 0.14, -0.12) as Array), 0.03, 0.008,
		cor, mortar.lerp(cor, 0.4))


## Auvent de tuiles tout autour d'un étage (hu × hv, axes au / av) qui monte de
## l'égout (débord `ov`, à la hauteur e) jusqu'au pied de l'étage suivant (hu2 × hv2).
## Renvoie la hauteur du haut de l'auvent.
static func castle_skirt(mb: BastideMeshBuilder, base: Vector3, au: Vector3, av: Vector3, hu: float, hv: float,
		hu2: float, hv2: float, e: float, ov: float, tan_p: float, ws: BastideWallStyle, seed: int, key: int) -> float:
	var top := e + maxf(hu + ov - hu2, hv + ov - hv2) * tan_p
	var tile := ws.cap_color
	var under := ws.cap_wood_color
	# Faces : normale, tangente, demi-profondeur, demi-étendue (dehors puis dedans).
	var faces: Array = [[av, au, hv, hu, hv2, hu2], [au, -av, hu, hv, hu2, hv2], [-av, -au, hv, hu, hv2, hu2], [-au, av, hu, hv, hu2, hv2]]
	for fi in 4:
		var n: Vector3 = faces[fi][0]
		var t: Vector3 = faces[fi][1]
		var d0: float = faces[fi][2]
		var x0: float = faces[fi][3]
		var d1: float = faces[fi][4]
		var x1: float = faces[fi][5]
		# Égout droit et net (les coins relevés faisaient un toit qui paraît tordu).
		var sori := 0.0
		var oa := base + n * (d0 + ov) - t * (x0 + ov) + Vector3(0, e + sori, 0)
		var ob := base + n * (d0 + ov) + t * (x0 + ov) + Vector3(0, e + sori, 0)
		var om := base + n * (d0 + ov) + Vector3(0, e, 0)
		var ia := base + n * d1 - t * x1 + Vector3(0, top, 0)
		var ib := base + n * d1 + t * x1 + Vector3(0, top, 0)
		var im := base + n * d1 + Vector3(0, top, 0)
		var tc := tile.darkened(0.05 + BastideRng.randf_at(seed, "skirt", key * 4 + fi) * 0.05)
		var tl := tc.lightened(0.05)
		mb.add_quad(ROLE_ROOF, oa, om, im, ia, n + Vector3.UP, tc, tc, tl, tl)
		mb.add_quad(ROLE_ROOF, om, ob, ib, im, n + Vector3.UP, tc, tc, tl, tl)
		var dk := tc.darkened(0.15)
		var down := Vector3(0, 0.2, 0)
		mb.add_quad(ROLE_ROOF, oa - down, om - down, om, oa, n, dk, dk, tc, tc)
		mb.add_quad(ROLE_ROOF, om - down, ob - down, ob, om, n, dk, dk, tc, tc)
		var wa := base + n * d0 - t * x0 + Vector3(0, e - 0.12, 0)
		var wb := base + n * d0 + t * x0 + Vector3(0, e - 0.12, 0)
		var wm := base + n * d0 + Vector3(0, e - 0.12, 0)
		var ud := under.darkened(0.2)
		mb.add_quad(ROLE_WOOD, om - down, oa - down, wa, wm, Vector3.DOWN, under, under, ud, ud)
		mb.add_quad(ROLE_WOOD, ob - down, om - down, wm, wb, Vector3.DOWN, under, under, ud, ud)
		# Côtes de tuiles dans le sens de la pente.
		var ribs := maxi(4, floori(2.0 * x1 / 0.32))
		var rc := tile.lightened(0.06)
		for i in ribs:
			var u := -x1 + 2.0 * x1 * (i + 0.5) / ribs
			var top_p := base + n * d1 + t * u + Vector3(0, top + 0.02, 0)
			var bot_p := base + n * (d0 + ov) + t * (u * (x0 + ov) / maxf(x1, 0.01)) + Vector3(0, e + 0.02, 0)
			var dir := (bot_p - top_p).normalized()
			var side := dir.cross(Vector3.UP).normalized() * 0.06
			var lift := (n + Vector3.UP).normalized() * 0.05
			mb.add_quad(ROLE_ROOF, top_p - side + lift, top_p + side + lift, bot_p + side + lift, bot_p - side + lift,
				n + Vector3.UP, rc, rc, rc, rc)
	return top


## Auvent droit en appentis (le long de `au`, sur la face de normale n) : de la
## face (profondeur d_in, hauteur y_in) jusqu'à l'égout (d_out, y_out). Tuiles à
## côtes, rive épaisse et dessous en planches.
static func castle_pent(mb: BastideMeshBuilder, o: Vector3, au: Vector3, n: Vector3, hl: float, d_in: float, d_out: float,
		y_in: float, y_out: float, ws: BastideWallStyle, key: int) -> void:
	var tile := ws.cap_color.darkened(0.04 + BastideRng.unit(key) * 0.04)
	var under := ws.cap_wood_color
	var p := func(u: float, d: float, y: float) -> Vector3: return o + au * u + n * d + Vector3(0, y, 0)
	var ia: Vector3 = p.call(-hl, d_in, y_in)
	var ib: Vector3 = p.call(hl, d_in, y_in)
	var oa: Vector3 = p.call(-hl, d_out, y_out)
	var ob: Vector3 = p.call(hl, d_out, y_out)
	var up := n + Vector3.UP
	mb.add_quad(ROLE_ROOF, oa, ob, ib, ia, up, tile, tile, tile.lightened(0.05), tile.lightened(0.05))
	var down := Vector3(0, 0.15, 0)
	var dk := tile.darkened(0.15)
	mb.add_quad(ROLE_ROOF, oa - down, ob - down, ob, oa, n, dk, dk, tile, tile)
	mb.add_quad(ROLE_WOOD, ob - down, oa - down, ia - down, ib - down, Vector3.DOWN, under, under, under.darkened(0.25), under.darkened(0.25))
	for e in 2:
		var a: Vector3 = ia if e == 0 else ib
		var b: Vector3 = oa if e == 0 else ob
		var side := -au if e == 0 else au
		mb.add_quad(ROLE_ROOF, a - down, b - down, b, a, side, dk, dk, dk, dk)
	var ribs := maxi(4, floori(2.0 * hl / 0.32))
	var rc := tile.lightened(0.07)
	var lift := up.normalized() * 0.05
	for i in ribs:
		var u := -hl + 2.0 * hl * (i + 0.5) / ribs
		var t0: Vector3 = p.call(u, d_in, y_in + 0.02)
		var t1: Vector3 = p.call(u, d_out, y_out + 0.02)
		var side := au * 0.06
		mb.add_quad(ROLE_ROOF, t0 - side + lift, t0 + side + lift, t1 + side + lift, t1 - side + lift, up, rc, rc, rc, rc)


## Toit de château construit par le générateur des toits de maisons (égouts qui se
## relèvent en douceur vers les angles, tuiles rondes, faîtage maçonné, chevrons) :
## rectangle de demi-côtés hu (le long de au) × hv (le long de av) autour de base,
## dessous posé sur le haut des murs à eave_y. Renvoie le plan du toit (faîtages).
static func castle_roof(mb: BastideMeshBuilder, col: BastideBuildResult, style: BastideStyle, base: Vector3,
		au: Vector3, av: Vector3, hu: float, hv: float, eave_y: float, roof_type: int, overhang: float,
		pitch: float, seed: int, with_collision := false) -> BastideRoofLayout:
	var rs := style.get_roof_style().duplicate() as BastideRoofStyle
	rs.overhang = overhang
	rs.pitch = pitch
	rs.chimney_chance = 0.0
	rs.roof_colors = PackedColorArray([style.get_wall_style().cap_color])
	rs.eave_curve = maxf(rs.eave_curve, 0.12) * clampf(overhang / 0.95, 1.0, 2.2)
	var fp := PackedVector2Array()
	for q in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
		var p := base + au * (float(q[0]) * hu) + av * (float(q[1]) * hv)
		fp.append(Vector2(p.x, p.z))
	fp = BastidePolygon.ensure_direct(fp)
	var roof := BastideRoofGenerator.generate(fp, eave_y, rs, roof_type, seed)
	var st := style.duplicate() as BastideStyle
	st.roof = rs
	BastideRoofMesher.build_into(mb, col, roof, st, seed, with_collision)
	return roof


## Milieu et bouts du faîtage horizontal le plus long d'un toit (vide s'il n'y en a pas).
static func roof_ridge(roof: BastideRoofLayout) -> Array:
	var best: Array = []
	var bl := 0.0
	for arc in roof.arcs:
		if arc.kind == BastideRoofLayout.ArcKind.RIDGE:
			var a: Vector3 = arc.a
			var b: Vector3 = arc.b
			if absf(a.y - b.y) < 0.05 and a.distance_to(b) > bl:
				bl = a.distance_to(b)
				best = [a, b]
	return best


## Porte de château (yagura-mon) : deux gros poteaux et un linteau de bois sombre,
## grands vantaux cloutés ouverts contre le passage, poutres du plafond visibles
## par en dessous, et une galerie blanche à toit de tuiles qui enjambe le passage
## en prenant appui sur les deux murs.
static func _castle_gate(mb: BastideMeshBuilder, col: BastideBuildResult, layout: BastideWallLayout,
		g: Dictionary, gi: int, ws: BastideWallStyle, with_collision: bool, style: BastideStyle) -> void:
	var w: float = g.width
	var half := w * 0.5
	var H := layout.height
	var st := layout.stone_top
	var key := BastideRng.key(layout.seed, "castle_gate", gi)
	var wood := ws.gate_wood_color.darkened(0.15)
	var mortar := ws.mortar_color
	var gh := clampf(w * 0.75, 4.2, maxf(st - 2.6, 4.2))
	var ps := 0.3
	var pv := 0.42
	for e: float in [-1.0, 1.0]:
		var u := e * (half - ps)
		var stone := Color(0.55, 0.54, 0.5)
		mb.add_block(ROLE_BODY, _gate_box(g, u - ps - 0.12, u + ps + 0.12, -pv - 0.12, pv + 0.12, -0.1, 0.35), 0.04, 0.02,
			stone, mortar.lerp(stone, 0.4))
		mb.add_block(ROLE_WOOD, _gate_box(g, u - ps, u + ps, -pv, pv, 0.3, gh + 0.02), 0.0, 0.0, wood, wood.darkened(0.15))
		# Ferrures (bandes de fer) en bas et en haut des poteaux.
		for yb: float in [0.7, gh - 0.6]:
			mb.add_block(ROLE_WOOD, _gate_box(g, u - ps - 0.02, u + ps + 0.02, -pv - 0.02, pv + 0.02, yb, yb + 0.16),
				0.0, 0.0, CASTLE_IRON, CASTLE_IRON)
		if with_collision:
			col.add_box(_gate_box(g, u - ps, u + ps, -pv, pv, 0.0, gh))
	# Linteau (kabuki) qui déborde des poteaux.
	mb.add_block(ROLE_WOOD, _gate_box(g, -half - 0.45, half + 0.45, -0.5, 0.5, gh, gh + 0.55), 0.0, 0.0,
		wood.lightened(0.05), wood.darkened(0.1), true)
	# Vantaux ouverts à 90° contre le passage, du côté tiré par la seed.
	var side := 1.0 if BastideRng.unit(BastideRng.combine(key, 3)) < 0.5 else -1.0
	var lw := half - 2.0 * ps - 0.05
	var leaf := ws.gate_wood_color.lightened(0.05)
	for e: float in [-1.0, 1.0]:
		var uc := e * (half - 2.0 * ps - 0.12)
		var v0 := side * (pv + 0.05)
		var v1 := side * (pv + 0.05 + lw)
		mb.add_block(ROLE_WOOD, _gate_box(g, uc - 0.08, uc + 0.08, minf(v0, v1), maxf(v0, v1), 0.15, gh - 0.3), 0.0, 0.0,
			leaf, leaf.darkened(0.15))
		# Planches (joints verticaux) et bandes de fer côté passage.
		var face_u := uc - e * 0.085
		var planks := maxi(3, roundi(lw / 0.32))
		var jc := leaf.darkened(0.3)
		for k in planks - 1:
			var vv := lerpf(v0, v1, float(k + 1) / planks)
			var a := _gate_point(g, face_u, vv - 0.015, 0.2)
			var b := _gate_point(g, face_u, vv + 0.015, 0.2)
			mb.add_quad(ROLE_WOOD, a, b, b + Vector3(0, gh - 0.55, 0), a + Vector3(0, gh - 0.55, 0), (g.dir as Vector3) * -e, jc, jc, jc, jc)
		for yb: float in [0.6, (gh - 0.3) * 0.5, gh - 0.8]:
			var a := _gate_point(g, face_u - e * 0.01, v0, yb)
			var b := _gate_point(g, face_u - e * 0.01, v1, yb)
			mb.add_quad(ROLE_WOOD, a, b, b + Vector3(0, 0.14, 0), a + Vector3(0, 0.14, 0), (g.dir as Vector3) * -e,
				CASTLE_IRON, CASTLE_IRON, CASTLE_IRON, CASTLE_IRON)
	# Galerie au-dessus du passage, posée sur les deux murs.
	var span := half + 2.4
	var dv := layout.castle_half(gh) + 0.35
	var y0 := gh + 0.55
	var top := H + 2.3
	# Plancher (sous-face visible du passage) et solives.
	mb.add_block(ROLE_WOOD, _gate_box(g, -span, span, -dv, dv, y0 - 0.12, y0 + 0.02), 0.0, 0.0, wood, wood.darkened(0.25), true)
	var joists := maxi(3, roundi(2.0 * half / 1.1))
	for k in joists:
		var u := -half + 0.4 + (2.0 * half - 0.8) * k / maxi(joists - 1, 1)
		mb.add_block(ROLE_WOOD, _gate_box(g, u - 0.12, u + 0.12, -dv + 0.1, dv - 0.1, y0 - 0.42, y0 - 0.1), 0.0, 0.0,
			wood.lightened(0.04), wood.darkened(0.2), true)
	var o := _gate_point(g, 0.0, 0.0, 0.0)
	var white := layout.plaster_color
	var tan_p := layout.cap_tan * 1.35
	# Bande de planches sombres au-dessus du linteau, coiffée d'une grosse poutre dont
	# les abouts en saillie portent un auvent de tuiles (comme aux portes yagura-mon).
	var ym := y0 + 1.15
	mb.add_block(ROLE_WOOD, _gate_box(g, -span, span, -dv, dv, y0, ym), 0.0, 0.0, CASTLE_BOARD, CASTLE_BOARD.darkened(0.2), true)
	mb.add_block(ROLE_WOOD, _gate_box(g, -span - 0.3, span + 0.3, -dv - 0.14, dv + 0.14, ym - 0.5, ym), 0.0, 0.0,
		wood.lightened(0.04), wood.darkened(0.2), true)
	var jet := 1.25
	var cons := wood.lightened(0.06)
	var nc := maxi(4, roundi(2.0 * (span - 0.3) / 1.15))
	var pent_hi := ym + 0.12 + (jet + 0.4) * tan_p * 0.8
	for e: float in [-1.0, 1.0]:
		for k in nc + 1:
			var u := lerpf(-span + 0.3, span - 0.3, float(k) / nc)
			var va := e * dv
			var vb := e * (dv + jet)
			mb.add_block(ROLE_WOOD, _gate_box(g, u - 0.12, u + 0.12, minf(va, vb), maxf(va, vb), ym - 0.46, ym - 0.12), 0.0, 0.0,
				cons, cons.darkened(0.2), true)
		# Panne qui court sur les abouts, puis l'auvent.
		var vs := e * (dv + jet - 0.14)
		mb.add_block(ROLE_WOOD, _gate_box(g, -span - 0.25, span + 0.25, vs - 0.13, vs + 0.13, ym - 0.12, ym + 0.08), 0.0, 0.0,
			wood, wood.darkened(0.2), true)
		castle_pent(mb, o, g.dir, (g.right as Vector3) * e, span + 0.3, dv, dv + jet + 0.4, pent_hi, ym + 0.1, ws,
			BastideRng.combine(key, 20 + int(e > 0.0)))
	# Galerie blanche, d'aplomb sur les murs, à colombage sombre et bande de fenêtres.
	_castle_box(mb, o, g.dir, g.right, span, dv, ym, top, 0.0, white, mortar)
	var bays := maxi(2, roundi(2.0 * span / 1.9))
	var y_band := lerpf(pent_hi, top, 0.5)
	var post := CASTLE_BOARD.lightened(0.04)
	for e: float in [-1.0, 1.0]:
		var n: Vector3 = (g.right as Vector3) * e
		for k in bays + 1:
			var u := lerpf(-span + 0.12, span - 0.12, float(k) / bays)
			mb.add_block(ROLE_WOOD, _gate_box(g, u - 0.11, u + 0.11, e * dv - 0.07, e * dv + 0.07, pent_hi - 0.2, top - 0.2), 0.0, 0.0,
				post, post.darkened(0.2))
		# Longrine sombre sous les fenêtres et au-dessus.
		for yb: float in [y_band - 0.72, y_band + 0.55]:
			mb.add_block(ROLE_WOOD, _gate_box(g, -span, span, e * dv - 0.08, e * dv + 0.08, yb, yb + 0.17), 0.0, 0.0,
				post, post.darkened(0.2))
		for k in bays:
			var u := lerpf(-span + 0.12, span - 0.12, (k + 0.5) / bays)
			var bw := 2.0 * (span - 0.12) / bays - 0.55
			_castle_window(mb, _gate_point(g, u, e * dv, y_band - 0.08), n, bw, 0.95)
	# Toit à croupes et pignon du générateur des maisons, faîtage le long du passage.
	castle_roof(mb, null, style, o, g.dir, g.right, span, dv, top, BastideRoofStyle.RoofType.IRIMOYA, 1.6, 32.0,
		BastideRng.combine(key, 9))
	var rise := dv * tan(deg_to_rad(32.0)) + 0.5
	if with_collision:
		col.add_box(_gate_box(g, -span, span, -dv, dv, y0 - 0.12, top + rise * 0.6))
