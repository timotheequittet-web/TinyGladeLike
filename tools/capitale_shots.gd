extends SceneTree
## Contraste civilisation : une CAPITALE (cinq paliers de 7 m, avenue de 6 m aux
## escaliers monumentaux, rempart de 11 m, palais, tours, statues géantes) et, dans
## la plaine devant, un petit HAMEAU paysan (quatre maisons, rizière).
##   godot --path . -s tools/capitale_shots.gd -- <dossier_sortie> [heure]
## Pour s'y promener : godot --path . -s tools/capitale_shots.gd -- explore

const JP := "res://addons/bastide/styles/presets/japanese_wood.tres"
const MED := "res://addons/bastide/styles/presets/medieval_stone.tres"

var out_dir := "/tmp/shots"
var hour := 17.6
## « explore » : construit la scène puis rend la main (caméra, promenade, outils).
var explore := false


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and args[0] == "explore":
		explore = true
		args = args.slice(1)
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
		# --- CAPITALE : cinq paliers de 7 m adossés, une grande avenue de 6 m -------
		{"kind": "plateau", "seed": 4, "style": JP, "closed": true, "level": g + 7.0,
			"points": [[-70, 0, -95], [70, 0, -95], [72, 0, 4], [40, 0, 10], [-40, 0, 11], [-71, 0, 5]]},
		{"kind": "plateau", "seed": 5, "style": JP, "closed": true, "level": g + 14.0,
			"points": [[-56, 0, -95], [55, 0, -95], [54, 0, -20], [30, 0, -15], [-30, 0, -15], [-55, 0, -19]]},
		{"kind": "plateau", "seed": 6, "style": JP, "closed": true, "level": g + 21.0,
			"points": [[-41, 0, -95], [40, 0, -95], [40, 0, -38], [-40, 0, -38]]},
		{"kind": "plateau", "seed": 8, "style": JP, "closed": true, "level": g + 28.0,
			"points": [[-27, 0, -95], [26, 0, -95], [26, 0, -58], [-26, 0, -58]]},
		{"kind": "plateau", "seed": 9, "style": JP, "closed": true, "level": g + 34.0,
			"points": [[-16, 0, -95], [16, 0, -95], [16, 0, -74], [-16, 0, -74]]},
		# Grande avenue : de la plaine au sommet, un escalier monumental à chaque palier.
		{"kind": "path", "seed": 7, "style": JP, "width": 6.0,
			"points": [[0, 0, 62], [0, 0, 44], [0, 0, 26], [0, 0, 8], [0, 0, -10], [0, 0, -30], [0, 0, -50], [0, 0, -68], [0, 0, -84]]},
		# Rempart massif (11 m) en avant de la cité, avec ses flancs.
		{"kind": "wall", "seed": 3, "style": MED, "closed": false, "height": 11.0,
			"points": [[-84, 0, -70], [-86, 0, 20], [-50, 0, 40], [0, 0, 44], [50, 0, 40], [86, 0, 20], [84, 0, -70]]},
		# Palais au sommet, tours et grandes maisons sur chaque palier.
		{"kind": "house", "seed": 7, "style": JP, "floors": 3, "door": 0, "shape": 1, "points": [[-12, 0, -92], [12, 0, -92], [12, 0, -80], [-12, 0, -80]]},
		{"kind": "house", "seed": 81, "style": JP, "floors": 5, "shape": 4, "points": [[-24, 0, -92], [-18, 0, -92], [-18, 0, -86], [-24, 0, -86]]},
		{"kind": "house", "seed": 82, "style": JP, "floors": 5, "shape": 4, "points": [[18, 0, -92], [24, 0, -92], [24, 0, -86], [18, 0, -86]]},
		{"kind": "house", "seed": 52, "style": JP, "floors": 3, "shape": 1, "points": [[-36, 0, -80], [-20, 0, -80], [-20, 0, -68], [-36, 0, -68]]},
		{"kind": "house", "seed": 53, "style": JP, "floors": 3, "shape": 1, "points": [[20, 0, -80], [36, 0, -80], [36, 0, -68], [20, 0, -80]]},
		{"kind": "house", "seed": 54, "style": JP, "floors": 2, "shape": 1, "points": [[-34, 0, -54], [-18, 0, -54], [-18, 0, -43], [-34, 0, -43]]},
		{"kind": "house", "seed": 55, "style": JP, "floors": 2, "shape": 1, "points": [[18, 0, -54], [34, 0, -54], [34, 0, -43], [18, 0, -43]]},
		{"kind": "house", "seed": 56, "style": JP, "floors": 4, "shape": 4, "points": [[-50, 0, -60], [-43, 0, -60], [-43, 0, -53], [-50, 0, -53]]},
		{"kind": "house", "seed": 57, "style": JP, "floors": 4, "shape": 4, "points": [[43, 0, -60], [50, 0, -60], [50, 0, -53], [43, 0, -53]]},
		{"kind": "house", "seed": 31, "style": JP, "floors": 2, "shape": 1, "points": [[-48, 0, -36], [-30, 0, -36], [-30, 0, -25], [-48, 0, -25]]},
		{"kind": "house", "seed": 44, "style": JP, "floors": 2, "shape": 1, "points": [[30, 0, -36], [48, 0, -36], [48, 0, -25], [30, 0, -36]]},
		{"kind": "house", "seed": 61, "style": JP, "floors": 2, "points": [[-60, 0, -12], [-46, 0, -12], [-46, 0, -2], [-60, 0, -2]]},
		{"kind": "house", "seed": 62, "style": JP, "floors": 2, "points": [[-36, 0, -10], [-22, 0, -10], [-22, 0, 0], [-36, 0, 0]]},
		{"kind": "house", "seed": 63, "style": JP, "floors": 2, "points": [[22, 0, -10], [36, 0, -10], [36, 0, 0], [22, 0, 0]]},
		{"kind": "house", "seed": 64, "style": JP, "floors": 2, "points": [[46, 0, -12], [60, 0, -12], [60, 0, -2], [46, 0, -2]]},
		{"kind": "house", "seed": 65, "style": JP, "floors": 4, "shape": 4, "points": [[-68, 0, -4], [-62, 0, -4], [-62, 0, 2], [-68, 0, 2]]},
		{"kind": "house", "seed": 66, "style": JP, "floors": 4, "shape": 4, "points": [[62, 0, -4], [68, 0, -4], [68, 0, 2], [62, 0, 2]]},
		# Statues : gardiens de part et d'autre des grands escaliers, un colosse au sommet.
		{"kind": "statue", "seed": 1, "style": JP, "height": 12.0, "points": [[-10, 0, 27], [-10, 0, 40]]},
		{"kind": "statue", "seed": 2, "style": JP, "height": 12.0, "points": [[10, 0, 27], [10, 0, 40]]},
		{"kind": "statue", "seed": 3, "style": JP, "height": 9.0, "points": [[-9, 0, 1], [-9, 0, 14]]},
		{"kind": "statue", "seed": 4, "style": JP, "height": 9.0, "points": [[9, 0, 1], [9, 0, 14]]},
		{"kind": "statue", "seed": 5, "style": JP, "height": 20.0, "points": [[0, 0, -64], [0, 0, -40]]},
		# Forêts autour de la cité.
		{"kind": "forest", "seed": 70, "style": JP, "forest_kind": 3,
			"points": [[-130, 0, -90], [-92, 0, -90], [-92, 0, 30], [-130, 0, 30]]},
		{"kind": "forest", "seed": 71, "style": JP, "forest_kind": 5,
			"points": [[92, 0, -90], [130, 0, -90], [130, 0, 30], [92, 0, 30]]},
		# --- HAMEAU PAYSAN dans la plaine, devant : quatre petites maisons, rizière ---
		{"kind": "path", "seed": 90, "style": JP, "points": [[-40, 0, 112], [-26, 0, 104], [-10, 0, 90], [0, 0, 72], [0, 0, 62]]},
		{"kind": "house", "seed": 91, "style": JP, "shape": 2, "points": [[-36, 0, 96], [-30, 0, 96], [-30, 0, 101], [-36, 0, 101]]},
		{"kind": "house", "seed": 92, "style": JP, "shape": 2, "points": [[-22, 0, 108], [-16, 0, 108], [-16, 0, 113], [-22, 0, 113]]},
		{"kind": "house", "seed": 93, "style": JP, "shape": 3, "points": [[-20, 0, 90], [-15, 0, 90], [-15, 0, 94], [-20, 0, 94]]},
		{"kind": "house", "seed": 94, "style": JP, "points": [[-46, 0, 104], [-39, 0, 104], [-39, 0, 110], [-46, 0, 110]]},
		{"kind": "farm", "seed": 95, "style": JP, "closed": true, "farm_kind": 1,
			"points": [[-6, 0, 96], [16, 0, 96], [16, 0, 116], [-6, 0, 116]]},
		{"kind": "fence", "seed": 96, "style": JP, "variant": 1, "closed": false,
			"points": [[-50, 0, 92], [-38, 0, 88], [-26, 0, 86]]},
		{"kind": "plants", "seed": 97, "style": JP, "points": [[-28, 0, 98]]},
		{"kind": "plants", "seed": 98, "style": JP, "points": [[-48, 0, 98]]},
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
	for i in int(OS.get_environment("SETTLE")) if OS.has_environment("SETTLE") else 120:
		await process_frame
	if OS.has_environment("REBUILD"):
		for id in site.ids():
			if site.get_record(id).get("kind") == "plateau":
				site.node_of(id).rebuild()
		for i in 200:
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
	if explore:
		cam.set_process(true)
		cam.look_at_from_position(Vector3(40, g + 45, 130), Vector3(0, g + 12, -20))
		(scene.get_node("Interface") as CanvasLayer).visible = true
		day.running = true
		return
	if DisplayServer.get_name() == "headless":
		quit()
		return
	var views := [
		# Le hameau au premier plan, la capitale derrière : le contraste d'échelle.
		[Vector3(-70, g + 16, 150), Vector3(-4, g + 18, -20), 50.0, "contraste"],
		[Vector3(70, g + 75, 120), Vector3(0, g + 12, -35), 50.0, "capitale_ensemble"],
		[Vector3(24, g + 10, 38), Vector3(0, g + 9, 4), 60.0, "capitale_escaliers"],
		[Vector3(16, g + 31, -36), Vector3(0, g + 36, -70), 60.0, "capitale_sommet"],
		[Vector3(-22, g + 4, 126), Vector3(-24, g + 3, 100), 60.0, "hameau"],
		# La porterie et les tours d'angle du rempart, depuis l'avenue.
		[Vector3(18, g + 5, 78), Vector3(0, g + 7, 44), 58.0, "porterie"],
	]
	if OS.get_environment("ONLY") != "":
		views = views.filter(func(v3: Array) -> bool: return String(v3[3]) in OS.get_environment("ONLY").split(","))
	for v2: Array in views:
		cam.fov = v2[2]
		cam.look_at_from_position(v2[0], v2[1])
		for i in int(OS.get_environment("VIEW_FRAMES")) if OS.has_environment("VIEW_FRAMES") else 20:
			await process_frame
		root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(v2[3] + ".png"))
		print("capture ", v2[3])
	quit()
