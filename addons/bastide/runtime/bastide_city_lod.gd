class_name BastideCityLod
extends Node3D
## Maisons vues de loin (HLOD) : les maisons d'un même quartier (case de `cell` m)
## sont fusionnées en un seul objet très simplifié, une surface par matériau. Au-delà
## de `distance` de la caméra, c'est lui qui est dessiné, et ses maisons se cachent
## (visibility_parent de Godot) : une centaine d'appels de dessin (et autant pour les
## ombres) deviennent quelques-uns par quartier. De près, rien ne change.
##
## Les versions simplifiées sont préparées sur le thread de génération de chaque
## maison (BastideMeshLod.FAR, dans ses ancres) ; la fusion se fait ici, une case
## par image au plus, quand ses maisons ne bougent plus depuis un instant.

@export var site: BastideBuildSite
## Taille d'un quartier (m).
@export var cell := 48.0
## Distance (m) au-delà de laquelle le quartier fusionné remplace ses maisons
## (multipliée par BastideGraphics.detail, comme les autres distances d'affichage).
@export var distance := 95.0
## Une case n'est refaite qu'après ce calme (s) : pas pendant qu'une maison pousse.
@export var settle := 0.6

var _cells := {}    # Vector2i → [MeshInstance3D avec ombre, MeshInstance3D sans ombre]
var _members := {}  # Vector2i → {id: true}
var _of := {}       # id → Vector2i
var _dirty := {}    # Vector2i → temps restant (s)
var _watched := {}  # id → true


func _ready() -> void:
	if site == null:
		site = get_parent() as BastideBuildSite
	if site == null:
		return
	site.structure_added.connect(_touch)
	site.structure_changed.connect(_touch)
	site.structure_removed.connect(_forget)
	for id in site.ids():
		_touch(id)


func _touch(id: int) -> void:
	var node := site.node_of(id) as BastideStructure
	if node == null or not node.wants_far_mesh():
		return
	if not _watched.has(id):
		_watched[id] = true
		node.rebuilt.connect(func(_st: Dictionary) -> void: _rebuilt(id))
	_rebuilt(id)


func _rebuilt(id: int) -> void:
	var node := site.node_of(id)
	if node == null:
		_forget(id)
		return
	var c := _cell_of(node.global_position)
	if _of.has(id) and _of[id] != c:
		_drop(id)
	_of[id] = c
	if not _members.has(c):
		_members[c] = {}
	_members[c][id] = true
	_dirty[c] = settle


func _forget(id: int) -> void:
	_watched.erase(id)
	_drop(id)


func _drop(id: int) -> void:
	if not _of.has(id):
		return
	var c: Vector2i = _of[id]
	_of.erase(id)
	if _members.has(c):
		(_members[c] as Dictionary).erase(id)
	_dirty[c] = settle


func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / cell), floori(p.z / cell))


func _process(delta: float) -> void:
	var ready: Array = []
	for c: Vector2i in _dirty:
		_dirty[c] = float(_dirty[c]) - delta
		if float(_dirty[c]) <= 0.0:
			ready.append(c)
	if ready.is_empty():
		return
	# Une case par image : la fusion se fait sur le thread principal.
	var c: Vector2i = ready[0]
	for id in (_members.get(c, {}) as Dictionary).keys():
		var node := site.node_of(id)
		if node and (node.is_building() or node.is_rebuild_pending()):
			_dirty[c] = settle
			return
	_dirty.erase(c)
	_rebuild_cell(c)


