extends SceneTree
## Planches du catalogue de décor : chaque objet posé sur une grille, par catégorie,
## dans un petit studio (sol, soleil, ciel) qui se rend vite même sans carte graphique.
##   godot --path . -s tools/decor_shots.gd -- <dossier_sortie> [catégorie] [nuit]
## Sans affichage (--headless) : liste des objets et de leurs triangles, sans image.
##
## Avec « hameau » à la place de la catégorie : le hameau de départ et son décor,
## dans le vrai jeu, à l'heure donnée (17.4 par défaut ; 21.5 : la nuit).
##   godot --path . -s tools/decor_shots.gd -- <dossier_sortie> hameau [heure] [vues…]
## Variables d'environnement : WITH_UI (garder l'interface), COULEURS (repeindre les
## maisons, vues c_*), SELECT (sélectionner la grande maison : panneau des couleurs),
## DECOR_UI=<objet> (ouvrir le mode Décor avec cet objet en main).
## Avec « tout » à la place de l'heure : jour, nuit, catalogue ouvert et maisons
## repeintes en un seul lancement (le hameau n'est construit qu'une fois).
## UI_ONLY : seulement les deux vues avec l'interface.

var out_dir := "/tmp/decor"
var only := ""
var night := false


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		only = args[1]
	night = args.size() > 2
	_run.call_deferred()


