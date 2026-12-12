extends SceneTree
## Partie scriptée du mode Décor : pinceau, rangée de lanternes, fleurs semées, main
## (déplacer, tourner, taille, couleur), gomme, objet posé sur une terrasse,
## annulation, sauvegarde.
##   godot --headless --path . -s tools/decor_play.gd -- [dossier_captures]

var out_dir := "/tmp/shots"
var scene: Node
var cam: Camera3D
var site: BastideBuildSite
var tool: BastideBuildTool
var decor: BastideDecorTool
var layer: BastideDecorLayer
var _fail := 0
var _held := false
var _slow := false   # rendu logiciel : les images durent plus d'une demi-seconde


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	_run.call_deferred()


func _run() -> void:
	# Le décor d'exemple du hameau arriverait au milieu de la partie : on s'en passe.
	OS.set_environment("BASTIDE_NO_DECOR", "1")
	scene = (load("res://demos/04_runtime/runtime_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	cam = scene.get_node("Camera")
	site = scene.get_node("Chantier")
	tool = scene.get_node("Outil")
	decor = scene.get("decor_tool")
	layer = scene.get("decor_layer")
	preload("res://tools/play_light.gd").apply(scene)
	_slow = DisplayServer.get_name() != "headless"
	var n0: int = scene.call("_starting_village").size()
	var t0 := Time.get_ticks_msec()
	while not _all_built(n0) and Time.get_ticks_msec() - t0 < 180000:
		await process_frame
	await _wait(2.0)
	layer.clear()
	var C := BastideDecorCatalog

	print("Entrer dans le mode Décor")
	_key(KEY_O)
	await _wait(0.3)
	check(tool.mode == BastideBuildTool.Mode.DECOR and decor.is_active(), "la touche O ouvre le mode Décor")
	check((scene.get("_decor_panel") as Control).visible, "le panneau du catalogue s'affiche")
	check(tool.current_hint().contains("catalogue"), "l'aide invite à choisir un objet (%s)" % tool.current_hint())

	print("Une lanterne au clic")
	# Un pré dégagé au sud-est du hameau.
	var a := Vector3(16, 0, 22)
	cam.call("glide_to", a + Vector3(4, 0, 0), 26.0, 0.0)
	await _camera_still()
	decor.set_brush("lanterne_pierre")
	await process_frame
	check(decor.tool == BastideDecorTool.Tool.BRUSH and tool.current_hint().contains("Lanterne de pierre"), "la lanterne est en main (%s)" % tool.current_hint())
	_mouse("move", _screen(a))
	await _wait(0.2)
	await _click(a)
	check(layer.count() == 1, "un clic : une lanterne")
	var first: int = layer.ids()[0]
	var p0: Vector3 = layer.get_item(first)["pos"]
	check(Vector2(p0.x - a.x, p0.z - a.z).length() < 0.3 and absf(p0.y) < 0.01, "posée sous la souris, au sol (%.2f m d'écart)" % Vector2(p0.x - a.x, p0.z - a.z).length())
	check(tool.can_undo(), "la pose entre dans l'historique")

	print("Une rangée en glissant")
	var b0 := Vector3(10, 0, 26)
	var b1 := Vector3(30, 0, 26)
	await _drag(b0, b1, 24)
	var row := layer.count() - 1
	check(row >= 5 and row <= 7, "20 m de glissé : une lanterne tous les 4 m (%d)" % row)
	var yaws := {}
	for id: int in layer.ids():
		yaws[snappedf(layer.get_item(id)["yaw"], 0.01)] = true
	check(yaws.size() == 1, "toutes tournées du même côté")
	_ctrl(KEY_Z)
	await _wait(0.2)
	check(layer.count() == 1, "Ctrl+Z retire toute la rangée d'un coup")
	_ctrl(KEY_Y)
	await _wait(0.2)
	check(layer.count() == row + 1, "Ctrl+Y la remet")
	await _shot("decor_rangee")

	print("Tourner et agrandir le pinceau")
	var y_before := decor.yaw
	_wheel(1, true)
	await process_frame
	check(is_equal_approx(wrapf(decor.yaw - y_before, -PI, PI), PI / 12.0), "Maj + molette : un cran de 15°")
	var s_before := decor.size
	_key(KEY_EQUAL)
	await _wait(0.1)
	check(decor.size > s_before, "+ : le pinceau grandit (%.2f)" % decor.size)
	_key(KEY_MINUS)
	await _wait(0.1)

	print("Des fleurs semées")
	decor.set_brush("fleurs_pres")
	await process_frame
	var n_before := layer.count()
	await _drag(Vector3(12, 0, 12), Vector3(22, 0, 13), 30)
	var flowers := layer.count() - n_before
	check(flowers >= 15, "10 m de glissé : %d touffes" % flowers)
	var fy := {}
	var fs := {}
	for id: int in layer.ids():
		var it := layer.get_item(id)
		if it["kind"] == "fleurs_pres":
			fy[snappedf(it["yaw"], 0.05)] = true
			fs[snappedf(it["scale"], 0.02)] = true
	check(fy.size() > flowers / 3 and fs.size() > 3, "chacune tournée et dimensionnée au hasard")
	decor.set_tint(C.palette("fleurs_pres")[1])
	await process_frame
	n_before = layer.count()
	await _click(Vector3(24, 0, 14))
	var last := layer.get_item(layer.ids()[-1])
	check(layer.count() == n_before + 1 and last["kind"] == "fleurs_pres" and (last["tint"] as Color).is_equal_approx(Color(C.palette("fleurs_pres")[1], 1.0)),
			"la couleur choisie teinte les suivantes")

	print("La main : prendre, déplacer, tourner, recolorer")
	_key(KEY_ESCAPE)
	await _wait(0.2)
	check(decor.tool == BastideDecorTool.Tool.HAND, "Échap lâche le pinceau")
	_mouse("move", _screen_at(a, 0.8))
	await _wait(0.2)
	check(tool.current_hint().contains("prendre"), "survol : l'aide propose de prendre l'objet (%s)" % tool.current_hint())
	await _click_screen(_screen_at(a, 0.8))
	check(decor.selected == first, "clic : la première lanterne est sélectionnée")
	check(tool.current_hint().contains("Lanterne de pierre") and tool.current_hint().contains("Suppr"), "l'aide liste ses réglages")
	var yaw0: float = layer.get_item(first)["yaw"]
	_wheel(1, true)
	await process_frame
	_wheel(1, true)
	await _wait(0.2)
	check(is_equal_approx(wrapf(float(layer.get_item(first)["yaw"]) - yaw0, -PI, PI), PI / 6.0), "Maj + molette deux fois : 30°")
	_ctrl(KEY_Z)
	await _wait(0.2)
	# (deux crans donnés coup sur coup ne font qu'une action ; le rendu logiciel est trop lent pour ça)
	if not _slow:
		check(is_equal_approx(layer.get_item(first)["yaw"], yaw0), "les deux crans s'annulent d'un seul Ctrl+Z")
	else:
		_ctrl(KEY_Z)
		await _wait(0.2)
	check(decor.selected == first, "et la lanterne reste en main")
	# Glisser la lanterne 5 m plus loin.
	var to := a + Vector3(5, 0, 2)
	_mouse("move", _screen_at(a, 0.8))
	await process_frame
	_mouse("down", _screen_at(a, 0.8))
	_held = true
	await process_frame
	for k in 10:
		_mouse("move", _screen_at(a.lerp(to, (k + 1) / 10.0), 0.8), true)
		await process_frame
	check(tool.current_hint().contains("déplacer"), "pendant le glissé : l'aide dit de relâcher")
	_mouse("up", _screen_at(to, 0.8))
	_held = false
	await _wait(0.3)
	var moved: Vector3 = layer.get_item(first)["pos"]
	check(Vector2(moved.x - to.x, moved.z - to.z).length() < 0.6, "la lanterne a suivi la souris (%.2f m de la cible)" % Vector2(moved.x - to.x, moved.z - to.z).length())
	_ctrl(KEY_Z)
	await _wait(0.2)
	check((layer.get_item(first)["pos"] as Vector3).distance_to(p0) < 0.01, "Ctrl+Z la ramène")
	_ctrl(KEY_Y)
	await _wait(0.2)
	_key(KEY_DELETE)
	await _wait(0.2)
	check(not layer.has(first) and decor.selected == -1, "Suppr la retire")
	_ctrl(KEY_Z)
	await _wait(0.2)
	check(layer.has(first), "et Ctrl+Z la rend")

	print("Couleur et forme d'un objet posé")
	decor.set_brush("etal")
	await process_frame
	var stall_at := Vector3(18, 0, 16)
	await _click(stall_at)
	var stall: int = layer.ids()[-1]
	_key(KEY_ESCAPE)
	await _wait(0.2)
	await _click_screen(_screen_at(stall_at, 1.0))
	check(decor.selected == stall, "l'étal est sélectionné")
	var t0c: Color = layer.get_item(stall)["tint"]
	_key(KEY_C)
	await _wait(0.2)
	var t1c: Color = layer.get_item(stall)["tint"]
	check(not t1c.is_equal_approx(t0c) and t1c.a > 0.0, "C : sa toile change de couleur")
	_key(KEY_R)
	await _wait(0.2)
	check(int(layer.get_item(stall)["variant"]) == 1, "R : autre marchandise")
	await _shot("decor_etal")
	_key(KEY_ESCAPE)
	await _wait(0.1)

	print("La gomme")
	_key(KEY_X)
	await _wait(0.2)
	check(decor.tool == BastideDecorTool.Tool.ERASER and tool.current_hint().contains("Gomme"), "X sort la gomme")
	var n_flowers := _count("fleurs_pres")
	await _drag(Vector3(11, 0, 12), Vector3(23, 0, 13), 30)
	check(_count("fleurs_pres") < n_flowers / 3, "un passage de gomme retire les fleurs (%d → %d)" % [n_flowers, _count("fleurs_pres")])
	check(_count("lanterne_pierre") == row + 1, "sans toucher aux lanternes plus loin")
	_ctrl(KEY_Z)
	await _wait(0.2)
	check(_count("fleurs_pres") == n_flowers, "Ctrl+Z ramène toutes les fleurs gommées")
	_key(KEY_ESCAPE)
	await _wait(0.1)

	print("Sur une terrasse, pas sur un toit")
	var terrace := -1
	var house := -1
	for id in site.ids():
		var rec: Dictionary = site.get_record(id)
		# La terrasse isolée au bord de l'étang (la plus à l'ouest).
		if rec["kind"] == "terrace" and (terrace < 0 or BastideStroke.centroid(rec["points"]).x < BastideStroke.centroid(site.get_record(terrace)["points"]).x):
			terrace = id
		if rec["kind"] == "house" and house < 0:
			house = id
	var tc := BastideStroke.centroid(site.get_record(terrace)["points"])
	cam.call("glide_to", tc, 16.0, 30.0)
	await _camera_still()
	decor.set_brush("chat")
	await process_frame
	var cats := _count("chat")
	var deck := _deck_screen(terrace, tc)
	check(deck.x >= 0.0, "le plancher de la terrasse est visible")
	if deck.x >= 0.0:
		await _click_screen(deck)
		check(_count("chat") == cats + 1, "un chat se pose sur la terrasse")
		if _count("chat") == cats + 1:
			var cat := layer.get_item(layer.ids()[-1])
			check(int(cat["on"]) == terrace and float((cat["pos"] as Vector3).y) > 0.15, "sur le plancher, pas dessous (%.2f m au-dessus du sol)" % float((cat["pos"] as Vector3).y))
		await _shot("decor_terrasse")
	var hc := BastideStroke.centroid(site.get_record(house)["points"])
	cam.call("glide_to", hc, 30.0, 0.0)
	await _camera_still()
	decor.set_brush("banc")
	await process_frame
	var benches := _count("banc")
	await _click(hc)
	check(_count("banc") == benches, "on ne pose pas un banc sur un toit")

	print("Couleurs d'une maison")
	_key(KEY_2)
	await _wait(0.3)
	tool.select(house)
	await _wait(0.4)
	var color_row: Control = scene.get("_color_row")
	var boxes: Dictionary = scene.get("_color_boxes")
	check(color_row.is_visible_in_tree() and (boxes["roof"] as Control).get_child_count() == BastideTint.ROOFS.size(),
		"une maison sélectionnée montre ses pastilles de couleurs")
	var roof_c := Color.html((BastideTint.ROOFS[1] as Color).to_html(false))
	var wall_c := Color.html((BastideTint.WALLS[6] as Color).to_html(false))
	((boxes["roof"] as Control).get_child(1) as Button).pressed.emit()
	await _wait(0.2)
	((boxes["wall"] as Control).get_child(6) as Button).pressed.emit()
	await _wait(0.2)
	var crec: Dictionary = site.get_record(house)
	var chosen: Dictionary = crec.get("colors", {})
	check(String(chosen.get("roof", "")) == roof_c.to_html(false) and String(chosen.get("wall", "")) == wall_c.to_html(false),
		"un clic sur une pastille peint le toit, un autre les murs")
	var hn := site.node_of(house) as BastideBuilding
	var tw0 := Time.get_ticks_msec()
	while hn.is_building() and Time.get_ticks_msec() - tw0 < 20000:
		await process_frame
	var hst := hn.get_effective_style()
	check(hst.tint_base() != null and hst.get_roof_style().roof_colors[0].is_equal_approx(roof_c)
		and hst.get_building_style().plaster_color.is_equal_approx(wall_c), "la maison est rebâtie dans ces couleurs")
	check(hst.source_path() == String(crec["style"]) and hst.get_material() == hst.tint_base().get_material(),
		"son style et ses matériaux restent les mêmes")
	check(((boxes["roof"] as Control).get_child(1) as Button).get_theme_stylebox("normal").get_border_width(SIDE_LEFT) == 3,
		"la pastille choisie est entourée")
	_ctrl(KEY_Z)
	await _wait(0.3)
	check(not (site.get_record(house).get("colors", {}) as Dictionary).has("wall")
		and (site.get_record(house).get("colors", {}) as Dictionary).has("roof"), "Ctrl+Z défait la dernière couleur seulement")
	for b in color_row.find_children("*", "Button", true, false):
		if (b as Button).text == "Couleurs d'origine":
			(b as Button).pressed.emit()
	await _wait(0.3)
	check(not site.get_record(house).has("colors") and (site.node_of(house) as BastideBuilding).get_effective_style().tint_base() == null,
		"« Couleurs d'origine » rend à la maison les couleurs de son style")
	_ctrl(KEY_Z)
	await _wait(0.3)
	check(String((site.get_record(house).get("colors", {}) as Dictionary).get("roof", "")) == roof_c.to_html(false), "et Ctrl+Z les lui repeint")
	tool.select(-1)
	_key(KEY_O)
	await _wait(0.3)

	print("Sauvegarde")
	var saved: Dictionary = scene.call("save_data")
	var n_all := layer.count()
	var json: Variant = JSON.parse_string(JSON.stringify(saved))
	check(int(saved["version"]) == 2 and (saved["decor"] as Array).size() == n_all, "la sauvegarde contient les %d objets" % n_all)
	_key(KEY_ESCAPE)
	await _wait(0.1)
	tool.clear_all()
	await _wait(0.5)
	check(layer.count() == 0 and site.ids().is_empty(), "« Tout retirer » emporte aussi les objets")
	_ctrl(KEY_Z)
	await _wait(0.5)
	check(layer.count() == n_all and not site.ids().is_empty(), "et un seul Ctrl+Z ramène tout")
	check(scene.call("load_data", json, 0.0), "rechargement de la sauvegarde")
	await _wait(1.0)
	check(layer.count() == n_all, "les %d objets sont revenus" % layer.count())
	var kept := false
	for id: int in site.ids():
		if String((site.get_record(id).get("colors", {}) as Dictionary).get("roof", "")) == roof_c.to_html(false):
			kept = true
	check(kept, "la maison repeinte a gardé la couleur de son toit")
	check(scene.call("load_data", site.to_data(), 0.0) and layer.count() == 0, "une ancienne sauvegarde (structures seules) se charge encore")

	print("Changer d'outil")
	_key(KEY_O)
	await _wait(0.2)
	decor.set_brush("banc")
	await process_frame
	_key(KEY_2)
	await _wait(0.3)
	check(tool.mode == BastideBuildTool.Mode.HOUSE and not decor.is_active(), "la touche 2 revient aux maisons")
	await _wait(1.0)
	check(not (scene.get("_decor_panel") as Control).visible or (scene.get("_decor_panel") as Control).modulate.a < 0.5, "le catalogue se range")
	print("")
	print("%s" % ("tout est bon" if _fail == 0 else "%d échec(s)" % _fail))
	quit(_fail)


## Attend que la caméra ait fini de glisser (les clics visent des points de l'écran).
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


func _count(kind: String) -> int:
	var n := 0
	for id: int in layer.ids():
		if layer.get_item(id)["kind"] == kind:
			n += 1
	return n


## Point de l'écran où le rayon de la souris touche le dessus de la terrasse.
func _deck_screen(terrace: int, center: Vector3) -> Vector2:
	var space := root.get_world_3d().direct_space_state
	for dy in [0.0, 0.3, 0.6]:
		for off: Vector3 in [Vector3.ZERO, Vector3(0.5, 0, 0.4), Vector3(-0.5, 0, -0.4), Vector3(0.6, 0, -0.5)]:
			var s := _screen_at(center + off, dy)
			var from := cam.project_ray_origin(s)
			var q := PhysicsRayQueryParameters3D.create(from, from + cam.project_ray_normal(s) * 300.0, site.structure_layer)
			var hit := space.intersect_ray(q)
			if not hit.is_empty() and site.id_of(hit["collider"]) == terrace and (hit["normal"] as Vector3).y > 0.7:
				return s
	return Vector2(-1, -1)


func _click(p: Vector3) -> void:
	await _click_screen(_screen(p))


func _click_screen(s: Vector2) -> void:
	_mouse("move", s)
	await process_frame
	_mouse("down", s)
	await process_frame
	_mouse("up", s)
	await _wait(0.2)


func _drag(a: Vector3, b: Vector3, steps: int) -> void:
	_mouse("move", _screen(a))
	await process_frame
	_mouse("down", _screen(a))
	_held = true
	await process_frame
	for k in steps:
		_mouse("move", _screen(a.lerp(b, (k + 1) / float(steps))), true)
		await process_frame
	_mouse("up", _screen(b))
	_held = false
	await _wait(0.2)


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
	return _screen_at(p, 0.0)


## Point de l'écran d'un point du sol, `up` mètres au-dessus.
func _screen_at(p: Vector3, up: float) -> Vector2:
	var field := BastideTerrain.field_for(cam)
	if field:
		p.y += field.height(p.x, p.z)
	return cam.unproject_position(p + Vector3(0, up, 0))


func _mouse(type: String, pos: Vector2, pressed := false) -> void:
	var ev: InputEvent
	if type == "move":
		var m := InputEventMouseMotion.new()
		m.position = pos
		m.global_position = pos
		m.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		ev = m
	else:
		var b := InputEventMouseButton.new()
		b.position = pos
		b.global_position = pos
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = type == "down"
		ev = b
	root.push_input(ev)


func _wheel(dir: int, shift := false) -> void:
	for pressed in [true, false]:
		var b := InputEventMouseButton.new()
		b.position = root.get_mouse_position()
		b.button_index = MOUSE_BUTTON_WHEEL_UP if dir > 0 else MOUSE_BUTTON_WHEEL_DOWN
		b.pressed = pressed
		b.shift_pressed = shift
		b.button_mask = MOUSE_BUTTON_MASK_LEFT if _held else 0
		root.push_input(b)


func _shot(shot_name: String) -> void:
	for i in 6:
		await process_frame
	if DisplayServer.get_name() == "headless":
		return
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(shot_name + ".png"))
	print("capture ", shot_name)


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)


func _ctrl(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.ctrl_pressed = true
	e.pressed = true
	root.push_input(e)
