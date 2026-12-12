extends SceneTree
## Banc de fluidité : une grande ville (le hameau de départ recopié sur une grille,
## avec son décor) et des gestes de joueuse chronométrés, dans le vrai jeu.
##   godot --headless --path . -s tools/fluidite_bench.gd -- [copies] [sortie.json]
## copies : 1, 4, 9… hameaux (9 par défaut : 172 structures, 36 maisons, ~700 objets).
##
## Sans rendu : on mesure les calculs du jeu (scripts, physique, régénérations), pas
## la carte graphique. Chaque ligne donne la durée moyenne et la pire durée d'une
## image (16,7 ms = 60 images par seconde), et pour une retouche le nombre de
## structures régénérées et le temps avant le retour au calme.
##
## Comparer deux versions : lancer avec le même nombre de copies avant et après.
## ANCIEN=1 : l'ancienne règle de voisinage (chaque changement réveille toutes les
## structures de niveau supérieur du monde, BastideStructure.notify_everything).

const SPACING := Vector2(84.0, 64.0)
const CENTER := Vector3(7.0, 0.0, -15.0)

var copies := 9
var out_path := ""
var scene: Node
var site: BastideBuildSite
var tool: BastideBuildTool
var layer: BastideDecorLayer
var cam: BastideOrbitCamera
var rows := []      # lignes du tableau final
var _rebuilt := {}  # sorte -> nombre de régénérations depuis _watch()
var _build_ms := 0.0
var _garden_ms := 0.0


func _init() -> void:
	OS.set_environment("BASTIDE_NO_VILLAGE", "1")
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		copies = maxi(int(args[0]), 1)
	if args.size() > 1:
		out_path = args[1]
	_run.call_deferred()


