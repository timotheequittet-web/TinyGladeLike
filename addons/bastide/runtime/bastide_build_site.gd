class_name BastideBuildSite
extends Node3D
## Chantier de construction en jeu : il possède les murs et les maisons posés par
## le joueur, chacun décrit par un « enregistrement » (un simple Dictionary).
##
## Toute modification passe par apply_record(id, record) : créer (record d'un id
## inconnu), modifier (id connu) ou supprimer (record null). C'est ce qui rend
## l'annulation triviale (on réapplique l'ancien record) et la sauvegarde aussi
## (to_data / from_data ne manipulent que des records).
##
## Format d'un record :
##   kind    : "wall", "house", "path" (chemin), "torii", "fence" (clôture basse),
##             "plants" (massif ; un seul point = un arbre) ou "terrace" (terrasse
##             de bois ; contre une maison, un engawa), "forest" (forêt) ou
##             "pond" (jardin d'eau : étang creusé dans le relief),
##             "farm" (cultures : potager, rizière en terrasses, champ de thé),
##             "statue" (statue sur socle : [centre, regard], height, civ, variant),
##             "keep" (donjon de château : [centre, façade], storeys)
##   points  : PackedVector3Array, en coordonnées du chantier (points de contrôle
##             du mur, angles de la maison). Chantier à l'origine = coordonnées monde.
##   closed  : bool (murs : enceinte fermée)
##   seed    : int
##   floors  : int (maisons ; 0 = style)
##   shape   : int (maisons ; BastideSilhouette.Kind, 0 = automatique)
##   door    : int (maisons, facultatif : côté de la porte, -1 = automatique)
##   height  : float (murs ; 0 = style)
##   variant : int (clôtures : 0 pierres sèches, 1 bambou)
##   entry   : int (terrasses, facultatif : côté des marches, -1 = automatique)
##   pond_kind : int (étangs : BastidePondBuilder.Kind, jardin / onsen / mare)
##   farm_kind : int (champs : BastideFarmBuilder.Kind, potager / rizière / thé)
##   width   : float (chemins, facultatif : largeur ; large = escaliers monumentaux)
##   civ     : String (statues : dossier kit/statues/<civ>/ des modèles .glb)
##   style   : chemin du .tres de style

## Maisons lointaines fusionnées par quartier (voir BastideCityLod).
@export var city_lod := true
## Groupes d'arbres et de plantes de toutes les forêts réunis par case (BastideInstanceBatch).
@export var batch_instances := true

signal structure_added(id: int)
signal structure_changed(id: int)
signal structure_removed(id: int)
## Aperçu pendant un geste (déplacer, tourner, tirer une poignée) : la structure a
## bougé ou changé de forme, mais sa génération complète (collisions, voisins,
## habillage, herbe) n'arrivera qu'à la fin du geste, avec structure_changed.
signal structure_previewed(id: int)

## Durée de l'apparition (pousse depuis le sol) et de la disparition.
@export var rise_time := 0.9
@export var sink_time := 0.55
## Couche de collision des structures posées (pour les retrouver sous la souris).
@export_flags_3d_physics var structure_layer := 1
## Petits nuages de poussière quand une structure sort de terre ou y retourne.
@export var dust := true
@export var dust_color := Color(0.78, 0.71, 0.58, 0.3)
## Jardin automatique : galets, plantes au pied des murs et des maisons, touffes au
## bord des chemins. Il suit tout seul chaque changement du chantier.
@export var auto_garden := true
## Style du jardin automatique (vide : style par défaut).
@export var garden_style: BastideStyle:
	set(value):
		garden_style = value
		if garden:
			garden.style = value

## Le jardin automatique (null si auto_garden est faux).
var garden: BastideGarden

var _nodes := {}    # id -> BastideStructure
var _records := {}  # id -> Dictionary
var _next_id := 1
var _style_cache := {}
var _dust_texture: Texture2D
var _live := {}  # id -> true : structures en cours de geste (voir end_live)


