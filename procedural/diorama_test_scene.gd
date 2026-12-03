extends SceneTree
## Le micro-diorama décrit UNIQUEMENT par des Records (2 volumes, 1 mur d'enceinte
## fermé, 1 chemin, 2 bosquets) ; WorldBuilder en déduit tout le reste.
##   godot --path . -s procedural/diorama_test_scene.gd -- explore         (s'y promener)
##   godot --path . -s procedural/diorama_test_scene.gd -- <dossier> [heure] (captures)


var out_dir := "/tmp/shots"
var hour := 17.6
var explore := false


static func make_world() -> WorldBuilder:
	var wb := WorldBuilder.new()
	# Maison : un corps à étage et une annexe basse collée à l'est.
	wb.buildings = [
		WorldRecords.BuildingVolumeRecord.new("corps", Vector2(-1, -6), Vector2(8, 6), 2),
		WorldRecords.BuildingVolumeRecord.new("annexe", Vector2(5.5, -6), Vector2(5, 4), 1),
	]
	# Enceinte basse fermée : une ellipse qui ceint la maison (25 m de large).
	var ring := PackedVector2Array()
	for k in 14:
		var a := TAU * k / 14.0
		ring.append(Vector2(11.0 * cos(a), -2.0 + 10.0 * sin(a)))
	wb.walls = [WorldRecords.WallSplineRecord.new("enceinte", ring, WorldRecords.WallType.LOW_GARDEN, true)]
	# Chemin sinueux du bord sud jusqu'à la façade du corps.
	wb.paths = [WorldRecords.PathSplineRecord.new("allee", PackedVector2Array([Vector2(3, 12.5), Vector2(0.5, 9.5),
		Vector2(1.5, 6.5), Vector2(-0.5, 3), Vector2(-1.5, -1.5)]))]
	# Un cerisier dans le recoin ouest, des érables dans l'angle est.
	wb.nature = [
		WorldRecords.NatureZoneRecord.new("cerisiers", WorldRecords.NatureType.FOREST_PATCH,
			PackedVector2Array([Vector2(-10, -7), Vector2(-6, -7), Vector2(-6, -2), Vector2(-10, -2)]), "sakura"),
		WorldRecords.NatureZoneRecord.new("erables", WorldRecords.NatureType.FOREST_PATCH,
			PackedVector2Array([Vector2(5, -1), Vector2(9.5, -1), Vector2(9.5, 3), Vector2(5, 3)]), "maple"),
	]
	return wb


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		if args[0] == "explore":
			explore = true
		else:
			out_dir = args[0]
	if args.size() > 1:
		hour = float(args[1])
	OS.set_environment("BASTIDE_NO_VILLAGE", "1")
	_run.call_deferred()


