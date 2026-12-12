@tool
class_name BastideDecorMesher
extends RefCounted
## Les objets de décor que le joueur pose à la main (lanternes, bancs, pots, étals,
## statues…), dessinés en triangles sur un BastideMeshBuilder. Fonctions pures.
##
## Chaque objet tient dans un seul maillage à un seul matériau (bastide_decor.gdshader) :
## le rôle d'un triangle dit sa matière (pierre, bois, tissu, papier lumineux…) et,
## pour les rôles en « _t », qu'il prend la teinte choisie par le joueur. Ces
## surfaces teintées sont dessinées en blanc : la teinte les multiplie.
## Origine au sol, au centre de l'objet ; dimensions en mètres.

const GM := preload("res://addons/bastide/core/backends/procedural/bastide_garden_mesher.gd")

# Couleurs (alpha 0 : rien ne bouge au vent sauf demande explicite).
const STONE := Color(0.56, 0.55, 0.52, 0.0)
const STONE_DARK := Color(0.4, 0.4, 0.39, 0.0)
const STONE_LIGHT := Color(0.68, 0.66, 0.62, 0.0)
const WOOD := Color(0.46, 0.32, 0.2, 0.0)
const WOOD_DARK := Color(0.27, 0.19, 0.14, 0.0)
const WOOD_LIGHT := Color(0.7, 0.55, 0.36, 0.0)
const BAMBOO := Color(0.6, 0.64, 0.3, 0.0)
const BAMBOO_DRY := Color(0.78, 0.68, 0.42, 0.0)
const STRAW := Color(0.82, 0.7, 0.42, 0.0)
const PAPER := Color(1.0, 0.86, 0.6, 0.0)
const IRON := Color(0.17, 0.16, 0.16, 0.0)
const SOIL := Color(0.25, 0.18, 0.13, 0.0)
const LEAF := Color(0.3, 0.46, 0.2, 0.0)
const LEAF_DARK := Color(0.2, 0.34, 0.17, 0.0)
const PINE := Color(0.2, 0.36, 0.22, 0.0)
const MOSS := Color(0.38, 0.5, 0.2, 0.0)
const WHITE := Color(1.0, 1.0, 1.0, 0.0)
const CREAM := Color(0.93, 0.9, 0.82, 0.0)
const TERRACOTTA := Color(0.72, 0.42, 0.28, 0.0)
const WATER := Color(0.14, 0.24, 0.26, 0.0)
const BLACK := Color(0.09, 0.08, 0.08, 0.0)


## Maillage (à valider avec commit_merged) de l'objet `kind`, variante `variant`.
static func build(kind: String, variant: int) -> BastideMeshBuilder:
	var mb := BastideMeshBuilder.new()
	var key := BastideRng.combine(absi(kind.hash()) % 1000003, variant)
	match kind:
		"lanterne_pierre": GM.lantern(mb, Vector3.ZERO, 0.0, 1.15, STONE, key)
		"lanterne_neige": _yukimi(mb, key)
		"lanterne_poteau": _post_lantern(mb)
		"lampion": _chochin(mb, key)
		"andon": _andon(mb)
		"brasero": _brazier(mb)
		"lanterne_flottante": _floating(mb)
		"banc": _bench(mb)
		"banc_pierre": _stone_bench(mb)
		"table_basse": _tea_table(mb, key)
		"tonneau": _barrel(mb)
		"tonneaux_sake": _sake(mb)
		"caisses": _crates(mb, variant, key)
		"jarre": _jar(mb, variant)
		"seau": _bucket(mb)
		"charrette": _cart(mb)
		"puits": _well(mb)
		"etal": _stall(mb, variant, key)
		"buches": _logs(mb, key)
		"panneau": _sign(mb)
		"sechoir": _drying(mb, key)
		"epouvantail": _scarecrow(mb, key)
		"parasol": _parasol(mb)
		"chat": _cat(mb, variant, key)
		"nichoir": _birdhouse(mb)
		"rocher": _rock(mb, variant, key, false)
		"rocher_mousse": _rock(mb, variant, key, true)
		"rochers": _rock_group(mb, key)
		"pas_japonais": GM.slab(mb, Vector3.ZERO, 0.36, 0.05, GM.h(key, 1) * TAU, key, STONE, 7, 1.0 + GM.h(key, 2) * 0.35)
		"bassin": _basin(mb, key)
		"shishi": _shishi(mb, key)
		"pot_fleurs": _flower_pot(mb, key)
		"pot_arbuste": _shrub_pot(mb, variant, key)
		"bonsai": _bonsai(mb, key)
		"jardiniere": _planter(mb, key)
		"pergola": _pergola(mb, key)
		"jizo": _jizo(mb, variant, key)
		"hokora": _hokora(mb)
		"cairn": _cairn(mb, key)
		"meule": _haystack(mb)
		"souche": _stump(mb, key)
		"nenuphar": _lily(mb, key)
		"nobori": _nobori(mb)
		"koinobori": _koinobori(mb)
		"tambour": _drum(mb)
		"barque": _boat(mb)
	return mb


# --- Primitives ----------------------------------------------------------------------

static func _c(col: Color, soft := 0.0) -> Color:
	return Color(col.r, col.g, col.b, soft)


## Bloc à 8 coins (0-3 un bout, 4-7 l'autre, même ordre) : faces plates, ombrées
## selon leur pente (dessus clair, dessous sombre).
static func hexa(mb: BastideMeshBuilder, role: StringName, k: Array, col: Color, soft := 0.0) -> void:
	var ctr := Vector3.ZERO
	for p: Vector3 in k:
		ctr += p
	ctr /= 8.0
	for f: Array in [[4, 5, 6, 7], [0, 3, 2, 1], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]:
		var a: Vector3 = k[f[0]]
		var b: Vector3 = k[f[1]]
		var cc: Vector3 = k[f[2]]
		var d: Vector3 = k[f[3]]
		var out := (a + b + cc + d) * 0.25 - ctr
		var up := out.normalized().y if out.length_squared() > 1e-10 else 0.0
		var s := _c(GM.tint(col, lerpf(-0.2, 0.07, up * 0.5 + 0.5)), soft)
		mb.add_quad(role, a, b, cc, d, out, s, s, s, s)


