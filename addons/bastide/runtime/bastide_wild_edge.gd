class_name BastideWildEdge
extends Node3D
## Lisière sauvage (voir BastideWildScatter) : fleurs des champs qui débordent sur
## les dalles des chemins, fougères et hautes herbes au pied des murets et des
## clôtures, et touffes fleuries éparses dans la prairie autour de la caméra.
##
## Une seule MultiMesh par sorte de plante (cinq appels de dessin en tout), sans
## ombre ni collision. La lisière est refaite quand le chantier change ; les touffes
## de prairie, quand le point regardé change de case. Masquée au niveau Bas, plus
## clairsemée en Moyen, et quand la caméra s'éloigne.

@export var site: BastideBuildSite
@export var camera: Camera3D
## Rayon (m) des touffes de prairie autour du point regardé (× le niveau de détail).
@export var meadow_radius := 22.0
## Au-delà de cette distance de la caméra au point regardé, plus de lisière.
@export var hide_distance := 95.0
@export var scatter_seed := 5
## Niveau de détail minimal (BastideGraphics.detail) : 0,75 = Moyen.
@export var min_detail := 0.7

var _mmis := {}          # sorte → MultiMeshInstance3D (lisière des chemins et murs)
var _mmis_meadow := {}   # sorte → MultiMeshInstance3D (touffes de prairie, refaites souvent)
var _edges: Array = []
var _meadow: Array = []
## Tampons déjà posés sur le relief (sorte → PackedFloat32Array) : la lisière des
## chemins et des murs ne change pas quand la caméra bouge, seule la prairie est
## refaite (une grande ville a des milliers de plantes de lisière).
var _edge_bufs_ok := false
## Mesures (µs cumulées) pour les outils de profilage.
static var PROF := {}
var _edges_dirty := true
var _edges_timer := 0.0
var _meadow_center := Vector2(INF, INF)
var _detail := -1.0
var _terrain: BastideTerrain


func _ready() -> void:
	if site:
		site.structure_added.connect(_dirty.unbind(1))
		site.structure_changed.connect(_dirty.unbind(1))
		site.structure_removed.connect(_dirty.unbind(1))
	for kind: int in BastideWildScatter.KINDS:
		var item := _item(kind)
		if item.is_empty():
			continue
		for meadow in [false, true]:
			var mmi := MultiMeshInstance3D.new()
			mmi.name = ("Prairie_%d" if meadow else "Lisiere_%d") % kind
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.material_override = item["mat"]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = item["mesh"]
			mmi.multimesh = mm
			add_child(mmi)
			if meadow:
				_mmis_meadow[kind] = mmi
			else:
				_mmis[kind] = mmi


static func _item(kind: int) -> Dictionary:
	match kind:
		BastideWildScatter.MEADOW:
			return BastideKitNature.tuft("meadow", Color.WHITE, 1.0)
		BastideWildScatter.MEADOW_SMALL:
			return BastideKitNature.tuft("meadow", Color.WHITE, 0.6)
		BastideWildScatter.FERN:
			return BastideKitNature.tuft("fern", Color.WHITE, 0.9)
		BastideWildScatter.TALL:
			return BastideKitNature.tuft("reed", Color(0.95, 1.0, 0.78), 1.05)
		BastideWildScatter.FLOWER:
			return BastideKitNature.tuft("flower", Color.WHITE, 0.42)
	return {}


## Le relief change (palier posé, déplacé, effacé) : la lisière se repose dessus.
func _watch_terrain() -> void:
	var t := BastideTerrain.find(self)
	if t == _terrain:
		return
	if _terrain and is_instance_valid(_terrain) and _terrain.changed.is_connected(_dirty):
		_terrain.changed.disconnect(_dirty)
	_terrain = t
	if _terrain:
		_terrain.changed.connect(_dirty)


func _dirty() -> void:
	_edges_dirty = true
	_edges_timer = 0.5
	_meadow_center = Vector2(INF, INF)