## Le hameau décoré, dans la scène du jeu.
func _hameau(args: PackedStringArray) -> void:
	var all := args.size() > 2 and args[2] == "tout"
	var hour := float(args[2]) if args.size() > 2 and not all else 17.4
	var wanted := args.slice(3)
	var scene: Node = (load("res://demos/04_runtime/runtime_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	var cam: Camera3D = scene.get_node("Camera")
	var site: BastideBuildSite = scene.get_node("Chantier")
	(scene.get_node("Interface") as CanvasLayer).visible = OS.has_environment("WITH_UI")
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
	var t0 := Time.get_ticks_msec()
	# Pendant que le hameau sort de terre, la 3D est rendue en tout petit : sans
	# carte graphique, chaque image coûte sinon plus d'une seconde.
	root.scaling_3d_scale = 0.25
	while not bool(scene.get("decor_ready")) and Time.get_ticks_msec() - t0 < 300000:
		await process_frame
	var layer: BastideDecorLayer = scene.get("decor_layer")
	print("hameau décoré en ", (Time.get_ticks_msec() - t0) / 1000.0, " s  ·  ", layer.stats())
	for i in 40:
		await process_frame
	root.scaling_3d_scale = 1.0
	var tool: BastideBuildTool = scene.get_node("Outil")
	var ui := scene.get_node("Interface") as CanvasLayer
	if all and DisplayServer.get_name() != "headless":
		ui.visible = false
		if not OS.has_environment("UI_ONLY"):
			await _views(scene, 17.4, ["d_ensemble", "d_kura", "d_marche"])
			await _views(scene, 21.5, ["d_ensemble", "d_marche", "d_chemin", "d_engawa", "d_etang"])
		# Le catalogue ouvert, un étal en main.
		ui.visible = true
		tool.mode = BastideBuildTool.Mode.DECOR
		(scene.get("decor_tool") as BastideDecorTool).set_brush("etal")
		await _views(scene, 17.4, ["d_marche"], "_catalogue")
		tool.mode = BastideBuildTool.Mode.HOUSE
		# Les maisons repeintes : d'abord sans interface, puis la grande maison
		# sélectionnée avec son panneau de couleurs.
		ui.visible = false
		await _repaint(site)
		if not OS.has_environment("UI_ONLY"):
			await _views(scene, 15.0, ["c_maisons", "c_kura"])
		ui.visible = true
		_select_house(site, tool)
		await _views(scene, 15.0, ["c_grande"], "_panneau")
		quit()
		return
	if OS.has_environment("COULEURS"):
		await _repaint(site)
	if OS.has_environment("SELECT"):
		_select_house(site, tool)
	if OS.has_environment("DECOR_UI"):
		tool.mode = BastideBuildTool.Mode.DECOR
		(scene.get("decor_tool") as BastideDecorTool).set_brush(OS.get_environment("DECOR_UI"))
	for i in 30:
		await process_frame
	if DisplayServer.get_name() == "headless":
		# Laisse finir les fils de calcul (niveaux de détail) avant de fermer.
		await create_timer(0.5).timeout
		for id: int in layer.ids():
			var it := layer.get_item(id)
			if int(it["on"]) > 0 or float((it["pos"] as Vector3).y) > 0.0:
				print("  porté : ", it["kind"], " sur ", it["on"], " à ", snappedf((it["pos"] as Vector3).y, 0.01), " m")
		quit()
		return
	var names: Array = []
	for v: Array in VIEWS:
		if not wanted.is_empty() and not wanted.has(String(v[3])):
			continue
		if wanted.is_empty() and String(v[3]).begins_with("c_") != OS.has_environment("COULEURS"):
			continue
		names.append(String(v[3]))
	await _views(scene, hour, names)
	quit()


# [œil (x, hauteur au-dessus du sol visé, z), cible (x, hauteur, z), champ, nom]
const VIEWS := [
	[Vector3(2, 26, 52), Vector3(3, 0, 12), 50.0, "d_ensemble"],
	[Vector3(1.5, 5.5, 34.5), Vector3(11, 1.0, 22), 52.0, "d_marche"],
	[Vector3(-0.2, 3.2, 38.5), Vector3(-0.4, 1.6, 20), 48.0, "d_chemin"],
	[Vector3(-5, 4.5, 10.5), Vector3(-7.0, 1.6, 0.5), 52.0, "d_engawa"],
	[Vector3(-19.5, 5.5, 27.5), Vector3(-32, 0.3, 19), 52.0, "d_etang"],
	[Vector3(20.5, 2.6, 4.5), Vector3(25.5, 1.3, -6), 50.0, "d_kura"],
	[Vector3(3, 70, 14), Vector3(3, 0, 8), 55.0, "d_dessus"],
	[Vector3(6, 17, 30), Vector3(7, 2.5, -6), 50.0, "c_maisons"],
	[Vector3(-4, 8, 17), Vector3(-9, 3.2, -4), 50.0, "c_grande"],
	[Vector3(30, 5, 6), Vector3(29, 2.5, -7), 50.0, "c_kura"],
]


## Rend les vues nommées à l'heure donnée (le hameau suit : lanternes, fenêtres…).
func _views(scene: Node, hour: float, names: Array, suffix := "") -> void:
	var cam: Camera3D = scene.get_node("Camera")
	var site: BastideBuildSite = scene.get_node("Chantier")
	var day := scene.get_node("JourNuit") as BastideDayNight
	var field := BastideTerrain.find(site).field
	if not is_equal_approx(day.hour, hour):
		day.hour = hour
		# Le temps que les lumières s'allument ou s'éteignent (en petit : plus vite).
		root.scaling_3d_scale = 0.25
		for i in 60:
			await process_frame
		root.scaling_3d_scale = 1.0
	for v: Array in VIEWS:
		if not names.has(String(v[3])):
			continue
		var target: Vector3 = v[1]
		var g := field.height(target.x, target.z)
		cam.fov = v[2]
		var eye: Vector3 = v[0]
		cam.look_at_from_position(Vector3(eye.x, g + eye.y, eye.z), Vector3(target.x, g + target.y, target.z),
				Vector3.UP if String(v[3]) != "d_dessus" else Vector3(0, 0, -1))
		for i in 24:
			await process_frame
		root.get_viewport().get_texture().get_image().save_png(
				out_dir.path_join("%s%s_%s.png" % [v[3], suffix, ("%.1f" % hour).replace(".", "h")]))
		print("capture ", v[3], suffix, " à ", hour, " h")


## Quatre maisons, quatre humeurs : brique et bois noir, ocre et terre cuite,
## bleu pâle et bois gris, rose et bois rouge.
func _repaint(site: BastideBuildSite) -> void:
	var T := BastideTint
	var combos := [
		{"wall": T.WALLS[6], "wood": T.WOODS[4], "roof": T.ROOFS[5]},
		{"wall": T.WALLS[1], "roof": T.ROOFS[2]},
		{"wall": T.WALLS[5], "wood": T.WOODS[5], "roof": T.ROOFS[1]},
		{"wall": T.WALLS[3], "wood": T.WOODS[3], "roof": T.ROOFS[4]},
	]
	var k := 0
	for id: int in site.ids():
		var rec: Dictionary = site.get_record(id)
		if rec["kind"] != "house":
			continue
		var colors := {}
		var combo: Dictionary = combos[k % combos.size()]
		for part: String in combo:
			colors[part] = (combo[part] as Color).to_html(false)
		rec["colors"] = colors
		site.apply_record(id, rec, false)
		k += 1
	var tc := Time.get_ticks_msec()
	var busy := true
	while busy and Time.get_ticks_msec() - tc < 120000:
		await process_frame
		busy = false
		for id: int in site.ids():
			if site.node_of(id) and site.node_of(id).is_building():
				busy = true
	print(k, " maisons repeintes en ", (Time.get_ticks_msec() - tc) / 1000.0, " s")


func _select_house(site: BastideBuildSite, tool: BastideBuildTool) -> void:
	for id: int in site.ids():
		if site.get_record(id)["kind"] == "house":
			tool.select(id)
			break


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	if only == "hameau":
		await _hameau(OS.get_cmdline_user_args())
		return
	var total := 0
	for k: String in BastideDecorCatalog.kinds():
		var line := "%-20s" % k
		for v in BastideDecorCatalog.variants(k):
			var t := BastideDecorCatalog.triangles(k, v)
			total += t
			line += " %6d" % t
		print(line, "   r ", snappedf(BastideDecorCatalog.radius(k), 0.01), " h ", snappedf(BastideDecorCatalog.height(k), 0.01))
	print("TOTAL triangles (toutes variantes) : ", total, "  ·  objets : ", BastideDecorCatalog.kinds().size())
	if DisplayServer.get_name() == "headless":
		quit()
		return
	var world := Node3D.new()
	root.add_child(world)
	var env := Environment.new()
	var sky := Sky.new()
	var psm := ProceduralSkyMaterial.new()
	psm.sky_top_color = Color(0.3, 0.45, 0.7)
	psm.sky_horizon_color = Color(0.75, 0.8, 0.85)
	psm.ground_bottom_color = Color(0.3, 0.32, 0.28)
	psm.ground_horizon_color = Color(0.75, 0.8, 0.85)
	sky.sky_material = psm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.25 if night else 1.0
	env.background_energy_multiplier = 0.08 if night else 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 35, 0)
	sun.light_energy = 0.12 if night else 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.42, 0.5, 0.3)
	gm.roughness = 1.0
	pm.material = gm
	ground.mesh = pm
	world.add_child(ground)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.current = true
	BastideDecorCatalog.material().set_shader_parameter("lamp", 1.0 if night else 0.0)
	var holder := Node3D.new()
	world.add_child(holder)
	for cat: Array in BastideDecorCatalog.CATEGORIES:
		if only != "" and only != cat[0]:
			continue
		for c in holder.get_children():
			c.free()
		var cells: Array = []
		for k: String in BastideDecorCatalog.kinds(cat[0]):
			var nv := BastideDecorCatalog.variants(k)
			for v in (nv if not BastideDecorCatalog.is_tree(k) else 1):
				cells.append([k, v])
		var big: bool = cat[0] == "arbres"
		var step := 13.0 if big else 3.4
		var cols := 5 if big else 6
		var rows := ceili(float(cells.size()) / cols)
		for i in cells.size():
			var k: String = cells[i][0]
			var v: int = cells[i][1]
			var pal := BastideDecorCatalog.palette(k)
			var tint := BastideDecorCatalog.default_tint(k)
			if not pal.is_empty() and v > 0:
				tint = pal[(int(BastideDecorCatalog.entry(k).get("tint", 0)) + v) % pal.size()]
			var n := BastideDecorCatalog.make_node(k, v, tint, BastideDecorCatalog.default_scale(k))
			for g in n.get_children():
				(g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			n.position = Vector3((i % cols - (cols - 1) * 0.5) * step, 0, (i / cols) * step * 1.25)
			n.rotation.y = -0.5
			holder.add_child(n)
			var lab := Label3D.new()
			lab.text = "%s%s" % [k, "" if v == 0 else " #%d" % v]
			lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lab.pixel_size = 0.006 if not big else 0.025
			lab.position = n.position + Vector3(0, 0.02, step * 0.5)
			lab.no_depth_test = true
			lab.modulate = Color(1, 1, 0.9)
			holder.add_child(lab)
		var depth := (rows - 1) * step * 1.25
		var span := cols * step
		cam.fov = 38.0
		var dist := (span * 0.5 + 0.5) / tan(deg_to_rad(31.0))
		cam.look_at_from_position(Vector3(0, dist * 0.62, depth + dist * 0.72), Vector3(0, 0.3 if not big else 3.0, depth * 0.55))
		for i in 12:
			await process_frame
		var name := "catalogue_%s%s.png" % [cat[0], "_nuit" if night else ""]
		root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name))
		print("capture ", name)
	quit()
