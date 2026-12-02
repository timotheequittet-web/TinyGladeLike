@tool
class_name BastideStatueMesher
extends RefCounted
## Statue monumentale sur socle à gradins.
##
## Deux sources pour la figure :
##   - mode kit : un modèle .glb d'artiste (par exemple généré avec Meshy) rangé dans
##     KIT_DIR/<civilisation>/ ; il est mis à l'échelle pour faire exactement `height`
##     mètres, posé sur le socle, tourné vers `facing` ;
##   - sinon un gardien procédural en pierre (placeholder lisible de loin : robe,
##     épaules, tête casquée, mains posées sur une grande épée plantée devant lui).
##
## Le socle est toujours procédural : il raccorde la statue au sol et à la ville.
## Fonction pure (n'importe quel thread).

const ROLE_STONE := BastideGardenMesher.ROLE_STONE
const KIT_DIR := "res://addons/bastide/kit/statues/"

## Couleurs par défaut : pierre grise un peu verdie (mousse en bas).
const STONE := Color(0.56, 0.55, 0.5)
const MOSS := Color(0.36, 0.4, 0.28)
const PLINTH := Color(0.5, 0.48, 0.44)


## Modèles .glb disponibles pour une civilisation (triés), vide si aucun.
static func kit_models(civ: String) -> PackedStringArray:
	var out := PackedStringArray()
	if civ == "":
		return out
	var dir := KIT_DIR.path_join(civ)
	if not DirAccess.dir_exists_absolute(dir):
		return out
	for f in DirAccess.get_files_at(dir):
		# Exporté : les .glb deviennent des .glb.import / .remap ; on garde le nom source.
		var name := f.trim_suffix(".remap").trim_suffix(".import")
		if name.get_extension().to_lower() in ["glb", "gltf", "tscn", "scn"] and not out.has(dir.path_join(name)):
			out.append(dir.path_join(name))
	out.sort()
	return out


## `base` : centre du socle au sol (local) ; `facing` : direction horizontale du
## regard ; `height` : hauteur de la figure seule (m), socle en plus.
static func build(base: Vector3, facing: Vector3, height: float, seed: int, style: BastideStyle,
		civ := "", variant := 0, with_collision := true) -> BastideBuildResult:
	var result := BastideBuildResult.new()
	height = clampf(height, 2.0, 40.0)
	var f := Vector3(facing.x, 0.0, facing.z)
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	var x := f.cross(Vector3.UP).normalized()
	var mb := BastideMeshBuilder.new()

	# --- Socle à trois gradins -----------------------------------------------------------
	var half := clampf(height * 0.26, 1.0, 7.0)
	var tiers := [[half * 1.25, height * 0.035], [half * 1.08, height * 0.05], [half, height * 0.09]]
	var y := base.y - 0.4
	for i in tiers.size():
		var hw: float = tiers[i][0]
		var th: float = tiers[i][1] + (0.4 if i == 0 else 0.0)
		var col := PLINTH.darkened(0.06 * (2 - i) + BastideRng.randf_at(seed, "socle", i) * 0.04)
		var k := _box_corners(Vector3(base.x, y, base.z), x, f, hw, hw, th)
		mb.add_block(ROLE_STONE, k, minf(0.08 * height / 10.0, 0.12), 0.01, col, col.darkened(0.25))
		if with_collision:
			result.add_box(k)
		y += th
	var top := Vector3(base.x, y, base.z)

	var path := ""
	var models := kit_models(civ)
	if models.size() > 0:
		path = models[posmod(variant, models.size())]
	var figure_aabb := AABB()
	if path != "" and _kit_figure(result, path, top, x, f, height, seed):
		figure_aabb = AABB(top - Vector3(half, 0, half) * 0.7, Vector3(half * 1.4, height, half * 1.4))
	else:
		_guardian(mb, top, x, f, height, seed)
		figure_aabb = AABB(top - Vector3(half, 0, half) * 0.6, Vector3(half * 1.2, height * 0.85, half * 1.2))
	if with_collision:
		var c := figure_aabb.get_center()
		var he := figure_aabb.size * 0.5
		result.add_box(_box_corners(Vector3(c.x, figure_aabb.position.y, c.z), x, f, he.x, he.z, figure_aabb.size.y))

	result.mesh = mb.commit(BastideGardenMesher.materials(style))
	result.anchors = {"top": top, "height": height, "half": half * 1.25, "facing": f, "kit": path}
	result.stats = {"triangles": mb.triangle_count, "height": snappedf(height, 0.01), "kit": path.get_file()}
	return result


