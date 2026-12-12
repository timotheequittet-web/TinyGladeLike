class_name BastideDecorLayer
extends Node3D
## Le calque des objets de décor posés à la main (voir BastideDecorCatalog).
##
## Pensé pour des milliers d'objets sans ralentir :
## - un objet n'est pas un nœud : c'est une ligne de données {kind, pos, yaw, scale,
##   tint, variant, on} ;
## - le rendu passe par des groupes d'instances (MultiMesh), un par sorte d'objet et
##   par case de terrain : la carte graphique dessine toutes les lanternes d'une
##   case en un seul appel, et une case hors champ ou trop lointaine n'est pas
##   dessinée du tout ;
## - poser ou retirer un objet ne refait que son groupe (quelques microsecondes),
##   jamais le reste de la ville ; aucune structure voisine n'est régénérée.
##
## `pos` est dans le repère du chantier : x et z au sol, y = hauteur au-dessus du
## sol (0 pour un objet posé par terre, la hauteur du plancher pour un objet posé
## sur une terrasse). Les objets suivent donc le relief quand il change.

## Un objet a été posé, modifié ou retiré.
signal changed
## Les lanternes posées ont changé (BastideLife refait ses lumières).
signal lights_changed
## Un objet qui dégage l'herbe a changé (BastideGrass refait son masque).
signal ground_changed

const Catalog := preload("res://addons/bastide/core/decor/bastide_decor_catalog.gd")
## Taille des cases par taille d'objet (m) : petites cases pour les petits objets
## (ils disparaissent tôt, par petits paquets), grandes pour ceux qu'on voit de loin.
const CELLS := [16.0, 24.0, 48.0]

@export var site: BastideBuildSite
## Couche de collision des objets (le promeneur bute dessus ; l'outil de
## construction ne les prend pas pour des structures).
@export_flags_3d_physics var collision_layer := 8
@export var with_collision := true

var _items := {}          # id -> objet (avec ses caches "_c", "_g", "_xf")
var _next_id := 1
var _groups := {}         # clé de groupe -> {cell, ids: {id: true}, nodes: [MultiMeshInstance3D]}
var _cell_items := {}     # Vector3i(taille, cx, cz) -> {id: true}
var _bodies := {}         # case -> StaticBody3D
var _dirty_groups := {}
var _dirty_bodies := {}
var _hidden := {}         # objets tenus par l'outil (sortis des groupes le temps du geste)
var _lit := {}            # objets lumineux
var _clearing := {}       # objets qui dégagent l'herbe
var _supported := {}      # objets posés sur une structure
var _support_at := {}     # structure porteuse -> son centre (pour suivre ses déplacements)
var _flush_queued := false
var _lights_dirty := true
var _lights_big := PackedVector3Array()
var _lights_small := PackedVector3Array()
var _lamp := -1.0
var _terrain: BastideTerrain
static var _shapes := {}


func _ready() -> void:
	Catalog.material()
	if site:
		global_transform = site.global_transform
		site.structure_removed.connect(_on_structure_removed)
		site.structure_changed.connect(_on_structure_changed)
	_find_terrain()
	if not Engine.is_editor_hint() and DisplayServer.get_name() != "headless":
		Catalog.prewarm()


func _process(_delta: float) -> void:
	# Le papier des lanternes s'allume avec le soir (même état que le reste du hameau).
	var lamp := BastideGlow.lamps * (0.6 + 0.4 * BastideGlow.night) if BastideGlow.cycle else 0.35
	if absf(lamp - _lamp) > 0.004:
		_lamp = lamp
		Catalog.material().set_shader_parameter(&"lamp", lamp)


func _find_terrain() -> void:
	_terrain = BastideTerrain.find(self)
	if _terrain and not _terrain.changed.is_connected(_on_terrain_changed):
		_terrain.changed.connect(_on_terrain_changed)


# --- Données -----------------------------------------------------------------------

func new_id() -> int:
	_next_id += 1
	return _next_id - 1


func ids() -> Array:
	return _items.keys()


func count() -> int:
	return _items.size()


func has(id: int) -> bool:
	return _items.has(id)


