extends SceneTree
## Partie scriptée de « Mes villes » : sauvegarde automatique, renommer, nouvelle
## ville, ouvrir, copier, supprimer, fermeture du jeu, retour dans la dernière ville.
##   godot --headless --path . -s tools/towns_play.gd -- [dossier_captures]
## Les villes d'essai vivent dans user://essai_villes_jeu (effacé au début et à la fin).

const DIR := "user://essai_villes_jeu"
const OLD_SAVE := "user://bastide_chantier.json"

var out_dir := "/tmp/shots"
var scene: Node
var cam: Camera3D
var site: BastideBuildSite
var tool: BastideBuildTool
var decor: BastideDecorTool
var layer: BastideDecorLayer
var towns: BastideTownStore
var _fail := 0
var _made_old := false


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	_run.call_deferred()


func _open_game() -> void:
	scene = (load("res://demos/04_runtime/runtime_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	cam = scene.get_node("Camera")
	site = scene.get_node("Chantier")
	tool = scene.get_node("Outil")
	decor = scene.get("decor_tool")
	layer = scene.get("decor_layer")
	towns = scene.get("towns")
	preload("res://tools/play_light.gd").apply(scene)


func _run() -> void:
	_wipe(DIR)
	OS.set_environment("BASTIDE_VILLES", DIR)
	OS.set_environment("BASTIDE_NO_DECOR", "1")
	# Une ancienne sauvegarde unique (Ctrl+S d'avant) : elle doit devenir une ville.
	if not FileAccess.file_exists(OLD_SAVE):
		var f := FileAccess.open(OLD_SAVE, FileAccess.WRITE)
		f.store_string(JSON.stringify([{"id": 1, "kind": "wall", "points": [[0, 0, 0], [6, 0, 0]], "seed": 4, "floors": 0,
			"style": "res://addons/bastide/styles/presets/japanese_wood.tres"}]))
		f.close()
		_made_old = true
	_open_game()
	var n0: int = scene.call("_starting_village").size()
	var t0 := Time.get_ticks_msec()
	while not _all_built(n0) and Time.get_ticks_msec() - t0 < 180000:
		await process_frame
	await _wait(1.5)

	print("Premier lancement")
	check(towns != null and String(scene.get("town_name")) == "Mon hameau", "le hameau de départ s'appelle « Mon hameau »")
	check(site.ids().size() == n0, "le hameau de départ est là (%d structures)" % site.ids().size())
	check(not towns.has("Mon hameau") and not bool(scene.get("_dirty")), "rien n'est écrit tant qu'on n'a rien changé")
	check(towns.has("Ancien hameau") and towns.last() == "", "l'ancienne sauvegarde unique est devenue la ville « Ancien hameau »")
	check((scene.get("_town_title") as Label).text == "Mon hameau", "le nom de la ville s'affiche en haut à gauche")

	print("Sauvegarde automatique")
	_key(KEY_O)
	await _wait(0.3)
	var a := Vector3(16, 0, 24)
	cam.call("glide_to", a, 26.0, 0.0)
	await _camera_still()
	decor.set_brush("banc")
	await process_frame
	await _click(a)
	check(layer.count() == 1 and bool(scene.get("_dirty")), "un banc posé : la ville est à enregistrer")
	scene.set("_autosave_wait", 0.05)
	await _until(func() -> bool: return towns.has("Mon hameau") and int(scene.get("_save_task")) < 0)
	check(towns.has("Mon hameau") and not bool(scene.get("_dirty")) and towns.last() == "Mon hameau", "elle s'enregistre toute seule")
	var saved: Variant = towns.load_town("Mon hameau")
	check(saved is Dictionary and (saved["decor"] as Array).size() == 1 and (saved["structures"] as Array).size() == n0
		and saved["name"] == "Mon hameau" and (saved["view"] as Array).size() == 4, "le fichier contient le hameau, le banc et le point de vue")
	check((scene.get("_town_status") as Label).text.begins_with("Enregistrée"), "l'état s'affiche : « %s »" % (scene.get("_town_status") as Label).text)

	print("Mes villes : renommer")
	_ctrl(KEY_O)
	await _wait(0.3)
	var dim: Control = scene.get("_towns_dim")
	var edit: LineEdit = scene.get("_town_edit")
	check(dim.visible and edit.text == "Mon hameau" and not tool.is_processing_unhandled_input(), "Ctrl+O ouvre le panneau ; on ne construit plus derrière")
	edit.text = "Kyoto: la belle?"
	edit.text_submitted.emit(edit.text)
	await _wait(0.3)
	await _until(func() -> bool: return int(scene.get("_save_task")) < 0)
	check(String(scene.get("town_name")) == "Kyoto la belle" and towns.has("Kyoto la belle") and not towns.has("Mon hameau")
		and towns.last() == "Kyoto la belle", "renommée « Kyoto la belle » (caractères interdits retirés), le fichier suit")
	check((towns.load_town("Kyoto la belle") as Dictionary)["name"] == "Kyoto la belle", "le nouveau nom est aussi dans le fichier")
	await _shot("villes_panneau")

	print("Mes villes : nouvelle ville sur un pré vide")
	_press(dim, "Sur un pré vide")
	await _wait(0.5)
	await _until(func() -> bool: return int(scene.get("_save_task")) < 0)
	check(String(scene.get("town_name")) == "Nouvelle ville" and site.ids().is_empty() and layer.count() == 0, "un pré vide, nommé « Nouvelle ville »")
	check(towns.has("Nouvelle ville") and towns.has("Kyoto la belle"), "elle existe tout de suite dans la liste, l'autre aussi")
	check(edit.has_focus() and dim.visible, "le champ du nom est prêt : on peut la nommer aussitôt")
	edit.text = "Nara"
	edit.text_submitted.emit(edit.text)
	await _wait(0.3)
	await _until(func() -> bool: return int(scene.get("_save_task")) < 0)
	check(String(scene.get("town_name")) == "Nara" and towns.has("Nara") and not towns.has("Nouvelle ville"), "nommée « Nara »")
	_esc()
	await _wait(0.3)
	check(not dim.visible and tool.is_processing_unhandled_input(), "Échap referme le panneau, on peut reconstruire")
	decor.set_brush("lanterne_pierre")
	await process_frame
	cam.call("glide_to", a, 26.0, 0.0)
	await _camera_still()
	await _click(a)
	await _click(a + Vector3(3, 0, 0))
	check(layer.count() == 2 and bool(scene.get("_dirty")), "deux lanternes posées à Nara")

	print("Mes villes : ouvrir une autre ville")
	_ctrl(KEY_O)
	await _wait(0.3)
	_pick(dim, "Kyoto la belle")
	await _wait(0.2)
	_press(dim, "Ouvrir")
	await _wait(0.5)
	check(String(scene.get("town_name")) == "Kyoto la belle" and not dim.visible and towns.last() == "Kyoto la belle", "retour à Kyoto, le panneau se referme")
	check(((towns.load_town("Nara") as Dictionary)["decor"] as Array).size() == 2, "Nara a été enregistrée avant de partir (2 lanternes)")
	t0 = Time.get_ticks_msec()
	while not _all_built(n0) and Time.get_ticks_msec() - t0 < 120000:
		await process_frame
	check(site.ids().size() == n0 and layer.count() == 1 and not bool(scene.get("_dirty")), "Kyoto est revenue entière (%d structures, 1 banc)" % site.ids().size())

	print("Mes villes : copier, supprimer")
	_ctrl(KEY_O)
	await _wait(0.3)
	_pick(dim, "Nara")
	await _wait(0.2)
	_press(dim, "Faire une copie")
	await _wait(0.3)
	check(towns.has("Nara (copie)") and towns.list().size() == 4, "copie de Nara : « Nara (copie) »")
	_pick(dim, "Nara (copie)")
	await _wait(0.2)
	_press(dim, "Supprimer")
	await _wait(0.2)
	check(towns.has("Nara (copie)"), "un premier clic sur Supprimer ne supprime rien")
	_press(dim, "Supprimer « Nara (copie) » ?")
	await _wait(0.3)
	check(not towns.has("Nara (copie)") and DirAccess.get_files_at(DIR.path_join("corbeille")).size() == 1, "le second l'envoie dans la corbeille du jeu")
	_esc()
	await _wait(0.3)

	print("Tout retirer : deux clics")
	var clear_btn: Button = scene.get("_clear_btn")
	clear_btn.pressed.emit()
	await _wait(0.3)
	check(site.ids().size() == n0 and clear_btn.text != "Tout retirer", "un clic demande confirmation (« %s »)" % clear_btn.text)
	clear_btn.pressed.emit()
	await _wait(0.5)
	check(site.ids().is_empty() and layer.count() == 0, "le second vide la ville")
	_ctrl(KEY_Z)
	await _wait(0.5)
	check(site.ids().size() == n0 and layer.count() == 1, "et Ctrl+Z la ramène")

	print("Fermer le jeu")
	_key(KEY_O)
	await _wait(0.3)
	decor.set_brush("banc")
	await process_frame
	cam.call("glide_to", a, 26.0, 0.0)
	await _camera_still()
	await _click(a + Vector3(0, 0, 4))
	check(layer.count() == 2 and bool(scene.get("_dirty")), "un second banc, pas encore enregistré")
	var view: Array = cam.call("get_view")
	root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check(not bool(scene.get("_dirty")) and ((towns.load_town("Kyoto la belle") as Dictionary)["decor"] as Array).size() == 2,
		"fermer la fenêtre enregistre la ville avant de quitter")
	scene.queue_free()
	await _wait(0.5)

	print("Relancer le jeu")
	_open_game()
	await _wait(1.0)
	t0 = Time.get_ticks_msec()
	while (String(scene.get("town_name")) == "" or not _all_built(n0)) and Time.get_ticks_msec() - t0 < 180000:
		await process_frame
	check(String(scene.get("town_name")) == "Kyoto la belle", "on revient dans la dernière ville : « %s »" % scene.get("town_name"))
	check(site.ids().size() == n0 and layer.count() == 2, "telle qu'on l'a laissée (%d structures, %d bancs)" % [site.ids().size(), layer.count()])
	await _wait(5.0)
	await _camera_still()
	var back: Array = cam.call("get_view")
	check(absf(float(back[0]) - float(view[0])) < 0.5 and absf(float(back[1]) - float(view[1])) < 0.5 and absf(float(back[2]) - float(view[2])) < 0.5,
		"la caméra retrouve son point de vue (%s → %s)" % [view, back])
	check(not bool(scene.get("_dirty")) and (scene.get("_town_title") as Label).text == "Kyoto la belle", "rien à enregistrer, le titre est le bon")
	await _shot("villes_retour")

	scene.queue_free()
	await _wait(0.3)
	_wipe(DIR)
	if _made_old:
		DirAccess.remove_absolute(OLD_SAVE)
	print("")
	print("%s" % ("tout est bon" if _fail == 0 else "%d échec(s)" % _fail))
	quit(_fail)


func _wipe(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		_wipe(dir.path_join(sub))
	for f in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(dir)


## Appuie sur le bouton du panneau qui porte ce texte.
func _press(panel: Control, text: String) -> void:
	for b in panel.find_children("*", "Button", true, false):
		if (b as Button).text == text:
			if (b as Button).disabled:
				printerr("  (bouton « %s » désactivé)" % text)
			(b as Button).pressed.emit()
			return
	printerr("  (bouton « %s » introuvable)" % text)


## Choisit une ville dans la liste des autres villes.
func _pick(panel: Control, town: String) -> void:
	for b in panel.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with(town + "      ·"):
			(b as Button).pressed.emit()
			return
	printerr("  (ville « %s » absente de la liste)" % town)


func _until(cond: Callable, timeout := 20.0) -> void:
	var t := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t < timeout * 1000.0:
		await process_frame


func _camera_still() -> void:
	await _wait(0.6)
	var last := cam.global_transform
	var calm := 0
	var t := Time.get_ticks_msec()
	while calm < 4 and Time.get_ticks_msec() - t < 30000:
		await process_frame
		var now := cam.global_transform
		if now.origin.distance_to(last.origin) < 0.002 and now.basis.z.distance_to(last.basis.z) < 0.0005:
			calm += 1
		else:
			calm = 0
		last = now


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


func _click(p: Vector3) -> void:
	var s := _screen(p)
	_mouse("move", s)
	await process_frame
	_mouse("down", s)
	await process_frame
	_mouse("up", s)
	await _wait(0.2)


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


func _shot(shot_name: String) -> void:
	for i in 6:
		await process_frame
	if DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(shot_name + ".png"))
	print("capture ", shot_name)


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)


func _ctrl(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.ctrl_pressed = true
		e.pressed = pressed
		Input.parse_input_event(e)


func _esc() -> void:
	var e := InputEventAction.new()
	e.action = "ui_cancel"
	e.pressed = true
	Input.parse_input_event(e)
	var r := InputEventAction.new()
	r.action = "ui_cancel"
	r.pressed = false
	Input.parse_input_event(r)