## Pose un modèle d'artiste : maillages repris tels quels (avec leurs matériaux),
## mis à l'échelle et centrés sur le socle. Faux si le modèle est illisible.
static func _kit_figure(result: BastideBuildResult, path: String, top: Vector3, x: Vector3, f: Vector3,
		height: float, seed: int) -> bool:
	var ps := load(path) as PackedScene
	if ps == null:
		return false
	var inst := ps.instantiate()
	var parts: Array = []
	_collect(inst, Transform3D.IDENTITY, parts)
	inst.free()
	if parts.is_empty():
		return false
	var box := AABB()
	for i in parts.size():
		var b: AABB = parts[i][1] * (parts[i][0] as Mesh).get_aabb()
		box = b if i == 0 else box.merge(b)
	if box.size.y < 1e-4:
		return false
	var s := height / box.size.y
	# Le modèle regarde vers +Z (convention glTF) : on l'aligne sur `f`, avec un
	# léger écart d'angle par seed pour que deux statues jumelles ne soient pas clonées.
	var basis := Basis(Vector3.UP.cross(f).normalized(), Vector3.UP, f).rotated(Vector3.UP,
			BastideRng.signed_at(seed, "statue_rot") * 0.05)
	var offset := Vector3(-(box.position.x + box.size.x * 0.5), -box.position.y, -(box.position.z + box.size.z * 0.5))
	var place := Transform3D(basis.scaled(Vector3.ONE * s), top) * Transform3D(Basis.IDENTITY, offset)
	for p: Array in parts:
		result.add_instances(p[0], null, [place * (p[1] as Transform3D)])
	return true


static func _collect(n: Node, xf: Transform3D, out: Array) -> void:
	var here := xf
	if n is Node3D:
		here = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		out.append([(n as MeshInstance3D).mesh, here])
	for c in n.get_children():
		_collect(c, here, out)