func _ready() -> void:
	BastideWarmup.prepare()
	if city_lod and get_node_or_null(^"Quartiers") == null:
		var lod := BastideCityLod.new()
		lod.name = "Quartiers"
		lod.site = self
		add_child(lod)
	if batch_instances and get_node_or_null(^"Bois") == null:
		var batch := BastideInstanceBatch.new()
		batch.name = "Bois"
		batch.site = self
		add_child(batch)
	if auto_garden and garden == null:
		garden = BastideGarden.new()
		garden.name = "Jardin"
		garden.style = garden_style
		garden.generate_collision = false
		add_child(garden)


## Voisinage de tout le chantier (pour placer un torii, par exemple), en
## coordonnées du chantier.
## Contexte (descriptions de toutes les structures), gardé en cache : le décor
## autour de la caméra (lisière, herbe) le demande souvent et le recalculer coûte
## cher dans une grande ville. Invalidé à chaque création, modification, aperçu,
## suppression ou régénération de structure.
var _ctx_cache: BastideGardenContext


func invalidate_context() -> void:
	_ctx_cache = null


func _watch_node(node: BastideStructure) -> void:
	if not node.rebuilt.is_connected(_on_node_rebuilt):
		node.rebuilt.connect(_on_node_rebuilt)


func _on_node_rebuilt(_stats: Dictionary) -> void:
	_ctx_cache = null


func context() -> BastideGardenContext:
	if _ctx_cache != null:
		return _ctx_cache
	_ctx_cache = _context_now()
	return _ctx_cache


func _context_now() -> BastideGardenContext:
	var entries: Array = []
	var to_local := global_transform.affine_inverse() if is_inside_tree() else Transform3D.IDENTITY
	for id in _nodes:
		var node: BastideStructure = _nodes[id]
		if node and node.context_enabled and node.is_inside_tree():
			var d := node.describe()
			if not d.is_empty():
				entries.append(BastideGardenContext.transform_entry(d, to_local))
	return BastideGardenContext.from_entries(entries)


func new_id() -> int:
	_next_id += 1
	return _next_id - 1


func ids() -> Array:
	return _records.keys()


func has(id: int) -> bool:
	return _records.has(id)


## Copie de l'enregistrement d'une structure (null si elle n'existe pas).
func get_record(id: int) -> Variant:
	return copy_record(_records[id]) if _records.has(id) else null


func node_of(id: int) -> BastideStructure:
	return _nodes.get(id) as BastideStructure


## Id d'une structure, ou d'un nœud qui lui appartient (collision, mesh). -1 sinon.
func id_of(node: Node) -> int:
	while node != null and node != self:
		if node is BastideStructure:
			for id in _nodes:
				if _nodes[id] == node:
					return id
			return -1
		node = node.get_parent()
	return -1


static func copy_record(rec: Dictionary) -> Dictionary:
	var c := rec.duplicate(true)
	c["points"] = PackedVector3Array(rec.get("points", PackedVector3Array()))
	return c


## Crée, modifie ou supprime (record null) la structure `id`.
## animate : pousse depuis le sol à la création, s'enfonce à la suppression,
## petit tassement à la modification.
func apply_record(id: int, rec: Variant, animate := true) -> void:
	_ctx_cache = null
	if rec == null:
		_remove(id, animate)
		return
	var r: Dictionary = copy_record(rec)
	var node := node_of(id)
	if node == null:
		node = make_node(r)
		_nodes[id] = node
		_records[id] = r
		_next_id = maxi(_next_id, id + 1)
		_watch_node(node)
		add_child(node)
		configure(node, r)
		node.generate_collision = true
		node.collision_layer = structure_layer
		if animate:
			_rise(node)
		if r.get("kind", "") in ["terrace", "house"]:
			_sync_engawa_doors()
		structure_added.emit(id)
		return
	if node.is_queued_for_deletion():
		return
	_records[id] = r
	if _live.erase(id):
		node.live_edit = false
	configure(node, r)
	if animate:
		_settle(node)
	if r.get("kind", "") in ["terrace", "house"]:
		_sync_engawa_doors()
	structure_changed.emit(id)


# --- Gestes en direct --------------------------------------------------------------
# Pendant un geste, on évite de tout régénérer à chaque image : déplacer et tourner
# ne font que bouger le nœud (rien n'est recalculé), tirer une poignée régénère la
# forme seule (sans collisions ni voisins). end_live fait la génération complète.