func _process(delta: float) -> void:
	var d := BastideGraphics.detail
	var on := d >= min_detail
	if camera:
		on = on and camera.global_position.distance_to(_focus()) < hide_distance
	visible = on
	if not on or site == null:
		return
	_watch_terrain()
	if not is_equal_approx(d, _detail):
		_detail = d
		_edges_dirty = true
		_meadow_center = Vector2(INF, INF)
	var rebuild := false
	_edges_timer -= delta
	if _edges_dirty and _edges_timer <= 0.0:
		_edges_dirty = false
		var ctx := site.context()
		_edges = BastideWildScatter.edges(ctx, scatter_seed, _density())
		_edge_bufs_ok = false
		rebuild = true
	var f := _focus()
	var c := Vector2(f.x, f.z)
	if c.distance_to(_meadow_center) > 5.0:
		_meadow_center = c
		var t0 := Time.get_ticks_usec()
		var ctx := site.context()
		var t1 := Time.get_ticks_usec()
		_meadow = BastideWildScatter.meadow(ctx, c, meadow_radius * minf(d, 1.2), scatter_seed, _density())
		PROF["ctx"] = int(PROF.get("ctx", 0)) + t1 - t0
		PROF["meadow"] = int(PROF.get("meadow", 0)) + Time.get_ticks_usec() - t1
		PROF["n"] = int(PROF.get("n", 0)) + 1
		rebuild = true
	if rebuild:
		var t2 := Time.get_ticks_usec()
		_fill()
		PROF["fill"] = int(PROF.get("fill", 0)) + Time.get_ticks_usec() - t2


func _density() -> float:
	return clampf(BastideGraphics.detail, 0.5, 1.2)


func _focus() -> Vector3:
	if camera is BastideOrbitCamera:
		return (camera as BastideOrbitCamera).target
	return camera.global_position if camera else global_position


## Remplit les MultiMesh d'un coup (tampon brut : 12 flottants de repère + 4 de couleur).
func _fill() -> void:
	# Toujours le relief du moment : un palier ajouté ou effacé le remplace.
	var field := BastideTerrain.field_for(self)
	var ctx := site.context()
	var t0 := Time.get_ticks_usec()
	if not _edge_bufs_ok:
		_upload(_mmis, _ground(_edges, field, ctx))
		_edge_bufs_ok = true
		PROF["edges_ground"] = int(PROF.get("edges_ground", 0)) + Time.get_ticks_usec() - t0
	var t1 := Time.get_ticks_usec()
	_upload(_mmis_meadow, _ground(_meadow, field, ctx))
	PROF["meadow_ground"] = int(PROF.get("meadow_ground", 0)) + Time.get_ticks_usec() - t1


func _upload(mmis: Dictionary, bufs: Dictionary) -> void:
	for kind in mmis:
		var mm: MultiMesh = (mmis[kind] as MultiMeshInstance3D).multimesh
		var buf: PackedFloat32Array = bufs.get(kind, PackedFloat32Array())
		mm.instance_count = buf.size() / 16
		if mm.instance_count > 0:
			mm.buffer = buf


## Pose une liste de plantes sur le relief : tampons bruts par sorte (12 flottants
## de repère + 4 de couleur).
func _ground(items: Array, field: BastideHeightField, ctx: BastideGardenContext) -> Dictionary:
	var xf := site.global_transform
	var lists := {}
	# Une sorte à la fois, dans un tampon local (un PackedFloat32Array rangé dans
	# un dictionnaire serait recopié à chaque ajout).
	for kind in _mmis:
		var buf := PackedFloat32Array()
		for e: Array in items:
			if int(e[0]) != kind:
				continue
			var p2: Vector2 = e[1]
			var w := xf * Vector3(p2.x, 0.0, p2.y)
			if field:
				# Pas de sol ici (mur de palier) : pas de plante plutôt qu'une plante en l'air.
				w.y = BastideWildScatter.ground(ctx, field, p2, w)
				if is_nan(w.y):
					continue
			var b := Basis(Vector3.UP, float(e[2]))
			var col: Color = e[3]
			buf.append_array([b.x.x, b.y.x, b.z.x, w.x, b.x.y, b.y.y, b.z.y, w.y, b.x.z, b.y.z, b.z.z, w.z,
				col.r, col.g, col.b, 1.0])
		lists[kind] = buf
	return lists
