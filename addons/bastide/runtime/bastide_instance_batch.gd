class_name BastideInstanceBatch
extends Node3D
## Arbres et plantes de toutes les forêts réunis : chaque forêt pose ses groupes
## d'instances (un MultiMesh par partie d'arbre, plante, case), soit un appel de
## dessin chacun, et une ville compte des dizaines de petits bois et jardins. Ici,
## les groupes qui partagent maillage, matériau, ombre et distances d'affichage dans
## une même case du monde ne font plus qu'un seul MultiMesh, et ceux des forêts sont
## cachés. Les maillages d'arbres étant partagés (BastideKitNature les garde en cache),
## le nombre d'appels ne dépend plus du nombre de bois.
##
## Une forêt qu'on modifie, sélectionne, fait pousser ou disparaître reprend ses
## propres groupes le temps du geste ; elle rejoint le lot après un instant de calme.
## L'abattage d'un arbre (BastideTreeBody) refait les lots concernés.

@export var site: BastideBuildSite
## Taille d'une case (m) : un lot s'efface en entier selon sa propre distance.
@export var cell := 96.0
## Calme demandé (s) avant de reprendre une forêt.
@export var settle := 0.6

var _batches := {}   # clé → {mmi: MultiMeshInstance3D, members: {id: Array[MultiMeshInstance3D]}}
var _keys_of := {}   # id → Array[clé]
var _pending := {}   # id → temps restant (s)
var _watched := {}   # id → true
var _check := 0.0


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
	if node == null:
		return
	if not _watched.has(id):
		_watched[id] = true
		node.rebuilt.connect(func(_st: Dictionary) -> void: _touch(id))
	_release(id)
	_pending[id] = settle


func _forget(id: int) -> void:
	_watched.erase(id)
	_pending.erase(id)
	_release(id)


func _process(delta: float) -> void:
	for id: int in _pending.keys():
		_pending[id] = float(_pending[id]) - delta
		if float(_pending[id]) <= 0.0:
			if _eligible(site.node_of(id)):
				_pending.erase(id)
				_claim(id)
			else:
				_pending[id] = settle
	# Une forêt sélectionnée, rendue transparente ou cachée reprend ses groupes.
	_check -= delta
	if _check <= 0.0:
		_check = 0.4
		for id: int in _keys_of.keys():
			if not _eligible(site.node_of(id)):
				_release(id)
				_pending[id] = settle


static func _eligible(node: BastideStructure) -> bool:
	return node != null and node.is_inside_tree() and node.is_visible_in_tree() \
			and not node.is_building() and not node.is_rebuild_pending() \
			and node.mesh_transparency <= 0.0 and node.mesh_overlay == null and node.mesh_casts_shadow \
			and node.scale.is_equal_approx(Vector3.ONE)


## Groupes d'instances qu'on peut réunir (pas ceux qui portent des données par
## instance, lues par leur shader).
static func _natives(node: Node) -> Array:
	var out: Array = []
	for c in node.get_children(true):
		var mmi := c as MultiMeshInstance3D
		if mmi and String(mmi.name).begins_with(BastideResultApplier.MULTI_PREFIX) and mmi.multimesh \
				and mmi.multimesh.mesh and mmi.multimesh.instance_count > 0 \
				and not mmi.multimesh.use_custom_data and not mmi.multimesh.use_colors \
				and mmi.multimesh.transform_format == MultiMesh.TRANSFORM_3D:
			out.append(mmi)
	return out


func _claim(id: int) -> void:
	var node := site.node_of(id) as BastideStructure
	var natives := _natives(node)
	if natives.is_empty():
		return
	var keys: Array = []
	for mmi: MultiMeshInstance3D in natives:
		var key := _key_of(mmi)
		if not _batches.has(key):
			_batches[key] = {"mmi": null, "members": {}}
		var members: Dictionary = _batches[key]["members"]
		if not members.has(id):
			members[id] = []
			keys.append(key)
		(members[id] as Array).append(mmi)
		mmi.visible = false
	_keys_of[id] = keys
	for c in node.get_children(true):
		if c is BastideTreeBody and not (c as BastideTreeBody).instances_changed.is_connected(_refresh.bind(id)):
			(c as BastideTreeBody).instances_changed.connect(_refresh.bind(id))
	for key: String in keys:
		_rebuild(key)