## Déplace ou tourne des structures d'un seul coup : `delta` s'applique au nœud
## (dans le repère du chantier) et `recs[i]` est le record déjà transformé de `ids[i]`.
func move_live(ids: Array, recs: Array, delta: Transform3D) -> void:
	for i in ids.size():
		var id: int = ids[i]
		var node := node_of(id)
		if node == null or node.is_queued_for_deletion():
			continue
		_records[id] = copy_record(recs[i])
		node.transform = delta * node.transform
		_live[id] = true
		_ctx_cache = null
		structure_previewed.emit(id)


## Change la forme d'une structure en aperçu léger (poignée tirée).
func reshape_live(id: int, rec: Dictionary) -> void:
	var node := node_of(id)
	if node == null or node.is_queued_for_deletion():
		return
	_records[id] = copy_record(rec)
	node.live_edit = true
	configure(node, _records[id])
	_live[id] = true
	_ctx_cache = null
	structure_previewed.emit(id)


func is_live(id: int) -> bool:
	return _live.has(id)


## Fin du geste : une seule génération complète par structure touchée.
func end_live(settle := true) -> void:
	if _live.is_empty():
		return
	var ids := _live.keys()
	_live = {}
	_sync_engawa_doors()
	for id: int in ids:
		var node := node_of(id)
		if node == null or node.is_queued_for_deletion():
			continue
		node.live_edit = false
		configure(node, _records[id])
		node.queue_rebuild()
		if settle:
			_settle(node)
		structure_changed.emit(id)


## Adopte une structure d'aperçu (déjà dans l'arbre, déjà générée) comme structure
## définitive : pas de régénération, elle passe juste du fantôme au solide.
func adopt(id: int, node: BastideStructure, rec: Dictionary) -> void:
	var r := copy_record(rec)
	if node.get_parent() != self:
		node.reparent(self)
	_nodes[id] = node
	_records[id] = r
	_next_id = maxi(_next_id, id + 1)
	_ctx_cache = null
	_watch_node(node)
	configure(node, r)
	node.generate_collision = true
	node.collision_layer = structure_layer
	node.mesh_overlay = null
	node.context_enabled = true
	var tw := node.create_tween().set_parallel()
	tw.tween_property(node, "mesh_transparency", 0.0, 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void: node.mesh_casts_shadow = true).set_delay(0.12)
	_settle(node)
	_puff(r)
	if r.get("kind", "") in ["terrace", "house"]:
		_sync_engawa_doors()
	structure_added.emit(id)


func clear(animate := false) -> void:
	for id in _records.keys():
		_remove(id, animate)


## Nouveau nœud (pas encore dans l'arbre) pour un record.
func make_node(rec: Dictionary) -> BastideStructure:
	var node: BastideStructure
	match String(rec.get("kind", "wall")):
		"house":
			node = BastideBuilding.new()
			node.name = "Maison"
		"path":
			node = BastidePath.new()
			node.name = "Chemin"
		"torii":
			node = BastideTorii.new()
			node.name = "Torii"
		"fence":
			node = BastideFence.new()
			node.name = "Cloture"
		"plants":
			node = BastidePlanting.new()
			node.name = "Massif"
		"terrace":
			node = BastideTerrace.new()
			node.name = "Terrasse"
		"forest":
			node = BastideForest.new()
			node.name = "Foret"
		"pond":
			node = BastidePond.new()
			node.name = "Etang"
		"farm":
			node = BastideFarm.new()
			node.name = "Champ"
		"hill":
			node = BastideHill.new()
			node.name = "Colline"
		"plateau":
			node = BastidePlateau.new()
			node.name = "Palier"
		"statue":
			node = BastideStatue.new()
			node.name = "Statue"
		"keep":
			node = BastideKeep.new()
			node.name = "Donjon"
		_:
			node = BastideWall.new()
			node.name = "Mur"
	node.generate_collision = false
	var pts: PackedVector3Array = rec.get("points", PackedVector3Array())
	if pts.size() > 0:
		var c := BastideStroke.centroid(pts)
		node.position = Vector3(c.x, pts[0].y, c.z)
	return node