## Boîte de centre `c`, tournée de `yaw` autour de la verticale.
static func box(mb: BastideMeshBuilder, role: StringName, c: Vector3, size: Vector3, yaw: float, col: Color, soft := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	var hx := b.x * (size.x * 0.5)
	var hz := b.z * (size.z * 0.5)
	var hy := Vector3(0, size.y * 0.5, 0)
	hexa(mb, role, [c - hx - hz - hy, c + hx - hz - hy, c + hx + hz - hy, c - hx + hz - hy,
			c - hx - hz + hy, c + hx - hz + hy, c + hx + hz + hy, c - hx + hz + hy], col, soft)


## Poutre de section w × h entre deux points quelconques.
static func beam(mb: BastideMeshBuilder, role: StringName, a: Vector3, b: Vector3, w: float, h: float, col: Color, soft := 0.0) -> void:
	var ax := b - a
	if ax.length_squared() < 1e-8:
		return
	ax = ax.normalized()
	var side := ax.cross(Vector3.UP)
	side = side.normalized() if side.length_squared() > 1e-6 else Vector3.RIGHT
	var s := side * (w * 0.5)
	var u := side.cross(ax).normalized() * (h * 0.5)
	hexa(mb, role, [a - s - u, a + s - u, a + s + u, a - s + u, b - s - u, b + s - u, b + s + u, b - s + u], col, soft)


## Planche épaisse dont le dessus est le quadrilatère a-b-c-d.
static func plank(mb: BastideMeshBuilder, role: StringName, a: Vector3, b: Vector3, c: Vector3, d: Vector3, thick: float, col: Color) -> void:
	var n := (b - a).cross(d - a).normalized()
	if n.y < 0.0:
		n = -n
	var o := n * thick
	hexa(mb, role, [a - o, b - o, c - o, d - o, a, b, c, d], col)


## Petit toit à deux pans : faîtage le long de l'axe X tourné de `yaw`, égouts à la hauteur de `c`.
static func gable(mb: BastideMeshBuilder, role: StringName, c: Vector3, half_len: float, half_span: float, rise: float,
		thick: float, yaw: float, col: Color) -> void:
	var b := Basis(Vector3.UP, yaw)
	var x := b.x * half_len
	var z := b.z * half_span
	var up := Vector3(0, rise, 0)
	plank(mb, role, c - x + up, c + x + up, c + x + z, c - x + z, thick, col)
	plank(mb, role, c + x + up, c - x + up, c - x - z, c + x - z, thick, col)


## Cylindre lisse entre deux points, bouts fermés (bois de bout un peu plus clair).
static func rod(mb: BastideMeshBuilder, role: StringName, a: Vector3, b: Vector3, ra: float, rb: float, col: Color,
		segs := 6, caps := true, soft := 0.0) -> void:
	GM.tube(mb, role, a, b, ra, rb, col, segs, soft)
	if not caps or (b - a).length_squared() < 1e-10:
		return
	var ax := (b - a).normalized()
	var side := ax.cross(Vector3.FORWARD if absf(ax.z) < 0.9 else Vector3.RIGHT).normalized()
	var up := side.cross(ax)
	var cc := Color(minf(col.r * 1.12, 1.0), minf(col.g * 1.12, 1.0), minf(col.b * 1.12, 1.0), soft)
	for j in segs:
		var t0 := TAU * j / segs
		var t1 := TAU * (j + 1) / segs
		var o0 := side * cos(t0) + up * sin(t0)
		var o1 := side * cos(t1) + up * sin(t1)
		if ra > 1e-4:
			mb.add_tri(role, a, a + o0 * ra, a + o1 * ra, -ax, cc, cc, cc)
		if rb > 1e-4:
			mb.add_tri(role, b, b + o0 * rb, b + o1 * rb, ax, cc, cc, cc)


static func ball(mb: BastideMeshBuilder, role: StringName, c: Vector3, r: Vector3, col: Color, key := 0, soft := 0.0,
		rings := 5, segs := 8, dark := 0.25, bump := 0.0) -> void:
	GM.blob(mb, role, c, r, col, key, rings, segs, dark, bump, Color(0, 0, 0, 0), soft)


## Forme de révolution autour de la verticale : profil (rayon, hauteur) du bas vers le haut.
static func lathe(mb: BastideMeshBuilder, role: StringName, c: Vector3, prof: Array, segs: int, col: Color, soft := 0.0) -> void:
	var n := prof.size()
	for i in n - 1:
		var p0: Vector2 = prof[i]
		var p1: Vector2 = prof[i + 1]
		var nl := Vector2(p1.y - p0.y, p0.x - p1.x)
		nl = nl.normalized() if nl.length_squared() > 1e-10 else Vector2(1, 0)
		var k0 := 0.9 + 0.14 * float(i) / maxf(n - 1, 1.0)
		var k1 := 0.9 + 0.14 * float(i + 1) / maxf(n - 1, 1.0)
		var c0 := Color(col.r * k0, col.g * k0, col.b * k0, soft)
		var c1 := Color(col.r * k1, col.g * k1, col.b * k1, soft)
		for j in segs:
			var a0 := TAU * j / segs
			var a1 := TAU * (j + 1) / segs
			var d0 := Vector3(cos(a0), 0, sin(a0))
			var d1 := Vector3(cos(a1), 0, sin(a1))
			var n0 := Vector3(d0.x * nl.x, nl.y, d0.z * nl.x)
			var n1 := Vector3(d1.x * nl.x, nl.y, d1.z * nl.x)
			var a := c + d0 * p0.x + Vector3(0, p0.y, 0)
			var b := c + d1 * p0.x + Vector3(0, p0.y, 0)
			var cc := c + d1 * p1.x + Vector3(0, p1.y, 0)
			var d := c + d0 * p1.x + Vector3(0, p1.y, 0)
			mb.add_tri_smooth(role, a, b, cc, n0, n1, n1, c0, c0, c1)
			mb.add_tri_smooth(role, a, cc, d, n0, n1, n0, c0, c1, c1)


static func disc(mb: BastideMeshBuilder, role: StringName, c: Vector3, r: float, sides: int, col: Color, rot := 0.0, up := true) -> void:
	var cc := _c(col)
	for i in sides:
		var a0 := rot + TAU * i / sides
		var a1 := rot + TAU * (i + 1) / sides
		mb.add_tri(role, c, c + Vector3(cos(a0), 0, sin(a0)) * r, c + Vector3(cos(a1), 0, sin(a1)) * r,
				Vector3.UP if up else Vector3.DOWN, cc, cc, cc)


## Couronne plate (margelle), vue de dessus.
static func ring(mb: BastideMeshBuilder, role: StringName, c: Vector3, r0: float, r1: float, sides: int, col: Color, rot := 0.0) -> void:
	var cc := _c(col)
	for i in sides:
		var d0 := Vector3(cos(rot + TAU * i / sides), 0, sin(rot + TAU * i / sides))
		var d1 := Vector3(cos(rot + TAU * (i + 1) / sides), 0, sin(rot + TAU * (i + 1) / sides))
		mb.add_quad(role, c + d0 * r0, c + d1 * r0, c + d1 * r1, c + d0 * r1, Vector3.UP, cc, cc, cc, cc)


## Paroi cylindrique vue de l'intérieur (puits, bassin).
static func wall_in(mb: BastideMeshBuilder, role: StringName, c: Vector3, r: float, y0: float, y1: float, sides: int, col: Color, rot := 0.0) -> void:
	var cc := _c(col)
	for i in sides:
		var d0 := Vector3(cos(rot + TAU * i / sides), 0, sin(rot + TAU * i / sides))
		var d1 := Vector3(cos(rot + TAU * (i + 1) / sides), 0, sin(rot + TAU * (i + 1) / sides))
		mb.add_quad(role, c + d0 * r + Vector3(0, y0, 0), c + d1 * r + Vector3(0, y0, 0), c + d1 * r + Vector3(0, y1, 0),
				c + d0 * r + Vector3(0, y1, 0), -(d0 + d1), cc, cc, cc, cc)


## Pan de tissu a-b (haut) / d-c (bas), visible des deux côtés. `s0`, `s1` : souplesse
## au vent en haut et en bas (ou de a vers b si `along_u`) ; `alt` : rôle d'une
## colonne sur deux (rayures).
static func cloth(mb: BastideMeshBuilder, role: StringName, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color,
		nx := 2, ny := 3, s0 := 0.0, s1 := 1.0, alt := &"", along_u := false) -> void:
	for i in nx:
		var u0 := float(i) / nx
		var u1 := float(i + 1) / nx
		var r: StringName = alt if (alt != &"" and i % 2 == 1) else role
		var k := 1.0 - 0.07 * float(i % 2)
		for j in ny:
			var v0 := float(j) / ny
			var v1 := float(j + 1) / ny
			var p00 := a.lerp(b, u0).lerp(d.lerp(c, u0), v0)
			var p10 := a.lerp(b, u1).lerp(d.lerp(c, u1), v0)
			var p11 := a.lerp(b, u1).lerp(d.lerp(c, u1), v1)
			var p01 := a.lerp(b, u0).lerp(d.lerp(c, u0), v1)
			var base := Color(col.r * k, col.g * k, col.b * k, 0.0)
			var c00 := _c(base, lerpf(s0, s1, u0 if along_u else v0))
			var c10 := _c(base, lerpf(s0, s1, u1 if along_u else v0))
			var c11 := _c(base, lerpf(s0, s1, u1 if along_u else v1))
			var c01 := _c(base, lerpf(s0, s1, u0 if along_u else v1))
			var n := (p10 - p00).cross(p01 - p00).normalized()
			mb.add_tri_2s(r, p00, p10, p11, n, c00, c10, c11)
			mb.add_tri_2s(r, p00, p11, p01, n, c00, c11, c01)


## Touffe de feuilles en lanières (pots, jardinières).
static func blades(mb: BastideMeshBuilder, role: StringName, c: Vector3, size: float, col: Color, key: int, n := 8, spread := 1.0) -> void:
	for i in n:
		var a := TAU * (float(i) + GM.hs(key, i) * 0.4) / n
		var dir := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-dir.z, 0, dir.x) * size * 0.09
		var mid := c + dir * size * 0.3 * spread + Vector3(0, size * 0.6, 0)
		var tip := c + dir * size * 0.75 * spread + Vector3(0, size * (0.75 + GM.h(key, 20 + i) * 0.3), 0)
		var nrm := (mid - c).cross(side).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		var cb := Color(col.r * 0.75, col.g * 0.75, col.b * 0.75, 0.2)
		var cm := Color(col.r, col.g, col.b, 0.6)
		var ct := Color(minf(col.r * 1.12, 1.0), minf(col.g * 1.12, 1.0), minf(col.b * 1.12, 1.0), 1.0)
		mb.add_tri_2s(role, c - side, c + side, mid + side * 0.8, nrm, cb, cb, cm)
		mb.add_tri_2s(role, c - side, mid + side * 0.8, mid - side * 0.8, nrm, cb, cm, cm)
		mb.add_tri_2s(role, mid - side * 0.8, mid + side * 0.8, tip, nrm, cm, cm, ct)


## Une fleur : tige fine et cœur rond (blanc sur un rôle teinté).
static func flower(mb: BastideMeshBuilder, role: StringName, base: Vector3, h: float, col: Color, key: int, r := 0.05) -> void:
	var top := base + Vector3(GM.hs(key, 1), 0, GM.hs(key, 2)) * h * 0.25 + Vector3(0, h, 0)
	GM.tube(mb, &"foliage", base, top, 0.008, 0.006, LEAF_DARK, 3, 0.5)
	ball(mb, role, top, Vector3(r, r * 0.8, r), col, key, 1.0, 3, 6, 0.15)


## Roue à rayons dans un plan vertical, autour de l'essieu `axis` (horizontal).
static func wheel(mb: BastideMeshBuilder, c: Vector3, r: float, axis: Vector3, col: Color) -> void:
	var u := axis.cross(Vector3.UP).normalized()
	var n := 10
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		var p0 := c + (u * cos(a0) + Vector3.UP * sin(a0)) * r
		var p1 := c + (u * cos(a1) + Vector3.UP * sin(a1)) * r
		beam(mb, &"wood", p0, p1, 0.07, 0.07, col)
		if i % 2 == 0:
			beam(mb, &"wood", c, p0, 0.05, 0.045, col.lightened(0.06))
	rod(mb, &"wood", c - axis * 0.07, c + axis * 0.07, 0.08, 0.08, col.darkened(0.1), 6)


# --- Lumières ------------------------------------------------------------------------

## Lanterne des neiges (yukimi-dōrō) : basse, trois pieds, large toit.
static func _yukimi(mb: BastideMeshBuilder, key: int) -> void:
	for i in 3:
		var a := TAU * i / 3.0 + 0.3
		var d := Vector3(cos(a), 0, sin(a))
		beam(mb, &"stone", d * 0.38 + Vector3(0, -0.04, 0), d * 0.2 + Vector3(0, 0.38, 0), 0.11, 0.11, STONE)
	GM.prism(mb, &"stone", Vector3.ZERO, 0.3, 0.34, 0.36, 0.45, 6, STONE, 0.0, true, true)
	GM.prism(mb, &"paper", Vector3.ZERO, 0.2, 0.2, 0.45, 0.68, 6, PAPER, PI / 6.0, false)
	for i in 6:
		var a := TAU * i / 6.0 + PI / 6.0
		GM.prism(mb, &"stone", Vector3(cos(a), 0, sin(a)) * 0.21, 0.035, 0.035, 0.45, 0.68, 4, STONE, a)
	GM.prism(mb, &"stone", Vector3.ZERO, 0.66, 0.64, 0.65, 0.68, 6, STONE.darkened(0.12), 0.0, false, true)
	GM.prism(mb, &"stone", Vector3.ZERO, 0.64, 0.14, 0.68, 0.9, 6, STONE.darkened(0.04), 0.0, true, false)
	ball(mb, &"stone", Vector3(0, 0.96, 0), Vector3(0.08, 0.09, 0.08), STONE, key, 0.0, 4, 6, 0.1)


