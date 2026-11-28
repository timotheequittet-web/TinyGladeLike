extends SceneTree
## Partie scriptée : une annexe à un étage accolée contre une maison à deux étages,
## et une barrière de bois.
##   godot --headless --path . -s tools/annex_play.gd -- [dossier_captures]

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
	var R := BastideOrientationRules
	var ids := site.ids()
	ids.sort()
	var big: int = ids[0]
	var bp: PackedVector3Array = site.get_record(big)["points"]
	var c := BastideStroke.centroid(bp)

	print("Une annexe accolée")
	# On part de l'extérieur, du côté opposé à l'engawa, et on tire jusque dans la maison.
	var far := Vector3.ZERO
	var best := -1.0
	for i in bp.size():
		var mid := (bp[i] + bp[(i + 1) % bp.size()]) * 0.5
		var d := mid.distance_to(c)
		if d > best:
			best = d
			far = mid
	var outdir := (far - c).normalized()
	var a := far + outdir * 4.5 + outdir.cross(Vector3.UP) * 2.0
	var b := far - outdir * 1.0 - outdir.cross(Vector3.UP) * 2.0
	cam.call("glide_to", far + outdir * 2.0, 30.0, 0.0)
	await _wait(2.5)
	_key(KEY_2)
	await process_frame
	tool.select(-1)
	var before := site.ids().duplicate()
	_mouse("move", _screen(a))
	await process_frame
	_mouse("down", _screen(a))
	await process_frame
	_held = true
	for k in 8:
		_mouse("move", _screen(a.lerp(b, (k + 1) / 8.0)), true)
		await process_frame
	check(tool.current_hint().contains("annexe"), "l'aide annonce une annexe (%s)" % tool.current_hint())
	_mouse("up", _screen(b))
	_held = false
	await _wait(3.0)
	var nid := _new_id(before)
	check(nid >= 0, "une nouvelle maison est posée")
	check(site.get_record(big)["points"] == bp, "la grande maison n'a pas changé")
	if nid >= 0:
		var np: PackedVector3Array = site.get_record(nid)["points"]
		check(int(site.get_record(nid)["floors"]) == 1, "l'annexe a un seul étage")
		check(not R.overlaps(R.flat(np), R.flat(bp)), "elle ne rentre pas dans la maison")
		var touch := INF
		for q in np:
			for i in bp.size():
				var qq := Vector2(q.x, q.z)
				touch = minf(touch, qq.distance_to(Geometry2D.get_closest_point_to_segment(qq, Vector2(bp[i].x, bp[i].z), Vector2(bp[(i + 1) % bp.size()].x, bp[(i + 1) % bp.size()].z))))
		check(touch < 0.05, "elle est collée contre sa façade (%.2f m)" % touch)
		await _wait(2.0)
		var bn := site.node_of(big) as BastideBuilding
		var an := site.node_of(nid) as BastideBuilding
		var linked_big := bn.extra_doors.size()
		check(an.extra_doors.size() == 1, "l'annexe a une porte vers la maison (%s)" % [an.extra_doors])
		check(linked_big >= 1, "et la maison une porte vers l'annexe (%s)" % [bn.extra_doors])
		var da: Array = an.last_anchors.get("doors", [])
		var db: Array = bn.last_anchors.get("doors", [])
		var close := INF
		for x: Dictionary in da:
			for y: Dictionary in db:
				close = minf(close, (an.transform * (x["pos"] as Vector3)).distance_to(bn.transform * (y["pos"] as Vector3)))
		check(close < 0.6, "les deux portes se font face (%.2f m)" % close)
		tool.select(-1)
		await _wait(1.0)
		await _shot("annexe")

		print("Copier-coller")
		tool.select(nid)
		var spot := c + Vector3(-16, 0, -10)
		_mouse("move", _screen(spot))
		await _wait(0.3)
		var bef := site.ids().duplicate()
		var kc := InputEventKey.new()
		kc.keycode = KEY_C
		kc.ctrl_pressed = true
		kc.pressed = true
		root.push_input(kc)
		await process_frame
		var kv := InputEventKey.new()
		kv.keycode = KEY_V
		kv.ctrl_pressed = true
		kv.pressed = true
		root.push_input(kv)
		await _wait(2.0)
		var pid := _new_id(bef)
		check(pid >= 0, "Ctrl+C puis Ctrl+V colle une copie")
		if pid >= 0:
			var pr: Dictionary = site.get_record(pid)
			check(pr["kind"] == "house" and int(pr["floors"]) == 1, "la même annexe à un étage")
			check(BastideStroke.centroid(pr["points"]).distance_to(spot) < 2.0, "sous la souris")
			check(tool.selected == pid, "et sélectionnée")

	print("Une barrière de bois")
	tool.wall_variant = BastideBuildTool.WallVariant.WOOD
	var fa := c + Vector3(-14, 0, 12)
	var fb := c + Vector3(-6, 0, 14)
	cam.call("glide_to", (fa + fb) * 0.5, 14.0, 20.0)
	await _wait(2.5)
	_key(KEY_1)
	await process_frame
	tool.wall_variant = BastideBuildTool.WallVariant.WOOD
	before = site.ids().duplicate()
	_mouse("move", _screen(fa))
	await process_frame
	_mouse("down", _screen(fa))
	await process_frame
	_held = true
	for k in 10:
		_mouse("move", _screen(fa.lerp(fb, (k + 1) / 10.0)), true)
		await process_frame
	_mouse("up", _screen(fb))
	_held = false
	await _wait(2.0)
	var fid := _new_id(before)
	check(fid >= 0 and site.get_record(fid)["kind"] == "fence" and int(site.get_record(fid)["variant"]) == BastideGardenStyle.FenceKind.WOOD, "une barrière de bois est posée")
	if fid >= 0:
		check(int(site.node_of(fid).last_stats.get("triangles", 0)) > 100, "avec des poteaux et des planches (%d triangles)" % int(site.node_of(fid).last_stats.get("triangles", 0)))
		await _wait(1.0)
		await _shot("barriere_bois")
	print("")
	print("%s" % ("tout est bon" if _fail == 0 else "%d échec(s)" % _fail))
	quit(_fail)


func _new_id(before: Array) -> int:
	for id in site.ids():
		if not before.has(id):
			return id
	return -1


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