## Recopie un record sur un nœud (points en coordonnées locales du nœud).
func configure(node: BastideStructure, rec: Dictionary) -> void:
	var st := style_of(rec)
	if node.style != st:
		node.style = st
	if node.seed != int(rec.get("seed", 1)):
		node.seed = int(rec.get("seed", 1))
	# Repère du nœud sans son échelle (animée quand la structure sort de terre) ; il
	# peut être tourné : une structure tournée en direct garde sa forme locale.
	var to_local := Transform3D(node.transform.basis.orthonormalized(), node.position).affine_inverse()
	var local := PackedVector3Array()
	for p: Vector3 in rec.get("points", PackedVector3Array()):
		local.append(to_local * p)
	if node is BastideBuilding:
		var b := node as BastideBuilding
		var f := int(rec.get("floors", 0))
		if b.floors != f:
			b.floors = f
		var shape := int(rec.get("shape", BastideSilhouette.Kind.AUTO))
		if b.silhouette != shape:
			b.silhouette = shape
		var door := int(rec.get("door", -1))
		if b.door_facade != door:
			b.door_facade = door
		var at := float(rec.get("door_at", -1.0))
		if not is_equal_approx(b.door_at, at):
			b.door_at = at
		_set_engawa_doors(b, rec)
		b.set_footprint(local)
	elif node is BastideWall:
		var w := node as BastideWall
		var h := float(rec.get("height", 0.0))
		if w.height != h:
			w.height = h
		var closed := bool(rec.get("closed", false))
		w.set_points(BastideStroke.wall_path(local, closed, st.get_wall_style().station_spacing), closed)
	elif node is BastidePath:
		var pa := node as BastidePath
		var pw := float(rec.get("width", 0.0))
		if not is_equal_approx(pa.width, pw):
			pa.width = pw
		pa.set_points(BastideStroke.wall_path(local, false, 0.4))
	elif node is BastideStatue:
		var su := node as BastideStatue
		var sh := float(rec.get("height", 9.0))
		if not is_equal_approx(su.height, sh):
			su.height = sh
		var civ := String(rec.get("civ", ""))
		if su.civilisation != civ:
			su.civilisation = civ
		var sv := int(rec.get("variant", 0))
		if su.variant != sv:
			su.variant = sv
		su.set_points(local)
	elif node is BastideKeep:
		var kp := node as BastideKeep
		var ks := int(rec.get("storeys", 5))
		if kp.storeys != ks:
			kp.storeys = ks
		kp.set_points(local)
	elif node is BastideFence:
		var fe := node as BastideFence
		var closed := bool(rec.get("closed", false))
		var v := int(rec.get("variant", 0))
		if int(fe.variant) != v:
			fe.variant = v
		fe.set_points(BastideStroke.wall_path(local, closed, 0.45), closed)
	elif node is BastideTorii:
		if local.size() >= 2:
			(node as BastideTorii).set_points(BastideGardenRules.fit_torii(local[0], local[1]))
	elif node is BastideTerrace:
		var t := node as BastideTerrace
		var e := int(rec.get("entry", -1))
		if t.entry_side != e:
			t.entry_side = e
		t.set_footprint(local)
	elif node is BastideForest:
		var fo := node as BastideForest
		var fk := int(rec.get("forest_kind", 0))
		if int(fo.forest_kind) != fk:
			fo.forest_kind = fk
		# Bosquets de ville : arbres plus petits, plus ou moins serrés.
		var ts := float(rec.get("tree_scale", 1.0))
		if not is_equal_approx(fo.tree_scale, ts):
			fo.tree_scale = ts
		var dn := float(rec.get("density", 1.0))
		if not is_equal_approx(fo.density, dn):
			fo.density = dn
		fo.set_footprint(local)
	elif node is BastidePond:
		var po := node as BastidePond
		var pk := int(rec.get("pond_kind", 0))
		if int(po.pond_kind) != pk:
			po.pond_kind = pk
		po.set_footprint(local)
	elif node is BastideHill:
		(node as BastideHill).set_footprint(local)
	elif node is BastidePlateau:
		var pl := node as BastidePlateau
		var lv := float(rec.get("level", NAN))
		if not is_nan(lv) and (is_nan(pl.level) or not is_equal_approx(pl.level, lv)):
			pl.level = lv
		var sl := float(rec.get("slope", 0.0))
		if not is_equal_approx(pl.slope, sl):
			pl.slope = sl
		var sr := float(rec.get("reach", 20.0))
		if not is_equal_approx(pl.slope_reach, sr):
			pl.slope_reach = sr
		pl.set_footprint(local)
	elif node is BastideFarm:
		var fa := node as BastideFarm
		var fk := int(rec.get("farm_kind", 0))
		if int(fa.farm_kind) != fk:
			fa.farm_kind = fk
		fa.set_footprint(local)
	elif node is BastidePlanting:
		(node as BastidePlanting).set_points(local if local.size() < 2 else BastideStroke.wall_path(local, false, 0.5))