func _run() -> void:
	scene = (load("res://demos/04_runtime/runtime_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	preload("res://tools/play_light.gd").apply(scene)
	site = scene.get_node("Chantier")
	tool = scene.get_node("Outil")
	cam = scene.get_node("Camera")
	layer = scene.get("decor_layer")
	# Après l'arrivée du jeu (0,6 s après le lancement, elle vide le chantier).
	await create_timer(1.2).timeout
	# Pas de limite d'images ni de pause entre deux images (sans affichage, Godot
	# dort 6,9 ms par image) : la durée d'une image est alors le travail du jeu.
	Engine.max_fps = 0
	OS.low_processor_usage_mode_sleep_usec = 1
	BastideStructure.notify_everything = OS.has_environment("ANCIEN")
	if BastideStructure.notify_everything:
		print("ancienne règle de voisinage : chaque changement réveille tout le monde")
	site.structure_added.connect(func(_id: int) -> void: _hook())
	var data := _town(copies)
	var t0 := Time.get_ticks_msec()
	scene.call("load_data", data, 0.0)
	var settle := await _calm(900.0)
	var kinds := {}
	for id: int in site.ids():
		var k := String(site.get_record(id)["kind"])
		kinds[k] = int(kinds.get(k, 0)) + 1
	print("ville : %d hameaux, %d structures %s, %d objets de décor, prête en %.1f s" % [
			copies, site.ids().size(), kinds, layer.count(), (Time.get_ticks_msec() - t0) / 1000.0])
	if settle["timeout"]:
		print("ATTENTION : la ville n'était pas au calme après 900 s")
	_hook()
	# La caméra au-dessus du hameau du milieu, comme en jeu.
	cam.glide_to(Vector3(0, 0, 0), 46.0, 14.0, 0.0)
	for i in 60:
		await process_frame

	_row("repos (rien ne bouge)", await _frames(240))
	_row("survol (la souris se promène)", await _frames(240, _sweep))
	_row("souris en mode Décor (aperçu de l'objet)", await _decor_hover())

	var house := _nearest("house", Vector3.ZERO)
	_row("déplacer une maison de 50 cm", await _edit(house, Vector3(0.5, 0, 0)))
	_row("la remettre en place", await _edit(house, Vector3(-0.5, 0, 0)))
	var path := _nearest("path", Vector3.ZERO)
	_row("déplacer un chemin de 50 cm", await _edit(path, Vector3(0.5, 0, 0)))
	var plants := _nearest("plants", Vector3.ZERO)
	_row("déplacer un massif de 50 cm", await _edit(plants, Vector3(0.5, 0, 0)))
	_row("construire une maison (tracé à la souris)", await _draw_house())
	_row("poser 20 objets de décor", await _decor_add(20))
	_row("repos après les gestes", await _frames(240))
	_row("rouvrir la ville (comme au lancement du jeu)", await _reopen(data))

	print("")
	print("%-44s %9s %9s %8s %8s  %s" % ["geste", "moy. ms", "pire ms", "régén.", "calme s", "détail"])
	for r: Dictionary in rows:
		print("%-44s %9.2f %9.2f %8s %8s  %s" % [r["name"], r["avg"], r["worst"],
				str(r["rebuilt"]) if r.has("rebuilt") else "", ("%.2f" % r["calm"]) if r.has("calm") else "",
				str(r.get("detail", ""))])
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify({"copies": copies, "structures": site.ids().size(),
					"decor": layer.count(), "rows": rows}, "\t"))
	# Laisse finir les fils de calcul avant de fermer.
	await create_timer(0.5).timeout
	quit()


# --- La ville d'essai -----------------------------------------------------------

func _town(n: int) -> Dictionary:
	var plan: Array = scene.call("_village_plan")
	var scale: float = scene.get("VILLAGE_SCALE")
	var decor: Array = scene.get("VILLAGE_DECOR")
	var side := int(ceil(sqrt(float(n))))
	var structures := []
	var objects := []
	var next := 1
	for c in n:
		var off := Vector3((float(c % side) - (side - 1) * 0.5) * SPACING.x, 0.0,
				(float(c / side) - (side - 1) * 0.5) * SPACING.y) + CENTER
		for rec: Dictionary in plan:
			# Une seule grande forêt pour toute la ville (celle du premier hameau).
			if rec["kind"] == "forest" and c > 0:
				continue
			var r := rec.duplicate(true)
			r["points"] = (rec["points"] as Array).map(func(p: Array) -> Array:
				return [p[0] * scale + off.x, p[1], p[2] * scale + off.z])
			r["seed"] = int(rec["seed"]) + c * 7
			r["id"] = next
			next += 1
			structures.append(r)
		for d: Array in decor:
			if d[7]:
				continue   # les objets posés sur une terrasse (hauteur liée à la structure)
			var kind: String = d[0]
			var pal := BastideDecorCatalog.palette(kind)
			var tint := ""
			if int(d[5]) >= 0 and not pal.is_empty():
				tint = (pal[mini(int(d[5]), pal.size() - 1)] as Color).to_html(false)
			objects.append([kind, float(d[1]) + off.x, 0.0, float(d[2]) + off.z, deg_to_rad(d[3]), d[4], tint, d[6], 0])
	return {"version": 2, "structures": structures, "decor": objects}


# --- Mesures ----------------------------------------------------------------------

func _busy() -> int:
	var n := 0
	for node in get_nodes_in_group(BastideStructure.GROUP):
		if (node as BastideStructure).is_building():
			n += 1
	return n


## Attend que plus rien ne se régénère (20 images de suite). Renvoie la durée, la
## pire image et la moyenne pendant l'attente.
func _calm(timeout_s: float) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var last := t0
	var worst := 0.0
	var frames := 0
	var quiet := 0
	var quiet_at := t0
	while quiet < 20:
		await process_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		last = now
		frames += 1
		if _busy() == 0:
			if quiet == 0:
				quiet_at = now
			quiet += 1
		else:
			quiet = 0
		if (now - t0) / 1e6 > timeout_s:
			return {"calm": (now - t0) / 1e6, "worst": worst, "avg": (now - t0) / 1000.0 / frames, "timeout": true}
	return {"calm": (quiet_at - t0) / 1e6, "worst": worst, "avg": (quiet_at - t0) / 1000.0 / maxi(frames - 20, 1), "timeout": false}


## `count` images ; `each` (facultatif) est appelé avant chacune avec son rang.
func _frames(count: int, each := Callable()) -> Dictionary:
	_watch()
	var last := Time.get_ticks_usec()
	var t0 := last
	var worst := 0.0
	for i in count:
		if each.is_valid():
			each.call(i, count)
		await process_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		last = now
	var out := {"avg": (last - t0) / 1000.0 / count, "worst": worst}
	var n := _count()
	if n > 0:
		out["rebuilt"] = n
	return out


func _sweep(i: int, count: int) -> void:
	var t := float(i) / count
	_mouse("move", Vector2(200.0 + 1200.0 * t, 450.0 + 250.0 * sin(t * 40.0)))


func _hook() -> void:
	for node in get_nodes_in_group(BastideStructure.GROUP):
		var s := node as BastideStructure
		if s.rebuilt.is_connected(_on_rebuilt):
			continue
		s.rebuilt.connect(_on_rebuilt.bind(s))


func _on_rebuilt(stats: Dictionary, s: BastideStructure) -> void:
	var id := site.id_of(s)
	var kind := "jardin" if s == site.garden else (String(site.get_record(id)["kind"]) if id >= 0 else "aperçu")
	_rebuilt[kind] = int(_rebuilt.get(kind, 0)) + 1
	_build_ms += float(stats.get("build_ms", 0.0))
	if kind == "jardin":
		_garden_ms += float(stats.get("build_ms", 0.0))


func _watch() -> void:
	_rebuilt = {}
	_build_ms = 0.0
	_garden_ms = 0.0


func _count() -> int:
	var n := 0
	for k: String in _rebuilt:
		n += int(_rebuilt[k])
	return n


func _nearest(kind: String, to: Vector3) -> int:
	var best := -1
	var best_d := INF
	for id: int in site.ids():
		var rec: Dictionary = site.get_record(id)
		if rec["kind"] != kind:
			continue
		var c := Vector3.ZERO
		for p: Vector3 in rec["points"]:
			c += p
		c /= maxf((rec["points"] as PackedVector3Array).size(), 1.0)
		if c.distance_to(to) < best_d:
			best_d = c.distance_to(to)
			best = id
	return best


## Déplace la structure `id` et attend le retour au calme.
func _edit(id: int, by: Vector3) -> Dictionary:
	_hook()
	_watch()
	var rec: Dictionary = site.get_record(id)
	var pts := PackedVector3Array()
	for p: Vector3 in rec["points"]:
		pts.append(p + by)
	rec["points"] = pts
	var t0 := Time.get_ticks_usec()
	site.apply_record(id, rec, false)
	var apply_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var r := await _calm(300.0)
	r["rebuilt"] = _count()
	r["detail"] = "%s · calcul %.0f ms (dont jardin %.0f) · appel %.1f ms" % [_rebuilt, _build_ms, _garden_ms, apply_ms]
	r["build_ms"] = _build_ms
	r["garden_ms"] = _garden_ms
	return r


## Trace une maison à la souris dans un coin libre du hameau du milieu.
func _draw_house() -> Dictionary:
	_hook()
	tool.mode = BastideBuildTool.Mode.HOUSE
	var a := cam.unproject_position(Vector3(-22.0, 0.0, 2.0))
	var b := cam.unproject_position(Vector3(-15.0, 0.0, 7.0))
	_watch()
	var last := Time.get_ticks_usec()
	var t0 := last
	var worst := 0.0
	var frames := 0
	_mouse("move", a)
	await process_frame
	_mouse("down", a)
	for i in 45:
		_mouse("move", a.lerp(b, (i + 1) / 45.0))
		await process_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		last = now
		frames += 1
	var drag := {"avg": (last - t0) / 1000.0 / frames, "worst": worst}
	_mouse("up", b)
	_hook()
	var r := await _calm(300.0)
	_hook()
	r["rebuilt"] = _count()
	r["detail"] = "tracé : %.2f ms en moyenne, pire %.2f ms · %s · calcul %.0f ms" % [drag["avg"], drag["worst"], _rebuilt, _build_ms]
	r["drag_avg"] = drag["avg"]
	r["drag_worst"] = drag["worst"]
	return r


## Recharge la ville comme le fait « Mes villes » : les structures arrivent l'une
## après l'autre en 3 s, et l'on attend que tout soit régénéré.
func _reopen(data: Dictionary) -> Dictionary:
	_watch()
	var t0 := Time.get_ticks_usec()
	scene.call("load_data", data)
	# L'arrivée dure 3 s : on ne conclut pas au calme entre deux arrivées.
	var last := t0
	var worst := 0.0
	var frames := 0
	while (Time.get_ticks_usec() - t0) < 3500000:
		await process_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		last = now
		frames += 1
	var r := await _calm(900.0)
	_hook()
	r["calm"] = float(r["calm"]) + 3.5
	r["worst"] = maxf(worst, r["worst"])
	r["rebuilt"] = _count()
	r["detail"] = "%s · calcul %.0f ms (dont jardin %.0f)" % [_rebuilt, _build_ms, _garden_ms]
	r["build_ms"] = _build_ms
	r["garden_ms"] = _garden_ms
	return r


## La souris se promène en mode Décor, une lanterne en main.
func _decor_hover() -> Dictionary:
	tool.mode = BastideBuildTool.Mode.DECOR
	var decor: BastideDecorTool = scene.get("decor_tool")
	decor.set_brush("lanterne_pierre")
	var r := await _frames(240, _sweep)
	tool.mode = BastideBuildTool.Mode.HOUSE
	return r


## Pose `n` objets, un par image (comme une joueuse qui clique vite).
func _decor_add(n: int) -> Dictionary:
	_watch()
	var last := Time.get_ticks_usec()
	var t0 := last
	var worst := 0.0
	var call_ms := 0.0
	for i in n:
		var p := Vector3(-18.0 + i * 0.9, 0.0, 12.0)
		var it := BastideDecorLayer.make_item("lanterne_pierre" if i % 2 == 0 else "banc", p, i * 0.3)
		var t := Time.get_ticks_usec()
		layer.apply(layer.new_id(), it)
		call_ms += (Time.get_ticks_usec() - t) / 1000.0
		await process_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		last = now
	var r := {"avg": (last - t0) / 1000.0 / n, "worst": worst, "detail": "appel %.2f ms par objet" % (call_ms / n)}
	var calm := await _calm(60.0)
	r["calm"] = calm["calm"]
	r["rebuilt"] = _count()
	return r


func _row(name: String, r: Dictionary) -> void:
	r["name"] = name
	rows.append(r)
	print("  · ", name, " : ", r)


func _mouse(type: String, pos: Vector2) -> void:
	var ev: InputEvent
	if type == "move":
		var m := InputEventMouseMotion.new()
		m.position = pos
		m.global_position = pos
		ev = m
	else:
		var b := InputEventMouseButton.new()
		b.position = pos
		b.global_position = pos
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = type == "down"
		ev = b
	root.push_input(ev)