## Lanterne de bois et de papier sur un poteau.
static func _post_lantern(mb: BastideMeshBuilder) -> void:
	box(mb, &"stone", Vector3(0, 0.07, 0), Vector3(0.32, 0.18, 0.32), 0.0, STONE)
	box(mb, &"wood", Vector3(0, 0.98, 0), Vector3(0.12, 1.9, 0.12), 0.0, WOOD_DARK)
	box(mb, &"wood", Vector3(0, 1.93, 0), Vector3(0.44, 0.05, 0.44), 0.0, WOOD_DARK)
	box(mb, &"paper", Vector3(0, 2.15, 0), Vector3(0.3, 0.38, 0.3), 0.0, PAPER)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(mb, &"wood", Vector3(sx * 0.16, 2.15, sz * 0.16), Vector3(0.035, 0.4, 0.035), 0.0, WOOD_DARK)
	GM.prism(mb, &"wood", Vector3.ZERO, 0.4, 0.03, 2.35, 2.56, 4, WOOD_DARK.darkened(0.1), PI / 4.0, true, true)


## Lampion de papier (chōchin) pendu à une perche de bambou. Papier teinté.
static func _chochin(mb: BastideMeshBuilder, key: int) -> void:
	box(mb, &"stone", Vector3(0, 0.05, 0), Vector3(0.26, 0.12, 0.26), 0.3, STONE)
	rod(mb, &"wood", Vector3(0, 0.05, 0), Vector3(0, 2.15, 0), 0.035, 0.028, BAMBOO, 6)
	rod(mb, &"wood", Vector3(-0.08, 2.02, 0), Vector3(0.5, 2.1, 0), 0.02, 0.016, BAMBOO, 5)
	rod(mb, &"wood", Vector3(0.44, 2.09, 0), Vector3(0.44, 1.93, 0), 0.006, 0.006, BLACK, 4, false)
	ball(mb, &"paper_t", Vector3(0.44, 1.7, 0), Vector3(0.18, 0.23, 0.18), WHITE, key, 0.0, 6, 10, 0.12)
	GM.prism(mb, &"paint", Vector3(0.44, 0, 0), 0.09, 0.09, 1.9, 1.94, 8, BLACK, 0.0, true, true)
	GM.prism(mb, &"paint", Vector3(0.44, 0, 0), 0.09, 0.09, 1.46, 1.5, 8, BLACK, 0.0, true, true)


## Lanterne de papier posée au sol (andon).
static func _andon(mb: BastideMeshBuilder) -> void:
	box(mb, &"paper", Vector3(0, 0.37, 0), Vector3(0.26, 0.46, 0.26), 0.0, PAPER)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(mb, &"wood", Vector3(sx * 0.14, 0.33, sz * 0.14), Vector3(0.03, 0.66, 0.03), 0.0, WOOD_DARK)
	box(mb, &"wood", Vector3(0, 0.61, 0), Vector3(0.32, 0.03, 0.32), 0.0, WOOD_DARK)
	box(mb, &"wood", Vector3(0, 0.13, 0), Vector3(0.32, 0.03, 0.32), 0.0, WOOD_DARK)
	beam(mb, &"wood", Vector3(-0.14, 0.72, 0), Vector3(0.14, 0.72, 0), 0.025, 0.025, WOOD_DARK)
	for sx: float in [-1.0, 1.0]:
		box(mb, &"wood", Vector3(sx * 0.14, 0.67, 0), Vector3(0.025, 0.1, 0.025), 0.0, WOOD_DARK)


## Brasero : panier de fer sur trois pieds, bûches et flammes.
static func _brazier(mb: BastideMeshBuilder) -> void:
	for i in 3:
		var a := TAU * i / 3.0
		var d := Vector3(cos(a), 0, sin(a))
		beam(mb, &"metal", d * 0.36, d * 0.17 + Vector3(0, 0.56, 0), 0.035, 0.035, IRON)
	GM.prism(mb, &"metal", Vector3.ZERO, 0.17, 0.34, 0.5, 0.7, 8, IRON, 0.0, false, true)
	wall_in(mb, &"metal", Vector3.ZERO, 0.33, 0.56, 0.7, 8, IRON.darkened(0.3))
	disc(mb, &"stone", Vector3(0, 0.6, 0), 0.3, 8, Color(0.1, 0.09, 0.09))
	for i in 3:
		var a := TAU * i / 3.0 + 0.5
		var d := Vector3(cos(a), 0, sin(a))
		rod(mb, &"wood", d * 0.24 + Vector3(0, 0.62, 0), -d * 0.16 + Vector3(0, 0.74, 0), 0.04, 0.04, WOOD_DARK, 5)
	GM.prism(mb, &"flame", Vector3.ZERO, 0.15, 0.0, 0.68, 1.05, 5, Color(1.0, 0.5, 0.12, 1.0), 0.0, false)
	GM.prism(mb, &"flame", Vector3(0.03, 0, 0.02), 0.08, 0.0, 0.7, 0.92, 4, Color(1.0, 0.86, 0.42, 1.0), 0.6, false)


## Lanterne flottante (tōrō nagashi) : papier teinté sur un petit radeau.
static func _floating(mb: BastideMeshBuilder) -> void:
	box(mb, &"wood", Vector3(0, 0.02, 0), Vector3(0.36, 0.05, 0.36), 0.0, WOOD_LIGHT)
	box(mb, &"paper_t", Vector3(0, 0.19, 0), Vector3(0.24, 0.28, 0.24), 0.0, WHITE)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(mb, &"wood", Vector3(sx * 0.125, 0.19, sz * 0.125), Vector3(0.02, 0.3, 0.02), 0.0, WOOD_LIGHT)


# --- Mobilier ------------------------------------------------------------------------

static func _bench(mb: BastideMeshBuilder) -> void:
	box(mb, &"wood", Vector3(0, 0.43, 0), Vector3(1.5, 0.06, 0.4), 0.0, WOOD)
	for sx: float in [-1.0, 1.0]:
		box(mb, &"wood", Vector3(sx * 0.58, 0.2, 0), Vector3(0.06, 0.4, 0.34), 0.0, WOOD.darkened(0.08))
	box(mb, &"wood", Vector3(0, 0.22, 0), Vector3(1.1, 0.06, 0.05), 0.0, WOOD.darkened(0.12))


static func _stone_bench(mb: BastideMeshBuilder) -> void:
	box(mb, &"stone", Vector3(0, 0.4, 0), Vector3(1.5, 0.14, 0.48), 0.0, STONE_LIGHT)
	for sx: float in [-1.0, 1.0]:
		box(mb, &"stone", Vector3(sx * 0.5, 0.165, 0), Vector3(0.24, 0.33, 0.4), 0.0, STONE)


## Table basse ronde, deux coussins teintés, théière en fonte et tasses.
static func _tea_table(mb: BastideMeshBuilder, key: int) -> void:
	GM.prism(mb, &"wood", Vector3.ZERO, 0.5, 0.5, 0.29, 0.34, 12, WOOD_DARK, 0.0, true, true)
	for i in 4:
		var a := PI / 4.0 + TAU * i / 4.0
		box(mb, &"wood", Vector3(cos(a) * 0.36, 0.145, sin(a) * 0.36), Vector3(0.06, 0.29, 0.06), a, WOOD_DARK)
	for i in 2:
		var a := PI * i + 0.3
		box(mb, &"cloth_t", Vector3(cos(a) * 0.88, 0.045, sin(a) * 0.88), Vector3(0.46, 0.09, 0.46), a + 0.2, WHITE)
	ball(mb, &"metal", Vector3(0.08, 0.41, -0.04), Vector3(0.085, 0.07, 0.085), IRON, key, 0.0, 4, 8, 0.2)
	beam(mb, &"metal", Vector3(0.15, 0.42, -0.04), Vector3(0.22, 0.46, -0.04), 0.02, 0.02, IRON)
	for i in 2:
		GM.prism(mb, &"paint", Vector3(-0.16 + i * 0.1, 0, 0.14 - i * 0.22), 0.028, 0.036, 0.34, 0.39, 6, CREAM)


static func _barrel(mb: BastideMeshBuilder) -> void:
	GM.prism(mb, &"wood", Vector3.ZERO, 0.26, 0.32, 0.0, 0.37, 12, WOOD, 0.0, false)
	GM.prism(mb, &"wood", Vector3.ZERO, 0.32, 0.26, 0.37, 0.74, 12, WOOD, 0.0, true)
	for y: float in [0.09, 0.6]:
		GM.prism(mb, &"wood", Vector3.ZERO, 0.288, 0.288, y, y + 0.05, 12, BAMBOO_DRY.darkened(0.25), 0.0, false)
	GM.prism(mb, &"wood", Vector3.ZERO, 0.328, 0.328, 0.345, 0.395, 12, BAMBOO_DRY.darkened(0.25), 0.0, false)


## Tonneaux de saké habillés de paille (komodaru), bandeau teinté.
static func _sake(mb: BastideMeshBuilder) -> void:
	for p: Vector3 in [Vector3(-0.33, 0, 0), Vector3(0.33, 0, 0), Vector3(0, 0.57, 0)]:
		GM.prism(mb, &"cloth", p, 0.31, 0.31, 0.0, 0.56, 10, CREAM.darkened(0.06), 0.0, true)
		GM.prism(mb, &"paint_t", p, 0.316, 0.316, 0.2, 0.38, 10, WHITE, 0.0, false)
		for y: float in [0.07, 0.47]:
			GM.prism(mb, &"cloth", p, 0.322, 0.322, y, y + 0.03, 10, STRAW.darkened(0.15), 0.0, false)