func _rebuild_cell(c: Vector2i) -> void:
	var ids: Array = (_members.get(c, {}) as Dictionary).keys()
	# Surfaces regroupées par matériau (et format) : sommets mis en repère monde.
	var groups := {}
	var hosts: Array = []   # [MeshInstance3D, porte une ombre]
	for id in ids:
		var node := site.node_of(id)
		if node == null:
			continue
		var far: Array = node.last_anchors.get(BastideMeshLod.FAR, [])
		var mi := node.get_mesh_instance()
		if far.is_empty() or mi == null:
			_unparent(node)
			continue
		var xf := mi.global_transform
		var nb := Transform3D(xf.basis.inverse().transposed().orthonormalized(), Vector3.ZERO)
		# Chemins, dallages : sans ombre, dans un second objet qui n'en porte pas.
		var shade: int = 1 if mi.get_meta(&"mesh_shadow", true) \
				or mi.get_parent().has_node(NodePath(BastideResultApplier.SHADOW_NAME)) else 0
		for s: Dictionary in far:
			var mat: Material = s["material"]
			var key := "%d/%d/%d" % [mat.get_instance_id() if mat else 0, int(s["flags"]), shade]
			if not groups.has(key):
				groups[key] = {"material": mat, "flags": s["flags"], "parts": [], "shade": shade}
			(groups[key]["parts"] as Array).append([s["arrays"], xf, nb])
		hosts.append([mi, shade])
	var proxies: Array = _cells.get(c, [null, null])
	if hosts.is_empty():
		for p: Variant in proxies:
			if p:
				(p as Node).queue_free()
		_cells.erase(c)
		return
	var meshes: Array = [ArrayMesh.new(), ArrayMesh.new()]
	for key: String in groups:
		var g: Dictionary = groups[key]
		var arr := _concat(g["parts"])
		if arr.is_empty():
			continue
		var mesh: ArrayMesh = meshes[1 - int(g["shade"])]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, int(g["flags"]))
		mesh.surface_set_material(mesh.get_surface_count() - 1, g["material"])
	for k in 2:
		var proxy := proxies[k] as MeshInstance3D
		if proxy == null:
			proxy = MeshInstance3D.new()
			proxy.name = "Quartier_%d_%d%s" % [c.x, c.y, "" if k == 0 else "_sol"]
			add_child(proxy)
			proxies[k] = proxy
		proxy.global_transform = Transform3D.IDENTITY
		proxy.mesh = meshes[k] if (meshes[k] as ArrayMesh).get_surface_count() > 0 else null
		proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if k == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		proxy.visibility_range_begin = distance
		proxy.visibility_range_begin_margin = 4.0
		proxy.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		proxy.remove_meta(&"vis_base")
		proxy.remove_meta(&"vis_last")
		BastideGraphics.scale_ranges(proxy)
	_cells[c] = proxies
	for h: Array in hosts:
		var mi: MeshInstance3D = h[0]
		var proxy: MeshInstance3D = proxies[1 - int(h[1])]
		mi.visibility_parent = mi.get_path_to(proxy)
		var sh := mi.get_parent().get_node_or_null(NodePath(BastideResultApplier.SHADOW_NAME)) as GeometryInstance3D
		if sh:
			sh.visibility_parent = sh.get_path_to(proxy)


func _unparent(node: BastideStructure) -> void:
	var mi := node.get_mesh_instance()
	if mi:
		mi.visibility_parent = NodePath()
		var sh := mi.get_parent().get_node_or_null(NodePath(BastideResultApplier.SHADOW_NAME)) as GeometryInstance3D
		if sh:
			sh.visibility_parent = NodePath()


## Concatène les parties [arrays, repère, repère des normales] d'un groupe.
static func _concat(parts: Array) -> Array:
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	var idx := PackedInt32Array()
	var base := 0
	for part: Array in parts:
		var a: Array = part[0]
		var xf: Transform3D = part[1]
		var nb: Transform3D = part[2]
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n := verts.size()
		if n == 0:
			continue
		for ch in Mesh.ARRAY_MAX:
			if ch == Mesh.ARRAY_INDEX or a[ch] == null:
				continue
			var v: Variant = a[ch]
			if ch == Mesh.ARRAY_VERTEX:
				v = xf * (v as PackedVector3Array)
			elif ch == Mesh.ARRAY_NORMAL:
				v = nb * (v as PackedVector3Array)
			if out[ch] == null:
				out[ch] = v.duplicate()
			else:
				out[ch].append_array(v)
		var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var shifted := PackedInt32Array(ix)
		for i in shifted.size():
			shifted[i] += base
		idx.append_array(shifted)
		base += n
	if base == 0:
		return []
	out[Mesh.ARRAY_INDEX] = idx
	return out
