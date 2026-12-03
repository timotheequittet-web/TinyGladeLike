class_name WorldRecords
extends RefCounted
## Données d'entrée du monde : de simples primitives géométriques, sans aucun détail
## d'architecture (pas de fenêtres, de porches ni de piliers). Le moteur de règles
## (WorldBuilder et ses solveurs) en déduit tout le reste.
##
## Tout est en mètres, à plat (x, z) : le relief est appliqué par le moteur.


enum ShapeType { RECT, CYLINDER }
enum RoofType { AUTO, IRIMOYA, GABLE, HIP, LEAN_TO }
enum WallType { LOW_GARDEN, PALISADE, FORTRESS }
enum PathSurface { STEPPING_STONES, GRAVEL, COBBLESTONE, DIRT }
enum NatureType { FOREST_PATCH, WATER_POND, CROP_FIELD }


## Un volume bâti : la maison est une grappe de plusieurs volumes qui se touchent.
class BuildingVolumeRecord:
	extends Resource
	var id := ""
	var shape := ShapeType.RECT
	var position := Vector2.ZERO
	var rotation_y := 0.0
	## Largeur (x) et profondeur (z) ; pour un cylindre, size.x est le rayon.
	var size := Vector2(6, 5)
	var floors := 1
	var roof_style := RoofType.AUTO

	func _init(p_id := "", p_position := Vector2.ZERO, p_size := Vector2(6, 5), p_floors := 1) -> void:
		id = p_id
		position = p_position
		size = p_size
		floors = clampi(p_floors, 1, 3)

	## Les quatre coins, dans l'ordre, à plat (x, z).
	func corners() -> PackedVector2Array:
		var h := size * 0.5
		var out := PackedVector2Array()
		for c in [Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y)]:
			out.append(position + (c as Vector2).rotated(-rotation_y))
		return out


## Un mur qui suit une courbe.
class WallSplineRecord:
	extends Resource
	var id := ""
	var points := PackedVector2Array()
	var height_type := WallType.LOW_GARDEN
	var closed := false

	func _init(p_id := "", p_points := PackedVector2Array(), p_type := WallType.LOW_GARDEN, p_closed := false) -> void:
		id = p_id
		points = p_points
		height_type = p_type
		closed = p_closed


## Un chemin qui suit une courbe.
class PathSplineRecord:
	extends Resource
	var id := ""
	var points := PackedVector2Array()
	## 0 = largeur du style.
	var width := 0.0
	var surface := PathSurface.STEPPING_STONES

	func _init(p_id := "", p_points := PackedVector2Array(), p_width := 0.0) -> void:
		id = p_id
		points = p_points
		width = p_width


## Une zone de nature : bosquet, étang ou champ.
class NatureZoneRecord:
	extends Resource
	var id := ""
	var type := NatureType.FOREST_PATCH
	var polygon := PackedVector2Array()
	## Essence ou variété : "sakura", "maple", "pine", "cedar", "oak", "mixed" ;
	## "onsen", "wild" pour un étang ; "rice", "tea" pour un champ.
	var species := ""

	func _init(p_id := "", p_type := NatureType.FOREST_PATCH, p_polygon := PackedVector2Array(), p_species := "") -> void:
		id = p_id
		type = p_type
		polygon = p_polygon
		species = p_species