## Caisses empilées ; une variante sur trois déborde de fruits.
static func _crates(mb: BastideMeshBuilder, v: int, key: int) -> void:
	box(mb, &"wood", Vector3(-0.28, 0.24, 0), Vector3(0.52, 0.48, 0.5), 0.12, WOOD_LIGHT)
	box(mb, &"wood", Vector3(0.3, 0.2, 0.05), Vector3(0.48, 0.4, 0.46), -0.2, WOOD_LIGHT.darkened(0.1))
	box(mb, &"wood", Vector3(-0.05, 0.66, 0.02), Vector3(0.46, 0.36, 0.44), 0.4, WOOD_LIGHT.lightened(0.05))
	if posmod(v, 3) == 1:
		var cols := [Color(0.95, 0.55, 0.12), Color(0.85, 0.2, 0.15), Color(0.6, 0.72, 0.25)]
		for i in 7:
			var c: Color = cols[i % 3]
			ball(mb, &"paint", Vector3(-0.05 + GM.hs(key, i) * 0.15, 0.87, 0.02 + GM.hs(key, 9 + i) * 0.14),
					Vector3(0.06, 0.055, 0.06), c, key + i, 0.0, 3, 6, 0.2)
	elif posmod(v, 3) == 2:
		rod(mb, &"cloth", Vector3(-0.3, 0.92, -0.05), Vector3(0.2, 0.92, 0.1), 0.2, 0.2, STRAW, 7)


## Jarre de céramique émaillée (teinte = émail). Trois formes.
static func _jar(mb: BastideMeshBuilder, v: int) -> void:
	var profs := [
		[Vector2(0.15, 0), Vector2(0.3, 0.28), Vector2(0.3, 0.52), Vector2(0.17, 0.72), Vector2(0.15, 0.78), Vector2(0.19, 0.84)],
		[Vector2(0.2, 0), Vector2(0.36, 0.2), Vector2(0.36, 0.38), Vector2(0.24, 0.5), Vector2(0.27, 0.56)],
		[Vector2(0.1, 0), Vector2(0.17, 0.3), Vector2(0.14, 0.62), Vector2(0.07, 0.86), Vector2(0.1, 0.95)],
	]
	var p: Array = profs[posmod(v, 3)]
	lathe(mb, &"paint_t", Vector3.ZERO, p, 12, WHITE)
	var top: Vector2 = p[p.size() - 1]
	disc(mb, &"paint", Vector3(0, top.y - 0.03, 0), top.x * 0.92, 12, BLACK)


## Seau de bois et sa louche de bambou.
static func _bucket(mb: BastideMeshBuilder) -> void:
	lathe(mb, &"wood", Vector3.ZERO, [Vector2(0.15, 0), Vector2(0.18, 0.3)], 10, WOOD_LIGHT)
	wall_in(mb, &"wood", Vector3.ZERO, 0.17, 0.2, 0.3, 10, WOOD_LIGHT.darkened(0.25))
	disc(mb, &"water", Vector3(0, 0.24, 0), 0.17, 10, WATER)
	for y: float in [0.05, 0.22]:
		GM.prism(mb, &"wood", Vector3.ZERO, 0.178, 0.178, y, y + 0.03, 10, BAMBOO_DRY.darkened(0.25), 0.0, false)
	for sx: float in [-1.0, 1.0]:
		box(mb, &"wood", Vector3(sx * 0.165, 0.36, 0), Vector3(0.03, 0.16, 0.05), 0.0, WOOD_LIGHT)
	beam(mb, &"wood", Vector3(-0.165, 0.43, 0), Vector3(0.165, 0.43, 0), 0.03, 0.03, WOOD_LIGHT)
	rod(mb, &"wood", Vector3(-0.32, 0.33, 0.12), Vector3(0.24, 0.31, -0.07), 0.009, 0.009, BAMBOO_DRY, 4)
	GM.prism(mb, &"wood", Vector3(0.26, 0, -0.08), 0.04, 0.04, 0.27, 0.33, 6, BAMBOO_DRY)


## Charrette à bras : plateau, deux grandes roues, brancards, deux ballots.
static func _cart(mb: BastideMeshBuilder) -> void:
	var bed := 0.62
	box(mb, &"wood", Vector3(0, bed, 0), Vector3(1.0, 0.07, 1.7), 0.0, WOOD)
	for sx: float in [-1.0, 1.0]:
		box(mb, &"wood", Vector3(sx * 0.47, bed + 0.15, 0), Vector3(0.05, 0.22, 1.7), 0.0, WOOD.darkened(0.1))
		wheel(mb, Vector3(sx * 0.62, 0.5, 0.1), 0.5, Vector3(sx, 0, 0), WOOD_DARK)
		beam(mb, &"wood", Vector3(sx * 0.4, bed, -0.85), Vector3(sx * 0.4, bed + 0.12, -1.9), 0.06, 0.06, WOOD)
	rod(mb, &"wood", Vector3(-0.62, 0.5, 0.1), Vector3(0.62, 0.5, 0.1), 0.04, 0.04, WOOD_DARK, 5, false)
	beam(mb, &"wood", Vector3(-0.44, bed + 0.12, -1.86), Vector3(0.44, bed + 0.12, -1.86), 0.05, 0.05, WOOD)
	box(mb, &"wood", Vector3(0, 0.3, -0.72), Vector3(0.07, 0.6, 0.07), 0.0, WOOD_DARK)
	rod(mb, &"cloth", Vector3(-0.3, bed + 0.27, 0.45), Vector3(0.3, bed + 0.27, 0.45), 0.22, 0.22, STRAW, 8)
	rod(mb, &"cloth", Vector3(-0.3, bed + 0.27, -0.05), Vector3(0.3, bed + 0.27, -0.05), 0.22, 0.22, STRAW.darkened(0.06), 8)


## Puits : margelle de pierre, portique, petit toit, poulie et seau.
static func _well(mb: BastideMeshBuilder) -> void:
	var rot := PI / 8.0
	GM.prism(mb, &"stone", Vector3.ZERO, 0.8, 0.76, 0.0, 0.72, 8, STONE, rot, false)
	ring(mb, &"stone", Vector3(0, 0.72, 0), 0.52, 0.76, 8, STONE_LIGHT, rot)
	wall_in(mb, &"stone", Vector3.ZERO, 0.52, 0.4, 0.72, 8, STONE_DARK, rot)
	disc(mb, &"water", Vector3(0, 0.42, 0), 0.52, 8, WATER, rot)
	for sx: float in [-1.0, 1.0]:
		box(mb, &"wood", Vector3(sx * 0.92, 1.15, 0), Vector3(0.13, 2.3, 0.13), 0.0, WOOD_DARK)
	beam(mb, &"wood", Vector3(-1.02, 2.2, 0), Vector3(1.02, 2.2, 0), 0.1, 0.12, WOOD_DARK)
	gable(mb, &"wood", Vector3(0, 2.3, 0), 1.3, 0.78, 0.42, 0.05, 0.0, WOOD)
	rod(mb, &"wood", Vector3(0, 2.06, -0.05), Vector3(0, 2.06, 0.05), 0.09, 0.09, WOOD_LIGHT, 8)
	rod(mb, &"cloth", Vector3(0, 1.98, 0), Vector3(0, 1.12, 0), 0.012, 0.012, STRAW, 4, false)
	lathe(mb, &"wood", Vector3(0, 0.86, 0), [Vector2(0.11, 0), Vector2(0.14, 0.26)], 8, WOOD_LIGHT)
	disc(mb, &"wood", Vector3(0, 0.87, 0), 0.11, 8, WOOD_LIGHT.darkened(0.2), 0.0, false)
	disc(mb, &"water", Vector3(0, 1.08, 0), 0.135, 8, WATER)


## Étal de marché : comptoir, auvent rayé teinté, marchandises (fruits, poteries, tissus).
static func _stall(mb: BastideMeshBuilder, v: int, key: int) -> void:
	for sx: float in [-1.0, 1.0]:
		box(mb, &"wood", Vector3(sx * 1.12, 1.18, -0.5), Vector3(0.08, 2.36, 0.08), 0.0, WOOD)
		box(mb, &"wood", Vector3(sx * 1.12, 1.0, 0.5), Vector3(0.08, 2.0, 0.08), 0.0, WOOD)
		beam(mb, &"wood", Vector3(sx * 1.12, 2.36, -0.5), Vector3(sx * 1.12, 2.0, 0.5), 0.06, 0.06, WOOD)
	box(mb, &"wood", Vector3(0, 0.82, 0.05), Vector3(2.3, 0.06, 0.95), 0.0, WOOD_LIGHT)
	box(mb, &"wood", Vector3(0, 0.4, -0.38), Vector3(2.2, 0.8, 0.05), 0.0, WOOD.darkened(0.1))
	cloth(mb, &"cloth_t", Vector3(-1.15, 0.8, 0.54), Vector3(1.15, 0.8, 0.54), Vector3(1.15, 0.12, 0.54), Vector3(-1.15, 0.12, 0.54),
			WHITE, 6, 2, 0.0, 0.25)
	cloth(mb, &"cloth_t", Vector3(-1.3, 2.44, -0.72), Vector3(1.3, 2.44, -0.72), Vector3(1.3, 1.98, 0.86), Vector3(-1.3, 1.98, 0.86),
			WHITE, 8, 2, 0.0, 0.1, &"cloth")
	cloth(mb, &"cloth_t", Vector3(-1.3, 1.98, 0.86), Vector3(1.3, 1.98, 0.86), Vector3(1.3, 1.76, 0.88), Vector3(-1.3, 1.76, 0.88),
			WHITE, 8, 1, 0.1, 1.0, &"cloth")
	match posmod(v, 3):
		0:
			var cols := [Color(0.95, 0.55, 0.12), Color(0.85, 0.2, 0.15), Color(0.6, 0.72, 0.25)]
			for i in 3:
				var cx := -0.75 + i * 0.75
				box(mb, &"wood", Vector3(cx, 0.9, 0.1), Vector3(0.56, 0.1, 0.5), 0.0, WOOD)
				for j in 8:
					ball(mb, &"paint", Vector3(cx - 0.18 + (j % 4) * 0.12, 0.99, 0.0 + (j / 4) * 0.18 + GM.hs(key, i * 8 + j) * 0.02),
							Vector3(0.06, 0.055, 0.06), cols[i], key + i * 8 + j, 0.0, 3, 5, 0.2)
		1:
			var glaze := [Color(0.2, 0.33, 0.6), Color(0.56, 0.72, 0.62), Color(0.72, 0.42, 0.28), Color(0.92, 0.9, 0.85)]
			for i in 5:
				var c: Color = glaze[i % 4]
				var s := 0.75 + GM.h(key, i) * 0.5
				lathe(mb, &"paint", Vector3(-0.85 + i * 0.42, 0.85, 0.05 + GM.hs(key, 9 + i) * 0.15),
						[Vector2(0.07 * s, 0), Vector2(0.13 * s, 0.12 * s), Vector2(0.11 * s, 0.26 * s), Vector2(0.07 * s, 0.3 * s)], 8, _c(c))
		2:
			var dyes := [Color(0.17, 0.24, 0.42), Color(0.72, 0.18, 0.14), Color(0.84, 0.63, 0.2), Color(0.42, 0.55, 0.36), Color(0.93, 0.9, 0.82)]
			for i in 5:
				var c: Color = dyes[i]
				rod(mb, &"cloth", Vector3(-0.9 + i * 0.3, 0.93, -0.25), Vector3(-0.9 + i * 0.3, 0.93, 0.35), 0.075, 0.075, c, 7)
			for i in 3:
				var c: Color = dyes[(i + 2) % 5]
				box(mb, &"cloth", Vector3(0.75, 0.88 + i * 0.06, 0.1), Vector3(0.42, 0.06, 0.34), 0.1 * i, c)