## Copie de l'objet `id` (sans ses caches), ou {} s'il n'existe pas.
func get_item(id: int) -> Dictionary:
	var it: Variant = _items.get(id)
	return _public(it) if it != null else {}


static func _public(it: Dictionary) -> Dictionary:
	return {"kind": it["kind"], "pos": it["pos"], "yaw": it["yaw"], "scale": it["scale"], "tint": it["tint"],
		"variant": it["variant"], "on": it["on"]}


## Objet complet et propre à partir d'un dictionnaire partiel.
static func make_item(kind: String, pos: Vector3, yaw := 0.0, scale := -1.0, tint := Color(0, 0, 0, -1.0), variant := 0, on := 0) -> Dictionary:
	var lim := Catalog.scale_limits(kind)
	return {"kind": kind, "pos": pos, "yaw": yaw,
		"scale": clampf(scale if scale > 0.0 else Catalog.default_scale(kind), lim.x, lim.y),
		"tint": tint if tint.a >= 0.0 else Catalog.default_tint(kind), "variant": variant, "on": on}


## Crée, modifie ou retire (item null) l'objet `id`.
func apply(id: int, item: Variant) -> void:
	_announce(_put(id, item))


## Applique une liste de changements [[id, avant, après], …] (ou les défait) :
## les voisins (lumières, herbe, interface) ne sont prévenus qu'une fois.
func apply_changes(changes: Array, forward := true) -> void:
	var touched := 0
	for c: Array in changes:
		touched |= _put(c[0], c[2] if forward else c[1])
	_announce(touched)


func clear() -> void:
	var touched := 0
	for id: int in _items.keys():
		touched |= _put(id, null)
	_announce(touched)


const _LIGHT := 1
const _GROUND := 2

func _put(id: int, item: Variant) -> int:
	var old: Variant = _items.get(id)
	var touched := 0
	if old != null:
		touched = (_LIGHT if _lit.has(id) else 0) | (_GROUND if _clearing.has(id) else 0)
		_unlink(id, old)
	if item == null:
		_items.erase(id)
		_hidden.erase(id)
		return touched
	var src: Dictionary = item
	var it := make_item(String(src.get("kind", "")), src.get("pos", Vector3.ZERO), float(src.get("yaw", 0.0)),
			float(src.get("scale", -1.0)), src.get("tint", Color(0, 0, 0, -1.0)), int(src.get("variant", 0)), int(src.get("on", 0)))
	if not Catalog.has(it["kind"]):
		_items.erase(id)
		return touched
	_items[id] = it
	_next_id = maxi(_next_id, id + 1)
	_link(id, it)
	return touched | (_LIGHT if _lit.has(id) else 0) | (_GROUND if _clearing.has(id) else 0)


func _announce(touched: int) -> void:
	if touched & _LIGHT:
		_lights_dirty = true
		lights_changed.emit()
	if touched & _GROUND:
		ground_changed.emit()
	changed.emit()
	_queue_flush()


## Sauvegarde compacte : une ligne [sorte, x, hauteur, z, angle, taille, teinte, variante, support] par objet.
func to_data() -> Array:
	var out: Array = []
	for id: int in _items:
		var it: Dictionary = _items[id]
		var p: Vector3 = it["pos"]
		var t: Color = it["tint"]
		out.append([it["kind"], snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001), snappedf(it["yaw"], 0.001),
			snappedf(it["scale"], 0.001), t.to_html(false) if t.a > 0.0 else "", it["variant"], it["on"]])
	return out


func from_data(data: Array) -> void:
	for id: int in _items.keys():
		_put(id, null)
	add_rows(data)


## Ajoute des objets (lignes de to_data) sans toucher à ceux qui sont déjà là.
func add_rows(data: Array) -> void:
	for row: Variant in data:
		if not (row is Array) or (row as Array).size() < 6:
			continue
		var r: Array = row
		var tint := Color(0, 0, 0, 0)
		if r.size() > 6 and String(r[6]) != "":
			tint = Color.html(String(r[6]))
		var it := make_item(String(r[0]), Vector3(float(r[1]), float(r[2]), float(r[3])), float(r[4]), float(r[5]), tint,
				int(r[7]) if r.size() > 7 else 0, int(r[8]) if r.size() > 8 else 0)
		if not Catalog.has(it["kind"]):
			continue
		var id := new_id()
		_items[id] = it
		_link(id, it)
	_announce(_LIGHT | _GROUND)