## Portes qu'ouvrent les engawa collés contre cette maison : Vector2(côté, place 0..1).
## Une terrasse posée devant la porte principale ne perce pas de porte en plus : elle
## sert d'entrée (`main_door` : place de la porte principale dans le chantier, ou INF).
func engawa_doors(house: Dictionary, main_door := Vector3.INF) -> Array:
	var out: Array = []
	var hp: PackedVector3Array = house.get("points", PackedVector3Array())
	if hp.size() < 3:
		return out
	for id in _records:
		var t: Dictionary = _records[id]
		if t.get("kind", "") != "terrace":
			continue
		var tp: PackedVector3Array = t["points"]
		var counts := {}
		for q in tp:
			for i in hp.size():
				var a := Vector2(hp[i].x, hp[i].z)
				var b := Vector2(hp[(i + 1) % hp.size()].x, hp[(i + 1) % hp.size()].z)
				var qq := Vector2(q.x, q.z)
				if qq.distance_to(Geometry2D.get_closest_point_to_segment(qq, a, b)) < BastideTerraceRules.HOUSE_GAP + 0.35:
					counts[i] = int(counts.get(i, 0)) + 1
		if main_door != Vector3.INF and _door_faces(main_door, hp, tp):
			continue
		for i: int in counts:
			if counts[i] < 2:
				continue
			var a := Vector2(hp[i].x, hp[i].z)
			var b := Vector2(hp[(i + 1) % hp.size()].x, hp[(i + 1) % hp.size()].z)
			var c := BastideStroke.centroid(tp)
			var len2 := (b - a).length_squared()
			if len2 < 1e-4:
				continue
			out.append(Vector2(i, snappedf(clampf((Vector2(c.x, c.z) - a).dot(b - a) / len2, 0.0, 1.0), 0.01)))
			break
	out.sort()
	return out


## Terrasses collées contre la maison (contours à plat, repère du chantier).
func _hugging_terraces(house: Dictionary) -> Array:
	var out: Array = []
	var hp: PackedVector3Array = house.get("points", PackedVector3Array())
	for id in _records:
		var t: Dictionary = _records[id]
		if t.get("kind", "") != "terrace":
			continue
		var tp: PackedVector3Array = t["points"]
		var near := 0
		for q in tp:
			if _near_poly(q, hp, BastideTerraceRules.HOUSE_GAP + 0.35):
				near += 1
		if near >= 2:
			out.append(tp)
	return out


## Vrai si la terrasse est DEVANT la porte (le milieu de la porte, avancé hors de la
## façade, tombe sur elle) : elle sert alors d'entrée. Une terrasse qui passe juste à
## côté de la porte la laisse où elle est.
static func _door_faces(door: Vector3, house: PackedVector3Array, terrace: PackedVector3Array) -> bool:
	var q := Vector2(door.x, door.z)
	var hp := PackedVector2Array()
	for v in house:
		hp.append(Vector2(v.x, v.z))
	var tp := PackedVector2Array()
	for v in terrace:
		tp.append(Vector2(v.x, v.z))
	if hp.size() < 3 or tp.size() < 3:
		return false
	var best := INF
	var n := Vector2.ZERO
	for i in hp.size():
		var a := hp[i]
		var b := hp[(i + 1) % hp.size()]
		var d := q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b))
		if d < best and a.distance_to(b) > 1e-3:
			best = d
			var e := (b - a).normalized()
			n = Vector2(e.y, -e.x)
	if Geometry2D.is_point_in_polygon(q + n * 0.1, hp):
		n = -n
	return Geometry2D.is_point_in_polygon(q + n * (BastideTerraceRules.HOUSE_GAP + 0.4), tp)


