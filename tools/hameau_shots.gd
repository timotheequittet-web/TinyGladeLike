extends SceneTree
## Hameau de départ : bilan des maisons et terrasses (portes, hauteur de pose, marches)
## et captures autour des portes.
##   godot --path . -s tools/hameau_shots.gd -- <dossier_sortie> [heure]
## Sans affichage (--headless) : bilan seul.

var out_dir := "/tmp/shots"
var hour := 17.6


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		hour = float(args[1])
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	var scene: Node = (load("res://demos/04_runtime/runtime_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	var cam: Camera3D = scene.get_node("Camera")
	var site: BastideBuildSite = scene.get_node("Chantier")
	(scene.get_node("Interface") as CanvasLayer).visible = false
	var gfx: Node = scene.get_node_or_null("Graphismes")
	if gfx:
		gfx.set("auto_apply", false)
		gfx.call("apply", 2, false)
	var day := scene.get_node("JourNuit") as BastideDayNight
	day.running = false
	day.hour = hour
	cam.set_process(false)
	if cam.attributes is CameraAttributesPractical:
		(cam.attributes as CameraAttributesPractical).dof_blur_far_enabled = false
		(cam.attributes as CameraAttributesPractical).dof_blur_near_enabled = false
	var n0: int = scene.call("_starting_village").size()
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 300000:
		var ok := site.ids().size() >= n0
		for id in site.ids():
			var n := site.node_of(id)
			if n == null or n.last_stats.is_empty():
				ok = false
		if ok:
			break
		await process_frame
	print("hameau construit en ", (Time.get_ticks_msec() - t0) / 1000.0, " s")
	for i in 60:
		await process_frame
	var ids := site.ids()
	ids.sort()
	for id in ids:
		var rec: Dictionary = site.get_record(id)
		var n := site.node_of(id)
		if not rec.get("kind", "") in ["house", "terrace"] or n == null:
			continue
		var s: Dictionary = n.last_stats
		print("BILAN ", id, " ", rec["kind"], " pts ", rec["points"], " lift ", s.get("terrain_lift"),
			" marches ", s.get("stone_steps", "-"), " seuil ", s.get("seat_drop", "-"), " engawa ", s.get("engawa", "-"), " marches de porte ", s.get("door_steps", "-"))
		for d: Dictionary in n.last_anchors.get("doors", []):
			if rec["kind"] == "terrace": print("   rect ", n.last_anchors.get("rect"), " xf ", n.transform.origin)
			print("   porte ", n.transform * (d["pos"] as Vector3), " sortie ", n.transform.basis * (d["out"] as Vector3), " larg ", d.get("width"))
		if n is BastideBuilding and OS.get_environment("PROBE_STEPS") != "":
			var mi := n.find_children("*", "MeshInstance3D", true, false)
			for m: MeshInstance3D in mi:
				var am := m.mesh as ArrayMesh
				if am == null:
					continue
				for si in am.get_surface_count():
					if am.surface_get_name(si) == "body":
						var arr := am.surface_get_arrays(si)
						print("   corps : ", (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), " sommets, indexé ", arr[Mesh.ARRAY_INDEX] != null, " ", m.name)
		if n is BastideBuilding:
			print("   extra_doors ", (n as BastideBuilding).extra_doors.size(), " couverte par ", (n as BastideBuilding).covered_by.size())
	if DisplayServer.get_name() == "headless":
		quit()
		return
	var g: float = BastideTerrain.find(site).base_field.height(-5, 1)
	var views := [
		[Vector3(-5, g + 4.5, 9), Vector3(-6.5, g + 1.0, 0.5), 55.0, "h_porte"],
		[Vector3(-6.5, g + 13, 6), Vector3(-6.5, g, 0.5), 50.0, "h_porte_dessus"],
		[Vector3(4, g + 4.5, 11), Vector3(9, g + 1.0, 3), 55.0, "h_maison2"],
	]
	for v: Array in views:
		cam.fov = v[2]
		cam.look_at_from_position(v[0], v[1])
		for i in 20:
			await process_frame
		root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(v[3] + ".png"))
		print("capture ", v[3])
	quit()
