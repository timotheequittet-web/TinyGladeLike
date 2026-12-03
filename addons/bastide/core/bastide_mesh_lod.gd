class_name BastideMeshLod
extends RefCounted
## Niveaux de détail automatiques d'un maillage de structure (maisons, remparts,
## chemins dallés…) : Godot choisit seul le niveau selon la taille à l'écran. Une
## capitale aligne des centaines de maisons de 30 000 triangles : au loin, quelques
## centaines suffisent.
##
## Appelé sur le thread de génération, après la pose sur le relief, à partir des
## tableaux gardés côté processeur (pas de relecture au serveur de rendu).

## En dessous, pas la peine (petites pièces, aperçus).
const MIN_TRIANGLES := 4000


static func apply(result: BastideBuildResult, want_far := false) -> bool:
	if result == null or result.mesh == null or not result.mesh.has_meta(BastideDrape.CPU_ARRAYS):
		return false
	var mesh := result.mesh
	var cpu: Array = mesh.get_meta(BastideDrape.CPU_ARRAYS)
	if cpu.size() != mesh.get_surface_count():
		return false
	var tris := 0
	for arr: Array in cpu:
		tris += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3 if arr[Mesh.ARRAY_INDEX] == null \
				else (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	if tris < MIN_TRIANGLES:
		# Trop petit pour des niveaux de détail, mais la version lointaine sert quand
		# même (fusion par quartier) : le maillage tel quel.
		if want_far:
			result.anchors[FAR] = _raw_arrays(cpu, mesh)
		return false
	var im := ImporterMesh.new()
	for s in cpu.size():
		# Les maillages sont « en vrac » (un sommet par coin de triangle) : un index
		# trivial suffit, la simplification soude elle-même les sommets confondus.
		var arr: Array = cpu[s]
		if arr[Mesh.ARRAY_INDEX] == null:
			var n := (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var ix := PackedInt32Array()
			ix.resize(n)
			for i in n:
				ix[i] = i
			arr = arr.duplicate()
			arr[Mesh.ARRAY_INDEX] = ix
			cpu[s] = arr
		# Canaux personnalisés (vent, teintes…) : mêmes formats que la surface d'origine.
		var fmt := mesh.surface_get_format(s)
		var flags := 0
		for c in 4:
			var shift: int = Mesh.ARRAY_FORMAT_CUSTOM_BASE + c * Mesh.ARRAY_FORMAT_CUSTOM_BITS
			flags |= fmt & (Mesh.ARRAY_FORMAT_CUSTOM_MASK << shift)
		im.add_surface(mesh.surface_get_primitive_type(s), cpu[s], [], {}, mesh.surface_get_material(s), mesh.surface_get_name(s), flags)
	im.generate_lods(25.0, 60.0, [])
	if want_far:
		result.anchors[FAR] = _far_arrays(im, cpu, mesh)
	if result.mesh_shadow:
		var sa := _shadow_arrays(im, cpu, result.shadow_share)
		if not sa.is_empty():
			# Ses propres niveaux de détail : sans eux, chaque maison proche envoie tous
			# ses triangles dans chacune des quatre cascades d'ombre.
			var sim := ImporterMesh.new()
			sim.add_surface(Mesh.PRIMITIVE_TRIANGLES, sa)
			sim.generate_lods(25.0, 60.0, [])
			result.set_meta(SHADOW, sim)
	# Le maillage final se crée sur le thread principal (finish) : le créer ici
	# touche au serveur de rendu depuis un autre thread.
	result.set_meta(PENDING, im)
	result.stats["lods"] = im.get_surface_lod_count(0) if im.get_surface_count() > 0 else 0
	return true


const PENDING := &"bastide_lod_mesh"
## Version très simplifiée, gardée dans les ancres : [{material, arrays}] en repère
## local (après pose sur le relief). BastideCityLod en fait un seul objet par quartier
## pour les maisons vues de loin.
const FAR := "far_mesh"
## Part de triangles visée pour la version lointaine.
const FAR_SHARE := 0.12


## Pour chaque surface : le niveau de détail le plus proche de FAR_SHARE, sommets
## inutilisés retirés (tous les canaux recopiés au même pas).
static func _far_arrays(im: ImporterMesh, cpu: Array, mesh: ArrayMesh) -> Array:
	var out: Array = []
	for s in im.get_surface_count():
		var src: Array = cpu[s]
		var full: PackedInt32Array = src[Mesh.ARRAY_INDEX]
		var want := int(full.size() * FAR_SHARE)
		var ix := full
		for l in im.get_surface_lod_count(s):
			var li := im.get_surface_lod_indices(s, l)
			ix = li
			if li.size() <= want:
				break
		var verts: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
		var n := verts.size()
		if n == 0 or ix.is_empty():
			continue
		var remap := PackedInt32Array()
		remap.resize(n)
		remap.fill(-1)
		var used := PackedInt32Array()
		var nix := PackedInt32Array()
		nix.resize(ix.size())
		for i in ix.size():
			var v := ix[i]
			if remap[v] < 0:
				remap[v] = used.size()
				used.append(v)
			nix[i] = remap[v]
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		for c in Mesh.ARRAY_MAX:
			if c == Mesh.ARRAY_INDEX or src[c] == null:
				continue
			var ch: Variant = src[c]
			var size: int = ch.size()
			if size == 0 or size % n != 0:
				continue
			var stride := size / n
			var dst: Variant = ch.duplicate()
			dst.resize(used.size() * stride)
			for j in used.size():
				var o := used[j] * stride
				for q in stride:
					dst[j * stride + q] = ch[o + q]
			arr[c] = dst
		arr[Mesh.ARRAY_INDEX] = nix
		var fmt := mesh.surface_get_format(s)
		var flags := 0
		for c in 4:
			var shift: int = Mesh.ARRAY_FORMAT_CUSTOM_BASE + c * Mesh.ARRAY_FORMAT_CUSTOM_BITS
			flags |= fmt & (Mesh.ARRAY_FORMAT_CUSTOM_MASK << shift)
		out.append({"material": mesh.surface_get_material(s), "arrays": arr, "flags": flags})
	return out


## Surfaces telles quelles (petits maillages : chemins, cabanes), indexées.
static func _raw_arrays(cpu: Array, mesh: ArrayMesh) -> Array:
	var out: Array = []
	for s in cpu.size():
		var arr: Array = cpu[s]
		var n := (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		if n == 0:
			continue
		if arr[Mesh.ARRAY_INDEX] == null:
			var ix := PackedInt32Array()
			ix.resize(n)
			for i in n:
				ix[i] = i
			arr = arr.duplicate()
			arr[Mesh.ARRAY_INDEX] = ix
		var fmt := mesh.surface_get_format(s)
		var flags := 0
		for c in 4:
			var shift: int = Mesh.ARRAY_FORMAT_CUSTOM_BASE + c * Mesh.ARRAY_FORMAT_CUSTOM_BITS
			flags |= fmt & (Mesh.ARRAY_FORMAT_CUSTOM_MASK << shift)
		out.append({"material": mesh.surface_get_material(s), "arrays": arr, "flags": flags})
	return out


## Sur le thread principal, avant la pose : remplace le maillage par sa version à
## niveaux de détail préparée sur le thread de génération.
static func finish(result: BastideBuildResult) -> void:
	if result == null or not result.has_meta(PENDING):
		return
	var im: ImporterMesh = result.get_meta(PENDING)
	result.remove_meta(PENDING)
	var out := im.get_mesh()
	if out == null:
		return
	if result.mesh:
		out.custom_aabb = result.mesh.custom_aabb
	result.mesh = out
	if result.has_meta(SHADOW):
		var sim: ImporterMesh = result.get_meta(SHADOW)
		result.remove_meta(SHADOW)
		var sm := sim.get_mesh()
		if sm:
			sm.custom_aabb = out.custom_aabb
			result.shadow_mesh = sm


const SHADOW := &"bastide_shadow_arrays"


## Ombre : toutes les surfaces en une seule (positions seules) : un appel de dessin
## par passe d'ombre au lieu d'un par matériau.
static func _shadow_arrays(im: ImporterMesh, cpu: Array, share := 1.0) -> Array:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	for s in im.get_surface_count():
		var src: Array = cpu[s]
		var full: PackedInt32Array = src[Mesh.ARRAY_INDEX]
		# Tous les triangles : une ombre simplifiée laisserait passer le soleil par
		# des trous (dans les intérieurs) ; le gain est dans le nombre d'appels.
		var ix := full
		if share < 1.0:
			for l in im.get_surface_lod_count(s):
				ix = im.get_surface_lod_indices(s, l)
				if ix.size() <= int(full.size() * share):
					break
		var base := verts.size()
		verts.append_array(src[Mesh.ARRAY_VERTEX])
		if src[Mesh.ARRAY_NORMAL] != null and (src[Mesh.ARRAY_NORMAL] as PackedVector3Array).size() == (src[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
			normals.append_array(src[Mesh.ARRAY_NORMAL])
		else:
			var fill := PackedVector3Array()
			fill.resize((src[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
			fill.fill(Vector3.UP)
			normals.append_array(fill)
		var sh := PackedInt32Array(ix)
		for i in sh.size():
			sh[i] += base
		idx.append_array(sh)
	if verts.is_empty():
		return []
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_INDEX] = idx
	return arr