static func _near_poly(p: Vector3, poly: PackedVector3Array, dist: float) -> bool:
	var q := Vector2(p.x, p.z)
	var flat := PackedVector2Array()
	for v in poly:
		flat.append(Vector2(v.x, v.z))
	if Geometry2D.is_point_in_polygon(q, flat):
		return true
	for i in flat.size():
		if q.distance_to(Geometry2D.get_closest_point_to_segment(q, flat[i], flat[(i + 1) % flat.size()])) < dist:
			return true
	return false


## Portes en plus et terrasses devant les portes d'une maison.
func _set_engawa_doors(b: BastideBuilding, rec: Dictionary) -> void:
	var main := Vector3.INF
	var hp: PackedVector3Array = rec.get("points", PackedVector3Array())
	var side := int(rec.get("door", -1))
	if side >= 0 and side < hp.size():
		var at := float(rec.get("door_at", -1.0))
		main = hp[side].lerp(hp[(side + 1) % hp.size()], at if at >= 0.0 else 0.5)
	else:
		for d: Dictionary in b.last_anchors.get("doors", []):
			if d.get("main", true):
				main = Transform3D(b.transform.basis.orthonormalized(), b.position) * (d["pos"] as Vector3)
		main.y = 0.0
	var extra := engawa_doors(rec, main)
	var neighbours := _linked_houses(rec)
	extra.append_array(neighbours["doors"])
	if extra != b.extra_doors:
		b.extra_doors = extra
	var covered := _hugging_terraces(rec)
	var only_terraces := covered.duplicate()
	covered.append_array(neighbours["polys"])
	if covered != b.covered_by:
		b.covered_by = covered
	var party: Array = []
	for i in neighbours["polys"].size():
		party.append({"poly": neighbours["polys"][i], "floors": neighbours["floors"][i]})
	if party != b.party_walls:
		b.party_walls = party
	# Terrasse devant la porte principale : la porte se centre sur elle.
	var aligned := Vector2(-1, -1)
	if main != Vector3.INF:
		for tp: PackedVector3Array in only_terraces:
			if not _door_faces(main, hp, tp):
				continue
			var best := -1
			var best_d := INF
			var q := Vector2(main.x, main.z)
			for i in hp.size():
				var a := Vector2(hp[i].x, hp[i].z)
				var bb := Vector2(hp[(i + 1) % hp.size()].x, hp[(i + 1) % hp.size()].z)
				var d := q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, bb))
				if d < best_d:
					best_d = d
					best = i
			var a2 := Vector2(hp[best].x, hp[best].z)
			var b2 := Vector2(hp[(best + 1) % hp.size()].x, hp[(best + 1) % hp.size()].z)
			var c := BastideStroke.centroid(tp)
			var len2 := (b2 - a2).length_squared()
			if len2 > 1e-4:
				aligned = Vector2(best, snappedf(clampf((Vector2(c.x, c.z) - a2).dot(b2 - a2) / len2, 0.0, 1.0), 0.01))
			break
	if aligned != b.door_aligned:
		b.door_aligned = aligned