## Sort un objet des groupes (l'outil le montre lui-même pendant qu'il le déplace) ou l'y remet.
func set_hidden(id: int, hidden: bool) -> void:
	if not _items.has(id) or _hidden.has(id) == hidden:
		return
	if hidden:
		_hidden[id] = true
	else:
		_hidden.erase(id)
	var it: Dictionary = _items[id]
	_dirty_groups[it["_g"]] = true
	_dirty_bodies[it["_c"]] = true
	_queue_flush()


# --- Sol ---------------------------------------------------------------------------

## Hauteur du sol (ou de l'eau si `floats`) au point (x, z) du chantier, dans le repère du calque.
func ground_at(x: float, z: float, floats := false) -> float:
	if _terrain == null and is_inside_tree():
		_find_terrain()   # relief créé après le calque
	var field: BastideHeightField = _terrain.field if _terrain else null
	if field == null:
		return 0.0
	var world := _world()
	var w := world * Vector3(x, 0, z)
	var h := field.height(w.x, w.z)
	if floats:
		var wl := field.water_level(w.x, w.z)
		if wl > h:
			h = wl
	return h - world.origin.y


## Repère du calque dans le monde (le sien propre tant qu'il n'est pas dans l'arbre).
func _world() -> Transform3D:
	return global_transform if is_inside_tree() else transform


## Position et orientation de l'objet dans le repère du calque.
func local_transform(it: Dictionary) -> Transform3D:
	var p: Vector3 = it["pos"]
	var kind: String = it["kind"]
	var y := ground_at(p.x, p.z, bool(Catalog.entry(kind).get("float", false))) + p.y
	return Transform3D(Basis(Vector3.UP, it["yaw"]).scaled(Vector3.ONE * Catalog.instance_scale(kind, it["scale"])), Vector3(p.x, y, p.z))


func world_transform(it: Dictionary) -> Transform3D:
	return _world() * local_transform(it)


## Objets dont le pied est à moins de `radius` (plus une part de leur propre rayon)
## du point (x, z) du chantier : pour la gomme.
func ids_near(x: float, z: float, radius: float) -> Array:
	var out: Array = []
	for cls in CELLS.size():
		var size: float = CELLS[cls]
		var reach := radius + 0.6
		for cx in range(floori((x - reach) / size), floori((x + reach) / size) + 1):
			for cz in range(floori((z - reach) / size), floori((z + reach) / size) + 1):
				var cell: Variant = _cell_items.get(Vector3i(cls, cx, cz))
				if cell == null:
					continue
				for id: int in cell:
					var it: Dictionary = _items[id]
					var p: Vector3 = it["pos"]
					var r := radius + minf(Catalog.radius(it["kind"]) * float(it["scale"]) * 0.5, 0.6)
					if (p.x - x) * (p.x - x) + (p.z - z) * (p.z - z) <= r * r:
						out.append(id)
	return out


func _on_terrain_changed() -> void:
	for id: int in _items:
		var it: Dictionary = _items[id]
		it["_xf"] = local_transform(it)
		_dirty_groups[it["_g"]] = true
	for ck: Vector3i in _bodies:
		_dirty_bodies[ck] = true
	if not _lit.is_empty():
		_lights_dirty = true
		lights_changed.emit()
	_queue_flush()


# --- Objets posés sur une structure ----------------------------------------------------

## Ce qui porte un objet au point (x, z) du chantier : {on, lift}. Une terrasse sous
## ce point : son numéro et la hauteur de son plancher au-dessus du sol ; sinon le sol.
func support_at(x: float, z: float) -> Dictionary:
	return _deck_under(x, z, -1)


