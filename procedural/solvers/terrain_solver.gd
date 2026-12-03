class_name TerrainSolver
extends RefCounted
## Passe 1 — Terrain et eau. Le relief existant est gardé tel quel ; les étangs se
## creusent et les champs s'aplanissent d'eux-mêmes (BastidePond, BastideFarm
## modifient le relief). Ici on ne fait que traduire les zones d'eau et de cultures.

const JP := "res://addons/bastide/styles/presets/japanese_wood.tres"
const POND_KIND := {"onsen": 1, "wild": 2}
const FARM_KIND := {"rice": 1, "tea": 2}


static func solve(zones: Array, report: Dictionary) -> Array:
	var out: Array = []
	for z: WorldRecords.NatureZoneRecord in zones:
		if z.type == WorldRecords.NatureType.WATER_POND:
			out.append({"kind": "pond", "seed": WorldGeometry2D.seed_of(z.id), "style": JP, "closed": true,
				"pond_kind": POND_KIND.get(z.species, 0), "points": WorldGeometry2D.to_site(z.polygon)})
		elif z.type == WorldRecords.NatureType.CROP_FIELD:
			out.append({"kind": "farm", "seed": WorldGeometry2D.seed_of(z.id), "style": JP, "closed": true,
				"farm_kind": FARM_KIND.get(z.species, 0), "points": WorldGeometry2D.to_site(z.polygon)})
	report["terrain"] = "%d zone(s) d'eau ou de culture" % out.size()
	return out
