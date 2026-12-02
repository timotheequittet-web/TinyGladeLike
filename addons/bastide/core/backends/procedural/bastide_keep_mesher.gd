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
	# Soubassement.
	var hu := 7.5
	var hv := 5.8
	var y_base := 5.0
	BastideWallMesher.castle_bastion(mb, seed, 1, base, f, hu, hv, 2.0, -0.6, y_base, 1.9, ws)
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
		var st := BastideWallMesher.castle_skirt(mb, base, r, f, au, av, au2, av2, y1, ov, tan_p, ws, seed, 10 + i)
		# Pignons décoratifs (chidori-hafu), disposés de façon asymétrique : un grand
		# sur la façade au premier auvent, puis avant/arrière et côtés en alternance.
		match i:
			0:
				_chidori(mb, base, f, r, av + ov, av2, y1, st, minf(au2 * 0.7, 4.2), tan_p, ws, seed * 31 + 1)
			1, 3:
				for sd: float in [1.0, -1.0]:
					_chidori(mb, base, f * sd, r, av + ov, av2, y1, st, minf(au2 * 0.5, 3.0), tan_p, ws, seed * 31 + i * 2 + int(sd > 0.0))
			2:
				for sd: float in [1.0, -1.0]:
					_chidori(mb, base, r * sd, f, au + ov, au2, y1, st, minf(av2 * 0.55, 3.0), tan_p, ws, seed * 37 + i * 2 + int(sd > 0.0))
		y = st - 0.3
		au = au2
		av = av2
	# Toit du sommet : grand toit à pignons, faîtage le long de la façade.
	var ho := av + 1.6
	var rise := ho * tan_p * 1.1
	var ridge := func(u: float) -> Vector3: return base + r * u + Vector3(0, top + rise, 0)
	var eave := func(u: float, sd: float) -> Vector3: return base + r * u + f * (sd * ho) + Vector3(0, top, 0)
	BastideWallMesher._tiled_gable(mb, ridge, eave, -(au + 1.2), au + 1.2, ws, seed * 7 + 3, tan_p * 1.1, f, true, true)
	BastideWallMesher.castle_soffit(mb, base, r, f, au + 1.18, ho - 0.05, top, ws)
	# Poissons dorés (shachihoko) aux deux bouts du faîtage, en simples blocs.
	var gold := Color(0.85, 0.66, 0.28)
	for e: float in [-1.0, 1.0]:
		var p: Vector3 = ridge.call(e * (au + 1.0)) + Vector3(0, 0.15, 0)
		var k := []
		for yy in [0.0, 1.1]:
			for q in [[-0.18, -0.35], [0.18, -0.35], [0.18, 0.35], [-0.18, 0.35]]:
				k.append(p + r * (float(q[0]) + e * yy * 0.15) + f * float(q[1]) * (1.0 - yy * 0.3) + Vector3(0, yy, 0))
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