## Plancher de terrasse à la verticale du point (celui de `only` s'il est donné), en
## traversant ce qui le couvre (l'avant-toit de la maison au-dessus d'un engawa).
func _deck_under(x: float, z: float, only: int) -> Dictionary:
	var none := {"on": 0, "lift": 0.0}
	if site == null or not is_inside_tree():
		return none
	var w := _world() * Vector3(x, ground_at(x, z), z)
	var q := PhysicsRayQueryParameters3D.create(w + Vector3(0, 9.0, 0), w + Vector3(0, -0.5, 0), site.structure_layer)
	var space := get_world_3d().direct_space_state
	var skip: Array[RID] = []
	for attempt in 6:
		q.exclude = skip
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return none
		var sid := site.id_of(hit["collider"])
		var rec: Variant = site.get_record(sid) if sid >= 0 else null
		var is_deck := rec != null and String((rec as Dictionary).get("kind", "")) == "terrace" and (only < 0 or sid == only)
		if is_deck and (hit["normal"] as Vector3).y >= 0.7:
			return {"on": sid, "lift": maxf((hit["position"] as Vector3).y - w.y, 0.0)}
		if is_deck:
			# Un garde-corps, une marche vue de côté : on continue dessous, à côté.
			q.from = (hit["position"] as Vector3) - Vector3(0, 0.02, 0)
		else:
			skip.append(hit["rid"])
	return none


func _on_structure_removed(sid: int) -> void:
	_support_at.erase(sid)
	if _supported.is_empty():
		return
	var touched := 0
	var any := false
	for id: int in _supported.keys():
		var it: Dictionary = _items[id]
		if int(it["on"]) == sid:
			var item := _public(it)
			item["pos"] = Vector3(it["pos"].x, 0.0, it["pos"].z)
			item["on"] = 0
			touched |= _put(id, item)
			any = true
	if any:
		_announce(touched)


## La structure porteuse a changé : ses objets la suivent si elle a glissé, puis se
## reposent sur elle une fois qu'elle est refaite.
func _on_structure_changed(sid: int) -> void:
	if _supported.is_empty() or site == null:
		return
	var mine: Array = []
	for id: int in _supported:
		if int(_items[id]["on"]) == sid:
			mine.append(id)
	if mine.is_empty():
		return
	var rec: Variant = site.get_record(sid)
	if rec != null:
		var center := _center_of(rec)
		var was: Vector3 = _support_at.get(sid, center)
		_support_at[sid] = center
		var delta := center - was
		if delta.length() > 0.01:
			var touched := 0
			for id: int in mine:
				var item := _public(_items[id])
				item["pos"] = (item["pos"] as Vector3) + Vector3(delta.x, 0.0, delta.z)
				touched |= _put(id, item)
			_announce(touched)
	get_tree().create_timer(0.6).timeout.connect(_resettle.bind(sid, 30))


static func _center_of(rec: Dictionary) -> Vector3:
	var pts: PackedVector3Array = rec.get("points", PackedVector3Array())
	var c := Vector3.ZERO
	for p in pts:
		c += p
	return c / maxf(pts.size(), 1.0)


## Repose sur leur support (ou par terre s'il n'est plus dessous) les objets portés par `sid`.
func _resettle(sid: int, tries := 0) -> void:
	if site == null or not is_inside_tree():
		return
	var node := site.node_of(sid)
	if node == null:
		return
	if (node.is_building() or node.scale.y < 0.995) and tries > 0:
		# Elle se refait encore (ou sort de terre) : on revient un peu plus tard.
		get_tree().create_timer(0.4).timeout.connect(_resettle.bind(sid, tries - 1))
		return
	var touched := 0
	var any := false
	for id: int in _supported.keys():
		if not _items.has(id) or int(_items[id]["on"]) != sid:
			continue
		var it: Dictionary = _items[id]
		var p: Vector3 = it["pos"]
		var deck := _deck_under(p.x, p.z, sid)
		var item := _public(it)
		item["pos"] = Vector3(p.x, float(deck["lift"]), p.z)
		item["on"] = int(deck["on"])
		if not (item["pos"] as Vector3).is_equal_approx(p) or int(item["on"]) != int(it["on"]):
			touched |= _put(id, item)
			any = true
	if any:
		_announce(touched)


