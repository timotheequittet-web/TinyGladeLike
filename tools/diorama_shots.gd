extends SceneTree
## Micro-diorama cozy de 25 × 25 m monté avec les briques EXISTANTES de l'addon
## (aucune nouvelle classe) : maison à étage + annexe accolée + engawa, muret courbe
## traversé par un chemin sinueux (portail automatique), massifs, cerisiers et érables.
## Sert de banc d'essai des fondamentaux : on corrige ensuite un point à la fois.
##   godot --path . -s tools/diorama_shots.gd -- <dossier_sortie> [heure]
##   godot --path . -s tools/diorama_shots.gd -- explore      (s'y promener)

const JP := "res://addons/bastide/styles/presets/japanese_wood.tres"
const MED := "res://addons/bastide/styles/presets/medieval_stone.tres"

var out_dir := "/tmp/shots"
var hour := 17.6
var explore := false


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


## Le diorama, centré sur l'origine, tenu dans un carré de 25 m (x, z de -12,5 à 12,5).
## La maison est au nord (z < 0), le muret décrit un arc devant elle, le chemin
## serpente du bord sud jusqu'à la porte et coupe le muret.
static func diorama_data() -> Array:
	var wall_style := MED if OS.get_environment("MUR") == "pierre" else JP
	return [
		# Corps principal à étage.
		{"kind": "house", "seed": 44, "style": JP, "floors": 2, "door": 0,
			"points": [[-5, 0, -9], [3, 0, -9], [3, 0, -3], [-5, 0, -3]]},
		# Annexe basse accolée à l'est (l'accrochage la relie par une porte).
		{"kind": "house", "seed": 13, "style": JP, "floors": 1,
			"points": [[3, 0, -8], [8, 0, -8], [8, 0, -4], [3, 0, -4]]},
		# Engawa contre la façade sud : le « porche » du cahier des charges.
		{"kind": "terrace", "seed": 66, "style": JP,
			"points": [[-4.5, 0, -3], [0.5, 0, -3], [0.5, 0, -1.5], [-4.5, 0, -1.5]]},
		# Muret courbe : un arc qui ceint la cour devant la maison.
		{"kind": "wall", "seed": 3, "style": wall_style, "closed": false, "height": 1.3,
			"points": [[-11, 0, -6], [-10, 0, 1], [-6, 0, 5.5], [0, 0, 7], [6, 0, 5.5], [10, 0, 1], [11, 0, -5]]},
		# Chemin sinueux : du bord sud jusqu'à l'engawa, il traverse le muret.
		{"kind": "path", "seed": 7, "style": JP,
			"points": [[3, 0, 12.5], [0.5, 0, 9.5], [1.5, 0, 6.5], [-0.5, 0, 3], [-2, 0, -1]]},
		# Massifs près de la porte et au pied du muret.
		{"kind": "plants", "seed": 21, "style": JP, "points": [[-6.5, 0, -1.5]]},
		{"kind": "plants", "seed": 22, "style": JP, "points": [[4.5, 0, -2]]},
		{"kind": "plants", "seed": 27, "style": JP, "points": [[-7, 0, 4]]},
		# Un cerisier dans le recoin ouest, un érable dans l'angle maison/annexe.
		{"kind": "forest", "seed": 70, "style": JP, "forest_kind": 4, "density": 0.25,
			"points": [[-11, 0, -11], [-7, 0, -11], [-7, 0, -7], [-11, 0, -7]]},
		{"kind": "forest", "seed": 71, "style": JP, "forest_kind": 3, "density": 0.25,
			"points": [[6, 0, -2], [10, 0, -2], [10, 0, 2], [6, 0, 2]]},
	]


