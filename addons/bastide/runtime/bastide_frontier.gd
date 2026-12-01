class_name BastideFrontier
extends Node
## Le monde s'étend quand on construit au bord : dès qu'une structure posée (ou
## déplacée) approche de la limite de la zone constructible, une nouvelle clairière
## s'ouvre au-delà. Les collines s'y retirent (BastideTerrain.add_clearing), la caméra
## peut y aller (BastideOrbitCamera.extra_bounds) et le décor libère la place (signal
## `extended`). L'herbe, la lisière sauvage et la vie suivent déjà la caméra.
##
## La zone constructible est une union de disques : celui de départ (`base_radius`
## autour de l'origine) et ceux ajoutés, chacun accroché au précédent. Tout se
## déduit des structures posées : recharger un hameau rouvre les mêmes terres, sans
## rien de plus dans la sauvegarde.

## Une clairière vient de s'ouvrir (centre x, z en monde ; rayon en m).
signal extended(center: Vector2, radius: float)

@export var site: BastideBuildSite
@export var camera: BastideOrbitCamera
## Rayon de la zone constructible de départ (m).
@export var base_radius := 62.0
## Une structure à moins de cette distance du bord ouvre de nouvelles terres (m).
@export var margin := 7.0
## Rayon d'une clairière ajoutée (m).
@export var spot_radius := 30.0
## Une nouvelle clairière chevauche toujours la zone existante d'au moins ça (m).
@export var overlap := 10.0
## Distance maximale entre l'origine et le centre d'une clairière : le relief est
## fini (480 m de côté), ses collines doivent pouvoir monter avant son bord.
@export var max_center := 150.0
## Structures qui n'agrandissent pas le monde : on plante une forêt ou on dresse une
## colline justement au bord.
@export var ignored_kinds: PackedStringArray = ["forest", "hill"]

## Disques ajoutés (x, z, rayon), dans l'ordre.
var spots: Array[Vector3] = []
var _terrain: BastideTerrain


func _ready() -> void:
	if camera:
		camera.bounds_radius = base_radius
	if site:
		site.structure_added.connect(_check)
		site.structure_changed.connect(_check)


## Profondeur d'un point dans la zone constructible (m ; négative au-dehors).
func depth(p: Vector2) -> float:
	var best := base_radius - p.length()
	for s in spots:
		best = maxf(best, s.z - p.distance_to(Vector2(s.x, s.y)))
	return best


## Rayon de la zone constructible, vu de l'origine (pour l'affichage, les tests).
func reach() -> float:
	var r := base_radius
	for s in spots:
		r = maxf(r, Vector2(s.x, s.y).length() + s.z)
	return r


func _check(id: int) -> void:
	if site.is_live(id):
		return
	var rec: Variant = site.get_record(id)
	if not rec is Dictionary or str(rec.get("kind", "")) in ignored_kinds:
		return
	for p: Vector3 in rec.get("points", PackedVector3Array()):
		# Quelques pas au plus : chaque clairière avance vers le point, accrochée à
		# la zone (pas d'île isolée que la caméra ne pourrait pas rejoindre).
		for i in 6:
			if not _open_toward(Vector2(p.x, p.z)):
				break


## Ouvre une clairière vers `p` s'il est trop près du bord. Faux s'il n'y a rien à faire.
func _open_toward(p: Vector2) -> bool:
	if depth(p) >= margin:
		return false
	# Le disque existant le plus proche de p (celui dont p est le moins loin du bord).
	var c := Vector2.ZERO
	var r := base_radius
	var best := base_radius - p.length()
	for s in spots:
		var d := s.z - p.distance_to(Vector2(s.x, s.y))
		if d > best:
			best = d
			c = Vector2(s.x, s.y)
			r = s.z
	var dir := (p - c).normalized() if p.distance_to(c) > 0.01 else Vector2(0, 1)
	# Le nouveau centre : assez loin pour que p soit bien dedans, jamais au point de
	# décrocher du disque d'où il part.
	var want := p.distance_to(c) + spot_radius - margin * 2.0
	var dist := minf(want, r + spot_radius - overlap)
	var center := c + dir * dist
	if center.length() > max_center:
		center = center.normalized() * max_center
	# Déjà ouvert (on bute sur la limite du relief) : on s'arrête.
	for s in spots:
		if Vector2(s.x, s.y).distance_to(center) < 4.0:
			return false
	_add(center, spot_radius)
	return true


func _add(center: Vector2, radius: float) -> void:
	spots.append(Vector3(center.x, center.y, radius))
	if _terrain == null:
		_terrain = BastideTerrain.find(self)
	if _terrain:
		_terrain.add_clearing(center, radius)
	if camera:
		camera.extra_bounds.append(Vector3(center.x, center.y, radius))
	extended.emit(center, radius)


## Le point cardinal d'une direction (x, z) : le nord est vers −z.
static func cardinal(dir: Vector2) -> String:
	var a := fposmod(rad_to_deg(atan2(dir.x, -dir.y)), 360.0)
	var names := ["nord", "nord-est", "est", "sud-est", "sud", "sud-ouest", "ouest", "nord-ouest"]
	return names[int(round(a / 45.0)) % 8]
