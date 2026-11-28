extends SceneTree
## Partie scriptée de l'accrochage entre bâtiments (outil de développement) :
## une maison tirée tout près d'une autre se colle contre elle (et elles se relient
## par une porte), une maison poussée dans une autre glisse et s'y colle, une
## terrasse tirée d'une maison à celle d'en face devient une galerie qui les relie.
##   godot --headless --path . -s tools/attach_play.gd -- [dossier_captures]

var out_dir := "/tmp/shots"
var scene: Node
var cam: Camera3D
var site: BastideBuildSite
var tool: BastideBuildTool
var _fail := 0
var _held := false


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	_run.call_deferred()


func _run() -> void:
	scene = (load("res://demos/04_runtime/runtime_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	cam = scene.get_node("Camera")
	site = scene.get_node("Chantier")
	tool = scene.get_node("Outil")
	preload("res://tools/play_light.gd").apply(scene)
	var n0: int = scene.call("_starting_village").size()
	var t0 := Time.get_ticks_msec()
	while not _all_built(n0) and Time.get_ticks_msec() - t0 < 180000:
		await process_frame
	await _wait(2.0)
	var R := BastideOrientationRules
	# Pré dégagé : on retire le hameau de démonstration.
	tool.clear_all()
	await _wait(3.0)
	var o := Vector3(-6, 0, -3)
	cam.call("glide_to", o + Vector3(6, 0, 3), 30.0, 0.0)
	await _wait(2.5)
	tool.mode = BastideBuildTool.Mode.HOUSE
	await process_frame

	print("Une maison tirée à côté d'une autre s'y colle")
	var a := await _draw(o, o + Vector3(8, 0, 6))
	check(a >= 0, "première maison posée")
	await _settle()
	var ap: PackedVector3Array = site.get_record(a)["points"]
	var ax := _max_x(ap)
	# Tirée à 0,7 m de sa façade : avant, il restait un jour entre les deux.
	var b := await _draw(Vector3(ax + 0.7, 0, o.z + 0.5), Vector3(ax + 6.7, 0, o.z + 5.5))
	check(b >= 0, "seconde maison posée")
	await _settle()
	var bp: PackedVector3Array = site.get_record(b)["points"]
	check(absf(_min_x(bp) - ax) < 0.02, "elle touche la façade de la première (jour %.2f m)" % (_min_x(bp) - ax))
	check(not R.overlaps(R.flat(ap), R.flat(bp)), "sans mordre dedans")
	var ea: Array = (site.node_of(a) as BastideBuilding).extra_doors
	check(not ea.is_empty(), "les deux maisons sont reliées par une porte (%s)" % [ea])
	tool.select(-1)
	cam.call("glide_to", o + Vector3(7, 0, 3), 26.0, -30.0)
	await _wait(4.0)
	await _shot("accroche_collees")
	tool.undo()
	await _settle()
	cam.call("glide_to", o + Vector3(6, 0, 3), 30.0, 0.0)
	await _wait(3.0)

	print("Une maison poussée contre une autre glisse et s'y colle")
	var c := await _draw(Vector3(ax + 4.0, 0, o.z + 0.5), Vector3(ax + 10.0, 0, o.z + 5.5))
	await _settle()
	var cp: PackedVector3Array = site.get_record(c)["points"]
	tool.select(c)
	await process_frame
	var grab := BastideStroke.centroid(cp)
	_mouse("move", _screen(grab))
	await _wait(0.3)
	_mouse("down", _screen(grab))
	await process_frame
	_held = true
	var to := grab + Vector3(-5.5, 0, 0)
	for k in 16:
		_mouse("move", _screen(grab.lerp(to, (k + 1) / 16.0)), true)
		await process_frame
	_mouse("up", _screen(to))
	_held = false
	await _settle()
	var cp2: PackedVector3Array = site.get_record(c)["points"]
	check(absf(_min_x(cp2) - ax) < 0.02, "elle s'arrête collée contre la façade (jour %.2f m)" % (_min_x(cp2) - ax))
	check(not R.overlaps(R.flat(ap), R.flat(cp2)), "sans passer dedans")
	tool.undo()
	await _settle()
	check(site.get_record(c)["points"] == cp, "Ctrl+Z la remet")

	print("Une terrasse tirée d'une maison à l'autre les relie")
	tool.mode = BastideBuildTool.Mode.TERRACE
	await process_frame
	var cx := _min_x(cp)
	var t := await _draw(Vector3(ax + 0.3, 0, o.z + 1.5), Vector3(cx - 0.5, 0, o.z + 4.0))
	check(t >= 0, "terrasse posée")
	await _settle()
	var tp: PackedVector3Array = site.get_record(t)["points"]
	var tn := site.node_of(t)
	check(absf(_min_x(tp) - ax - 0.06) < 0.05 and absf(_max_x(tp) - cx + 0.06) < 0.05,
			"elle va d'une façade à l'autre (%.2f → %.2f)" % [_min_x(tp) - ax, cx - _max_x(tp)])
	check(tn.last_stats.get("bridge", false), "c'est une galerie entre deux maisons")
	check(not (site.node_of(a) as BastideBuilding).extra_doors.is_empty(), "la première maison ouvre une porte dessus")
	check(not (site.node_of(c) as BastideBuilding).extra_doors.is_empty(), "la seconde aussi")
	tool.select(-1)
	cam.call("glide_to", BastideStroke.centroid(tp), 26.0, -30.0)
	await _wait(4.0)
	await _shot("accroche_galerie")
	cam.call("glide_to", BastideStroke.centroid(tp), 16.0, 20.0)
	await _wait(4.0)
	await _shot("accroche_galerie_2")

	print("Déplacer une des maisons ne l'emporte pas")
	tool.mode = BastideBuildTool.Mode.HOUSE
	tool.select(c)
	await process_frame
	var followers: Array = tool.call("_followers", c)
	check(not followers.has(t), "la galerie reste avec l'autre maison")
	print("")
	print("%s" % ("tout est bon" if _fail == 0 else "%d échec(s)" % _fail))
	quit(_fail)


func _draw(p0: Vector3, p1: Vector3) -> int:
	var before := site.ids()
	tool.select(-1)
	_mouse("move", _screen(p0))
	await _wait(0.2)
	_mouse("down", _screen(p0))
	await process_frame
	_held = true
	for k in 12:
		_mouse("move", _screen(p0.lerp(p1, (k + 1) / 12.0)), true)
		await process_frame
	await _wait(0.4)
	_mouse("up", _screen(p1))
	_held = false
	await _wait(0.5)
	for id in site.ids():
		if not before.has(id):
			return id
	return -1


func _min_x(pts: PackedVector3Array) -> float:
	var m := INF
	for p in pts:
		m = minf(m, p.x)
	return m


func _max_x(pts: PackedVector3Array) -> float:
	var m := -INF
	for p in pts:
		m = maxf(m, p.x)
	return m


func _settle() -> void:
	await _wait(0.5)
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < 20000:
		var busy := false
		for id in site.ids():
			busy = busy or site.node_of(id).is_building()
		if not busy:
			break
		await process_frame
	await _wait(0.5)


func _all_built(n: int) -> bool:
	if site.ids().size() < n:
		return false
	for id in site.ids():
		var node := site.node_of(id)
		if node == null or node.last_stats.is_empty():
			return false
	return site.garden != null and not site.garden.last_stats.is_empty()


func check(cond: bool, label: String) -> void:
	if cond:
		print("  ok   ", label)
	else:
		_fail += 1
		printerr("  ÉCHEC ", label)


func _wait(sec: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < sec * 1000.0:
		await process_frame


func _screen(p: Vector3) -> Vector2:
	var field := BastideTerrain.field_for(cam)
	if field:
		p.y += field.height(p.x, p.z)
	return cam.unproject_position(p)


func _mouse(type: String, pos: Vector2, pressed := false) -> void:
	var ev: InputEvent
	if type == "move":
		var m := InputEventMouseMotion.new()
		m.position = pos
		m.global_position = pos
		m.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		ev = m
	else:
		var bt := InputEventMouseButton.new()
		bt.position = pos
		bt.global_position = pos
		bt.button_index = MOUSE_BUTTON_LEFT
		bt.pressed = type == "down"
		ev = bt
	root.push_input(ev)


func _shot(shot_name: String) -> void:
	for i in 6:
		await process_frame
	if DisplayServer.get_name() == "headless":
		return
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(shot_name + ".png"))
	print("capture ", shot_name)
