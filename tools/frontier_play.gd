extends SceneTree
## Partie scriptée du monde qui s'étend (outil de développement) : le hameau de
## départ n'ouvre rien ; une maison posée au bord est ouvre une clairière (collines
## aplanies, arbres retirés, caméra autorisée, nouveau bosquet autour) ; une maison
## posée très loin ouvre un chapelet de clairières accrochées ; recharger le hameau
## rouvre les mêmes terres sans doublon. Avec une fenêtre, prend des captures.
##   godot --headless --path . -s tools/frontier_play.gd
##   xvfb-run godot --path . -s tools/frontier_play.gd -- /tmp/shots

var out_dir := "/tmp/shots"
var scene: Node
var cam: BastideOrbitCamera
var site: BastideBuildSite
var fr: BastideFrontier
var terrain: BastideTerrain
var _fail := 0


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  ÉCHEC ") + what)
	if not ok:
		_fail += 1


func _house(points: Array, seed := 70) -> Dictionary:
	var pts := PackedVector3Array()
	for p: Array in points:
		pts.append(Vector3(p[0], 0, p[1]))
	return {"kind": "house", "seed": seed, "floors": 1, "door": 2, "points": pts,
		"style": "res://addons/bastide/styles/presets/japanese_wood.tres"}


func _trees_near(c: Vector2, r: float) -> int:
	var n := 0
	for b in scene.find_children("*", "BastideTreeBody", true, false):
		var tb := b as BastideTreeBody
		for id in tb.tree_count() + 400:
			var p := tb.tree_position(id)
			if p != Vector3.INF and Vector2(p.x, p.z).distance_to(c) < r:
				n += 1
	return n


func _run() -> void:
	scene = (load("res://demos/04_runtime/runtime_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	cam = scene.get_node("Camera")
	site = scene.get_node("Chantier")
	preload("res://tools/play_light.gd").apply(scene)
	fr = scene.get_node("Frontiere")
	terrain = scene.get_node("Terrain")
	var n0: int = scene.call("_starting_village").size()
	var t0 := Time.get_ticks_msec()
	while site.ids().size() < n0 and Time.get_ticks_msec() - t0 < 180000:
		await process_frame
	await _wait(8.0)

	print("Le hameau de départ")
	_check(fr.spots.is_empty(), "rien ne s'ouvre au lancement (%d clairière(s))" % fr.spots.size())
	_check(cam.clamp_to_bounds(Vector2(70, 0)).length() < 51.0, "la caméra s'arrête à 50 m")
	var h_before := terrain.height_at(Vector3(72, 0, 0))
	var trees_before := _trees_near(Vector2(72, 0), 26.0)
	cam.glide_to(Vector3(40, 0, 4), 70.0, 60.0, 0.1)
	await _wait(1.5)
	await _shot("frontiere_avant")

	print("Une maison au bord est")
	site.apply_record(site.new_id(), _house([[42, -3], [50, -3], [50, 4], [42, 4]]), false)
	await _wait(1.0)
	_check(fr.spots.size() >= 1, "une clairière s'ouvre (%d)" % fr.spots.size())
	if fr.spots.size() > 0:
		var s := fr.spots[0]
		print("    clairière en (%.0f, %.0f), rayon %.0f" % [s.x, s.y, s.z])
		_check(Vector2(s.x, s.y).x > 50.0, "elle est à l'est")
	_check(fr.depth(Vector2(50, 4)) >= fr.margin - 0.01, "la maison est bien dedans")
	var h_after := terrain.height_at(Vector3(72, 0, 0))
	print("    sol à 72 m : %.1f m → %.1f m" % [h_before, h_after])
	_check(h_after < h_before - 0.5 or h_before < 1.5, "les collines se retirent")
	_check(absf(terrain.field.height(72, 0) - h_after) < 0.01, "le relief lu est à jour")
	var trees_after := _trees_near(Vector2(72, 0), 26.0)
	print("    arbres à moins de 26 m : %d → %d" % [trees_before, trees_after])
	_check(trees_after == 0, "les arbres libèrent la place")
	_check(cam.clamp_to_bounds(Vector2(70, 0)).distance_to(Vector2(70, 0)) < 0.01, "la caméra peut y aller")
	_check(scene.get_node("Decor").find_children("Bosquet_*", "", false, false).is_empty(), "pas de bosquet de décor fixe")
	await _wait(3.0)
	cam.glide_to(Vector3(55, 0, 2), 70.0, 60.0, 0.1)
	await _wait(1.5)
	await _shot("frontiere_apres")

	print("Une maison très loin")
	var n1 := fr.spots.size()
	site.apply_record(site.new_id(), _house([[0, 112], [8, 112], [8, 119], [0, 119]], 71), false)
	await _wait(1.0)
	_check(fr.spots.size() > n1 + 1, "un chapelet de clairières (%d → %d)" % [n1, fr.spots.size()])
	_check(fr.depth(Vector2(4, 119)) > 0.0, "la maison lointaine est dedans")
	# Toutes accrochées : chaque disque touche la zone formée par les précédents.
	var chained := true
	for i in fr.spots.size():
		var s := fr.spots[i]
		var d := fr.base_radius - Vector2(s.x, s.y).length()
		for j in i:
			d = maxf(d, fr.spots[j].z - Vector2(s.x, s.y).distance_to(Vector2(fr.spots[j].x, fr.spots[j].y)))
		if d + s.z < 0.0:
			chained = false
	_check(chained, "aucune île isolée")
	# La caméra glisse d'un bout à l'autre sans être retenue.
	var walk_ok := true
	for k in 21:
		var p := Vector2(0, 0).lerp(Vector2(4, 116), k / 20.0)
		if cam.clamp_to_bounds(p).distance_to(p) > 0.5:
			walk_ok = false
	_check(walk_ok, "la caméra va jusqu'à la maison lointaine")

	print("Une maison dans la forêt du hameau")
	site.apply_record(site.new_id(), _house([[-4, -34], [4, -34], [4, -28], [-4, -28]], 72), false)
	await _wait(6.0)
	var inside := 0
	for b in scene.find_children("*", "BastideTreeBody", true, false):
		var tb := b as BastideTreeBody
		for id in tb.tree_count() + 400:
			var p := tb.tree_position(id)
			if p != Vector3.INF and Rect2(-4, -34, 8, 6).grow(0.3).has_point(Vector2(p.x, p.z)):
				inside += 1
	_check(inside == 0, "plus aucun arbre sous la maison (%d)" % inside)

	print("Recharger le hameau")
	var data := site.to_data()
	var n2 := fr.spots.size()
	site.from_data(data, false)
	await _wait(2.0)
	_check(fr.spots.size() == n2, "pas de clairière en double (%d → %d)" % [n2, fr.spots.size()])
	await _wait(4.0)
	cam.glide_to(Vector3(10, 0, 60), 75.0, 20.0, 0.1)
	await _wait(1.5)
	await _shot("frontiere_chapelet")

	print("%s : %d échec(s)" % ["OK" if _fail == 0 else "ÉCHEC", _fail])
	quit(1 if _fail > 0 else 0)


func _wait(sec: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < sec * 1000.0:
		await process_frame


func _shot(shot_name: String) -> void:
	for i in 6:
		await process_frame
	if DisplayServer.get_name() == "headless":
		return
	var img := root.get_viewport().get_texture().get_image()
	img.save_jpg(out_dir.path_join(shot_name + ".jpg"), 0.88)
	print("capture ", shot_name)
