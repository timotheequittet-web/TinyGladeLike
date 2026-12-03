class_name DetailAndFoliageSolver
extends RefCounted
## Passe 5 — Habillage et ambiance.
## Déjà faits par l'addon, rien à recopier : marches de pierre devant la porte,
## lanterne au bout du chemin, herbe et fougères au pied des murs (jardin auto),
## fenêtres réparties loin des angles et des faces collées, mousse et remontées
## d'humidité au bas de la pierre (shader bastide_stone).
## Ajouté ici à partir des contacts trouvés : deux massifs de part et d'autre de
## la porte et les arbres (un petit bosquet devient un arbre de jardin de l'essence
## demandée), jamais sur un chemin, devant une porte ni sur un volume bâti.
## Pas d'engawa automatique : sa grosse pierre de marche barrait l'entrée.

const JP := "res://addons/bastide/styles/presets/japanese_wood.tres"
const FOREST_KIND := {"mixed": 0, "cedar": 1, "oak": 2, "maple": 3, "sakura": 4, "pine": 5}
## En dessous (m²), un bosquet est un arbre de jardin isolé.
const SMALL_PATCH := 80.0
## Exclusions : marge au bord d'un chemin, devant d'une porte, autour d'un volume (m).
const PATH_MARGIN := 0.8
const DOOR_CLEAR := 2.5
const BUILDING_MARGIN := 0.4
## Encombrement au sol d'un massif et d'un tronc (m).
const MASSIF_RADIUS := 0.4
const TRUNK_RADIUS := 0.5


static func solve(zones: Array, paths: Array, volumes: Array, report: Dictionary) -> Array:
	var out: Array = []
	var gs: BastideGardenStyle = (load(JP) as BastideStyle).get_garden_style()
	var keep := Keepout.new(paths, volumes, report.get("doors", []), gs.path_width)
	var skipped := 0
	for d: Dictionary in report.get("doors", []):
		var p: Vector2 = d["point"]
		var n: Vector2 = d["outward"]
		var t := n.orthogonal()
		# Massifs bas (buissons, hortensias, fougères) le long de la façade, de part
		# et d'autre de la porte : un tracé de 2 m (un seul point ferait un arbre).
		# Leurs points restent hors du chemin, du devant de porte et des volumes.
		for side in [-1.0, 1.0]:
			var q: Vector2 = p + t * (side * 3.8) + n * 1.2
			var line := PackedVector2Array()
			for r in [q - t * 1.0, q + n * 0.25, q + t * 1.0]:
				if keep.allows(r, MASSIF_RADIUS):
					line.append(r)
			if line.size() < 2:
				skipped += 1
				continue
			out.append({"kind": "plants", "seed": WorldGeometry2D.seed_of(d["volume"] + "/massif%d" % side),
				"style": JP, "points": WorldGeometry2D.to_site(line)})
	for z: WorldRecords.NatureZoneRecord in zones:
		if z.type != WorldRecords.NatureType.FOREST_PATCH:
			continue
		var area := absf(_area(z.polygon))
		if area < SMALL_PATCH and z.species in BastidePlantingMesher.TREES:
			# Petit bosquet de jardin : un arbre d'ornement à taille humaine, de
			# l'essence voulue (la forêt de l'addon fait des arbres de 15-20 m).
			var c := Vector2.ZERO
			for q in z.polygon:
				c += q / z.polygon.size()
			if not keep.allows(c, TRUNK_RADIUS):
				skipped += 1
				push_warning("DetailAndFoliageSolver : arbre « %s » sur un chemin, une porte ou un bâtiment, retiré" % z.id)
				continue
			out.append({"kind": "plants", "seed": _seed_for_species(z.id, z.species, gs), "style": JP,
				"points": [[c.x, 0.0, c.y]]})
		else:
			out.append({"kind": "forest", "seed": WorldGeometry2D.seed_of(z.id), "style": JP,
				"forest_kind": FOREST_KIND.get(z.species, 0), "points": WorldGeometry2D.to_site(z.polygon)})
	report["details"] = "%d posé(s), %d retiré(s) par les exclusions" % [out.size(), skipped]
	return out


## Zones interdites à la végétation et aux accessoires : le chemin et ses bords
## (demi-largeur + 0,8 m), le devant de chaque porte (2,5 m) et l'emprise des
## volumes bâtis (+ 0,4 m).
class Keepout:
	var paths: Array = []        # PackedVector2Array par chemin
	var half_widths: Array = []
	var doors: Array = []        # Vector2
	var outlines: Array = []     # PackedVector2Array par volume, élargi

	func _init(p_paths: Array, volumes: Array, p_doors: Array, default_width: float) -> void:
		for p: WorldRecords.PathSplineRecord in p_paths:
			paths.append(p.points)
			half_widths.append((p.width if p.width > 0.0 else default_width) * 0.5 + PATH_MARGIN)
		for d: Dictionary in p_doors:
			doors.append(d["point"])
		for v: WorldRecords.BuildingVolumeRecord in volumes:
			var grown := Geometry2D.offset_polygon(BuildingSolver._outline(v), BUILDING_MARGIN, Geometry2D.JOIN_MITER)
			outlines.append(grown[0] if not grown.is_empty() else BuildingSolver._outline(v))

	## Vrai si un objet de rayon `r` posé en q ne gêne rien.
	func allows(q: Vector2, r: float) -> bool:
		for i in paths.size():
			var pts: PackedVector2Array = paths[i]
			for j in pts.size() - 1:
				if q.distance_to(Geometry2D.get_closest_point_to_segment(q, pts[j], pts[j + 1])) < float(half_widths[i]) + r:
					return false
		for d: Vector2 in doors:
			if q.distance_to(d) < DOOR_CLEAR + r:
				return false
		for o: PackedVector2Array in outlines:
			if Geometry2D.is_point_in_polygon(q, o):
				return false
			for j in o.size():
				if q.distance_to(Geometry2D.get_closest_point_to_segment(q, o[j], o[(j + 1) % o.size()])) < r:
					return false
		return true


## Graine stable qui donne l'essence voulue à un arbre isolé (BastidePlanting
## tire son essence de la graine).
static func _seed_for_species(id: String, species: String, gs: BastideGardenStyle) -> int:
	var base := WorldGeometry2D.seed_of(id)
	for i in 400:
		if BastidePlantingMesher.tree_species(gs, BastideRng.key(base + i, "tree")) == species:
			return base + i
	push_warning("DetailAndFoliageSolver : essence « %s » introuvable dans ce style" % species)
	return base


static func _area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		a += poly[i].cross(poly[(i + 1) % poly.size()])
	return a * 0.5