func _run() -> void:
	if not explore:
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
	elif gfx and not explore:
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
	if site.ids().size() > 0:
		site.clear(false)
	var terrain := BastideTerrain.find(site)
	var g := terrain.base_field.height(0, 0)
	var data := diorama_data()
	for i in data.size():
		data[i]["id"] = 1000 + i
	site.from_data(data, false)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 600000:
		var ok := site.ids().size() >= data.size()
		for id in site.ids():
			var n := site.node_of(id)
			if n == null or n.last_stats.is_empty():
				ok = false
		if ok:
			break
		await process_frame
	print("diorama construit en ", (Time.get_ticks_msec() - t0) / 1000.0, " s")
	for i in 120:
		await process_frame
	for id in site.ids():
		var n := site.node_of(id)
		print(id, " ", site.get_record(id).get("kind"), " ", n.last_stats if n else {})
	if OS.get_environment("PROBE_WALL") != "":
		_probe_wall(site.node_of(1003) as BastideWall)
	if explore:
		cam.set_process(true)
		cam.look_at_from_position(Vector3(14, g + 14, 22), Vector3(0, g + 2, -2))
		(scene.get_node("Interface") as CanvasLayer).visible = true
		return
	if DisplayServer.get_name() == "headless":
		quit()
		return
	var views := [
		# Vue « diorama » : trois quarts en hauteur, tout le carré dans le cadre.
		[Vector3(16, g + 16, 24), Vector3(0, g + 1.5, -1), 50.0, "d_ensemble"],
		# À hauteur d'homme sur le chemin, face au passage dans le muret.
		[Vector3(2.6, g + 1.6, 12.5), Vector3(0.5, g + 1.2, 4), 65.0, "d_passage"],
		# Dans la cour : la maison, l'engawa, l'annexe, les massifs.
		[Vector3(-3, g + 2.2, 5), Vector3(0, g + 2.5, -6), 70.0, "d_cour"],
		# Pied du muret et contact au sol, de près.
		[Vector3(-12, g + 1.8, 9), Vector3(-6, g + 0.5, 4), 60.0, "d_pied_muret"],
		# Les toits imbriqués, vus de côté.
		[Vector3(18, g + 6, -6), Vector3(0, g + 4, -6), 55.0, "d_toits"],
		# L'engawa et ses marches, de près (pierre de seuil, pierres d'assise).
		[Vector3(1.5, g + 1.5, 3.0), Vector3(-2.0, g + 0.6, -2.0), 60.0, "d_engawa"],
		[Vector3(1.0, g + 3.0, 3.5), Vector3(-2.0, g + 0.8, -2.0), 55.0, "d_engawa_haut"],
		[Vector3(4.0, g + 1.0, 1.5), Vector3(-1.5, g + 0.3, -2.2), 60.0, "d_engawa_cote"],
		# De dessus : tracés du muret et du chemin.
		[Vector3(0, g + 38, 0.5), Vector3(0, g, 0), 50.0, "d_dessus"],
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


## PROBE_WALL=1 : sol et hauteur de pose de chaque palier du muret (vérification des redans).
func _probe_wall(w: BastideWall) -> void:
	var spec := w.build_spec()
	spec.context = w.gather_context()
	spec.ground = w._drape_field()
	var xf := Transform3D(w.global_transform.basis.orthonormalized(), w.global_transform.origin)
	spec.ground_xf = xf
	var st := w.get_effective_style()
	var layout := BastideWallGenerator.generate(spec, st)
	var res := BastideWallMesher.build(layout, st, false)
	var steps := BastideDrape._steps(res.anchors["steps"], spec.ground, xf)
	print("PROBE redans ", layout.step_cuts, " longueur ", layout.length, " pose ", steps["h"])
	for run in layout.runs:
		var line := "PROBE tronçon %d s %.1f-%.1f palier %d sol :" % [run.index, run.s0, run.s1,
			BastideWallGenerator.step_of(layout, (run.s0 + run.s1) * 0.5)]
		for k in 6:
			var p: Vector3 = xf * run.pos_at(lerpf(run.s0, run.s1, k / 5.0))
			line += " (%.1f,%.1f)%.2f" % [p.x, p.z, spec.ground.height(p.x, p.z)]
		print(line)
	for g: Dictionary in layout.gates:
		var c: Vector3 = xf * (((g.a as Vector3) + (g.b as Vector3)) * 0.5)
		print("PROBE portail s %.1f-%.1f sol %.2f" % [g.s0, g.s1, spec.ground.height(c.x, c.z)])