## Bûcher : bûches rangées sous un petit toit de planches.
static func _logs(mb: BastideMeshBuilder, key: int) -> void:
	for sx: float in [-1.0, 1.0]:
		box(mb, &"wood", Vector3(sx * 0.8, 0.55, 0), Vector3(0.07, 1.1, 0.07), 0.0, WOOD_DARK)
	box(mb, &"wood", Vector3(0, 0.04, 0), Vector3(1.66, 0.06, 0.5), 0.0, WOOD_DARK)
	for row in 4:
		var n := 6 - (row % 2)
		for i in n:
			var x := (float(i) - (n - 1) * 0.5) * 0.24 + GM.hs(key, row * 9 + i) * 0.015
			var r := 0.105 + GM.hs(key, 50 + row * 9 + i) * 0.012
			var y := 0.18 + row * 0.2
			rod(mb, &"wood", Vector3(x, y, -0.28), Vector3(x, y, 0.28), r, r, WOOD.lerp(WOOD_DARK, GM.h(key, 90 + row * 9 + i) * 0.6), 5)
	gable(mb, &"wood", Vector3(0, 1.08, 0), 0.98, 0.44, 0.16, 0.04, 0.0, WOOD.darkened(0.15))


## Panneau d'affichage de village, sous son petit toit.
static func _sign(mb: BastideMeshBuilder) -> void:
	for sx: float in [-1.0, 1.0]:
		box(mb, &"wood", Vector3(sx * 0.5, 0.85, 0), Vector3(0.09, 1.7, 0.09), 0.0, WOOD_DARK)
	box(mb, &"wood", Vector3(0, 1.2, 0), Vector3(1.0, 0.6, 0.04), 0.0, WOOD_LIGHT)
	for i in 5:
		box(mb, &"paint", Vector3(-0.3 + i * 0.15, 1.24 - (i % 3) * 0.04, 0.023), Vector3(0.035, 0.4 - (i % 3) * 0.08, 0.004), 0.0, BLACK)
	gable(mb, &"wood", Vector3(0, 1.66, 0), 0.74, 0.22, 0.12, 0.035, 0.0, WOOD_DARK)


## Séchoir : perches de bambou et linge qui bat au vent (un pan sur deux teinté).
static func _drying(mb: BastideMeshBuilder, key: int) -> void:
	for sx: float in [-1.0, 1.0]:
		rod(mb, &"wood", Vector3(sx * 1.2, 0, -0.25), Vector3(sx * 1.15, 1.76, 0.0), 0.03, 0.025, BAMBOO_DRY, 5, false)
		rod(mb, &"wood", Vector3(sx * 1.2, 0, 0.25), Vector3(sx * 1.15, 1.76, 0.0), 0.03, 0.025, BAMBOO_DRY, 5, false)
	rod(mb, &"wood", Vector3(-1.35, 1.7, 0), Vector3(1.35, 1.7, 0), 0.025, 0.025, BAMBOO, 5)
	var x := -1.02
	for i in 4:
		var w := 0.4 + GM.h(key, i) * 0.14
		var length := 0.7 + GM.h(key, 10 + i) * 0.45
		var tinted := i % 2 == 0
		cloth(mb, &"cloth_t" if tinted else &"cloth", Vector3(x, 1.69, 0), Vector3(x + w, 1.69, 0),
				Vector3(x + w, 1.69 - length, 0.02), Vector3(x, 1.69 - length, 0.02), WHITE if tinted else CREAM, 2, 3, 0.0, 1.0)
		x += w + 0.1


## Épouvantail au chapeau de paille, kimono teinté.
static func _scarecrow(mb: BastideMeshBuilder, key: int) -> void:
	box(mb, &"wood", Vector3(0, 0.95, 0), Vector3(0.07, 1.9, 0.07), 0.0, WOOD)
	beam(mb, &"wood", Vector3(-0.78, 1.46, 0), Vector3(0.78, 1.46, 0), 0.05, 0.05, WOOD)
	ball(mb, &"cloth", Vector3(0, 1.72, 0), Vector3(0.15, 0.17, 0.15), CREAM, key, 0.0, 4, 8, 0.2)
	GM.prism(mb, &"cloth", Vector3.ZERO, 0.42, 0.03, 1.8, 2.02, 10, STRAW, 0.0, true, true)
	for sz: float in [-1.0, 1.0]:
		cloth(mb, &"cloth_t", Vector3(-0.2, 1.5, sz * 0.05), Vector3(0.2, 1.5, sz * 0.05), Vector3(0.27, 0.7, sz * 0.07),
				Vector3(-0.27, 0.7, sz * 0.07), WHITE, 2, 3, 0.0, 0.7)
	for sx: float in [-1.0, 1.0]:
		cloth(mb, &"cloth_t", Vector3(sx * 0.2, 1.5, 0.0), Vector3(sx * 0.78, 1.5, 0.0), Vector3(sx * 0.78, 1.02, 0.0),
				Vector3(sx * 0.2, 1.14, 0.0), WHITE, 2, 2, 0.0, 0.9)


## Grande ombrelle de thé (teintée) et son banc couvert de feutre.
static func _parasol(mb: BastideMeshBuilder) -> void:
	rod(mb, &"wood", Vector3.ZERO, Vector3(0, 2.5, 0), 0.035, 0.03, WOOD_DARK, 6, false)
	GM.prism(mb, &"cloth_t", Vector3.ZERO, 1.38, 0.05, 2.06, 2.44, 16, WHITE, 0.0, true, false)
	for i in 16:
		var d0 := Vector3(cos(TAU * i / 16.0), 0, sin(TAU * i / 16.0))
		var d1 := Vector3(cos(TAU * (i + 1) / 16.0), 0, sin(TAU * (i + 1) / 16.0))
		var cc := Color(0.62, 0.62, 0.62, 0.0)
		mb.add_tri(&"cloth_t", Vector3(0, 2.42, 0), d0 * 1.38 + Vector3(0, 2.06, 0), d1 * 1.38 + Vector3(0, 2.06, 0), Vector3.DOWN, cc, cc, cc)
		if i % 2 == 0:
			beam(mb, &"wood", Vector3(0, 2.4, 0), d0 * 1.36 + Vector3(0, 2.045, 0), 0.02, 0.02, BAMBOO_DRY)
	box(mb, &"wood", Vector3(0, 0.36, 1.0), Vector3(1.6, 0.06, 0.6), 0.0, WOOD)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(mb, &"wood", Vector3(sx * 0.7, 0.17, 1.0 + sz * 0.22), Vector3(0.06, 0.34, 0.06), 0.0, WOOD_DARK)
	box(mb, &"cloth_t", Vector3(0, 0.4, 1.0), Vector3(1.5, 0.025, 0.62), 0.0, WHITE)


## Chat (pelage teinté) : couché en boule, ou assis.
static func _cat(mb: BastideMeshBuilder, v: int, key: int) -> void:
	var head := Vector3(0.17, 0.13, 0.03)
	if posmod(v, 2) == 0:
		ball(mb, &"cloth_t", Vector3(0, 0.1, 0), Vector3(0.2, 0.11, 0.14), WHITE, key, 0.0, 5, 8, 0.2)
		rod(mb, &"cloth_t", Vector3(-0.17, 0.05, 0.04), Vector3(-0.02, 0.04, 0.17), 0.028, 0.02, WHITE, 5)
	else:
		head = Vector3(0.03, 0.37, 0)
		ball(mb, &"cloth_t", Vector3(0, 0.16, 0), Vector3(0.11, 0.17, 0.12), WHITE, key, 0.0, 5, 8, 0.2)
		rod(mb, &"cloth_t", Vector3(-0.08, 0.03, 0.0), Vector3(0.03, 0.03, 0.15), 0.026, 0.018, WHITE, 5)
	ball(mb, &"cloth_t", head, Vector3(0.078, 0.07, 0.078), WHITE, key + 1, 0.0, 4, 8, 0.15)
	for sz: float in [-1.0, 1.0]:
		GM.prism(mb, &"cloth_t", head + Vector3(0.0, 0, sz * 0.045), 0.028, 0.0, 0.045, 0.11, 3, WHITE, 0.4, false)
	ball(mb, &"paint", head + Vector3(0.075, -0.005, 0), Vector3(0.012, 0.01, 0.014), Color(0.85, 0.5, 0.5), key, 0.0, 2, 4, 0.0)


