extends SceneTree
## Vérifie qu'une retouche ne régénère que ses voisines, sans rien laisser de périmé.
##   godot --headless --path . -s tools/voisinage_check.gd
##
## La même ville (deux hameaux éloignés) et la même suite de retouches sont jouées
## deux fois, chacune dans son propre lancement du jeu :
##   A. comme avant : chaque changement réveille toutes les structures de niveau
##      supérieur, partout (BastideStructure.notify_everything) ;
##   B. maintenant : seules les voisines à portée, et seulement si ce qu'on leur
##      montre a changé.
## Après chaque retouche, on force tout le monde à se régénérer : une structure dont
## le résultat change alors était périmée (elle n'avait pas vu la retouche). B ne
## doit jamais laisser périmée une structure que A tenait à jour, l'état final doit
## être le même qu'en A, et le hameau d'à côté ne doit plus bouger.
##
## Hors de cette vérification : les terres qui s'ouvrent quand on bâtit au bord du
## monde (BastideFrontier). Le sol bouge alors de quelques millimètres jusqu'à 85 m
## de là, et BastideTerrain ne repose que ce qui a bougé de plus d'un centimètre :
## en A, tout se régénérait de toute façon ; en B, un potager éloigné reste tel
## qu'il était (sur un sol qui, à l'écran, n'a pas changé non plus).
##
## Une seule passe (ce que lance la commande ci-dessus, deux fois) :
##   godot --headless --path . -s tools/voisinage_check.gd -- passe A|B <fichier.json>

const SPACING := 140.0

var scene: Node
var site: BastideBuildSite
var _rebuilt := 0
var _far_rebuilt := 0
var _far_ids := {}
var _fail := 0


func _init() -> void:
	OS.set_environment("BASTIDE_NO_VILLAGE", "1")
	var args := OS.get_cmdline_user_args()
	if args.size() >= 3 and args[0] == "passe":
		_run_pass.call_deferred(args[1] == "A", args[2])
	else:
		_compare.call_deferred(args)


## Lance les deux passes (chacune dans son lancement : la seconde ne part pas du
## terrain laissé par la première), puis compare.
func _compare(args: PackedStringArray) -> void:
	var dir := OS.get_cache_dir().path_join("bastide_voisinage")
	DirAccess.make_dir_recursive_absolute(dir)
	var files := [dir.path_join("a.json"), dir.path_join("b.json")]
	if args.size() >= 2:
		# Deux fichiers déjà écrits : on compare seulement.
		files = [args[0], args[1]]
	else:
		for i in 2:
			print("passe ", "AB"[i], "…")
			var out := []
			var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
					"-s", "tools/voisinage_check.gd", "--", "passe", "AB"[i], files[i]], out, true)
			if code != 0 or not FileAccess.file_exists(files[i]):
				print("la passe ", "AB"[i], " a échoué (code ", code, ")")
				print("\n".join(out).right(3000))
				quit(1)
				return
	var a: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(files[0]))
	var b: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(files[1]))
	print("")
	print("%-40s | %5s %5s %8s | %5s %5s %8s | %s" % ["retouche", "A", "loin", "périmées", "B", "loin", "périmées", "état final"])
	var total_a := 0
	var total_b := 0
	for i in (a["steps"] as Array).size():
		var sa: Dictionary = a["steps"][i]
		var sb: Dictionary = b["steps"][i]
		var diff := _diff(sa["settled"], sb["settled"], sa["names"])
		var verdict := "identique" if diff.is_empty() else "DIFFÉRENT : %s" % ", ".join(diff)
		if not diff.is_empty():
			_fail += 1
		if i > 0:
			total_a += int(sa["rebuilt"])
			total_b += int(sb["rebuilt"])
		print("%-40s | %5d %5d %8d | %5d %5d %8d | %s" % [sa["name"], sa["rebuilt"], sa["far"], (sa["stale"] as Array).size(),
				sb["rebuilt"], sb["far"], (sb["stale"] as Array).size(), verdict])
		if not (sa["stale"] as Array).is_empty():
			print("    A laissait périmées : ", ", ".join(sa["stale"]))
		var worse := []
		for name: String in sb["stale"]:
			if not (sa["stale"] as Array).has(name):
				worse.append(name)
		if not (sb["stale"] as Array).is_empty():
			print("    B laisse périmées   : ", ", ".join(sb["stale"]))
		if not worse.is_empty():
			print("    ÉCHEC : périmées en B et pas en A : ", ", ".join(worse))
			for name: String in worse:
				for line: String in (sb.get("why", {}) as Dictionary).get(name, []):
					print("        ", name, " · ", line)
			_fail += 1
		# Le filtre doit servir : le hameau d'à côté ne bouge plus (sauf à la
		# construction de la ville, première ligne).
		if i > 0 and int(sb["far"]) > 0:
			print("    ÉCHEC B : ", sb["far"], " structure(s) du hameau voisin régénérée(s)")
			_fail += 1
	print("")
	print("régénérations sur toute la suite (hors construction) : A %d, B %d" % [total_a, total_b])
	print("B : jamais plus périmé que A, même état final, le hameau voisin ne bouge plus" if _fail == 0 else "%d échec(s)" % _fail)
	quit(_fail)