# --- Groupes d'instances -----------------------------------------------------------------

func _link(id: int, it: Dictionary) -> void:
	var kind: String = it["kind"]
	var cls := Catalog.size_class(kind)
	var size: float = CELLS[cls]
	var p: Vector3 = it["pos"]
	var ck := Vector3i(cls, floori(p.x / size), floori(p.z / size))
	var gk := "%d,%d,%d|%s" % [ck.x, ck.y, ck.z, Catalog.bucket_key(kind, it["variant"], it["scale"], it["tint"])]
	it["_c"] = ck
	it["_g"] = gk
	it["_xf"] = local_transform(it)
	if not _cell_items.has(ck):
		_cell_items[ck] = {}
	_cell_items[ck][id] = true
	var g: Variant = _groups.get(gk)
	if g == null:
		g = {"cell": ck, "ids": {}, "nodes": []}
		_groups[gk] = g
	g["ids"][id] = true
	_dirty_groups[gk] = true
	var e := Catalog.entry(kind)
	if Catalog.solid_radius(kind) > 0.0:
		_dirty_bodies[ck] = true
	if e.has("light"):
		_lit[id] = true
	if float(e.get("grass", 0.0)) > 0.0:
		_clearing[id] = true
	if int(it["on"]) > 0:
		_supported[id] = true
		if site and not _support_at.has(int(it["on"])):
			var rec: Variant = site.get_record(int(it["on"]))
			if rec != null:
				_support_at[int(it["on"])] = _center_of(rec)


func _unlink(id: int, it: Dictionary) -> void:
	var ck: Vector3i = it["_c"]
	var gk: String = it["_g"]
	if _cell_items.has(ck):
		_cell_items[ck].erase(id)
		if _cell_items[ck].is_empty():
			_cell_items.erase(ck)
	if _groups.has(gk):
		_groups[gk]["ids"].erase(id)
	_dirty_groups[gk] = true
	if Catalog.solid_radius(it["kind"]) > 0.0:
		_dirty_bodies[ck] = true
	_lit.erase(id)
	_clearing.erase(id)
	_supported.erase(id)


func _queue_flush() -> void:
	if _flush_queued or not is_inside_tree():
		return
	_flush_queued = true
	flush.call_deferred()


## Met les groupes à jour tout de suite (sinon : une fois par image, en différé).
func flush() -> void:
	_flush_queued = false
	if not is_inside_tree():
		return
	var gks := _dirty_groups.keys()
	_dirty_groups = {}
	for gk: String in gks:
		_flush_group(gk)
	if with_collision:
		var cks := _dirty_bodies.keys()
		_dirty_bodies = {}
		for ck: Vector3i in cks:
			_flush_body(ck)


func _flush_group(gk: String) -> void:
	var g: Variant = _groups.get(gk)
	if g == null:
		return
	var nodes: Array = g["nodes"]
	if (g["ids"] as Dictionary).is_empty():
		for n: Node in nodes:
			n.queue_free()
		_groups.erase(gk)
		return
	var shown: Array = []
	for id: int in g["ids"]:
		if not _hidden.has(id):
			shown.append(id)
	var first: Dictionary = _items[(g["ids"] as Dictionary).keys()[0]]
	var parts := Catalog.parts(first["kind"], first["variant"], first["scale"], first["tint"])
	if nodes.size() != parts.size():
		for n: Node in nodes:
			n.queue_free()
		nodes.clear()
		for p: Dictionary in parts:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = bool(p["tinted"])
			mm.mesh = p["mesh"]
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = p["mat"]
			mmi.cast_shadow = int(p["shadow"]) as GeometryInstance3D.ShadowCastingSetting
			var vis: Vector2 = p["vis"]
			mmi.visibility_range_begin = vis.x
			mmi.visibility_range_end = vis.y
			add_child(mmi)
			BastideGraphics.scale_ranges(mmi)
			nodes.append(mmi)
	var n := shown.size()
	var plain := PackedFloat32Array()
	var tinted := PackedFloat32Array()
	for pi in parts.size():
		var mmi: MultiMeshInstance3D = nodes[pi]
		mmi.visible = n > 0
		var mm := mmi.multimesh
		if mm.instance_count != n:
			mm.instance_count = n
		if n == 0:
			continue
		if mm.use_custom_data:
			if tinted.is_empty():
				tinted = _buffer(shown, true)
			mm.buffer = tinted
		else:
			if plain.is_empty():
				plain = _buffer(shown, false)
			mm.buffer = plain