## Maisons accolées : un passage entre les deux, au milieu du mur commun.
## {doors: [Vector2(côté, place)], polys: [contours des voisines], floors: [leurs étages]}.
func _linked_houses(house: Dictionary) -> Dictionary:
	var doors: Array = []
	var polys: Array = []
	var floors: Array = []
	var hp: PackedVector3Array = house.get("points", PackedVector3Array())
	if hp.size() < 3:
		return {"doors": doors, "polys": polys, "floors": floors}
	# Maison de ville (« mitoyen ») : le mur commun reste plein, pas de passage.
	var party := bool(house.get("mitoyen", false))
	var box := AABB(hp[0], Vector3.ZERO)
	for v in hp:
		box = box.expand(v)
	box = box.grow(0.5)
	for id in _records:
		var o: Dictionary = _records[id]
		if o.get("kind", "") != "house" or o == house:
			continue
		var op: PackedVector3Array = o["points"]
		if op == hp or op.is_empty():
			continue
		# Loin : inutile de comparer les murs un à un (une ville compte des centaines
		# de maisons).
		var obox := AABB(op[0], Vector3.ZERO)
		for v in op:
			obox = obox.expand(v)
		obox.position.y = box.position.y
		obox.size.y = box.size.y
		if not box.intersects(obox):
			continue
		var linked := false
		for i in hp.size():
			var a := Vector2(hp[i].x, hp[i].z)
			var b := Vector2(hp[(i + 1) % hp.size()].x, hp[(i + 1) % hp.size()].z)
			var L := a.distance_to(b)
			if L < 1.5:
				continue
			var dir := (b - a) / L
			var nrm := Vector2(-dir.y, dir.x)
			for j in op.size():
				var c := Vector2(op[j].x, op[j].z)
				var d := Vector2(op[(j + 1) % op.size()].x, op[(j + 1) % op.size()].z)
				if absf(dir.cross((d - c).normalized())) > 0.03:
					continue
				if absf((c - a).dot(nrm)) > 0.12 or absf((d - a).dot(nrm)) > 0.12:
					continue
				# Recouvrement des deux murs le long de la façade.
				var t0 := maxf(0.0, minf((c - a).dot(dir), (d - a).dot(dir)))
				var t1 := minf(L, maxf((c - a).dot(dir), (d - a).dot(dir)))
				if t1 - t0 < 2.0:
					continue
				if not party:
					doors.append(Vector2(i, snappedf((t0 + t1) * 0.5 / L, 0.01)))
				linked = true
		if linked:
			polys.append(op)
			floors.append(int(o.get("floors", 0)))
	doors.sort()
	return {"doors": doors, "polys": polys, "floors": floors}


## Un engawa posé, bougé ou retiré : les maisons voisines ouvrent (ou referment) une porte.
func _sync_engawa_doors() -> void:
	for id in _records:
		var r: Dictionary = _records[id]
		var node := node_of(id)
		if r.get("kind", "") != "house" or not node is BastideBuilding or node.is_queued_for_deletion():
			continue
		_set_engawa_doors(node as BastideBuilding, r)


func style_of(rec: Dictionary) -> BastideStyle:
	var path: String = rec.get("style", "")
	if path.is_empty():
		return null
	if not _style_cache.has(path):
		_style_cache[path] = load(path)
	var st := _style_cache[path] as BastideStyle
	# Couleurs choisies par le joueur pour cette structure (murs, bois, toit).
	var colors: Variant = rec.get("colors")
	if st and colors is Dictionary and not (colors as Dictionary).is_empty():
		return st.tinted(colors)
	return st


# --- Sauvegarde ------------------------------------------------------------------

## Toutes les structures, en données simples (convertibles en JSON).
func to_data() -> Array:
	var out := []
	var keys := _records.keys()
	keys.sort()
	for id in keys:
		var r: Dictionary = _records[id]
		var pts := []
		for p: Vector3 in r["points"]:
			pts.append([snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)])
		# Copie complète : la sauvegarde peut s'écrire sur un fil de calcul pendant
		# que le joueur continue de construire.
		var d := r.duplicate(true)
		d["points"] = pts
		d["id"] = id
		out.append(d)
	return out


## Remplace le chantier par des données de to_data(). `stagger` : délai entre deux
## apparitions (0 = tout d'un coup), pour une jolie arrivée au lancement.
func from_data(data: Array, animate := true, stagger := 0.0) -> void:
	clear(false)
	var i := 0
	for d: Dictionary in data:
		var rec := d.duplicate()
		var pts := PackedVector3Array()
		for p: Array in d.get("points", []):
			pts.append(Vector3(p[0], p[1], p[2]))
		rec["points"] = pts
		rec["seed"] = int(rec.get("seed", 1))
		rec["floors"] = int(rec.get("floors", 0))
		var id := int(rec.get("id", new_id()))
		rec.erase("id")
		if stagger > 0.0 and i > 0:
			_records[id] = copy_record(rec)  # réserve l'id tout de suite
			get_tree().create_timer(stagger * i).timeout.connect(func() -> void:
				_records.erase(id)
				apply_record(id, rec, animate))
		else:
			apply_record(id, rec, animate)
		i += 1


