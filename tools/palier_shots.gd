extends SceneTree
## Captures d'une petite ville en terrasses (outil de développement) : trois paliers
## empilés, un chemin qui les traverse (escaliers), des maisons sur chaque palier.
##   godot --path . -s tools/palier_shots.gd -- <dossier_sortie> [heure]

const JP := "res://addons/bastide/styles/presets/japanese_wood.tres"

var out_dir := "/tmp/shots"
var hour := 16.5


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
	for i in 60:
		await process_frame
	site.clear(false)
	var terrain := BastideTerrain.find(site)
	var g := terrain.base_field.height(0, 0)
	var data := [
		{"kind": "plateau", "seed": 4, "style": JP, "closed": true, "level": g + 3.0,
			"points": [[-30, 0, -26], [30, 0, -26], [31, 0, 14], [-29, 0, 15]]},
		{"kind": "plateau", "seed": 5, "style": JP, "closed": true, "level": g + 6.5,
			"points": [[-21, 0, -23], [19, 0, -23], [18, 0, 0], [-20, 0, 1]]},
		{"kind": "plateau", "seed": 6, "style": JP, "closed": true, "level": g + 10.0,
			"points": [[-11, 0, -21], [9, 0, -21], [9, 0, -10], [-11, 0, -10]]},
		{"kind": "path", "seed": 7, "style": JP, "points": [[0.5, 0, 30], [0, 0, 20], [0, 0, 8], [0.3, 0, -4], [0, 0, -16]]},
		{"kind": "house", "seed": 12, "style": JP, "door": 1, "points": [[-24, 0, 4], [-15, 0, 4], [-15, 0, 10], [-24, 0, 10]]},
		{"kind": "house", "seed": 31, "style": JP, "door": 3, "points": [[7, 0, -13], [15, 0, -13], [15, 0, -6], [7, 0, -6]]},
		{"kind": "house", "seed": 7, "style": JP, "door": 2, "points": [[-8, 0, -20], [3, 0, -20], [3, 0, -14], [-8, 0, -14]]},
		{"kind": "house", "seed": 44, "style": JP, "door": 0, "points": [[14, 0, 4], [22, 0, 4], [22, 0, 10], [14, 0, 10]]},
		{"kind": "pond", "seed": 9, "style": JP, "closed": true, "pond_kind": 0,
			"points": [[21, 0, -19], [28.5, 0, -18], [28, 0, -7], [21.5, 0, -8]]},
		{"kind": "farm", "seed": 58, "style": JP, "closed": true, "farm_kind": 0,
			"points": [[-28.5, 0, -21], [-23, 0, -21], [-23, 0, -3], [-28.5, 0, -3]]},
		{"kind": "plants", "seed": 21, "style": JP, "points": [[-8, 0, -4]]},
		{"kind": "plants", "seed": 27, "style": JP, "points": [[6, 0, 6]]},
	]
	# DIAG=1 : le chemin monte en biais (l'escalier doit suivre le chemin).
	if OS.get_environment("DIAG") != "":
		data[3]["points"] = [[13, 0, 30], [8, 0, 19], [2, 0, 8], [-3, 0, -4], [-6, 0, -16]]
	for i in data.size():
		data[i]["id"] = i + 1
	site.from_data(data, false)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 240000:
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
	var views := [
		[Vector3(5, g + 6.5, 9), Vector3(0, g + 1.5, 17), 60.0, "z_haut_escalier"],
		[Vector3(34, g + 12, 6), Vector3(24, g + 3, -12), 60.0, "z_etang"],
		[Vector3(-34, g + 12, 8), Vector3(-26, g + 3, -12), 60.0, "z_champ"],
		[Vector3(-4, g + 1.7, 21), Vector3(0, g + 2, 14), 65.0, "z_pied_escalier"],
		[Vector3(24, g + 14, 30), Vector3(0, g + 5, 0), 55.0, "ville"],
		[Vector3(38, g + 26, 52), Vector3(-2, g + 5, -6), 50.0, "ensemble"],
		[Vector3(6, g + 3.5, 32), Vector3(0, g + 6, 2), 60.0, "escaliers"],
		[Vector3(-4, g + 12.5, 2), Vector3(2, g + 9, -14), 62.0, "haut"],
		[Vector3(-40, g + 6, 20), Vector3(-20, g + 3, 0), 55.0, "mur"],
	]
	if OS.get_environment("ONLY_Z") != "":
		views = views.filter(func(v3: Array) -> bool: return String(v3[3]).begins_with("z_"))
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
