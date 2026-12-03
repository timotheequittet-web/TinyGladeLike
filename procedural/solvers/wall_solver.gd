class_name WallSolver
extends RefCounted
## Passe 4 — Murs et ouvertures. Les règles validées vivent dans le générateur de
## murs de l'addon et ne sont pas recopiées ici :
## - paliers à toit horizontal, redan net dès 35 cm de dénivelé, fondations à 1 m
##   sous le point bas (BastideWallGenerator.step_cuts, BastideDrape) ;
## - portail ouvert là où un chemin croise le mur : bois couvert sans seuil pour un
##   muret, arche de pierre pour une forteresse (BastideWall.open_for_paths).
## Le solveur choisit le style et la hauteur, et vérifie qu'à chaque croisement
## trouvé par PathSolver le générateur a bien ouvert un portail.

const JP := "res://addons/bastide/styles/presets/japanese_wood.tres"
const MED := "res://addons/bastide/styles/presets/medieval_stone.tres"


static func solve(walls: Array, report: Dictionary) -> Array:
	var out: Array = []
	for w: WorldRecords.WallSplineRecord in walls:
		var seed := WorldGeometry2D.seed_of(w.id)
		match w.height_type:
			WorldRecords.WallType.LOW_GARDEN:
				out.append({"kind": "wall", "seed": seed, "style": JP, "closed": w.closed, "height": 1.3,
					"points": WorldGeometry2D.to_site(w.points), "_wall": w.id})
			WorldRecords.WallType.PALISADE:
				out.append({"kind": "fence", "seed": seed, "style": JP, "variant": 3, "closed": w.closed,
					"points": WorldGeometry2D.to_site(w.points), "_wall": w.id})
			WorldRecords.WallType.FORTRESS:
				out.append({"kind": "wall", "seed": seed, "style": MED, "closed": w.closed, "height": 8.0,
					"points": WorldGeometry2D.to_site(w.points), "_wall": w.id})
	report["walls"] = out.size()
	return out


## Après construction : nombre de portails attendus (croisements) et ouverts.
static func check_gates(site: BastideBuildSite, ids: Dictionary, report: Dictionary) -> void:
	var expected := {}
	for h: Dictionary in report.get("wall_crossings", []):
		expected[h["wall"]] = int(expected.get(h["wall"], 0)) + 1
	var lines: Array = []
	for wid: String in expected:
		var node := site.node_of(int(ids.get(wid, -1)))
		var got := int(node.last_stats.get("gates", 0)) if node else 0
		lines.append("%s : %d croisement(s), %d portail(s)" % [wid, expected[wid], got])
	report["gates"] = lines