# --- Animations ------------------------------------------------------------------

func _remove(id: int, animate: bool) -> void:
	var node := node_of(id)
	var rec: Variant = _records.get(id)
	_live.erase(id)
	_nodes.erase(id)
	_records.erase(id)
	if rec != null and (rec as Dictionary).get("kind", "") in ["terrace", "house"]:
		_sync_engawa_doors()
	if node == null:
		return
	_ctx_cache = null
	structure_removed.emit(id)
	# Les voisins (jardin, clôtures, chemins) l'oublient tout de suite.
	node.context_enabled = false
	if not animate or not node.is_inside_tree():
		node.queue_free()
		return
	node.generate_collision = false
	node.mesh_casts_shadow = false
	var tw := node.create_tween().set_parallel()
	tw.tween_property(node, "scale:y", 0.02, sink_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(node, "mesh_transparency", 1.0, sink_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(node.queue_free)
	if rec != null:
		_puff(rec)


## La structure sort de terre dès que son mesh est prêt.
func _rise(node: BastideStructure) -> void:
	node.scale = Vector3(1, 0.02, 1)
	node.mesh_transparency = 0.6
	node.mesh_casts_shadow = false
	var start := func(_stats: Dictionary) -> void:
		var tw := node.create_tween().set_parallel()
		tw.tween_property(node, "scale:y", 1.0, rise_time).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		tw.tween_property(node, "mesh_transparency", 0.0, rise_time * 0.5).set_trans(Tween.TRANS_SINE)
		# Sortie de terre finie : le contexte (décrit à l'échelle) est à refaire.
		tw.tween_callback(invalidate_context).set_delay(rise_time + 0.01)
		tw.tween_callback(func() -> void: node.mesh_casts_shadow = true).set_delay(rise_time * 0.3)
		var id := id_of(node)
		if id >= 0:
			_puff(_records[id])
	node.rebuilt.connect(start, CONNECT_ONE_SHOT)


## Petit tassement : la structure « se pose » après une retouche.
func _settle(node: BastideStructure) -> void:
	var tw := node.create_tween()
	tw.tween_property(node, "scale", Vector3(1.0, 0.97, 1.0), 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## Nuage de poussière le long du pied d'une structure.
func _puff(rec: Dictionary) -> void:
	if not dust or not is_inside_tree():
		return
	var pts: PackedVector3Array = rec.get("points", PackedVector3Array())
	if pts.size() == 1:
		pts = PackedVector3Array([pts[0] + Vector3(-0.8, 0, 0), pts[0] + Vector3(0.8, 0, 0)])
	if pts.size() < 2:
		return
	var closed: bool = rec.get("kind", "") in ["house", "terrace", "forest", "pond", "farm", "hill", "plateau"] or bool(rec.get("closed", false))
	var emit_pts := PackedVector3Array()
	var path := BastideStroke.resample(pts, 0.6, closed)
	for p in path:
		emit_pts.append(p + Vector3(0, 0.15, 0))
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.85
	p.amount = clampi(emit_pts.size(), 8, 60)
	p.lifetime = 1.6
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
	p.emission_points = emit_pts
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.3
	p.gravity = Vector3(0, -0.3, 0)
	p.damping_min = 1.0
	p.damping_max = 2.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1, 1.4))
	p.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, dust_color)
	grad.set_color(1, Color(dust_color, 0.0))
	p.color_ramp = grad
	var quad := QuadMesh.new()
	quad.size = Vector2(0.55, 0.55)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _soft_dot()
	mat.disable_receive_shadows = true
	quad.material = mat
	p.mesh = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


func _soft_dot() -> Texture2D:
	if _dust_texture == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_dust_texture = t
	return _dust_texture
