extends SceneTree
## La lisière sauvage calculée en arrière-plan (BastideWildEdge) est-elle la même que
## calculée sur place ?
##   godot --headless --path . -s tools/lisiere_check.gd [-- copies]
## Dans une ville (le hameau de départ recopié, 4 fois par défaut), trois essais :
## la ville telle quelle, après un chemin déplacé, après une maison déplacée. À
## chaque fois, une fois la ville au calme, on redemande la lisière et on compare :
##   - les plantes posées par la tâche de fond avec celles du même calcul fait sur
##     place, et le nombre d'instances de chaque sorte ;
##   - le calcul sur une copie du voisinage (ce que reçoit la tâche) avec le calcul
##     sur l'original, plante par plante et tampon par tampon.

const SPACING := Vector2(84.0, 64.0)
const CENTER := Vector3(7.0, 0.0, -15.0)

var scene: Node
var site: BastideBuildSite


func _init() -> void:
	OS.set_environment("BASTIDE_NO_VILLAGE", "1")
	_run.call_deferred()


func _calm() -> void:
	var quiet := 0
	while quiet < 30:
		await process_frame
		var busy := false
		for node in get_nodes_in_group(BastideStructure.GROUP):
			if (node as BastideStructure).is_building():
				busy = true
				break
		quiet = 0 if busy else quiet + 1


func _wait(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < seconds * 1000.0:
		await process_frame


func _town(n: int) -> Dictionary:
	var plan: Array = scene.call("_village_plan")
	var scale: float = scene.get("VILLAGE_SCALE")
	var side := int(ceil(sqrt(float(n))))
	var structures := []
	var next := 1
	for c in n:
		var off := Vector3((float(c % side) - (side - 1) * 0.5) * SPACING.x, 0.0,
				(float(c / side) - (side - 1) * 0.5) * SPACING.y) + CENTER
		for rec: Dictionary in plan:
			if rec["kind"] == "forest" and c > 0:
				continue
			var r := rec.duplicate(true)
			r["points"] = (rec["points"] as Array).map(func(p: Array) -> Array:
				return [p[0] * scale + off.x, p[1], p[2] * scale + off.z])
			r["seed"] = int(rec["seed"]) + c * 7
			r["id"] = next
			next += 1
			structures.append(r)
	return {"version": 2, "structures": structures, "decor": []}


func _run() -> void:
	scene = (load("res://demos/04_runtime/runtime_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	preload("res://tools/play_light.gd").apply(scene)
	site = scene.get_node("Chantier")
	await create_timer(1.2).timeout
	Engine.max_fps = 0
	OS.low_processor_usage_mode_sleep_usec = 1
	var args := OS.get_cmdline_user_args()
	scene.call("load_data", _town(maxi(int(args[0]), 1) if args.size() > 0 else 4), 0.0)
	await _calm()
	var edge: BastideWildEdge = scene.get_node("Lisiere")
	var kinds: Array = (edge.get("_mmis") as Dictionary).keys()
	var bad := 0
	for round in 3:
		if round > 0:
			var kind := "path" if round == 1 else "house"
			var id := -1
			for i: int in site.ids():
				if site.get_record(i)["kind"] == kind:
					id = i
					break
			var rec: Dictionary = site.get_record(id)
			var pts := PackedVector3Array()
			for p: Vector3 in rec["points"]:
				pts.append(p + Vector3(0.6, 0, 0.3))
			rec["points"] = pts
			site.apply_record(id, rec, false)
			await _calm()
		# La ville est au calme : on redemande la lisière (0,5 s d'attente, puis la tâche).
		edge.call("_dirty")
		await _wait(4.0)
		var density: float = edge.call("_density")
		var ctx := site.context()
		var field := BastideTerrain.field_for(edge)
		var got: Array = edge.get("_edges")
		var want := BastideWildScatter.edges(ctx, edge.scatter_seed, density)
		var same := not got.is_empty() and got == want
		var bufs := BastideWildEdge.ground_buffers(want, kinds, site.global_transform, field, ctx)
		var counts := true
		var total := 0
		for kind: int in kinds:
			var mm: MultiMesh = ((edge.get("_mmis") as Dictionary)[kind] as MultiMeshInstance3D).multimesh
			total += mm.instance_count
			if mm.instance_count != (bufs[kind] as PackedFloat32Array).size() / 16:
				counts = false
		var twin := ctx.copy()
		var on_copy := BastideWildScatter.edges(twin, edge.scatter_seed, density)
		var copy_ok := on_copy == want and BastideWildEdge.ground_buffers(on_copy, kinds, site.global_transform, field, twin) == bufs
		print("%s : %d plantes de lisière, %d posées · mêmes plantes que le calcul sur place : %s · mêmes nombres par sorte : %s · même calcul sur une copie du voisinage : %s" % [
				["ville telle quelle", "chemin déplacé", "maison déplacée"][round], got.size(), total, same, counts, copy_ok])
		if not same or not counts or not copy_ok:
			bad += 1
	print("lisière en arrière-plan : identique au calcul sur place" if bad == 0 else "ÉCART dans %d essai(s)" % bad)
	await create_timer(0.3).timeout
	quit(bad)
