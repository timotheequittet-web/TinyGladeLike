@tool
class_name BastideKeepMesher
extends RefCounted
## Donjon de château japonais (tenshu), le repère d'une capitale : soubassement de
## gros blocs au profil en éventail, étages blancs qui rapetissent (planches sombres
## en bas des premiers), chacun ceint d'un auvent de tuiles, petits pignons
## décoratifs (chidori-hafu) en façade, grand toit à pignons au sommet.
##
## Mêmes matières que le rempart de château du style (pierre, enduit, tuiles).
## Fonction pure (n'importe quel thread).



## Pente des toits du donjon (degrés).
const ROOF_PITCH := 30.0


## `base` : centre au sol (local) ; `facing` : façade principale ; `storeys` : étages.
static func build(base: Vector3, facing: Vector3, storeys: int, seed: int, style: BastideStyle,
		with_collision := true) -> BastideBuildResult:
	var result := BastideBuildResult.new()
	var ws := style.get_wall_style()
	storeys = clampi(storeys, 2, 7)
	var f := Vector3(facing.x, 0.0, facing.z)
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	var r := BastidePolyline.right_of(f)
	var mb := BastideMeshBuilder.new()
	var mortar := ws.mortar_color
	var white := ws.plaster_color_alt.lerp(Color(0.96, 0.95, 0.92), 0.6)
	var tan_p := tan(deg_to_rad(ws.cap_pitch)) * 1.35
	var rs_thick := style.get_roof_style().thickness
	# Soubassement.
	var hu := 7.5
	var hv := 5.8
	var y_base := 7.0
	BastideWallMesher.castle_bastion(mb, seed, 1, base, f, hu, hv, 2.8, -0.6, y_base, 1.9, ws)
	_entrance(mb, result, style, base, f, r, hv, white, mortar, seed, with_collision)
	# Étages.
	var au := hu - 0.6
	var av := hv - 0.6
	var y := y_base + 0.14
	var top := y
	for i in storeys:
		var fh := 3.6 if i == 0 else 3.1 - 0.1 * i
		var y1 := y + fh
		BastideWallMesher._castle_box(mb, base, r, f, au, av, y, y1, 0.42 if i < 2 else 0.0, white, mortar)
		var wy := y + fh * (0.66 if i < 2 else 0.55)
		BastideWallMesher._castle_windows(mb, base, f, av + 0.02, au * 0.8, wy, 1.0, 0.6, 2.3)
		BastideWallMesher._castle_windows(mb, base, -f, av + 0.02, au * 0.8, wy, 1.0, 0.6, 2.3)
		BastideWallMesher._castle_windows(mb, base, r, au + 0.02, av * 0.8, wy, 1.0, 0.6, 2.3)
		BastideWallMesher._castle_windows(mb, base, -r, au + 0.02, av * 0.8, wy, 1.0, 0.6, 2.3)
		top = y1
		if i == storeys - 1:
			break
		var au2 := au * 0.8
		var av2 := av * 0.8
		var ov := 1.9 - 0.1 * i
		# Auvent : toit en croupes du générateur des maisons (égouts courbes, tuiles
		# rondes) ; l'étage suivant pose ses murs dedans, là où le toit les rejoint.
		BastideWallMesher.castle_roof(mb, null, style, base, r, f, au, av, y1, BastideRoofStyle.RoofType.HIP, ov,
			ROOF_PITCH, seed * 13 + i)
		var st := y1 + rs_thick + minf(au - au2, av - av2) * tan(deg_to_rad(ROOF_PITCH))
		y = st - 0.05
		au = au2
		av = av2
	# Toit du sommet à croupes et pignon (irimoya), faîtage le long de la façade.
	var roof := BastideWallMesher.castle_roof(mb, null, style, base, r, f, au, av, top, BastideRoofStyle.RoofType.IRIMOYA,
		1.9, ROOF_PITCH + 4.0, seed * 7 + 3)
	var ridge := BastideWallMesher.roof_ridge(roof)
	var rise := av * tan(deg_to_rad(ROOF_PITCH + 4.0)) + 0.6
	# Poissons dorés (shachihoko) aux deux bouts du faîtage, en simples blocs.
	var gold := Color(0.85, 0.66, 0.28)
	if ridge.size() == 2:
		rise = (ridge[0] as Vector3).y - top
		for e in 2:
			var p: Vector3 = ridge[e]
			var out := ((ridge[e] as Vector3) - (ridge[1 - e] as Vector3)).normalized()
			p += Vector3(0, 0.3, 0) - out * 0.2
			var k := []
			for yy in [0.0, 1.1]:
				for q in [[-0.18, -0.35], [0.18, -0.35], [0.18, 0.35], [-0.18, 0.35]]:
					k.append(p + out * (float(q[0]) + yy * 0.15) + out.cross(Vector3.UP) * float(q[1]) * (1.0 - yy * 0.3) + Vector3(0, yy, 0))
			mb.add_block(BastideWallMesher.ROLE_ROOF, k, 0.05, 0.02, gold, gold.darkened(0.2))
	if with_collision:
		var k0 := []
		for yy in [-0.6, top + rise]:
			for q in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
				k0.append(base + r * (float(q[0]) * (hu - 0.6)) + f * (float(q[1]) * (hv - 0.6)) + Vector3(0, yy, 0))
		result.add_box(k0)
	result.mesh = mb.commit({
		BastideWallMesher.ROLE_BODY: style.get_material(),
		BastideWallMesher.ROLE_ROOF: style.get_roof_material(),
		BastideWallMesher.ROLE_WOOD: style.get_wood_material(),
	})
	result.anchors = {"half": hu + 2.0, "height": top + rise}
	result.stats = {"triangles": mb.triangle_count, "storeys": storeys, "height": snappedf(top + rise, 0.1)}
	return result


