class_name WorldBuilder
extends RefCounted
## Orchestrateur : des Records (primitives brutes) au chantier de l'addon Bastide,
## en 5 passes déterministes. Les solveurs ne font que de la géométrie 2D et des
## règles de choix ; la génération des formes reste dans les générateurs de l'addon,
## qui se règlent ensuite entre voisins (portails, portes, jardins) par leurs
## niveaux de voisinage.
##
##   var wb := WorldBuilder.new()
##   wb.buildings = [...]; wb.walls = [...]; wb.paths = [...]; wb.nature = [...]
##   wb.build(site)          # puis wb.report pour ce que chaque passe a déduit

var buildings: Array = []   # WorldRecords.BuildingVolumeRecord
var walls: Array = []       # WorldRecords.WallSplineRecord
var paths: Array = []       # WorldRecords.PathSplineRecord
var nature: Array = []      # WorldRecords.NatureZoneRecord

## Ce que chaque passe a déduit (toits, croisements, portes, portails…).
var report := {}
## Identifiant du record → identifiant du chantier.
var ids := {}


## Les 5 passes, sans rien construire : la liste des records du chantier.
func solve() -> Array:
	report = {}
	var data: Array = []
	data.append_array(TerrainSolver.solve(nature, report))                       # 1
	var houses := BuildingSolver.solve(buildings, report)                        # 2
	var path_recs := PathSolver.solve(paths, walls, houses, report)              # 3 (fixe les portes)
	data.append_array(houses)
	data.append_array(path_recs)
	data.append_array(WallSolver.solve(walls, report))                           # 4
	data.append_array(DetailAndFoliageSolver.solve(nature, paths, buildings, report))              # 5
	return data


## Résout puis construit sur le chantier (le remplace).
func build(site: BastideBuildSite, first_id := 1000) -> Array:
	var data := solve()
	ids = {}
	for i in data.size():
		data[i]["id"] = first_id + i
		for key in ["_volume", "_wall"]:
			if data[i].has(key):
				ids[data[i][key]] = first_id + i
		for key in data[i].keys():
			if String(key).begins_with("_"):
				data[i].erase(key)
	site.from_data(data, false)
	return data


## À appeler une fois tout construit : vérifie les portails.
func check(site: BastideBuildSite) -> void:
	WallSolver.check_gates(site, ids, report)