func _buffer(shown: Array, with_tint: bool) -> PackedFloat32Array:
	var stride := 16 if with_tint else 12
	var buf := PackedFloat32Array()
	buf.resize(shown.size() * stride)
	var o := 0
	for id: int in shown:
		var it: Dictionary = _items[id]
		var xf: Transform3D = it["_xf"]
		var b := xf.basis
		var p := xf.origin
		buf[o] = b.x.x; buf[o + 1] = b.y.x; buf[o + 2] = b.z.x; buf[o + 3] = p.x
		buf[o + 4] = b.x.y; buf[o + 5] = b.y.y; buf[o + 6] = b.z.y; buf[o + 7] = p.y
		buf[o + 8] = b.x.z; buf[o + 9] = b.y.z; buf[o + 10] = b.z.z; buf[o + 11] = p.z
		if with_tint:
			var t: Color = it["tint"]
			buf[o + 12] = t.r; buf[o + 13] = t.g; buf[o + 14] = t.b
			buf[o + 15] = fposmod(id * 0.6180339, 1.0)
		o += stride
	return buf


func _flush_body(ck: Vector3i) -> void:
	var body: StaticBody3D = _bodies.get(ck)
	var solids: Array = []
	for id: int in _cell_items.get(ck, {}):
		if _hidden.has(id):
			continue
		var it: Dictionary = _items[id]
		var r := Catalog.solid_radius(it["kind"]) * float(it["scale"])
		var h := minf(Catalog.height(it["kind"]) * float(it["scale"]), 3.0)
		if r > 0.0 and h > 0.55:
			solids.append([(it["_xf"] as Transform3D).origin, r, h])
	if solids.is_empty():
		if body:
			body.queue_free()
			_bodies.erase(ck)
		return
	if body == null:
		body = StaticBody3D.new()
		body.name = "Corps_%d_%d_%d" % [ck.x, ck.y, ck.z]
		body.collision_layer = collision_layer
		body.collision_mask = 0
		add_child(body)
		_bodies[ck] = body
	for o in body.get_shape_owners():
		body.remove_shape_owner(o)
	for s: Array in solids:
		var o := body.create_shape_owner(body)
		body.shape_owner_add_shape(o, _shape(s[1], s[2]))
		body.shape_owner_set_transform(o, Transform3D(Basis.IDENTITY, (s[0] as Vector3) + Vector3(0, float(s[2]) * 0.5, 0)))


static func _shape(r: float, h: float) -> CylinderShape3D:
	var key := Vector2i(roundi(r * 20.0), roundi(h * 4.0))
	var s: CylinderShape3D = _shapes.get(key)
	if s == null:
		s = CylinderShape3D.new()
		s.radius = maxf(key.x / 20.0, 0.05)
		s.height = maxf(key.y / 4.0, 0.25)
		_shapes[key] = s
	return s


# --- Sélection à la souris -------------------------------------------------------------

## Objet touché par le rayon (monde) : {id, dist} ou {} si aucun avant `max_dist`.
## `with_hidden` : les objets tenus par l'outil comptent aussi (reprendre en main
## celui qu'on vient de sélectionner).
func pick(from: Vector3, dir: Vector3, max_dist := 400.0, with_hidden := false) -> Dictionary:
	var inv := _world().affine_inverse()
	var o := inv * from
	var d := (inv.basis * dir).normalized()
	var best := -1
	var best_t := max_dist
	for ck: Vector3i in _cell_items:
		var size: float = CELLS[ck.x]
		# La case (un peu élargie : un arbre déborde) est-elle sur le trajet du rayon ?
		if not _ray_hits_rect(o, d, best_t, Rect2(ck.y * size - 3.0, ck.z * size - 3.0, size + 6.0, size + 6.0)):
			continue
		for id: int in _cell_items[ck]:
			if not with_hidden and _hidden.has(id):
				continue
			var it: Dictionary = _items[id]
			var sc: float = it["scale"]
			var t := _ray_cylinder(o, d, (it["_xf"] as Transform3D).origin, maxf(Catalog.radius(it["kind"]) * sc, 0.3),
					maxf(Catalog.height(it["kind"]) * sc, 0.4))
			if t < best_t:
				best_t = t
				best = id
	return {"id": best, "dist": best_t} if best >= 0 else {}