## Nichoir peint (teinté) sur son poteau.
static func _birdhouse(mb: BastideMeshBuilder) -> void:
	box(mb, &"wood", Vector3(0, 0.9, 0), Vector3(0.07, 1.8, 0.07), 0.0, WOOD)
	box(mb, &"wood", Vector3(0, 1.8, 0), Vector3(0.32, 0.03, 0.3), 0.0, WOOD)
	box(mb, &"paint_t", Vector3(0, 1.94, 0), Vector3(0.26, 0.26, 0.24), 0.0, WHITE)
	gable(mb, &"wood", Vector3(0, 2.05, 0), 0.19, 0.2, 0.15, 0.025, PI * 0.5, WOOD_DARK)
	for sz: float in [-1.0, 1.0]:
		mb.add_tri(&"paint_t", Vector3(-0.13, 2.07, sz * 0.12), Vector3(0.13, 2.07, sz * 0.12), Vector3(0, 2.2, sz * 0.12),
				Vector3(0, 0, sz), WHITE, WHITE, WHITE)
	box(mb, &"paint", Vector3(0, 1.96, 0.122), Vector3(0.07, 0.07, 0.004), 0.0, BLACK)
	rod(mb, &"wood", Vector3(0, 1.87, 0.12), Vector3(0, 1.87, 0.2), 0.008, 0.008, WOOD_LIGHT, 4)


# --- Jardin --------------------------------------------------------------------------

static func _rock(mb: BastideMeshBuilder, v: int, key: int, moss: bool) -> void:
	var sizes := [Vector3(0.6, 0.5, 0.5), Vector3(0.95, 0.55, 0.7), Vector3(0.42, 0.85, 0.4)]
	var s: Vector3 = sizes[posmod(v, 3)]
	GM.rock(mb, Vector3.ZERO, s, key, STONE.lerp(STONE_DARK, GM.h(key, 3) * 0.6), 4, 7, 0.35)
	if moss:
		for i in 4:
			var a := TAU * GM.h(key, 20 + i)
			var d := GM.h(key, 30 + i) * 0.45
			var r := s.x * (0.3 + GM.h(key, 40 + i) * 0.2)
			ball(mb, &"foliage", Vector3(cos(a) * d * s.x, s.y * (0.62 - d * 0.25), sin(a) * d * s.z), Vector3(r, r * 0.3, r),
					MOSS.lerp(LEAF, GM.h(key, 50 + i) * 0.5), key + i, 0.0, 3, 6, 0.2, 0.15)


## Trois pierres dressées (san-zon) et une touffe à leur pied.
static func _rock_group(mb: BastideMeshBuilder, key: int) -> void:
	GM.rock(mb, Vector3(0, 0, -0.15), Vector3(0.5, 1.15, 0.45), key, STONE, 4, 7, 0.3)
	GM.rock(mb, Vector3(-0.7, 0, 0.2), Vector3(0.45, 0.6, 0.4), key + 5, STONE.lerp(STONE_DARK, 0.4), 4, 7, 0.35)
	GM.rock(mb, Vector3(0.72, 0, 0.3), Vector3(0.6, 0.32, 0.45), key + 9, STONE_LIGHT, 4, 7, 0.35)
	blades(mb, &"foliage", Vector3(0.25, 0, 0.5), 0.4, LEAF, key, 9)
	ball(mb, &"foliage", Vector3(-0.2, 0.05, 0.45), Vector3(0.3, 0.1, 0.25), MOSS, key, 0.0, 3, 7, 0.2, 0.15)


## Bassin de pierre (tsukubai), son tuyau de bambou, sa louche, des galets.
static func _basin(mb: BastideMeshBuilder, key: int) -> void:
	lathe(mb, &"stone", Vector3.ZERO, [Vector2(0.3, 0.0), Vector2(0.4, 0.14), Vector2(0.4, 0.36), Vector2(0.34, 0.42)], 9, STONE)
	ring(mb, &"stone", Vector3(0, 0.42, 0), 0.24, 0.34, 9, STONE_LIGHT)
	wall_in(mb, &"stone", Vector3.ZERO, 0.24, 0.34, 0.42, 9, STONE_DARK)
	disc(mb, &"water", Vector3(0, 0.37, 0), 0.24, 9, WATER)
	rod(mb, &"wood", Vector3(-0.52, 0, -0.1), Vector3(-0.52, 0.76, -0.1), 0.035, 0.035, BAMBOO, 6)
	rod(mb, &"wood", Vector3(-0.56, 0.69, -0.1), Vector3(-0.12, 0.6, -0.02), 0.022, 0.022, BAMBOO, 5)
	rod(mb, &"wood", Vector3(0.05, 0.44, 0.3), Vector3(0.44, 0.45, -0.1), 0.008, 0.008, BAMBOO_DRY, 4)
	GM.prism(mb, &"wood", Vector3(0.05, 0, 0.3), 0.04, 0.04, 0.4, 0.47, 6, BAMBOO_DRY)
	for i in 6:
		var a := TAU * (float(i) + GM.h(key, i)) / 6.0
		var s := 0.8 + GM.h(key, 10 + i) * 0.6
		GM.rock(mb, Vector3(cos(a) * 0.62, 0, sin(a) * 0.62), Vector3(0.11, 0.08, 0.09) * s, key + i, STONE_DARK.lerp(STONE, GM.h(key, 20 + i)), 3, 5, 0.3)


## Fontaine à bascule (shishi-odoshi).
static func _shishi(mb: BastideMeshBuilder, key: int) -> void:
	for sz: float in [-1.0, 1.0]:
		rod(mb, &"wood", Vector3(0, 0, sz * 0.09), Vector3(0, 0.64, sz * 0.09), 0.025, 0.025, BAMBOO, 5)
	rod(mb, &"wood", Vector3(0, 0.5, -0.12), Vector3(0, 0.5, 0.12), 0.012, 0.012, WOOD_DARK, 4)
	rod(mb, &"wood", Vector3(-0.42, 0.33, 0), Vector3(0.38, 0.63, 0), 0.04, 0.04, BAMBOO, 6)
	GM.rock(mb, Vector3(-0.5, 0, 0), Vector3(0.22, 0.2, 0.2), key, STONE, 3, 6, 0.3)
	rod(mb, &"wood", Vector3(0.78, 0, 0), Vector3(0.78, 0.98, 0), 0.03, 0.03, BAMBOO, 5)
	rod(mb, &"wood", Vector3(0.82, 0.9, 0), Vector3(0.44, 0.82, 0), 0.018, 0.018, BAMBOO, 5)
	for i in 5:
		var a := TAU * GM.h(key, i)
		GM.rock(mb, Vector3(-0.1 + cos(a) * 0.35, 0, sin(a) * 0.4), Vector3(0.1, 0.07, 0.09), key + i, STONE_DARK, 3, 5, 0.3)


## Pot de terre cuite et ses fleurs (teinte = fleurs).
static func _flower_pot(mb: BastideMeshBuilder, key: int) -> void:
	lathe(mb, &"paint", Vector3.ZERO, [Vector2(0.12, 0), Vector2(0.18, 0.24), Vector2(0.2, 0.25), Vector2(0.2, 0.29)], 10, TERRACOTTA)
	disc(mb, &"stone", Vector3(0, 0.26, 0), 0.19, 10, SOIL)
	blades(mb, &"foliage", Vector3(0, 0.26, 0), 0.3, LEAF, key, 7)
	for i in 6:
		var a := TAU * (float(i) + GM.h(key, i) * 0.5) / 6.0
		flower(mb, &"foliage_t", Vector3(cos(a) * 0.08, 0.26, sin(a) * 0.08), 0.2 + GM.h(key, 10 + i) * 0.14, WHITE, key + i, 0.045)


## Grand pot émaillé (teinté) : boule taillée, petit érable ou bambou nain.
static func _shrub_pot(mb: BastideMeshBuilder, v: int, key: int) -> void:
	lathe(mb, &"paint_t", Vector3.ZERO, [Vector2(0.2, 0), Vector2(0.3, 0.3), Vector2(0.27, 0.42), Vector2(0.3, 0.46)], 12, WHITE)
	disc(mb, &"stone", Vector3(0, 0.43, 0), 0.27, 12, SOIL)
	match posmod(v, 3):
		0:
			ball(mb, &"foliage", Vector3(0, 0.8, 0), Vector3(0.37, 0.35, 0.37), LEAF, key, 0.3, 5, 9, 0.35, 0.08)
		1:
			rod(mb, &"wood", Vector3(0, 0.42, 0), Vector3(0.05, 0.98, 0), 0.03, 0.02, WOOD_DARK, 5, false)
			for i in 4:
				var a := TAU * i / 4.0 + 0.4
				ball(mb, &"foliage", Vector3(0.05 + cos(a) * 0.2, 1.05 + (i % 2) * 0.12, sin(a) * 0.2), Vector3(0.26, 0.13, 0.24),
						Color(0.78, 0.25, 0.14).lerp(Color(0.9, 0.45, 0.15), GM.h(key, i)), key + i, 0.6, 4, 7, 0.3, 0.15)
		_:
			blades(mb, &"foliage", Vector3(0, 0.43, 0), 0.95, BAMBOO.darkened(0.15), key, 10, 0.45)
			blades(mb, &"foliage", Vector3(0, 0.43, 0), 0.6, LEAF, key + 3, 8, 0.8)


## Bonsaï (coupe teintée) sur sa sellette.
static func _bonsai(mb: BastideMeshBuilder, key: int) -> void:
	box(mb, &"wood", Vector3(0, 0.5, 0), Vector3(0.5, 0.04, 0.34), 0.0, WOOD_DARK)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(mb, &"wood", Vector3(sx * 0.21, 0.24, sz * 0.13), Vector3(0.04, 0.48, 0.04), 0.0, WOOD_DARK)
	box(mb, &"paint_t", Vector3(0, 0.56, 0), Vector3(0.36, 0.08, 0.24), 0.0, WHITE)
	box(mb, &"foliage", Vector3(0, 0.6, 0), Vector3(0.32, 0.012, 0.2), 0.0, MOSS)
	rod(mb, &"wood", Vector3(-0.04, 0.6, 0), Vector3(0.05, 0.74, 0.02), 0.03, 0.024, WOOD_DARK, 5, false)
	rod(mb, &"wood", Vector3(0.05, 0.74, 0.02), Vector3(-0.06, 0.88, -0.01), 0.024, 0.016, WOOD_DARK, 5, false)
	rod(mb, &"wood", Vector3(0.05, 0.74, 0.02), Vector3(0.17, 0.8, 0.03), 0.014, 0.01, WOOD_DARK, 4, false)
	ball(mb, &"foliage", Vector3(-0.07, 0.93, -0.01), Vector3(0.15, 0.06, 0.12), PINE, key, 0.2, 3, 7, 0.3, 0.12)
	ball(mb, &"foliage", Vector3(0.19, 0.84, 0.03), Vector3(0.11, 0.05, 0.09), PINE, key + 1, 0.2, 3, 7, 0.3, 0.12)
	ball(mb, &"foliage", Vector3(-0.02, 0.8, 0.08), Vector3(0.09, 0.04, 0.08), PINE.lightened(0.06), key + 2, 0.2, 3, 7, 0.3, 0.12)