func _run_pass(everything: bool, file: String) -> void:
	scene = (load("res://demos/04_runtime/runtime_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	preload("res://tools/play_light.gd").apply(scene)
	site = scene.get_node("Chantier")
	await create_timer(1.2).timeout
	OS.low_processor_usage_mode_sleep_usec = 1
	var result := await _pass(everything)
	var f := FileAccess.open(file, FileAccess.WRITE)
	f.store_string(JSON.stringify(result))
	f.close()
	await create_timer(0.5).timeout
	quit()


## Joue toute la suite avec ou sans le filtre. Renvoie {steps: [{name, sig, rebuilt, far}]}.
func _pass(everything: bool) -> Dictionary:
	BastideStructure.notify_everything = everything
	BastideResultApplier.keep_instance_keys = true
	var plan: Array = scene.call("_village_plan")
	var scale: float = scene.get("VILLAGE_SCALE")
	var data := []
	_far_ids = {}
	var next := 1
	for c in 2:
		for rec: Dictionary in plan:
			if rec["kind"] == "forest" and c > 0:
				continue
			var r := rec.duplicate(true)
			r["points"] = (rec["points"] as Array).map(func(p: Array) -> Array:
				return [p[0] * scale + c * SPACING, p[1], p[2] * scale])
			r["id"] = next
			if c > 0:
				_far_ids[next] = true
			next += 1
			data.append(r)
	var steps := []
	_watch()
	site.from_data(data, false, 0.0)
	_hook()
	await _calm()
	steps.append(await _step("construction de la ville"))
	# Les rangs suivent le plan du hameau : 1 grande maison, 2 longue maison, 3 mur,
	# 4 engawa, 5 chemin, 6 branche, 7 torii, 8 clôture, 9 muret, 10 à 13 massifs,
	# 14 terrasse de l'étang, 15 chemin de l'étang, 16 forêt, 17 tour, 18 kura,
	# 19 étang, 20 potager.
	var edits := [
		["grande maison : 50 cm à l'est", 1, Vector3(0.5, 0, 0)],
		["longue maison : en biais", 2, Vector3(-0.4, 0, 0.3)],
		["engawa : 30 cm", 4, Vector3(0.3, 0, 0)],
		["mur : 50 cm au sud", 3, Vector3(0, 0, 0.5)],
		["branche du chemin : 40 cm", 6, Vector3(0, 0, 0.4)],
		["clôture de bambou : 40 cm", 8, Vector3(0.4, 0, 0)],
		["massif : 60 cm", 10, Vector3(0.6, 0, 0)],
		["kura : 1 m au nord", 18, Vector3(0, 0, -1.0)],
		["étang : 50 cm", 19, Vector3(0.5, 0, 0)],
		["potager : 50 cm", 20, Vector3(-0.5, 0, 0)],
		["chemin principal : 40 cm", 5, Vector3(0.4, 0, 0)],
		["grande maison : retour", 1, Vector3(-0.5, 0, 0)],
	]
	for e: Array in edits:
		_watch()
		var rec: Dictionary = site.get_record(e[1])
		var pts := PackedVector3Array()
		for p: Vector3 in rec["points"]:
			pts.append(p + (e[2] as Vector3))
		rec["points"] = pts
		site.apply_record(e[1], rec, false)
		await _calm()
		steps.append(await _step(e[0]))
	# Comme à la souris : une suite de petits pas sans attendre la fin des calculs.
	for e: Array in [["grande maison glissée (8 pas de suite)", 1, Vector3(0.1, 0, 0.05)], ["chemin principal glissé (8 pas)", 5, Vector3(-0.08, 0, 0.04)],
			["mur glissé (8 pas)", 3, Vector3(0.0, 0, -0.07)]]:
		_watch()
		for k in 8:
			var rec: Dictionary = site.get_record(e[1])
			var pts := PackedVector3Array()
			for p: Vector3 in rec["points"]:
				pts.append(p + (e[2] as Vector3))
			rec["points"] = pts
			site.apply_record(e[1], rec, false)
			for w in 4:
				await process_frame
		await _calm()
		steps.append(await _step(e[0]))
	# Une maison de plus au bord du pré, puis on la retire.
	_watch()
	var j: String = plan[0]["style"]
	var extra := 900
	site.apply_record(extra, {"kind": "house", "seed": 77, "floors": 1, "style": j, "door": 2,
			"points": PackedVector3Array([Vector3(12, 0, 22), Vector3(19, 0, 22), Vector3(19, 0, 27), Vector3(12, 0, 27)])}, false)
	_hook()
	await _calm()
	steps.append(await _step("nouvelle maison au bord du pré"))
	_watch()
	site.apply_record(extra, null, false)
	await _calm()
	steps.append(await _step("on la retire"))
	# Un étage de moins, une autre couleur.
	_watch()
	var big: Dictionary = site.get_record(1)
	big["floors"] = 1
	site.apply_record(1, big, false)
	await _calm()
	steps.append(await _step("grande maison : un étage de moins"))
	_watch()
	big = site.get_record(1)
	big["colors"] = {"wall": BastideTint.WALLS[5].to_html(false)}
	site.apply_record(1, big, false)
	await _calm()
	steps.append(await _step("grande maison : murs repeints"))
	# On retire le chemin de l'étang, puis le mur.
	_watch()
	site.apply_record(15, null, false)
	await _calm()
	steps.append(await _step("chemin de l'étang retiré"))
	_watch()
	site.apply_record(3, null, false)
	await _calm()
	steps.append(await _step("mur retiré"))
	# Le relief : une colline se lève sous un côté de la grande maison (elle monte,
	# son engawa doit monter avec elle), puis on l'aplanit.
	_watch()
	var box := Rect2()
	var first := true
	for p: Vector3 in site.get_record(1)["points"]:
		box = Rect2(Vector2(p.x, p.z), Vector2.ZERO) if first else box.expand(Vector2(p.x, p.z))
		first = false
	var x0 := box.position.x - 9.0
	var x1 := box.position.x + 3.0
	var z0 := box.position.y - 5.0
	var z1 := box.end.y + 5.0
	var hill := 901
	site.apply_record(hill, {"kind": "hill", "seed": 5, "style": j,
			"points": PackedVector3Array([Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(x0, 0, z1)])}, false)
	_hook()
	await _calm()
	steps.append(await _step("colline sous un côté de la grande maison"))
	_watch()
	site.apply_record(hill, null, false)
	await _calm()
	steps.append(await _step("colline aplanie"))
	# Deux retouches de suite, sans remise à jour forcée entre les deux : un sentier
	# court à l'est du pré est allongé de 16 m, puis une maison est posée au bout,
	# porte tournée vers lui. Le sentier doit la voir arriver là où il vient de
	# s'allonger (et non autour de son ancien tracé) et rejoindre sa porte. Le tout
	# reste dans les terres déjà ouvertes : le sol ne bouge pas (voir plus bas).
	_watch()
	var lane := 902
	site.apply_record(lane, {"kind": "path", "seed": 9, "style": j,
			"points": PackedVector3Array([Vector3(24, 0, 10), Vector3(30, 0, 10)])}, false)
	_hook()
	await _calm()
	steps.append(await _step("nouveau sentier à l'est du pré"))
	_watch()
	var long: Dictionary = site.get_record(lane)
	long["points"] = PackedVector3Array([Vector3(24, 0, 10), Vector3(30, 0, 10), Vector3(38, 0, 10.4), Vector3(46.4, 0, 10)])
	site.apply_record(lane, long, false)
	await _calm()
	site.apply_record(903, {"kind": "house", "seed": 31, "floors": 1, "style": j, "door": 3,
			"points": PackedVector3Array([Vector3(48.5, 0, 7.5), Vector3(53, 0, 7.5), Vector3(53, 0, 12.5), Vector3(48.5, 0, 12.5)])}, false)
	_hook()
	await _calm()
	steps.append(await _step("sentier allongé de 16 m, puis maison au bout"))
	return {"steps": steps}


## Bilan d'une retouche, puis tout le monde se régénère : ce qui change alors était
## périmé. La retouche suivante repart d'une ville entièrement à jour.
func _step(name: String) -> Dictionary:
	var out := {"name": name, "rebuilt": _rebuilt, "far": _far_rebuilt}
	var before := _signatures()
	var settled := before
	for wave in 4:
		for node in get_nodes_in_group(BastideStructure.GROUP):
			if (node as BastideStructure).uses_context():
				(node as BastideStructure).queue_rebuild()
		await _calm()
		var now := _signatures()
		var moved := _diff(settled, now, {})
		settled = now
		if moved.is_empty():
			break
	out["names"] = _names()
	out["stale"] = _diff(before, settled, out["names"])
	# Ce qui différait, ligne à ligne, pour chaque structure en retard.
	var why := {}
	for id: String in before:
		if settled.has(id) and before[id] != settled[id]:
			var a: PackedStringArray = (before[id] as String).split("\n")
			var b: PackedStringArray = (settled[id] as String).split("\n")
			var lines := []
			for line in a:
				if not b.has(line):
					lines.append("en retard : " + line.left(400))
			for line in b:
				if not a.has(line):
					lines.append("à jour    : " + line.left(400))
			why[String((out["names"] as Dictionary).get(id, id))] = lines
	out["why"] = why
	out["settled"] = settled
	return out


## Nom lisible de chaque structure : "id" -> « house n°1 ».
func _names() -> Dictionary:
	var out := {"0": "jardin"}
	for id: int in site.ids():
		out[str(id)] = "%s n°%d" % [site.get_record(id)["kind"], id]
	return out


func _watch() -> void:
	_rebuilt = 0
	_far_rebuilt = 0


func _hook() -> void:
	for node in get_nodes_in_group(BastideStructure.GROUP):
		var s := node as BastideStructure
		if not s.rebuilt.is_connected(_on_rebuilt):
			s.rebuilt.connect(_on_rebuilt.bind(s))


func _on_rebuilt(_stats: Dictionary, s: BastideStructure) -> void:
	_rebuilt += 1
	if _far_ids.has(site.id_of(s)):
		_far_rebuilt += 1


func _calm() -> void:
	var quiet := 0
	var t0 := Time.get_ticks_msec()
	while quiet < 30 and Time.get_ticks_msec() - t0 < 300000:
		await process_frame
		var busy := false
		for node in get_nodes_in_group(BastideStructure.GROUP):
			if (node as BastideStructure).is_building():
				busy = true
				break
		quiet = 0 if busy else quiet + 1


## Empreinte de chaque structure : "id" -> texte (jardin : "0"), une ligne par
## maillage ou groupe d'instances et par statistique.
func _signatures() -> Dictionary:
	var out := {}
	for id: int in site.ids():
		out[str(id)] = _signature(site.node_of(id))
	if site.garden:
		out["0"] = _signature(site.garden)
	return out


func _signature(node: BastideStructure) -> String:
	if node == null:
		return ""
	var stats := node.last_stats.duplicate()
	for key: String in stats.keys():
		# Les durées changent d'un lancement à l'autre : elles ne font pas partie du
		# résultat. Un compteur à zéro vaut un compteur absent (« under_water: 0 »
		# n'apparaît qu'une fois un étang creusé quelque part).
		var v: Variant = stats[key]
		if key.ends_with("_ms") or key.ends_with("_us") or key == "drape_thread" \
				or ((v is int or v is float) and is_zero_approx(float(v))):
			stats.erase(key)
	var parts := PackedStringArray()
	_mix(parts, node)
	# L'ordre des nœuds internes dépend du nombre de régénérations : il ne compte pas.
	parts.sort()
	var keys := stats.keys()
	keys.sort()
	for key: String in keys:
		parts.append("%s=%s" % [key, var_to_str(stats[key])])
	return "\n".join(parts)


func _mix(parts: PackedStringArray, n: Node) -> void:
	for c in n.get_children(true):
		if c is MultiMeshInstance3D:
			var mm := (c as MultiMeshInstance3D).multimesh
			if mm:
				# Sans affichage, le groupe ne retient pas ses instances : l'empreinte
				# vient de la pose (BastideResultApplier.keep_instance_keys).
				parts.append("%d instances %d" % [mm.instance_count, int(c.get_meta(&"instances_key", 0))])
		elif c is MeshInstance3D:
			var mesh := (c as MeshInstance3D).mesh
			var line := "%s %d" % [c.name, hash((c as MeshInstance3D).transform)]
			if mesh:
				for s in mesh.get_surface_count():
					var arr := mesh.surface_get_arrays(s)
					if arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] != null:
						line += " %d" % hash(arr[Mesh.ARRAY_VERTEX])
			parts.append(line)
		_mix(parts, c)


func _diff(a: Dictionary, b: Dictionary, names: Dictionary) -> Array:
	var out := []
	for id: String in a:
		if not b.has(id):
			out.append("%s absente de la seconde" % names.get(id, id))
		elif a[id] != b[id]:
			out.append(String(names.get(id, id)))
	for id: String in b:
		if not a.has(id):
			out.append("%s absente de la première" % names.get(id, id))
	return out
