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


static func apply(result: BastideBuildResult) -> bool:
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
	# Le maillage final se crée sur le thread principal (finish) : le créer ici
	# touche au serveur de rendu depuis un autre thread.
	result.set_meta(PENDING, im)
	result.stats["lods"] = im.get_surface_lod_count(0) if im.get_surface_count() > 0 else 0
	return true


const PENDING := &"bastide_lod_mesh"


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