## Pignon triangulaire posé sur un auvent, perpendiculaire à la façade de normale n :
## faîtage de la façade de l'étage suivant (profondeur d1) jusqu'à l'égout (d0).
static func _chidori(mb: BastideMeshBuilder, base: Vector3, n: Vector3, t: Vector3, d0: float, d1: float,
		e: float, top: float, half: float, tan_p: float, ws: BastideWallStyle, key: int) -> void:
	var rise := half * tan_p * 1.15
	var y0 := lerpf(e, top, 0.25)
	var ridge := func(u: float) -> Vector3: return base + n * u + Vector3(0, y0 + rise, 0)
	var eave := func(u: float, sd: float) -> Vector3: return base + n * u + t * (sd * half) + Vector3(0, y0, 0)
	BastideWallMesher._tiled_gable(mb, ridge, eave, d1 - 0.2, d0 - 0.3, ws, key, tan_p * 1.15, t, false, true)
	# Tympan blanc sous le pignon.
	var white := Color(0.94, 0.93, 0.89)
	var face := base + n * (d0 - 0.35)
	mb.add_tri(BastideWallMesher.ROLE_BODY, face - t * (half - 0.15) + Vector3(0, y0 - 0.02, 0), face + t * (half - 0.15) + Vector3(0, y0 - 0.02, 0),
		face + Vector3(0, y0 + rise - 0.15, 0), n, white, white, white)


## Entrée au pied du socle, côté façade (comme ces donjons où l'on entre par le
## soubassement) : petit corps de garde à bas de planches et haut blanc, contre la
## pierre, grande porte de bois à ferrures, toit à pignon tourné vers la rue.
static func _entrance(mb: BastideMeshBuilder, col: BastideBuildResult, style: BastideStyle, base: Vector3, f: Vector3,
		r: Vector3, hv: float, white: Color, mortar: Color, seed: int, with_collision: bool) -> void:
	var half_w := 2.4
	var half_d := 1.35
	var h := 4.0
	var c := base + f * (hv + 1.25)
	BastideWallMesher._castle_box(mb, c, r, f, half_w, half_d, -0.4, h, 0.5, white, mortar)
	var wood := Color(0.24, 0.17, 0.12)
	var iron := BastideWallMesher.CASTLE_IRON
	var face := c + f * (half_d + 0.05)
	var box := func(u0: float, u1: float, d0: float, d1: float, y0: float, y1: float) -> Array:
		var k := []
		for yy in [y0, y1]:
			for q in [[u0, d0], [u1, d0], [u1, d1], [u0, d1]]:
				k.append(face + r * float(q[0]) + f * float(q[1]) + Vector3(0, yy, 0))
		return k
	var dw := 1.45
	var dh := 2.9
	# Poteaux, linteau et seuil.
	for e: float in [-1.0, 1.0]:
		mb.add_block(BastideWallMesher.ROLE_WOOD, box.call(e * dw - 0.2, e * dw + 0.2, -0.02, 0.22, -0.1, dh + 0.1), 0.0, 0.0,
			wood, wood.darkened(0.2))
	mb.add_block(BastideWallMesher.ROLE_WOOD, box.call(-dw - 0.45, dw + 0.45, -0.02, 0.26, dh + 0.05, dh + 0.5), 0.0, 0.0,
		wood.lightened(0.04), wood.darkened(0.2))
	mb.add_block(BastideWallMesher.ROLE_BODY, box.call(-dw - 0.3, dw + 0.3, -0.1, 0.6, -0.4, 0.12), 0.03, 0.01,
		Color(0.56, 0.55, 0.51), mortar)
	# Deux vantaux fermés : planches, joints sombres, bandes de fer et clous.
	var leaf := wood.lightened(0.08)
	for e: float in [-1.0, 1.0]:
		var u0 := minf(0.0, e * (dw - 0.2))
		var u1 := maxf(0.0, e * (dw - 0.2))
		mb.add_block(BastideWallMesher.ROLE_WOOD, box.call(u0 + 0.01, u1 - 0.01, -0.02, 0.1, 0.12, dh + 0.05), 0.0, 0.0,
			leaf, leaf.darkened(0.15))
		var planks := 4
		for k in planks - 1:
			var u := lerpf(u0, u1, float(k + 1) / planks)
			mb.add_block(BastideWallMesher.ROLE_WOOD, box.call(u - 0.015, u + 0.015, 0.1, 0.115, 0.15, dh), 0.0, 0.0,
				leaf.darkened(0.35), leaf.darkened(0.35))
		for yb: float in [0.5, dh * 0.5, dh - 0.45]:
			mb.add_block(BastideWallMesher.ROLE_WOOD, box.call(u0 + 0.04, u1 - 0.04, 0.1, 0.13, yb, yb + 0.13), 0.0, 0.0, iron, iron)
	# Toit à pignon tourné vers la rue (faîtage perpendiculaire à la façade).
	BastideWallMesher.castle_roof(mb, null, style, c, f, r, half_d, half_w, h, BastideRoofStyle.RoofType.GABLE, 0.75, 35.0,
		seed * 5 + 11)
	if with_collision:
		var k := []
		for yy in [-0.4, h + 1.5]:
			for q in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
				k.append(c + r * (float(q[0]) * half_w) + f * (float(q[1]) * half_d) + Vector3(0, yy, 0))
		col.add_box(k)