static func _ray_hits_rect(o: Vector3, d: Vector3, max_t: float, r: Rect2) -> bool:
	var t0 := 0.0
	var t1 := max_t
	for axis in 2:
		var oo := o.x if axis == 0 else o.z
		var dd := d.x if axis == 0 else d.z
		var lo := r.position.x if axis == 0 else r.position.y
		var hi := lo + (r.size.x if axis == 0 else r.size.y)
		if absf(dd) < 1e-9:
			if oo < lo or oo > hi:
				return false
			continue
		var a := (lo - oo) / dd
		var b := (hi - oo) / dd
		t0 = maxf(t0, minf(a, b))
		t1 = minf(t1, maxf(a, b))
		if t0 > t1:
			return false
	return true


## Distance le long du rayon jusqu'au cylindre vertical (pied c, rayon r, hauteur h), ou INF.
static func _ray_cylinder(o: Vector3, d: Vector3, c: Vector3, r: float, h: float) -> float:
	var ox := o.x - c.x
	var oz := o.z - c.z
	var a := d.x * d.x + d.z * d.z
	var t_hit := INF
	if a > 1e-9:
		var b := ox * d.x + oz * d.z
		var disc := b * b - a * (ox * ox + oz * oz - r * r)
		if disc >= 0.0:
			var t := (-b - sqrt(disc)) / a
			if t > 0.0:
				var y := o.y + d.y * t
				if y >= c.y - 0.05 and y <= c.y + h:
					t_hit = t
	if absf(d.y) > 1e-6:
		var t2 := (c.y + h - o.y) / d.y
		if t2 > 0.0 and t2 < t_hit:
			var px := o.x + d.x * t2 - c.x
			var pz := o.z + d.z * t2 - c.z
			if px * px + pz * pz <= r * r:
				t_hit = t2
	return t_hit


# --- Pour les autres systèmes ---------------------------------------------------------------

## Points lumineux des lanternes posées (monde) : `small` = lampions et petites lanternes de papier.
func light_points(small := false) -> PackedVector3Array:
	if _lights_dirty:
		_lights_dirty = false
		_lights_big = PackedVector3Array()
		_lights_small = PackedVector3Array()
		var world := _world()
		for id: int in _lit:
			var it: Dictionary = _items[id]
			var e := Catalog.entry(it["kind"])
			var w := world * ((it["_xf"] as Transform3D) * (e["light"] as Vector3))
			if bool(e.get("small", false)):
				_lights_small.append(w)
			else:
				_lights_big.append(w)
	return _lights_small if small else _lights_big


## Disques où l'herbe ne pousse pas (monde) : Vector3(x, z, rayon), dans `rect`.
func grass_discs(rect: Rect2) -> Array:
	var out: Array = []
	var world := _world()
	for id: int in _clearing:
		var it: Dictionary = _items[id]
		var w := world * (it["_xf"] as Transform3D).origin
		if rect.has_point(Vector2(w.x, w.z)):
			out.append(Vector3(w.x, w.z, float(Catalog.entry(it["kind"])["grass"]) * float(it["scale"])))
	return out


## Bilan pour le suivi des performances.
func stats() -> Dictionary:
	var instances := 0
	var nodes := 0
	for gk: String in _groups:
		nodes += (_groups[gk]["nodes"] as Array).size()
		instances += (_groups[gk]["ids"] as Dictionary).size()
	return {"items": _items.size(), "groups": _groups.size(), "nodes": nodes, "instances": instances, "bodies": _bodies.size()}