## Jardinière de bois, fleurs teintées.
static func _planter(mb: BastideMeshBuilder, key: int) -> void:
	box(mb, &"wood", Vector3(0, 0.15, 0), Vector3(1.1, 0.3, 0.34), 0.0, WOOD)
	box(mb, &"stone", Vector3(0, 0.3, 0), Vector3(1.02, 0.02, 0.26), 0.0, SOIL)
	for i in 7:
		var x := -0.45 + i * 0.15
		blades(mb, &"foliage", Vector3(x, 0.3, GM.hs(key, i) * 0.04), 0.22, LEAF, key + i, 5)
		flower(mb, &"foliage_t", Vector3(x + GM.hs(key, 30 + i) * 0.03, 0.3, GM.hs(key, 40 + i) * 0.06), 0.22 + GM.h(key, 50 + i) * 0.12,
				WHITE, key + 20 + i, 0.05)


## Pergola à glycine : grappes teintées qui pendent et se balancent.
static func _pergola(mb: BastideMeshBuilder, key: int) -> void:
	var hw := 1.4
	var hd := 1.0
	var top := 2.35
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(mb, &"wood", Vector3(sx * hw, top * 0.5, sz * hd), Vector3(0.12, top, 0.12), 0.0, WOOD_DARK)
	for sz: float in [-1.0, 1.0]:
		beam(mb, &"wood", Vector3(-hw - 0.3, top, sz * hd), Vector3(hw + 0.3, top, sz * hd), 0.09, 0.12, WOOD_DARK)
	for i in 6:
		var x := lerpf(-hw, hw, i / 5.0)
		beam(mb, &"wood", Vector3(x, top + 0.1, -hd - 0.3), Vector3(x, top + 0.1, hd + 0.3), 0.06, 0.08, WOOD)
	# Feuillage en petites masses bosselées, grappes serrées sous les chevrons.
	for i in 16:
		var r := 0.3 + GM.h(key, 30 + i) * 0.22
		ball(mb, &"foliage", Vector3(GM.hs(key, i) * (hw + 0.1), top + 0.2 + GM.h(key, 50 + i) * 0.1, GM.hs(key, 10 + i) * (hd + 0.15)),
				Vector3(r, r * 0.42, r * 0.9), LEAF.lerp(LEAF_DARK, GM.h(key, 20 + i)), key + i, 0.4, 3, 6, 0.35, 0.3)
	for i in 34:
		var p := Vector3(GM.hs(key, 100 + i) * (hw + 0.2), 0, GM.hs(key, 140 + i) * (hd + 0.2))
		var length := 0.34 + GM.h(key, 180 + i) * 0.5
		var k := 0.82 + GM.h(key, 220 + i) * 0.18
		GM.prism(mb, &"foliage_t", p, 0.0, 0.1, top + 0.06 - length, top + 0.06, 5, Color(k, k, k, 0.85), GM.h(key, i) * TAU, true)
		GM.prism(mb, &"foliage_t", p, 0.1, 0.03, top + 0.06, top + 0.14, 5, Color(k, k, k, 0.5), GM.h(key, i) * TAU, true)


## Petite statue de Jizō : bavoir teinté, bonnet une fois sur deux.
static func _jizo(mb: BastideMeshBuilder, v: int, key: int) -> void:
	box(mb, &"stone", Vector3(0, 0.05, 0), Vector3(0.36, 0.1, 0.32), 0.0, STONE_DARK)
	lathe(mb, &"stone", Vector3(0, 0.1, 0), [Vector2(0.15, 0), Vector2(0.14, 0.2), Vector2(0.1, 0.36), Vector2(0.06, 0.4)], 8, STONE)
	ball(mb, &"stone", Vector3(0, 0.6, 0), Vector3(0.105, 0.11, 0.105), STONE_LIGHT, key, 0.0, 5, 8, 0.15)
	cloth(mb, &"cloth_t", Vector3(-0.1, 0.5, 0.1), Vector3(0.1, 0.5, 0.1), Vector3(0.12, 0.33, 0.155), Vector3(-0.12, 0.33, 0.155),
			WHITE, 2, 2, 0.0, 0.5)
	if posmod(v, 2) == 1:
		ball(mb, &"cloth_t", Vector3(0, 0.66, 0), Vector3(0.115, 0.08, 0.115), WHITE, key, 0.0, 4, 8, 0.1)


## Petit sanctuaire de bois (hokora) sur son socle, corde sacrée et papiers pliés.
static func _hokora(mb: BastideMeshBuilder) -> void:
	box(mb, &"stone", Vector3(0, 0.25, 0), Vector3(0.7, 0.5, 0.6), 0.0, STONE)
	box(mb, &"stone", Vector3(0, 0.53, 0), Vector3(0.8, 0.06, 0.7), 0.0, STONE_LIGHT)
	box(mb, &"wood", Vector3(0, 0.8, -0.02), Vector3(0.46, 0.48, 0.4), 0.0, WOOD)
	box(mb, &"wood", Vector3(0, 0.8, 0.185), Vector3(0.3, 0.36, 0.02), 0.0, WOOD_DARK)
	for sx: float in [-1.0, 1.0]:
		box(mb, &"wood", Vector3(sx * 0.27, 0.78, 0.26), Vector3(0.05, 0.44, 0.05), 0.0, WOOD_DARK)
	gable(mb, &"wood", Vector3(0, 1.02, 0.05), 0.44, 0.48, 0.27, 0.05, 0.0, WOOD_DARK.darkened(0.1))
	rod(mb, &"cloth", Vector3(-0.27, 0.96, 0.27), Vector3(0.27, 0.96, 0.27), 0.018, 0.018, STRAW, 5, false)
	for i in 3:
		var x := -0.15 + i * 0.15
		cloth(mb, &"cloth", Vector3(x - 0.025, 0.95, 0.285), Vector3(x + 0.025, 0.95, 0.285), Vector3(x + 0.04, 0.8, 0.29),
				Vector3(x - 0.01, 0.8, 0.29), WHITE, 1, 2, 0.0, 1.0)


static func _cairn(mb: BastideMeshBuilder, key: int) -> void:
	var y := 0.0
	for i in 5:
		var r := 0.27 - i * 0.042
		var sy := r * 0.42
		GM.rock(mb, Vector3(GM.hs(key, i) * 0.03, y + sy * 0.5, GM.hs(key, 9 + i) * 0.03), Vector3(r, sy, r * 0.9), key + i * 7,
				STONE.lerp(STONE_DARK, GM.h(key, 20 + i) * 0.6), 3, 6, 0.0)
		y += sy * 1.25


## Meule de paille et deux gerbes à son pied.
static func _haystack(mb: BastideMeshBuilder) -> void:
	lathe(mb, &"cloth", Vector3.ZERO, [Vector2(0.72, 0), Vector2(0.8, 0.35), Vector2(0.62, 0.95), Vector2(0.2, 1.5), Vector2(0.04, 1.62)], 10, STRAW)
	rod(mb, &"wood", Vector3(0, 1.5, 0), Vector3(0, 1.95, 0), 0.03, 0.025, WOOD, 5)
	for sx: float in [-1.0, 1.0]:
		var p := Vector3(sx * 0.98, 0, 0.35)
		GM.prism(mb, &"cloth", p, 0.17, 0.06, 0.0, 0.5, 6, STRAW.lightened(0.06), 0.3, false)
		GM.prism(mb, &"cloth", p, 0.06, 0.14, 0.5, 0.72, 6, STRAW.lightened(0.1), 0.3, true)
		GM.prism(mb, &"cloth", p, 0.075, 0.075, 0.46, 0.52, 6, STRAW.darkened(0.25), 0.3, false)


## Souche et ses champignons.
static func _stump(mb: BastideMeshBuilder, key: int) -> void:
	rod(mb, &"wood", Vector3.ZERO, Vector3(0, 0.34, 0), 0.32, 0.27, WOOD_DARK, 9, false)
	disc(mb, &"wood", Vector3(0, 0.34, 0), 0.27, 9, WOOD_LIGHT)
	disc(mb, &"wood", Vector3(0, 0.342, 0), 0.12, 9, WOOD_LIGHT.darkened(0.12))
	for i in 4:
		var a := TAU * (float(i) + GM.h(key, i) * 0.6) / 4.0
		var d := Vector3(cos(a), 0, sin(a))
		beam(mb, &"wood", d * 0.24 + Vector3(0, 0.16, 0), d * 0.52 + Vector3(0, -0.04, 0), 0.12, 0.1, WOOD_DARK)
	for i in 3:
		var a := TAU * GM.h(key, 10 + i)
		var p := Vector3(cos(a) * 0.42, 0, sin(a) * 0.42)
		var h := 0.07 + GM.h(key, 20 + i) * 0.07
		rod(mb, &"cloth", p, p + Vector3(0, h, 0), 0.016, 0.013, CREAM, 4, false)
		ball(mb, &"cloth", p + Vector3(0, h + 0.01, 0), Vector3(0.05, 0.03, 0.05), Color(0.78, 0.22, 0.14) if i != 1 else Color(0.62, 0.42, 0.26),
				key + i, 0.0, 3, 6, 0.1)


