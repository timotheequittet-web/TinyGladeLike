extends SceneTree
## Captures des lucioles au-dessus de l'étang du hameau, la nuit (outil de développement).
##   godot --path . -s tools/fireflies_shots.gd -- <dossier_sortie> [heures, ex. 21.5,23]

var out_dir := "/tmp/shots"
var hours := [21.5]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		hours = []
		for h in args[1].split(","):
			hours.append(float(h))
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	var scene: Node = (load("res://demos/04_runtime/runtime_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	var cam := scene.get_node("Camera") as Camera3D
	var site := scene.get_node("Chantier") as BastideBuildSite
	(scene.get_node("Interface") as CanvasLayer).visible = false
	var day := scene.get_node("JourNuit") as BastideDayNight
	day.running = false
	var n0: int = scene.call("_starting_village").size()
	var t0 := Time.get_ticks_msec()
	while site.ids().size() < n0 and Time.get_ticks_msec() - t0 < 240000:
		await process_frame
	for i in 120:
		await process_frame
	cam.set_process(false)
	var pond: BastidePond
	for id in site.ids():
		if site.node_of(id) is BastidePond:
			pond = site.node_of(id)
	var ff := scene.find_child("Lucioles", true, false) as BastideFireflies
	print("lucioles : ", ff.get_child(0).multimesh.instance_count if ff else -1)
	if pond == null:
		quit(1)
		return
	var bp := pond.curve.get_baked_points()
	var c := Vector3.ZERO
	for p in bp:
		c += p
	c = pond.global_transform * (c / bp.size())
	var field := BastideTerrain.field_for(pond)
	c.y = field.height(c.x, c.z) if field else c.y
	for h: float in hours:
		day.hour = h
		day.set("_sky_hour", -100.0)
		for i in 10:
			await process_frame
		cam.fov = 65.0
		cam.global_transform = Transform3D(Basis.IDENTITY, c + Vector3(9.0, 2.4, 9.0)).looking_at(c + Vector3(0, 0.6, 0), Vector3.UP)
		for i in 6:
			await process_frame
		root.get_viewport().get_texture().get_image().save_png(out_dir.path_join("lucioles_%s.png" % str(h).replace(".", "_")))
		print("capture ", h)
	quit(0)