func _release(id: int) -> void:
	if not _keys_of.has(id):
		return
	var keys: Array = _keys_of[id]
	_keys_of.erase(id)
	for key: String in keys:
		if not _batches.has(key):
			continue
		var members: Dictionary = _batches[key]["members"]
		for mmi in members.get(id, []):
			if is_instance_valid(mmi):
				(mmi as MultiMeshInstance3D).visible = true
		members.erase(id)
		_rebuild(key)


func _refresh(id: int) -> void:
	for key: String in _keys_of.get(id, []):
		_rebuild(key)


func _key_of(mmi: MultiMeshInstance3D) -> String:
	var mm := mmi.multimesh
	var p := mmi.global_transform * mm.get_aabb().get_center()
	var c := Vector2i(floori(p.x / cell), floori(p.z / cell))
	var vr: Vector2 = mmi.get_meta(&"vis_base", Vector2(mmi.visibility_range_begin, mmi.visibility_range_end))
	var mat := mmi.material_override
	return "%d/%d/%d/%.1f/%.1f/%d/%d,%d" % [mm.mesh.get_instance_id(), mat.get_instance_id() if mat else 0,
			int(mmi.get_meta(&"cast", mmi.cast_shadow)), vr.x, vr.y, mmi.layers, c.x, c.y]


## Refait un lot à partir des groupes (cachés) de ses forêts : ils restent la
## référence (abattage, recalage au sol), le lot n'en est qu'une copie.
func _rebuild(key: String) -> void:
	var b: Dictionary = _batches[key]
	var members: Dictionary = b["members"]
	var buf := PackedFloat32Array()
	var model: MultiMeshInstance3D = null
	for id: int in members.keys():
		var list: Array = members[id].filter(func(m: Variant) -> bool: return is_instance_valid(m))
		members[id] = list
		for mmi: MultiMeshInstance3D in list:
			model = mmi
			var src := mmi.multimesh
			var xf := mmi.global_transform
			if xf.is_equal_approx(Transform3D.IDENTITY):
				buf.append_array(src.buffer)
			else:
				var part := PackedFloat32Array()
				part.resize(src.instance_count * 12)
				for i in src.instance_count:
					var t := xf * src.get_instance_transform(i)
					var o := i * 12
					part[o] = t.basis.x.x; part[o + 1] = t.basis.y.x; part[o + 2] = t.basis.z.x; part[o + 3] = t.origin.x
					part[o + 4] = t.basis.x.y; part[o + 5] = t.basis.y.y; part[o + 6] = t.basis.z.y; part[o + 7] = t.origin.y
					part[o + 8] = t.basis.x.z; part[o + 9] = t.basis.y.z; part[o + 10] = t.basis.z.z; part[o + 11] = t.origin.z
				buf.append_array(part)
	var out := b["mmi"] as MultiMeshInstance3D
	if model == null or buf.is_empty():
		if out:
			out.queue_free()
		_batches.erase(key)
		return
	if out == null:
		out = MultiMeshInstance3D.new()
		out.name = "Lot%d" % _batches.size()
		add_child(out)
		b["mmi"] = out
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = model.multimesh.mesh
	mm.instance_count = buf.size() / 12
	mm.buffer = buf
	out.multimesh = mm
	out.global_transform = Transform3D.IDENTITY
	out.material_override = model.material_override
	out.cast_shadow = model.get_meta(&"cast", model.cast_shadow)
	out.layers = model.layers
	out.visibility_range_begin = model.visibility_range_begin
	out.visibility_range_end = model.visibility_range_end
	out.visibility_range_begin_margin = model.visibility_range_begin_margin
	out.visibility_range_end_margin = model.visibility_range_end_margin
	out.visibility_range_fade_mode = model.visibility_range_fade_mode
	for m: StringName in [&"vis_base", &"vis_last"]:
		if model.has_meta(m):
			out.set_meta(m, model.get_meta(m))
		elif out.has_meta(m):
			out.remove_meta(m)