## Nénuphars et fleurs de lotus (teintées), posés sur l'eau.
static func _lily(mb: BastideMeshBuilder, key: int) -> void:
	for i in 6:
		var a := TAU * GM.h(key, i)
		var d := 0.12 + GM.h(key, 10 + i) * 0.55
		var c := Vector3(cos(a) * d, 0.015 + i * 0.001, sin(a) * d)
		var r := 0.15 + GM.h(key, 20 + i) * 0.1
		var col := _c(LEAF.lerp(LEAF_DARK, GM.h(key, 30 + i)))
		var rot := TAU * GM.h(key, 40 + i)
		for j in 9:
			var d0 := Vector3(cos(rot + TAU * j / 10.0), 0, sin(rot + TAU * j / 10.0))
			var d1 := Vector3(cos(rot + TAU * (j + 1) / 10.0), 0, sin(rot + TAU * (j + 1) / 10.0))
			mb.add_tri(&"foliage", c, c + d0 * r, c + d1 * r, Vector3.UP, col, col, col)
	for i in 2:
		var a := TAU * GM.h(key, 60 + i)
		var p := Vector3(cos(a) * 0.3, 0.03, sin(a) * 0.3)
		for j in 7:
			var d0 := Vector3(cos(TAU * j / 7.0), 0, sin(TAU * j / 7.0))
			var d1 := Vector3(cos(TAU * (j + 0.6) / 7.0), 0, sin(TAU * (j + 0.6) / 7.0))
			var tip := p + (d0 + d1) * 0.055 + Vector3(0, 0.09, 0)
			mb.add_tri_2s(&"foliage_t", p + d0 * 0.03, p + d1 * 0.03, tip, ((d0 + d1) * 0.5 + Vector3(0, 0.6, 0)).normalized(),
					WHITE, WHITE, Color(0.92, 0.92, 0.92, 0.0))
		ball(mb, &"foliage", p + Vector3(0, 0.03, 0), Vector3(0.025, 0.02, 0.025), Color(0.95, 0.8, 0.25), key + i, 0.0, 2, 5, 0.0)


# --- Fête ----------------------------------------------------------------------------

## Bannière de fête (nobori), tissu teinté tenu le long du mât.
static func _nobori(mb: BastideMeshBuilder) -> void:
	box(mb, &"stone", Vector3(0, 0.12, 0), Vector3(0.36, 0.24, 0.36), 0.0, STONE)
	rod(mb, &"wood", Vector3(0, 0.2, 0), Vector3(0, 4.25, 0), 0.035, 0.025, BAMBOO_DRY, 6)
	rod(mb, &"wood", Vector3(-0.04, 4.08, 0), Vector3(0.72, 4.08, 0), 0.018, 0.018, BAMBOO_DRY, 5)
	cloth(mb, &"cloth_t", Vector3(0.035, 4.05, 0), Vector3(0.7, 4.05, 0), Vector3(0.7, 1.0, 0), Vector3(0.035, 1.0, 0),
			WHITE, 3, 7, 0.0, 0.9, &"", true)
	cloth(mb, &"cloth", Vector3(0.035, 4.05, 0.004), Vector3(0.7, 4.05, 0.004), Vector3(0.7, 3.62, 0.004), Vector3(0.035, 3.62, 0.004),
			CREAM, 3, 1, 0.0, 0.9, &"", true)


## Carpe de tissu : manche à air effilée, de plus en plus libre vers la queue.
static func _carp(mb: BastideMeshBuilder, role: StringName, at: Vector3, length: float, col: Color) -> void:
	var segs := 5
	var sides := 6
	var prev: Array = []
	for i in segs + 1:
		var t := float(i) / segs
		var c := at + Vector3(length * t, -0.3 * length * t * t, 0)
		var r := lerpf(0.17, 0.06, t) * length / 1.5
		var cur: Array = []
		for j in sides:
			var a := TAU * j / sides
			cur.append(c + Vector3(0, cos(a) * r, sin(a) * r))
		if not prev.is_empty():
			var k := 1.0 - 0.12 * float(i % 2)
			var c0 := Color(col.r * k, col.g * k, col.b * k, float(i - 1) / segs)
			var c1 := Color(col.r * k, col.g * k, col.b * k, t)
			for j in sides:
				var j1 := (j + 1) % sides
				var mid: Vector3 = (prev[j] + prev[j1] + cur[j] + cur[j1]) * 0.25
				var axis := at + Vector3(length * (t - 0.5 / segs), -0.3 * length * t * t, 0)
				mb.add_quad(role, prev[j], prev[j1], cur[j1], cur[j], mid - axis, c0, c0, c1, c1)
		prev = cur
	var tail := at + Vector3(length, -0.3 * length, 0)
	var tc := _c(col, 1.0)
	mb.add_tri_2s(role, tail, tail + Vector3(0.22, 0.14, 0) * length / 1.5, tail + Vector3(0.22, -0.14, 0) * length / 1.5, Vector3(0, 0, 1), tc, tc, tc)
	for sz: float in [-1.0, 1.0]:
		ball(mb, &"paint", at + Vector3(0.12 * length / 1.5, 0.03, sz * 0.15 * length / 1.5), Vector3(0.035, 0.035, 0.012), CREAM, 0, 0.0, 2, 5, 0.0)


## Mât de koinobori : trois carpes, celle du milieu teintée.
static func _koinobori(mb: BastideMeshBuilder) -> void:
	box(mb, &"stone", Vector3(0, 0.12, 0), Vector3(0.4, 0.24, 0.4), 0.0, STONE)
	rod(mb, &"wood", Vector3(0, 0.2, 0), Vector3(0, 5.3, 0), 0.05, 0.03, BAMBOO_DRY, 6)
	ball(mb, &"metal", Vector3(0, 5.38, 0), Vector3(0.09, 0.09, 0.09), Color(0.85, 0.68, 0.25), 0, 0.0, 4, 8, 0.2)
	_carp(mb, &"cloth", Vector3(0.06, 4.8, 0), 1.5, Color(0.13, 0.13, 0.18))
	_carp(mb, &"cloth_t", Vector3(0.06, 4.05, 0), 1.25, WHITE)
	_carp(mb, &"cloth", Vector3(0.06, 3.4, 0), 1.0, Color(0.3, 0.52, 0.82))


## Tambour de fête (taiko) debout sur son support, baguettes posées dessus.
static func _drum(mb: BastideMeshBuilder) -> void:
	lathe(mb, &"wood", Vector3(0, 0.45, 0), [Vector2(0.36, 0), Vector2(0.44, 0.3), Vector2(0.36, 0.6)], 12, Color(0.52, 0.2, 0.12))
	disc(mb, &"cloth", Vector3(0, 1.05, 0), 0.36, 12, CREAM)
	GM.prism(mb, &"metal", Vector3(0, 0.45, 0), 0.372, 0.372, 0.53, 0.6, 12, IRON, 0.0, false)
	GM.prism(mb, &"metal", Vector3(0, 0.45, 0), 0.372, 0.372, 0.0, 0.07, 12, IRON, 0.0, false)
	for i in 4:
		var a := TAU * i / 4.0 + PI / 4.0
		var d := Vector3(cos(a), 0, sin(a))
		beam(mb, &"wood", d * 0.52, d * 0.3 + Vector3(0, 0.5, 0), 0.07, 0.07, WOOD_DARK)
	GM.prism(mb, &"wood", Vector3.ZERO, 0.4, 0.4, 0.38, 0.45, 8, WOOD_DARK, PI / 8.0, true, true)
	rod(mb, &"wood", Vector3(-0.2, 1.07, -0.1), Vector3(0.2, 1.07, 0.02), 0.014, 0.014, WOOD_LIGHT, 4)
	rod(mb, &"wood", Vector3(-0.15, 1.07, 0.12), Vector3(0.22, 1.07, 0.16), 0.014, 0.014, WOOD_LIGHT, 4)


## Barque de bois : flotte sur un étang, s'échoue sur la rive.
static func _boat(mb: BastideMeshBuilder) -> void:
	# Couples : z, demi-largeur, fond, plat-bord.
	var st := [[-1.65, 0.03, 0.2, 0.44], [-0.95, 0.42, -0.08, 0.3], [0.0, 0.56, -0.14, 0.26], [0.95, 0.46, -0.1, 0.3], [1.55, 0.14, 0.1, 0.4]]
	var outer := _c(WOOD)
	var inner := _c(WOOD_LIGHT.darkened(0.1))
	for i in st.size() - 1:
		var a: Array = st[i]
		var b: Array = st[i + 1]
		for sx: float in [-1.0, 1.0]:
			var g0 := Vector3(sx * float(a[1]), a[3], a[0])
			var g1 := Vector3(sx * float(b[1]), b[3], b[0])
			var k0 := Vector3(sx * float(a[1]) * 0.45, a[2], a[0])
			var k1 := Vector3(sx * float(b[1]) * 0.45, b[2], b[0])
			var out := Vector3(sx, -0.3, 0)
			mb.add_quad(&"wood", g0, g1, k1, k0, out, outer, outer, outer, outer)
			mb.add_quad(&"wood", g0, g1, k1, k0, -out, inner, inner, inner, inner)
		var l0 := Vector3(-float(a[1]) * 0.45, a[2], a[0])
		var r0 := Vector3(float(a[1]) * 0.45, a[2], a[0])
		var l1 := Vector3(-float(b[1]) * 0.45, b[2], b[0])
		var r1 := Vector3(float(b[1]) * 0.45, b[2], b[0])
		mb.add_quad(&"wood", l0, r0, r1, l1, Vector3.DOWN, outer, outer, outer, outer)
		mb.add_quad(&"wood", l0, r0, r1, l1, Vector3.UP, inner, inner, inner, inner)
	box(mb, &"wood", Vector3(0, 0.2, 0.15), Vector3(1.06, 0.04, 0.24), 0.0, WOOD_LIGHT)
	box(mb, &"wood", Vector3(0, 0.22, -0.85), Vector3(0.8, 0.04, 0.2), 0.0, WOOD_LIGHT)
	rod(mb, &"wood", Vector3(0.3, 0.3, -1.2), Vector3(0.48, 0.34, 1.1), 0.022, 0.022, WOOD_LIGHT, 5)
	box(mb, &"wood", Vector3(0.5, 0.345, 1.3), Vector3(0.12, 0.02, 0.5), 0.08, WOOD_LIGHT)