## Gardien de pierre procédural (placeholder).
static func _guardian(mb: BastideMeshBuilder, top: Vector3, x: Vector3, f: Vector3, H: float, seed: int) -> void:
	var key := seed * 7919
	var st := STONE.lerp(Color(0.5, 0.5, 0.52), BastideRng.randf_at(seed, "teinte") * 0.5)
	var up := Vector3.UP
	var P := func(fx: float, fy: float, fz: float) -> Vector3:
		return top + x * (fx * H) + up * (fy * H) + f * (fz * H)
	var R := BastideGardenMesher.ROLE_STONE
	# Robe : large au pied (mousse), se resserre à la taille.
	BastideGardenMesher.tube(mb, R, P.call(0, -0.01, 0), P.call(0, 0.2, 0), 0.2 * H, 0.17 * H, MOSS.lerp(st, 0.35), 12, 0.0, st)
	BastideGardenMesher.tube(mb, R, P.call(0, 0.2, 0), P.call(0, 0.46, 0), 0.17 * H, 0.12 * H, st, 12)
	# Pans de la robe (plis verticaux) devant et derrière.
	for side in [-1.0, 1.0]:
		BastideGardenMesher.blob(mb, R, P.call(side * 0.08, 0.16, 0.05), Vector3(0.07, 0.17, 0.12) * H, st.darkened(0.05), key + 3, 4, 8, 0.25, 0.03)
	# Ceinture.
	BastideGardenMesher.tube(mb, R, P.call(0, 0.45, 0), P.call(0, 0.49, 0), 0.125 * H, 0.125 * H, st.darkened(0.2), 12)
	# Torse et armure (plastron), épaules larges.
	BastideGardenMesher.tube(mb, R, P.call(0, 0.49, 0), P.call(0, 0.7, 0), 0.12 * H, 0.15 * H, st, 12)
	BastideGardenMesher.blob(mb, R, P.call(0, 0.6, 0.035), Vector3(0.12, 0.1, 0.09) * H, st.lightened(0.04), key + 5, 4, 10, 0.2, 0.02)
	for side in [-1.0, 1.0]:
		# Épaulières.
		BastideGardenMesher.blob(mb, R, P.call(side * 0.16, 0.68, 0), Vector3(0.085, 0.06, 0.08) * H, st.darkened(0.04), key + 7, 4, 8, 0.3, 0.05)
		# Bras : de l'épaule au coude puis aux mains jointes sur le pommeau.
		BastideGardenMesher.tube(mb, R, P.call(side * 0.17, 0.66, 0), P.call(side * 0.15, 0.5, 0.06), 0.045 * H, 0.04 * H, st, 8)
		BastideGardenMesher.tube(mb, R, P.call(side * 0.15, 0.5, 0.06), P.call(side * 0.035, 0.47, 0.16), 0.04 * H, 0.035 * H, st, 8)
	# Mains (une boule) sur la garde.
	BastideGardenMesher.blob(mb, R, P.call(0, 0.47, 0.17), Vector3(0.06, 0.045, 0.05) * H, st.darkened(0.03), key + 11, 3, 8, 0.2, 0.05)
	# Grande épée, pointe plantée devant les pieds.
	var steel := st.darkened(0.1)
	BastideGardenMesher.tube(mb, R, P.call(0, 0.52, 0.17), P.call(0, 0.47, 0.17), 0.02 * H, 0.02 * H, steel, 6)
	BastideGardenMesher.tube(mb, R, P.call(-0.07, 0.445, 0.17), P.call(0.07, 0.445, 0.17), 0.015 * H, 0.015 * H, steel, 6)
	BastideGardenMesher.tube(mb, R, P.call(0, 0.44, 0.17), P.call(0, 0.0, 0.2), 0.022 * H, 0.008 * H, steel.lightened(0.08), 4)
	# Cou, tête, casque à cimier.
	BastideGardenMesher.tube(mb, R, P.call(0, 0.7, 0), P.call(0, 0.76, 0), 0.04 * H, 0.04 * H, st, 8)
	BastideGardenMesher.blob(mb, R, P.call(0, 0.81, 0.005), Vector3(0.055, 0.07, 0.06) * H, st.lightened(0.03), key + 13, 5, 10, 0.25, 0.02)
	BastideGardenMesher.blob(mb, R, P.call(0, 0.84, -0.005), Vector3(0.075, 0.045, 0.075) * H, st.darkened(0.1), key + 17, 4, 10, 0.3, 0.03)
	BastideGardenMesher.tube(mb, R, P.call(0, 0.86, 0), P.call(0, 0.95, -0.02), 0.018 * H, 0.004 * H, st.darkened(0.12), 6)
	# Couvre-nuque (shikoro) en éventail.
	BastideGardenMesher.blob(mb, R, P.call(0, 0.79, -0.035), Vector3(0.09, 0.03, 0.06) * H, st.darkened(0.12), key + 19, 3, 10, 0.3, 0.02)


## 8 coins d'un pavé orienté (0-3 dessous, 4-7 dessus).
static func _box_corners(c: Vector3, x: Vector3, f: Vector3, hx: float, hz: float, h: float) -> Array:
	var k := []
	for yy in [0.0, h]:
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			k.append(c + x * (corner.x * hx) + f * (corner.y * hz) + Vector3.UP * yy)
	return k