func _run() -> void:
	var scene: Node = (load("res://demos/04_runtime/runtime_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	var cam: Camera3D = scene.get_node("Camera")
	var site: BastideBuildSite = scene.get_node("Chantier")
	(scene.get_node("Interface") as CanvasLayer).visible = false
	var gfx: Node = scene.get_node_or_null("Graphismes")
	if gfx and not explore:
		gfx.set("auto_apply", false)
		gfx.call("apply", 2, false)
	var day := scene.get_node("JourNuit") as BastideDayNight
	day.running = false
	day.hour = hour
	cam.set_process(false)
	if not explore and cam.attributes is CameraAttributesPractical:
		(cam.attributes as CameraAttributesPractical).dof_blur_far_enabled = false
		(cam.attributes as CameraAttributesPractical).dof_blur_near_enabled = false
	for i in 30:
		await process_frame
	var g := BastideTerrain.find(site).base_field.height(0, 0)
	var wb := make_world()
	var data := wb.build(site)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(OS.get_environment("WAIT_S")) * 1000 if OS.has_environment("WAIT_S") else 600000:
		var ok := site.ids().size() >= data.size()
		for id in site.ids():
			var n := site.node_of(id)
			if n == null or n.last_stats.is_empty():
				ok = false
		if ok:
			break
		await process_frame
	for i in 120:
		await process_frame
	wb.check(site)
	print("WorldBuilder : construit en ", (Time.get_ticks_msec() - t0) / 1000.0, " s")
	for k: String in wb.report:
		print("  ", k, " : ", wb.report[k])
	for id in site.ids():
		var n := site.node_of(id)
		print("  ", id, " ", site.get_record(id).get("kind"), " ", n.last_stats if n else {})
	if OS.get_environment("PROBE_CLIP") != "":
		probe_clipping(site)
	if explore:
		cam.set_process(true)
		cam.look_at_from_position(Vector3(14, g + 14, 22), Vector3(0, g + 2, -2))
		(scene.get_node("Interface") as CanvasLayer).visible = true
		return
	if DisplayServer.get_name() == "headless":
		quit()
		return
	DirAccess.make_dir_recursive_absolute(out_dir)
	var views := [
		[Vector3(16, g + 16, 24), Vector3(0, g + 1.5, -1), 50.0, "w_ensemble"],
		[Vector3(2.6, g + 1.6, 13.5), Vector3(0.5, g + 1.2, 5), 65.0, "w_passage"],
		[Vector3(-3, g + 2.2, 5), Vector3(0, g + 2.5, -6), 70.0, "w_cour"],
		[Vector3(0, g + 40, 0.5), Vector3(0, g, -1), 50.0, "w_dessus"],
		# Jonction du corps et de l'annexe : rien ne doit traverser l'autre volume.
		[Vector3(9, g + 5.5, 3.5), Vector3(3, g + 3.2, -5.5), 55.0, "w_jonction"],
		[Vector3(18, g + 6, -6), Vector3(0, g + 4, -6), 55.0, "w_toits"],
		# De près : une fenêtre de l'étage (lueur des shōji).
		[Vector3(-2.2, g + 5.2, 0.5), Vector3(-2.2, g + 5.0, -3.0), 45.0, "w_fenetre"],
	]
	if OS.get_environment("ONLY") != "":
		views = views.filter(func(v3: Array) -> bool: return String(v3[3]) in OS.get_environment("ONLY").split(","))
	for v2: Array in views:
		cam.fov = v2[2]
		cam.look_at_from_position(v2[0], v2[1])
		for i in 20:
			await process_frame
		root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(v2[3] + ".png"))
		print("capture ", v2[3])
	quit()


## PROBE_CLIP=1 : ce qui entre dans le corps des maisons (murs jusqu'à l'égout) :
## sommets des autres structures et instances (arbres, plantes) dans l'emprise.
static func probe_clipping(site: BastideBuildSite) -> void:
	for hid in site.ids():
		var rec: Dictionary = site.get_record(hid)
		if rec.get("kind") != "house":
			continue
		var house := site.node_of(hid) as BastideBuilding
		var outline := PackedVector2Array()
		for p: Vector3 in rec["points"]:
			outline.append(Vector2(p.x, p.z))
		var shrunk := Geometry2D.offset_polygon(outline, -0.2)
		if shrunk.is_empty():
			continue
		var inner: PackedVector2Array = shrunk[0]
		var floors := maxi(int(rec.get("floors", 1)), 1)
		var y0 := house.global_position.y + float(house.last_stats.get("terrain_lift", 0.0))
		var y1 := y0 + floors * 2.7
		for oid in site.ids():
			if oid == hid:
				continue
			var other := site.node_of(oid)
			if other == null:
				continue
			var hits := 0
			var where := Vector3.ZERO
			for mi: MeshInstance3D in other.find_children("*", "MeshInstance3D", true, false):
				if mi.mesh == null or not mi.visible:
					continue
				for si in mi.mesh.get_surface_count():
					var arr := mi.mesh.surface_get_arrays(si)
					for v: Vector3 in arr[Mesh.ARRAY_VERTEX]:
						var w := mi.global_transform * v
						if w.y > y0 + 0.3 and w.y < y1 and Geometry2D.is_point_in_polygon(Vector2(w.x, w.z), inner):
							hits += 1
							where = w
			for mm: MultiMeshInstance3D in other.find_children("*", "MultiMeshInstance3D", true, false):
				if mm.multimesh == null or mm.multimesh.mesh == null:
					continue
				var aabb := mm.multimesh.mesh.get_aabb()
				for i in mm.multimesh.instance_count:
					var t := mm.global_transform * mm.multimesh.get_instance_transform(i)
					for k in 8:
						var w := t * aabb.get_endpoint(k)
						if w.y > y0 + 0.3 and w.y < y1 and Geometry2D.is_point_in_polygon(Vector2(w.x, w.z), inner):
							hits += 1
							where = w
			if hits > 0:
				print("PROBE maison %d (%s) : %d point(s) de %d %s dedans, ex. %s" % [hid, rec.get("_volume", ""), hits,
					oid, site.get_record(oid).get("kind"), where])
	print("PROBE fin")
