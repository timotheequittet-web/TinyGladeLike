extends SceneTree
## Essai : reproduire une cité japonaise en terrasses (référence de Quittet) avec les
## outils existants uniquement. Paliers hauts empilés, grand escalier central,
## rempart crénelé, maisons sur chaque palier, étang, forêts d'érables.
##   godot --path . -s tools/cite_shots.gd -- <dossier_sortie> [heure]

const JP := "res://addons/bastide/styles/presets/japanese_wood.tres"
const MED := "res://addons/bastide/styles/presets/medieval_stone.tres"

var out_dir := "/tmp/shots"
var hour := 17.6


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		hour = float(args[1])
	OS.set_environment("BASTIDE_NO_VILLAGE", "1")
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
	if OS.has_environment("LIGHT"):
		preload("res://tools/play_light.gd").apply(scene)
	elif gfx:
		gfx.set("auto_apply", false)
		gfx.call("apply", 2, false)
	var day := scene.get_node("JourNuit") as BastideDayNight
	day.running = false
	day.hour = hour
	cam.set_process(false)
	if cam.attributes is CameraAttributesPractical:
		(cam.attributes as CameraAttributesPractical).dof_blur_far_enabled = false
		(cam.attributes as CameraAttributesPractical).dof_blur_near_enabled = false
	# Laisser le hameau de départ finir de se construire avant de tout effacer
	# (effacer pendant que des générations tournent peut geler).
	var n0: int = scene.call("_starting_village").size()
	var tw := Time.get_ticks_msec()
	while site.ids().size() < n0 and Time.get_ticks_msec() - tw < 180000:
		await process_frame
	while Time.get_ticks_msec() - tw < 8000:
		await process_frame
	print("scene prete")
	if site.ids().size() > 0:
		site.clear(false)
	var terrain := BastideTerrain.find(site)
	var g := terrain.base_field.height(0, 0)
	var data := [
		# Trois hauts paliers (5 m chacun) et un sanctuaire au sommet.
		{"kind": "plateau", "seed": 4, "style": JP, "closed": true, "level": g + 5.0,
			"points": [[-34, 0, -44], [34, 0, -44], [35, 0, 6], [-33, 0, 7]]},
		{"kind": "plateau", "seed": 5, "style": JP, "closed": true, "level": g + 10.0,
			"points": [[-26, 0, -44], [25, 0, -44], [24, 0, -10], [-25, 0, -9]]},
		{"kind": "plateau", "seed": 6, "style": JP, "closed": true, "level": g + 15.0,
			"points": [[-16, 0, -44], [15, 0, -44], [15, 0, -24], [-16, 0, -23]]},
		{"kind": "plateau", "seed": 8, "style": JP, "closed": true, "level": g + 19.0,
			"points": [[-9, 0, -44], [9, 0, -44], [9, 0, -33], [-9, 0, -33]]},
		# Grand chemin qui monte droit : un escalier à chaque mur.
		{"kind": "path", "seed": 7, "style": JP, "points": [[0, 0, 26], [0, 0, 14], [0, 0, 0], [0, 0, -16], [0, 0, -28], [0, 0, -37]]},
		# Chemin latéral au premier palier.
		{"kind": "path", "seed": 17, "style": JP, "points": [[-22, 0, 22], [-21, 0, 12], [-20, 0, 0], [-12, 0, -4], [0, 0, -5]]},
		# Rempart crénelé au bord du premier palier.
		{"kind": "wall", "seed": 3, "style": MED, "closed": false,
			"points": [[-31, 0, 4.6], [-12, 0, 4.8], [12, 0, 4.6], [32, 0, 3.8]]},
		# Maisons : en bas, puis sur chaque palier.
		{"kind": "house", "seed": 12, "style": JP, "door": 1, "points": [[-32, 0, 13], [-24, 0, 13], [-24, 0, 19], [-32, 0, 19]]},
		{"kind": "house", "seed": 13, "style": JP, "shape": 2, "points": [[9, 0, 14], [15, 0, 14], [15, 0, 19], [9, 0, 19]]},
		{"kind": "house", "seed": 31, "style": JP, "points": [[-30, 0, -6], [-22, 0, -6], [-22, 0, 1], [-30, 0, 1]]},
		{"kind": "house", "seed": 44, "style": JP, "floors": 2, "points": [[16, 0, -7], [26, 0, -7], [26, 0, 0], [16, 0, 0]]},
		{"kind": "house", "seed": 52, "style": JP, "points": [[-21, 0, -22], [-11, 0, -22], [-11, 0, -14], [-21, 0, -14]]},
		{"kind": "house", "seed": 53, "style": JP, "shape": 4, "points": [[12, 0, -20], [17, 0, -20], [17, 0, -15], [12, 0, -15]]},
		{"kind": "house", "seed": 61, "style": JP, "shape": 3, "points": [[-13, 0, -32], [-6, 0, -32], [-6, 0, -27], [-13, 0, -27]]},
		{"kind": "house", "seed": 7, "style": JP, "floors": 2, "door": 0, "points": [[-6, 0, -43], [6, 0, -43], [6, 0, -38], [-6, 0, -38]]},
		# Étang sur le premier palier, potager à côté.
		{"kind": "pond", "seed": 9, "style": JP, "closed": true, "pond_kind": 0,
			"points": [[5, 0, -6], [12, 0, -5], [12, 0, 1], [5, 0, 0.5]]},
		{"kind": "farm", "seed": 58, "style": JP, "closed": true, "farm_kind": 0,
			"points": [[-31, 0, -40], [-22, 0, -40], [-22, 0, -28], [-31, 0, -28]]},
		{"kind": "terrace", "seed": 66, "style": JP, "points": [[18, 0, -24], [24, 0, -24], [24, 0, -19], [18, 0, -19]]},
		# Érables d'automne et pins autour.
		{"kind": "forest", "seed": 70, "style": JP, "forest_kind": 3,
			"points": [[-60, 0, -40], [-38, 0, -40], [-38, 0, 25], [-60, 0, 25]]},
		{"kind": "forest", "seed": 71, "style": JP, "forest_kind": 5,
			"points": [[38, 0, -40], [58, 0, -40], [58, 0, 20], [38, 0, 20]]},
		{"kind": "plants", "seed": 21, "style": JP, "points": [[-8, 0, -12]]},
		{"kind": "plants", "seed": 22, "style": JP, "points": [[8, 0, -30]]},
		{"kind": "plants", "seed": 27, "style": JP, "points": [[-6, 0, 12]]},
		{"kind": "plants", "seed": 28, "style": JP, "points": [[22, 0, 12]]},
		{"kind": "fence", "seed": 30, "style": JP, "variant": 1, "closed": false,
			"points": [[-18, 0, -12], [-8, 0, -11]]},
	]
	if OS.get_environment("KEEP") != "":
		var keep := OS.get_environment("KEEP").split(",")
		var kept := []
		for i in data.size():
			if str(i) in keep:
				kept.append(data[i])
		data = kept
	for i in data.size():
		# Ids à part : le hameau de départ arrive en décalé (ids 1..N) et ne doit
		# pas écraser la cité si le rendu est lent.
		data[i]["id"] = 1000 + i
	print("from_data")
	site.from_data(data, false)
	print("from_data ok")
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(OS.get_environment("WAIT_S")) * 1000 if OS.has_environment("WAIT_S") else 1500000:
		var ok := site.ids().size() >= data.size()
		for id in site.ids():
			var n := site.node_of(id)
			if n == null or n.last_stats.is_empty():
				ok = false
		if ok:
			break
		if Engine.get_process_frames() % 50 == 0:
			var pend := []
			for id in site.ids():
				var n := site.node_of(id)
				if n == null or n.last_stats.is_empty():
					pend.append(site.get_record(id).get("kind", "?"))
			print("attente ", (Time.get_ticks_msec() - t0) / 1000.0, " s, en cours : ", pend)
		await process_frame
	print("construit en ", (Time.get_ticks_msec() - t0) / 1000.0, " s")
	for i in 120:
		await process_frame
	print("sol g = ", g)
	for id in site.ids():
		var n := site.node_of(id) as Node3D
		var r: Dictionary = site.get_record(id)
		var aabb := AABB()
		var first := true
		if n:
			for mi in n.find_children("*", "MeshInstance3D", true, false):
				var b: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
				aabb = b if first else aabb.merge(b)
				first = false
		print(id, " ", r.get("kind"), " noeud=", n != null, " stats=", n.last_stats if n else {}, " aabb=", aabb)
	if DisplayServer.get_name() == "headless":
		quit()
		return
	var views := [
		# Même angle que la référence : de face, en hauteur, un peu de côté.
		[Vector3(0, g + 110, 1), Vector3(0, g, 0), 60.0, "cite_dessus"],
		[Vector3(30, g + 30, 62), Vector3(-2, g + 8, -14), 50.0, "cite_ensemble"],
		# De près, le long des murs de palier : rien ne doit flotter devant le parement.
		[Vector3(44, g + 9, 14), Vector3(26, g + 6, -6), 55.0, "cite_palier"],
		[Vector3(14, g + 9, 36), Vector3(0, g + 9, -10), 58.0, "cite_escaliers"],
		[Vector3(-20, g + 12, 30), Vector3(4, g + 8, -8), 55.0, "cite_rempart"],
		[Vector3(10, g + 18, -6), Vector3(-2, g + 15, -34), 60.0, "cite_sommet"],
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
