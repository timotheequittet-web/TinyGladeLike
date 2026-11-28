extends SceneTree
## Sonde : ce que coûte la pose d'une maison déplacée ou tournée (images lentes,
## structures régénérées et leur temps).  godot --headless --path . -s tools/release_probe.gd

var scene: Node
var cam: Camera3D
var site: BastideBuildSite
var tool: BastideBuildTool
var _held := false
var _fail := 0
var out_dir := "/tmp"
var _log: Array = []
var _t0 := 0


func _init() -> void:
	_run.call_deferred()


func _on_rebuilt(stats: Dictionary, node: Node) -> void:
	_log.append("    %5d ms  %s %s" % [Time.get_ticks_msec() - _t0, node.name, stats])


func _frames(label: String, sec: float) -> void:
	var worst: Array = []
	var t := Time.get_ticks_msec()
	_t0 = t
	_log = []
	var last := Time.get_ticks_usec()
	while Time.get_ticks_msec() - t < sec * 1000.0:
		await process_frame
		var now := Time.get_ticks_usec()
		worst.append([(now - last) / 1000.0, Time.get_ticks_msec() - t])
		last = now
	worst.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	print(label, " : images les plus lentes ", worst.slice(0, 6).map(func(w: Array) -> String: return "%.0f ms @%d" % [w[0], w[1]]))
	for l in _log:
		print(l)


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
	await _wait(3.0)
	for n in root.find_children("*", "BastideStructure", true, false):
		(n as BastideStructure).rebuilt.connect(_on_rebuilt.bind(n))
	var ids := site.ids()
	ids.sort()
	var big: int = ids[0]
	cam.call("glide_to", Vector3(-4, 0, -2), 30.0, 0.0)
	await _wait(2.5)
	_key(KEY_2)
	await process_frame
	tool.select(big)
	await _wait(0.5)
	await _frames("repos", 1.0)
	var grab := BastideStroke.centroid(site.get_record(big)["points"])
	_mouse("move", _screen(grab))
	await _wait(0.3)
	_mouse("down", _screen(grab))
	await process_frame
	_held = true
	for k in 12:
		_mouse("move", _screen(grab + Vector3(0, 0, 0.25 * (k + 1))), true)
		await process_frame
	_mouse("up", _screen(grab + Vector3(0, 0, 3)))
	_held = false
	await _frames("pose après déplacement", 4.0)
	_wheel(1, true)
	await _frames("rotation d'un cran", 4.0)
	quit(0)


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
