class_name DetailAndFoliageSolver
extends RefCounted
## Passe 5 — Habillage et ambiance.
## Déjà faits par l'addon, rien à recopier : marches de pierre devant la porte,
## lanterne au bout du chemin, herbe et fougères au pied des murs (jardin auto),
## fenêtres réparties loin des angles et des faces collées, mousse et remontées
## d'humidité au bas de la pierre (shader bastide_stone).
## Ajouté ici à partir des contacts trouvés : un engawa devant la porte du volume
## principal, deux massifs de part et d'autre, et les arbres (un petit bosquet
## devient un arbre de jardin de l'essence demandée).

const JP := "res://addons/bastide/styles/presets/japanese_wood.tres"
const FOREST_KIND := {"mixed": 0, "cedar": 1, "oak": 2, "maple": 3, "sakura": 4, "pine": 5}
## En dessous (m²), un bosquet est un arbre de jardin isolé.
const SMALL_PATCH := 80.0


static func solve(zones: Array, report: Dictionary) -> Array:
	var out: Array = []
	for d: Dictionary in report.get("doors", []):
		var p: Vector2 = d["point"]
		var n: Vector2 = d["outward"]
		var t := n.orthogonal()
		# Engawa de 5 × 1,5 m le long de la façade, centré sur la porte.
		var eng := PackedVector2Array([p - t * 2.5, p + t * 2.5, p + t * 2.5 + n * 1.5, p - t * 2.5 + n * 1.5])
		out.append({"kind": "terrace", "seed": WorldGeometry2D.seed_of(d["volume"] + "/engawa"), "style": JP,
			"points": WorldGeometry2D.to_site(eng)})
		# Massifs bas (buissons, hortensias, fougères) le long de la façade, de part
		# et d'autre de l'engawa : un tracé de 2 m (un seul point ferait un arbre).
		for side in [-1.0, 1.0]:
			var q: Vector2 = p + t * (side * 3.8) + n * 0.9
			var line := PackedVector2Array([q - t * 1.0, q + n * 0.25, q + t * 1.0])
			out.append({"kind": "plants", "seed": WorldGeometry2D.seed_of(d["volume"] + "/massif%d" % side),
				"style": JP, "points": WorldGeometry2D.to_site(line)})
	var gs: BastideGardenStyle = (load(JP) as BastideStyle).get_garden_style()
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
			out.append({"kind": "plants", "seed": _seed_for_species(z.id, z.species, gs), "style": JP,
				"points": [[c.x, 0.0, c.y]]})
		else:
			out.append({"kind": "forest", "seed": WorldGeometry2D.seed_of(z.id), "style": JP,
				"forest_kind": FOREST_KIND.get(z.species, 0), "points": WorldGeometry2D.to_site(z.polygon)})
	report["details"] = out.size()
	return out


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
