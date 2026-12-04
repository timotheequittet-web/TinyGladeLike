extends SceneTree
## Partie scriptée des portes : un engawa ouvre une porte dans la maison ; la porte
## se déplace en glissant sa poignée orange ; Ctrl+Z ; retirer l'engawa la referme.
##   godot --headless --path . -s tools/door_play.gd -- [dossier_captures]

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


func _doors(node: BastideStructure) -> Array:
	return node.last_anchors.get("doors", [])


func _settle_all() -> void:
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
	var ids := site.ids()
	ids.sort()
	var big: int = ids[0]
	var engawa: int = ids[3]
	var house := site.node_of(big) as BastideBuilding

	print("L'engawa à côté de la porte principale : la porte reste libre, l'engawa a la sienne")
	check(site.get_record(engawa)["kind"] == "terrace", "l'engawa du hameau est là")
	check(house.covered_by.size() == 1, "la maison sait qu'un engawa la touche")
	check(house.extra_doors.size() == 1, "l'engawa ouvre sa propre porte")
	check(_doors(house).size() == 2, "deux portes (%d)" % _doors(house).size())
	var eg: PackedVector3Array = site.get_record(engawa)["points"]
	var ec := BastideStroke.centroid(eg)
	var main_d: Dictionary = _doors(house).filter(func(d: Dictionary) -> bool: return d.get("main", true))[0]
	var dpos: Vector3 = house.transform * (main_d["pos"] as Vector3)
	var dout: Vector3 = house.transform.basis * (main_d["out"] as Vector3)
	var tnode := site.node_of(engawa) as BastideTerrace
	var trect: PackedVector3Array = tnode.last_anchors.get("rect", PackedVector3Array())
	var tpoly := PackedVector2Array()
	for p in trect:
		var w := tnode.transform * p
		tpoly.append(Vector2(w.x, w.z))
	var front := dpos + dout * 0.9
	check(not Geometry2D.is_point_in_polygon(Vector2(front.x, front.z), tpoly), "la porte principale n'est pas barrée par l'engawa")
	var along := Vector3(-dout.z, 0, dout.x)
	var gap := INF
	for p in tpoly:
		gap = minf(gap, absf((Vector3(p.x, 0, p.y) - dpos).dot(along)))
	check(gap >= float(main_d["width"]) * 0.5 + BastideTerraceRules.DOOR_CLEAR - 0.05, "l'engawa garde toute sa place à côté (%.2f m du milieu de la porte)" % gap)
	# Entre le seuil de la porte de l'engawa et les planches, le promeneur a un sol sous les pieds.
	await physics_frame
	await physics_frame
	var ed: Dictionary = _doors(house).filter(func(d: Dictionary) -> bool: return not d.get("main", true))[0]
	var probe: Vector3 = house.transform * (ed["pos"] as Vector3) + dout * 0.35
	var q := PhysicsRayQueryParameters3D.create(probe + Vector3(0, 3, 0), probe + Vector3(0, -3, 0))
	var hit := house.get_world_3d().direct_space_state.intersect_ray(q)
	var floor_y: float = house.last_stats.get("terrain_lift", 0.0) + house.global_position.y
	check(not hit.is_empty() and (hit["position"] as Vector3).y > floor_y - 0.25, "pas de trou entre la porte et l'engawa (%s)" % ["rien" if hit.is_empty() else "%.2f m" % (hit["position"] as Vector3).y])
	cam.call("glide_to", ec, 16.0, 0.0)
	await _wait(3.0)
	await _shot("engawa_entree")
	print("La porte glissée sur un autre mur")
	cam.call("glide_to", Vector3(-4, 0, -2), 30.0, 0.0)
	await _wait(2.5)
	_key(KEY_2)
	await process_frame
	tool.select(big)
	await _wait(0.3)
	var handles: Array = tool.get("_handles")
	var di := -1
	for i in handles.size():
		if handles[i]["kind"] == "door":
			di = i
	check(di >= 0, "une poignée de porte")
	var rec: Dictionary = site.get_record(big)
	var pts: PackedVector3Array = rec["points"]
	var old_side := int(rec.get("door", -1))
	var side := (old_side + 1) % pts.size()
	if pts[side].distance_to(pts[(side + 1) % pts.size()]) < 3.0:
		side = (side + 1) % pts.size()
	var target := pts[side].lerp(pts[(side + 1) % pts.size()], 0.3)
	var dp: Vector3 = handles[di]["pos"]
	_mouse("move", _screen(dp))
	await _wait(0.3)
	check(tool.get("_hover_handle") == di, "la souris est sur la porte")
	check(tool.current_hint().begins_with("La porte"), "l'aide le dit")
	_mouse("down", _screen(dp))
	await process_frame
	_held = true
	var builds := house.last_stats.duplicate()
	for k in 8:
		_mouse("move", _screen(dp.lerp(target, (k + 1) / 8.0)), true)
		await process_frame
	check(not house.is_building(), "rien ne se recalcule pendant le glissé")
	_mouse("up", _screen(target))
	_held = false
	await _settle_all()
	var after: Dictionary = site.get_record(big)
	check(int(after.get("door", -1)) == side, "la porte est sur le mur visé (%d)" % int(after.get("door", -1)))
	check(absf(float(after.get("door_at", -1.0)) - 0.3) < 0.08, "à la place visée (%.2f)" % float(after.get("door_at", -1.0)))
	var main_pos := Vector3.INF
	for d: Dictionary in _doors(house):
		if d.get("main", true):
			main_pos = house.transform * (d["pos"] as Vector3)
	var flat_main := Vector2(main_pos.x, main_pos.z)
	check(flat_main.distance_to(Vector2(target.x, target.z)) < 1.6, "la maison a percé la porte là (%.2f m)" % flat_main.distance_to(Vector2(target.x, target.z)))
	check(house.extra_doors.size() == 1, "la porte partie ailleurs, l'engawa en ouvre une à lui")
	check(_doors(house).size() == 2, "deux portes (%d)" % _doors(house).size())
	var mains := _doors(house).filter(func(d: Dictionary) -> bool: return d.get("main", true))
	check(mains.size() == 1, "une seule porte principale")
	await _shot("porte_deplacee")
	cam.call("glide_to", ec, 16.0, 0.0)
	await _wait(3.0)
	await _shot("engawa_porte")
	tool.undo()
	await _settle_all()
	check(int(site.get_record(big).get("door", -1)) == old_side, "Ctrl+Z remet la porte")

	print("Sans l'engawa, plus de porte en plus")
	check(house.extra_doors.size() == 1 and _doors(house).size() == 2, "retour aux deux portes")
	tool.select(engawa)
	tool.delete_selected()
	await _settle_all()
	check(house.covered_by.is_empty(), "plus rien devant la maison")
	check(house.extra_doors.is_empty() and _doors(house).size() == 1, "une seule porte")
	tool.undo()
	await _settle_all()
	check(house.covered_by.size() == 1, "Ctrl+Z remet l'engawa")
	print("")
	print("%s" % ("tout est bon" if _fail == 0 else "%d échec(s)" % _fail))
	quit(_fail)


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
