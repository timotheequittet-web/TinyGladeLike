extends SceneTree
## Contraste civilisation : une CAPITALE (cinq paliers de 7 m, avenue de 6 m aux
## escaliers monumentaux, rempart de 11 m, palais, tours, statues géantes) et, dans
## la plaine devant, un petit HAMEAU paysan (quatre maisons, rizière).
##   godot --path . -s tools/capitale_shots.gd -- <dossier_sortie> [heure]
## Pour s'y promener : godot --path . -s tools/capitale_shots.gd -- explore

const JP := "res://addons/bastide/styles/presets/japanese_wood.tres"
const MED := "res://addons/bastide/styles/presets/medieval_stone.tres"
const FARM := "res://addons/bastide/styles/presets/japanese_farm.tres"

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
	# QUICK : seulement la porte, l'avenue, une rue et le donjon (au sol), pour
	# juger vite ces pièces de près.
	var quick := OS.get_environment("QUICK") != ""
	var data := _quick_records() if quick else _capital_records(g)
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
	# Les portes sont connues : un petit chemin de chaque seuil à sa rue.
	var branches := _door_paths(site, 1000 + data.size())
	for b: Dictionary in branches:
		site.apply_record(int(b["id"]), b)
	print("chemins de porte : ", branches.size())
	if OS.has_environment("LAYOUT"):
		for id in site.ids():
			var r: Dictionary = site.get_record(id)
			var nd := site.node_of(id)
			if r.get("kind") == "plateau" and nd:
				print("palier ", r.get("level"), " escaliers ", nd.last_anchors.get("stair_list"))
			if r.get("kind") == "house" and nd:
				var dd: Array = (nd as BastideBuilding).describe().get("doors", [])
				print("maison ", id, " ", r["points"][0], " portes ", dd.map(func(x: Dictionary) -> String: return "%s→%s" % [x["pos"], x["out"]]))
	var tb := Time.get_ticks_msec()
	while Time.get_ticks_msec() - tb < 60000:
		var ok2 := true
		for id in site.ids():
			var n2 := site.node_of(id)
			if n2 == null or n2.last_stats.is_empty() or n2.is_rebuild_pending():
				ok2 = false
		if ok2:
			break
		await process_frame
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
	if OS.has_environment("PERF"):
		# Mesure : temps de script par image et reconstructions, scène construite.
		var counts := {}
		for id in site.ids():
			var nd := site.node_of(id)
			if nd:
				nd.rebuilt.connect(func(_st: Dictionary) -> void:
					var kk := String(site.get_record(id).get("kind", "?"))
					counts[kk] = int(counts.get(kk, 0)) + 1)
		cam.set_process(true)
		day.running = true
		BastideWildEdge.PROF.clear()
		var worst := 0.0
		var sum := 0.0
		var spikes := 0
		var frames := int(OS.get_environment("PERF"))
		var orbit := cam as BastideOrbitCamera
		var route := [Vector3(0, g, 60), Vector3(-30, g + 7, 0), Vector3(30, g + 14, -30), Vector3(0, g + 34, -85), Vector3(-25, g, 100)]
		var off_names := ["", "Herbe", "Vie", "Habillage", "Graphismes", "Lisiere", "JourNuit", "Ambiance", "Decor", "Outil", "Camera"]
		var per := {}
		var split := {}
		var split_nodes: Array = []
		for i in frames:
			if i % 60 == 0 and orbit:
				orbit.glide_to(route[(i / 60) % route.size()], 40.0 + 30.0 * ((i / 60) % 3), 30.0 * (i / 60))
			var slot := (i * off_names.size()) / frames
			var off_name: String = off_names[slot]
			if OS.has_environment("PERF_OFF"):
				off_name = OS.get_environment("PERF_OFF")
			for nm: String in off_names + [off_name]:
				var nn := scene.get_node_or_null(nm)
				if nm != "" and nn:
					nn.process_mode = Node.PROCESS_MODE_DISABLED if nm in off_name.split(",") else Node.PROCESS_MODE_INHERIT
			if OS.has_environment("PERF_SPLIT"):
				# Chaque nœud appelé à la main, chronométré (les nœuds restent désactivés).
				if split_nodes.is_empty():
					for nd in [scene] + scene.find_children("*", "", true, false):
						if nd.get_script() != null and (nd.is_processing() or nd.is_physics_processing()) and nd.has_method("_process") and nd != cam:
							split_nodes.append(nd)
					print("PERF nœuds à _process : ", split_nodes.size())
				for nn: Node in split_nodes:
					var nm := String(nn.get_path()).trim_prefix(String(scene.get_path()))
					nn.process_mode = Node.PROCESS_MODE_DISABLED
					var tq := Time.get_ticks_usec()
					nn.call("_process", 1.0 / 60.0)
					split[nm] = int(split.get(nm, 0)) + Time.get_ticks_usec() - tq
			await process_frame
			var ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			per[off_name] = (per.get(off_name, []) as Array) + [ms]
			sum += ms
			worst = maxf(worst, ms)
			if ms > 16.0:
				spikes += 1
		print("PERF process moyen %.2f ms, pire %.1f ms, images > 16 ms : %d / %d" % [sum / frames, worst, spikes, frames])
		print("PERF reconstructions pendant la mesure : ", counts)
		print("PERF lisière (µs cumulées) : ", BastideWildEdge.PROF)
		var keys := split.keys()
		keys.sort_custom(func(a2: String, b2: String) -> bool: return split[a2] > split[b2])
		for nm: String in keys.slice(0, 12):
			print("PERF nœud %s : %.2f ms par image" % [nm, split[nm] / 1000.0 / frames])
		for k: String in per:
			var arr: Array = per[k]
			var tot := 0.0
			var mx := 0.0
			for v: float in arr:
				tot += v
				mx = maxf(mx, v)
			print("PERF sans '%s' : moyenne %.2f ms, pire %.1f ms" % [k, tot / arr.size(), mx])
		quit()
		return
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
		# De haut, dans l'axe : escaliers alignés sur l'avenue, rues et chemins des portes.
		[Vector3(0, g + 120, -10), Vector3(0, g, -30), 55.0, "axe_dessus"],
		# À hauteur d'homme sur l'avenue, devant la porterie puis sous la voûte.
		[Vector3(1.5, g + 1.6, 64), Vector3(0, g + 6, 40), 70.0, "promenade_porte"],
		[Vector3(-1.2, g + 1.6, 49), Vector3(0, g + 4, 20), 70.0, "sous_la_voute"],
		# Une rue du premier palier : chemins jusqu'aux portes.
		[Vector3(-14, g + 11, 14), Vector3(-34, g + 7, -2), 60.0, "rue_palier1"],
		# Jardins d'eau et champs dans l'enceinte ; rizières hors les murs.
		[Vector3(-40, g + 30, -10), Vector3(-62, g + 7, -50), 55.0, "jardin_eau"],
		[Vector3(60, g + 22, 110), Vector3(30, g, 70), 55.0, "rizieres"],
	]
	if quick:
		views = [
			[Vector3(1.5, g + 1.6, 64), Vector3(0, g + 6, 40), 70.0, "q_porte"],
			[Vector3(14, g + 9, 62), Vector3(0, g + 8, 46), 55.0, "q_porte_biais"],
			[Vector3(2, g + 1.7, 30), Vector3(0, g + 0.5, 12), 65.0, "q_avenue"],
			[Vector3(30, g + 14, 20), Vector3(0, g + 14, -20), 50.0, "q_donjon"],
			[Vector3(12, g + 4, -2), Vector3(0, g + 16, -20), 60.0, "q_donjon_bas"],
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


## Maison rectangulaire, porte côté +z (façade 2 : points dans cet ordre).
func _house(seed: int, x0: float, z0: float, x1: float, z1: float, floors := 2, shape := 1, door := 2) -> Dictionary:
	return {"kind": "house", "seed": seed, "style": JP, "floors": floors, "shape": shape, "door": door,
		"points": [[x0, 0, z0], [x1, 0, z0], [x1, 0, z1], [x0, 0, z1]]}


## Rangée de maisons le long d'une rue (portes vers la rue, au sud), symétrique.
func _row(out: Array, seed: int, xs: Array, z0: float, z1: float, floors := 2) -> void:
	for i in xs.size():
		var a: Vector2 = xs[i]
		var sh := 1 if (a.y - a.x) >= 11.0 else 0
		out.append(_house(seed + i * 2, a.x, z0, a.y, z1, floors, sh))
		out.append(_house(seed + i * 2 + 1, -a.y, z0, -a.x, z1, floors, sh))


## La capitale (cinq paliers, rues, maisons, jardins, champs) et le hameau paysan.
## Chaque maison a sa porte sur une rue ; les petits chemins jusqu'aux seuils sont
## ajoutés après la construction (voir _door_paths), quand les portes sont connues.
func _quick_records() -> Array:
	return [
		{"kind": "path", "seed": 7, "style": JP, "width": 6.0, "points": [[0, 0, 70], [0, 0, 50], [0, 0, 30], [0, 0, 10], [0, 0, -6]]},
		{"kind": "path", "seed": 101, "style": JP, "width": 3.0, "points": [[-30, 0, 20.5], [0, 0, 20.5], [30, 0, 20.5]]},
		{"kind": "wall", "seed": 3, "style": JP, "closed": false, "height": 11.0,
			"points": [[-50, 0, 44], [0, 0, 46], [50, 0, 44]]},
		{"kind": "keep", "seed": 7, "style": JP, "storeys": 5, "points": [[0, 0, -20], [0, 0, -3]]},
	]


func _capital_records(g: float) -> Array:
	var d: Array = [
		# --- Paliers ------------------------------------------------------------
		{"kind": "plateau", "seed": 4, "style": JP, "closed": true, "level": g + 7.0,
			"points": [[-70, 0, -95], [70, 0, -95], [72, 0, 4], [40, 0, 10], [-40, 0, 11], [-71, 0, 5]]},
		{"kind": "plateau", "seed": 5, "style": JP, "closed": true, "level": g + 14.0,
			"points": [[-56, 0, -95], [55, 0, -95], [54, 0, -20], [30, 0, -15], [-30, 0, -15], [-55, 0, -19]]},
		{"kind": "plateau", "seed": 6, "style": JP, "closed": true, "level": g + 21.0,
			"points": [[-41, 0, -95], [40, 0, -95], [40, 0, -38], [-40, 0, -38]]},
		{"kind": "plateau", "seed": 8, "style": JP, "closed": true, "level": g + 28.0,
			"points": [[-27, 0, -95], [26, 0, -95], [26, 0, -58], [-26, 0, -58]]},
		{"kind": "plateau", "seed": 9, "style": JP, "closed": true, "level": g + 34.0,
			"points": [[-16, 0, -95], [16, 0, -95], [16, 0, -78], [-16, 0, -78]]},
		# --- Grande avenue droite : un escalier monumental à chaque palier --------
		{"kind": "path", "seed": 7, "style": JP, "width": 6.0,
			"points": [[0, 0, 70], [0, 0, 50], [0, 0, 30], [0, 0, 10], [0, 0, -10], [0, 0, -30], [0, 0, -50], [0, 0, -70], [0, 0, -78.5]]},
		# --- Rues de chaque palier, parallèles au front, qui croisent l'avenue ----
		{"kind": "path", "seed": 101, "style": JP, "width": 3.0, "points": [[-64, 0, 4.5], [-30, 0, 4.5], [0, 0, 4.5], [30, 0, 4.5], [64, 0, 4.5]]},
		{"kind": "path", "seed": 102, "style": JP, "width": 3.0, "points": [[-46, 0, -20.5], [-20, 0, -20.5], [0, 0, -20.5], [20, 0, -20.5], [46, 0, -20.5]]},
		{"kind": "path", "seed": 103, "style": JP, "width": 3.0, "points": [[-36, 0, -43.5], [-16, 0, -43.5], [0, 0, -43.5], [16, 0, -43.5], [36, 0, -43.5]]},
		# --- Rempart de 11 m (porterie et tours automatiques) ----------------------
		{"kind": "wall", "seed": 3, "style": JP, "closed": false, "height": 11.0,
			"points": [[-84, 0, -70], [-86, 0, 20], [-50, 0, 44], [0, 0, 46], [50, 0, 44], [86, 0, 20], [84, 0, -70]]},
		# --- Palais au sommet, tours d'angle du palier 4 ------------------------------
		{"kind": "keep", "seed": 7, "style": JP, "storeys": 5, "points": [[0, 0, -87], [0, 0, -70]]},
		_house(81, -25, -93, -18, -86, 5, 4),
		_house(82, 18, -93, 25, -86, 5, 4),
		# --- Colosses de part et d'autre du dernier escalier (palier 4) ---------------
		{"kind": "statue", "seed": 5, "style": JP, "height": 16.0, "points": [[-15, 0, -67], [-15, 0, -50]]},
		{"kind": "statue", "seed": 6, "style": JP, "height": 16.0, "points": [[15, 0, -67], [15, 0, -50]]},
		# --- Gardiens au pied des escaliers ---------------------------------------
		{"kind": "statue", "seed": 1, "style": JP, "height": 12.0, "points": [[-11, 0, 31], [-11, 0, 44]]},
		{"kind": "statue", "seed": 2, "style": JP, "height": 12.0, "points": [[11, 0, 31], [11, 0, 44]]},
		{"kind": "statue", "seed": 3, "style": JP, "height": 8.0, "points": [[-8.5, 0, -1], [-8.5, 0, 10]]},
		{"kind": "statue", "seed": 4, "style": JP, "height": 8.0, "points": [[8.5, 0, -1], [8.5, 0, 10]]},
		# --- Jardins et champs dans l'enceinte --------------------------------------
		# Palier 1, flanc gauche : jardin d'eau ; flanc droit : champ de thé.
		{"kind": "pond", "seed": 110, "style": JP, "closed": true, "pond_kind": 0,
			"points": [[-68, 0, -60], [-58, 0, -62], [-57, 0, -40], [-67, 0, -36]]},
		{"kind": "plants", "seed": 111, "style": JP, "points": [[-63, 0, -30]]},
		{"kind": "farm", "seed": 112, "style": JP, "closed": true, "farm_kind": 2,
			"points": [[58, 0, -88], [68, 0, -88], [68, 0, -30], [58, 0, -30]]},
		# Palier 2, flancs : potager et bassin.
		{"kind": "farm", "seed": 113, "style": JP, "closed": true, "farm_kind": 0,
			"points": [[-53, 0, -88], [-43, 0, -88], [-43, 0, -50], [-53, 0, -50]]},
		{"kind": "pond", "seed": 114, "style": JP, "closed": true, "pond_kind": 0,
			"points": [[43, 0, -80], [52, 0, -82], [52, 0, -60], [44, 0, -58]]},
		# Palier 3, flancs : petits jardins d'érables.
		{"kind": "plants", "seed": 115, "style": JP, "points": [[-33, 0, -70], [-33, 0, -82]]},
		{"kind": "plants", "seed": 116, "style": JP, "points": [[33, 0, -70], [33, 0, -82]]},
		# --- Hors les murs : rizières et thé entre la plaine et le rempart -----------
		{"kind": "farm", "seed": 120, "style": JP, "closed": true, "farm_kind": 1,
			"points": [[14, 0, 58], [44, 0, 56], [46, 0, 84], [16, 0, 86]]},
		{"kind": "farm", "seed": 121, "style": JP, "closed": true, "farm_kind": 2,
			"points": [[-60, 0, 54], [-34, 0, 56], [-36, 0, 78], [-62, 0, 76]]},
		{"kind": "pond", "seed": 122, "style": JP, "closed": true, "pond_kind": 2,
			"points": [[22, 0, 96], [32, 0, 94], [34, 0, 104], [24, 0, 106]]},
		# --- Forêts autour ----------------------------------------------------------
		{"kind": "forest", "seed": 70, "style": JP, "forest_kind": 3,
			"points": [[-130, 0, -90], [-92, 0, -90], [-92, 0, 30], [-130, 0, 30]]},
		{"kind": "forest", "seed": 71, "style": JP, "forest_kind": 5,
			"points": [[92, 0, -90], [130, 0, -90], [130, 0, 30], [92, 0, 30]]},
		# --- Hameau paysan dans la plaine ---------------------------------------------
		{"kind": "path", "seed": 90, "style": JP, "points": [[-40, 0, 112], [-26, 0, 104], [-10, 0, 90], [0, 0, 78], [0, 0, 70]]},
		{"kind": "house", "seed": 91, "style": FARM, "floors": 1, "door": 2, "shape": 2, "points": [[-36, 0, 96], [-30, 0, 96], [-30, 0, 101], [-36, 0, 101]]},
		{"kind": "house", "seed": 92, "style": FARM, "floors": 1, "door": 0, "shape": 2, "points": [[-22, 0, 108], [-16, 0, 108], [-16, 0, 113], [-22, 0, 113]]},
		{"kind": "house", "seed": 93, "style": FARM, "floors": 1, "door": 2, "shape": 3, "points": [[-20, 0, 90], [-15, 0, 90], [-15, 0, 94], [-20, 0, 94]]},
		{"kind": "house", "seed": 94, "style": FARM, "floors": 1, "door": 2, "points": [[-46, 0, 104], [-39, 0, 104], [-39, 0, 110], [-46, 0, 110]]},
		{"kind": "house", "seed": 99, "style": FARM, "floors": 1, "door": 0, "shape": 3, "points": [[-31, 0, 113], [-27, 0, 113], [-27, 0, 117], [-31, 0, 117]]},
		{"kind": "farm", "seed": 95, "style": JP, "closed": true, "farm_kind": 0,
			"points": [[-6, 0, 98], [10, 0, 98], [10, 0, 112], [-6, 0, 112]]},
		{"kind": "fence", "seed": 96, "style": JP, "variant": 1, "closed": false,
			"points": [[-50, 0, 92], [-38, 0, 88], [-26, 0, 86]]},
		{"kind": "plants", "seed": 97, "style": JP, "points": [[-28, 0, 98]]},
		{"kind": "plants", "seed": 98, "style": JP, "points": [[-48, 0, 98]]},
	]
	# Faubourg au pied du premier palier : une rue marchande parallèle au rempart,
	# maisons serrées des deux côtés (portes sur la rue).
	d.append({"kind": "path", "seed": 104, "style": JP, "width": 3.0,
		"points": [[-62, 0, 24.5], [-30, 0, 24.5], [0, 0, 24.5], [30, 0, 24.5], [62, 0, 24.5]]})
	var nth := [Vector2(6, 13), Vector2(15, 22), Vector2(24, 32), Vector2(34, 41), Vector2(43, 50), Vector2(52, 59)]
	for i in nth.size():
		var a: Vector2 = nth[i]
		var fl := 2 if i % 3 != 2 else 1
		d.append(_house(300 + i * 2, a.x, 14.0, a.y, 21.5, fl, 0, 2))
		d.append(_house(301 + i * 2, -a.y, 14.0, -a.x, 21.5, fl, 0, 2))
	var sth := [Vector2(18, 25), Vector2(27, 34), Vector2(36, 43)]
	for i in sth.size():
		var a: Vector2 = sth[i]
		var fl := 1 if i == 2 else 2
		d.append(_house(330 + i * 2, a.x, 27.5, a.y, 34.0, fl, 0, 0))
		d.append(_house(331 + i * 2, -a.y, 27.5, -a.x, 34.0, fl, 0, 0))
	# Coins du faubourg : greniers (kura), petites maisons, bosquets d'érables, massifs.
	for e: float in [-1.0, 1.0]:
		var kx := func(a: float, b: float) -> Array: return [minf(a * e, b * e), maxf(a * e, b * e)]
		var k1: Array = kx.call(74.0, 79.0)
		d.append({"kind": "house", "seed": 350 + int(e > 0.0), "style": JP, "floors": 2, "shape": 3, "door": 2,
			"points": [[k1[0], 0, 6.5], [k1[1], 0, 6.5], [k1[1], 0, 12.5], [k1[0], 0, 12.5]]})
		var k2: Array = kx.call(66.0, 71.0)
		d.append({"kind": "house", "seed": 352 + int(e > 0.0), "style": JP, "floors": 2, "shape": 3, "door": 0,
			"points": [[k2[0], 0, 27.0], [k2[1], 0, 27.0], [k2[1], 0, 31.5], [k2[0], 0, 31.5]]})
		var h1: Array = kx.call(64.0, 70.5)
		d.append({"kind": "house", "seed": 354 + int(e > 0.0), "style": FARM, "floors": 1, "shape": 2, "door": 2,
			"points": [[h1[0], 0, 14.0], [h1[1], 0, 14.0], [h1[1], 0, 20.0], [h1[0], 0, 20.0]]})
		var f1: Array = kx.call(72.0, 81.0)
		d.append({"kind": "forest", "seed": 356 + int(e > 0.0), "style": JP, "forest_kind": 3,
			"points": [[f1[0], 0, 15.0], [f1[1], 0, 15.0], [f1[1], 0, 23.0], [f1[0], 0, 23.0]]})
		d.append({"kind": "plants", "seed": 358 + int(e > 0.0), "style": JP, "points": [[e * 56.0, 0, 31.0], [e * 48.0, 0, 36.0]]})
		d.append({"kind": "plants", "seed": 360 + int(e > 0.0), "style": JP, "points": [[e * 4.0, 0, 12.0], [e * 4.0, 0, 21.0]]})
	# Bandes entre le rempart et le premier palier : potagers et jardins.
	d.append({"kind": "farm", "seed": 340, "style": JP, "closed": true, "farm_kind": 0,
		"points": [[-80, 0, -62], [-74, 0, -62], [-74, 0, -22], [-80, 0, -22]]})
	d.append({"kind": "farm", "seed": 341, "style": JP, "closed": true, "farm_kind": 2,
		"points": [[74, 0, -62], [80, 0, -62], [80, 0, -22], [74, 0, -22]]})
	d.append({"kind": "plants", "seed": 342, "style": JP, "points": [[-77, 0, -12], [-77, 0, -2]]})
	d.append({"kind": "plants", "seed": 343, "style": JP, "points": [[77, 0, -12], [77, 0, -2]]})
	# --- Verdure de capitale : allées plantées, bosquets, jardins, sanctuaire ----
	# Allée de cerisiers puis de pins le long de l'avenue, sur le plat de chaque palier
	# (pas sur les escaliers) : bandes étroites de petits arbres.
	var alley := [[14.0, 38.0, 4], [-14.0, -5.0, 4], [-34.0, -26.0, 5], [-55.0, -42.0, 5], [-74.0, -60.0, 5]]
	for i in alley.size():
		var z0: float = alley[i][0]
		var z1: float = alley[i][1]
		for e: float in [-1.0, 1.0]:
			var xa := minf(e * 4.2, e * 8.0)
			var xb := maxf(e * 4.2, e * 8.0)
			d.append({"kind": "forest", "seed": 400 + i * 2 + int(e > 0.0), "style": JP, "forest_kind": alley[i][2],
				"tree_scale": 0.55, "density": 1.3, "points": [[xa, 0, minf(z0, z1)], [xb, 0, minf(z0, z1)], [xb, 0, maxf(z0, z1)], [xa, 0, maxf(z0, z1)]]})
	# Arbres qui débordent du rempart, derrière le faubourg (vus de la plaine).
	for e: float in [-1.0, 1.0]:
		d.append({"kind": "forest", "seed": 420 + int(e > 0.0), "style": JP, "forest_kind": 3, "tree_scale": 0.75, "density": 1.1,
			"points": [[minf(e * 14.0, e * 60.0), 0, 36.5], [maxf(e * 14.0, e * 60.0), 0, 36.5], [maxf(e * 14.0, e * 60.0), 0, 41.5], [minf(e * 14.0, e * 60.0), 0, 41.5]]})
	# Bosquets aux angles des paliers et le long des enceintes intérieures.
	var groves := [[-70, -8, -60, 0, 4], [60, -8, 70, 0, 3], [-54, -34, -46, -24, 3], [46, -34, 54, -24, 4],
		[-40, -56, -30, -46, 5], [30, -56, 40, -46, 3], [-26, -76, -19, -62, 3], [19, -76, 26, -62, 4]]
	for i in groves.size():
		var gq: Array = groves[i]
		d.append({"kind": "forest", "seed": 430 + i, "style": JP, "forest_kind": gq[4], "tree_scale": 0.7, "density": 1.0,
			"points": [[gq[0], 0, gq[1]], [gq[2], 0, gq[1]], [gq[2], 0, gq[3]], [gq[0], 0, gq[3]]]})
	# Massifs fleuris le long des rues de palier.
	var beds := [[-4.5], [-24.0], [-46.5]]
	for i in beds.size():
		var z: float = beds[i][0]
		for e: float in [-1.0, 1.0]:
			d.append({"kind": "plants", "seed": 450 + i * 2 + int(e > 0.0), "style": JP,
				"points": [[e * 10.0, 0, z], [e * 22.0, 0, z], [e * 34.0, 0, z]]})
	# Jardin d'eau dans la cour du palier 3 et sanctuaire (torii) au bord de l'avenue.
	d.append({"kind": "pond", "seed": 460, "style": JP, "closed": true, "pond_kind": 0,
		"points": [[-24, 0, -42], [-14, 0, -41], [-13, 0, -35], [-23, 0, -34]]})
	d.append({"kind": "plants", "seed": 461, "style": JP, "points": [[-26, 0, -38], [-20, 0, -32]]})
	d.append({"kind": "torii", "seed": 462, "style": JP, "points": [[-3.8, 0, 40.0], [3.8, 0, 40.0]]})
	# Rangées de maisons, portes sur la rue de leur palier.
	_row(d, 200, [Vector2(14, 28), Vector2(32, 46), Vector2(50, 62)], -12.0, 1.0, 2)
	_row(d, 220, [Vector2(10, 24), Vector2(28, 40)], -35.0, -24.0, 2)
	_row(d, 240, [Vector2(8, 20), Vector2(24, 36)], -55.0, -47.0, 3)
	return d


## Un petit chemin de chaque porte de la capitale jusqu'à la rue la plus proche.
func _door_paths(site: BastideBuildSite, first_id: int) -> Array:
	var streets: Array = []
	for id in site.ids():
		var r: Dictionary = site.get_record(id)
		if r.get("kind") == "path" and (float(r.get("width", 0.0)) > 2.0 or int(r.get("seed", 0)) == 90):
			streets.append(r)
	var out: Array = []
	var n := 0
	for id in site.ids():
		var r: Dictionary = site.get_record(id)
		if r.get("kind") != "house":
			continue
		var node := site.node_of(id) as BastideBuilding
		if node == null:
			continue
		var desc := node.describe()
		for dd: Dictionary in desc.get("doors", []):
			var dpos: Vector3 = dd["pos"]
			var dout: Vector3 = dd["out"]
			# Point de rue le plus proche, droit devant la porte.
			var best := Vector3.INF
			for sr: Dictionary in streets:
				var pts: PackedVector3Array = sr["points"]
				for k in pts.size() - 1:
					var q := Geometry3D.get_closest_point_to_segment(dpos, Vector3(pts[k].x, dpos.y, pts[k].z), Vector3(pts[k + 1].x, dpos.y, pts[k + 1].z))
					if (q - dpos).dot(dout) > 0.5 and q.distance_to(dpos) < best.distance_to(dpos):
						best = q
			if best == Vector3.INF or best.distance_to(dpos) > 14.0:
				continue
			var start := dpos + dout * 0.9
			out.append({"kind": "path", "seed": 300 + n, "style": JP, "id": first_id + n,
				"points": PackedVector3Array([Vector3(best.x, 0, best.z), Vector3(start.x, 0, start.z)])})
			n += 1
			break
	return out
