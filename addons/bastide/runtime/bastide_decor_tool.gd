class_name BastideDecorTool
extends Node3D
## Pose à la souris des objets de décor (mode DÉCOR de BastideBuildTool, touche O).
##
## Trois gestes, choisis dans le panneau du catalogue :
## - PINCEAU : un objet du catalogue suit la souris. Clic : on le pose. En glissant,
##   on en pose une rangée (lanternes le long d'un chemin) ou on en sème (fleurs,
##   rochers, arbres : chaque exemplaire tourne et grandit un peu au hasard).
## - MAIN : clic sur un objet posé pour le sélectionner ; on le glisse pour le
##   déplacer, Maj + molette le tourne, + / − change sa taille, C sa couleur, R sa
##   forme, Suppr le retire.
## - GOMME : clic ou glissé, tout ce qui passe sous le rond disparaît.
##
## Tout passe par l'historique de l'outil de construction : Ctrl+Z annule un trait
## de pinceau entier, un coup de gomme, un déplacement.
##
## Le nœud ne dessine que ce qui bouge (l'aperçu, l'objet tenu) ; les objets posés
## vivent dans BastideDecorLayer, par groupes d'instances.

enum Tool { BRUSH, HAND, ERASER }

## Le geste en cours a changé (pinceau, main, gomme).
signal tool_changed(tool: Tool)
## L'objet du pinceau ou ses réglages (taille, couleur, forme) ont changé.
signal brush_changed
## L'objet sélectionné (ou ses réglages) a changé ; -1 : plus de sélection.
signal selection_changed(id: int)

const Catalog := preload("res://addons/bastide/core/decor/bastide_decor_catalog.gd")
const HIGHLIGHT_SHADER := preload("res://addons/bastide/runtime/bastide_highlight.gdshader")
const STEP := PI / 12.0          # un cran de molette : 15°
const SIZE_STEP := 1.1
const DRAG_THRESHOLD := 6.0
## Structures sur lesquelles on peut poser un objet (dessus plat) : tout sur une
## terrasse ; seulement les petits objets sur un muret.
const STAND_ANY := ["terrace"]
const STAND_SMALL := ["wall", "fence"]
## Structures qui font partie du sol : on pose dessus comme par terre.
const GROUND_LIKE := ["path", "farm", "pond", "plateau", "hill", "plants", "forest"]

@export var build: BastideBuildTool
@export var layer: BastideDecorLayer

var tool := Tool.HAND:
	set(value):
		if tool == value:
			return
		_end_gesture()
		select(-1)
		tool = value
		_refresh_ghost()
		tool_changed.emit(tool)
		_hint()

## Objet du pinceau et ses réglages.
var kind := ""
var yaw := 0.0
var size := 1.0
var tint := Color(0, 0, 0, 0)
var variant := 0
## Largeur de la gomme (m).
var erase_radius := 0.8
## Objet sélectionné (-1 : aucun).
var selected := -1

enum _State { IDLE, STROKE, ERASING, PRESS_ON, MOVING }
var _state := _State.IDLE
var _active := false
var _memory := {}             # sorte -> {size, tint, variant} : derniers réglages choisis
var _ghost: Node3D
var _ghost_key := ""
var _ring: MeshInstance3D
var _overlay_ghost: ShaderMaterial
var _overlay_sel: ShaderMaterial
var _aim := {}                # {pos, on} sous la souris, {} si on ne peut pas poser là
var _mouse := Vector2(-1, -1)
var _roll := {}               # prochain tirage d'un objet semé {yaw, size, variant}
var _rng := RandomNumberGenerator.new()
var _stroke: Array = []       # changements du geste en cours [[id, avant, après], …]
var _stroke_last := Vector3.ZERO
var _hover := -1
var _sel_node: Node3D
var _sel_item := {}
var _press_screen := Vector2.ZERO
var _grab := Vector3.ZERO     # écart entre le pied de l'objet et le point visé, au clic
var _move_before := {}


func _ready() -> void:
	_rng.randomize()
	_overlay_ghost = ShaderMaterial.new()
	_overlay_ghost.shader = HIGHLIGHT_SHADER
	_overlay_ghost.set_shader_parameter("strength", 0.4)
	_overlay_ghost.set_shader_parameter("color", Color(0.85, 0.93, 1.0))
	_overlay_sel = ShaderMaterial.new()
	_overlay_sel.shader = HIGHLIGHT_SHADER
	_overlay_sel.set_shader_parameter("strength", 0.6)
	_ring = MeshInstance3D.new()
	_ring.name = "Rond"
	_ring.top_level = true
	var torus := TorusMesh.new()
	torus.inner_radius = 0.93
	torus.outer_radius = 1.0
	torus.rings = 48
	torus.ring_segments = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.96, 0.86, 0.6)
	mat.no_depth_test = true
	torus.material = mat
	_ring.mesh = torus
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)
	set_process(false)
	if build:
		build.decor = self
		build.mode_changed.connect(_on_mode)
		build.history_changed.connect(_on_history)
		_on_mode(build.mode)


## Le mode DÉCOR est-il actif (et pas mis en veille par la promenade) ?
func is_active() -> bool:
	return _active


## Met l'outil en veille (promenade) ou le réveille.
func set_suspended(on: bool) -> void:
	_set_active(not on and build != null and build.mode == BastideBuildTool.Mode.DECOR)


func _on_mode(mode: int) -> void:
	_set_active(mode == BastideBuildTool.Mode.DECOR)


func _set_active(on: bool) -> void:
	if _active == on:
		return
	_active = on
	set_process(on)
	if not on:
		_end_gesture()
		select(-1)
		_hover = -1
		_aim = {}
	_refresh_ghost()
	_place_ghost()


# --- API pour l'interface -------------------------------------------------------

## Prend un objet du catalogue en main (avec les derniers réglages choisis pour lui).
func set_brush(new_kind: String) -> void:
	if not Catalog.has(new_kind):
		return
	_end_gesture()
	select(-1)
	kind = new_kind
	var m: Dictionary = _memory.get(kind, {})
	size = float(m.get("size", Catalog.default_scale(kind)))
	tint = m.get("tint", Catalog.default_tint(kind))
	variant = int(m.get("variant", 0))
	# Face tournée vers la caméra, au cran de 15° le plus proche.
	if build and build.camera:
		var back := build.camera.global_transform.basis.z
		yaw = snappedf(atan2(back.x, back.z), STEP)
	_roll = {}
	if tool != Tool.BRUSH:
		tool = Tool.BRUSH
	else:
		_refresh_ghost()
		_hint()
	brush_changed.emit()


## Réglages affichés par le panneau : ceux de l'objet sélectionné, sinon du pinceau.
## {kind, size, tint, variant, selected} ; kind vide s'il n'y a rien à régler.
func current() -> Dictionary:
	if selected >= 0 and not _sel_item.is_empty():
		return {"kind": _sel_item["kind"], "size": _sel_item["scale"], "tint": _sel_item["tint"],
			"variant": _sel_item["variant"], "selected": true}
	if tool == Tool.BRUSH and kind != "":
		return {"kind": kind, "size": size, "tint": tint, "variant": variant, "selected": false}
	return {"kind": "", "size": 1.0, "tint": Color(0, 0, 0, 0), "variant": 0, "selected": false}


## Tourne d'un cran (dir = +1 / -1) l'objet sélectionné, sinon le pinceau.
func turn(dir: int) -> void:
	if selected >= 0:
		var it := _sel_item.duplicate()
		it["yaw"] = wrapf(float(it["yaw"]) + dir * STEP, -PI, PI)
		_edit_selected(it, "Tourner l'objet %d" % selected, true)
	elif tool == Tool.BRUSH and kind != "":
		yaw = wrapf(yaw + dir * STEP, -PI, PI)
		_place_ghost()


## Agrandit (dir = +1) ou réduit (-1) l'objet sélectionné, le pinceau, ou la gomme.
func resize(dir: int) -> void:
	var f := SIZE_STEP if dir > 0 else 1.0 / SIZE_STEP
	if selected >= 0:
		var it := _sel_item.duplicate()
		var lim := Catalog.scale_limits(it["kind"])
		it["scale"] = clampf(float(it["scale"]) * f, lim.x, lim.y)
		_edit_selected(it, "Taille de l'objet %d" % selected, true)
	elif tool == Tool.ERASER:
		erase_radius = clampf(erase_radius * (1.25 if dir > 0 else 0.8), 0.4, 6.0)
		_place_ghost()
		_hint()
	elif tool == Tool.BRUSH and kind != "":
		var lim := Catalog.scale_limits(kind)
		size = clampf(size * f, lim.x, lim.y)
		_remember()
		_roll = {}
		_refresh_ghost()
		brush_changed.emit()


## Donne une teinte de la palette à l'objet sélectionné, sinon au pinceau.
func set_tint(c: Color) -> void:
	if selected >= 0:
		if Catalog.palette(_sel_item["kind"]).is_empty():
			return
		var it := _sel_item.duplicate()
		it["tint"] = Color(c.r, c.g, c.b, 1.0)
		_edit_selected(it, "Couleur d'un objet", false)
	elif tool == Tool.BRUSH and kind != "" and not Catalog.palette(kind).is_empty():
		tint = Color(c.r, c.g, c.b, 1.0)
		_remember()
		_refresh_ghost()
		brush_changed.emit()


## Teinte suivante (ou précédente) de la palette.
func cycle_tint(dir := 1) -> void:
	var cur := current()
	var pal := Catalog.palette(cur["kind"])
	if pal.is_empty():
		return
	var at := 0
	var best := INF
	var t: Color = cur["tint"]
	for i in pal.size():
		var c: Color = pal[i]
		var d := absf(c.r - t.r) + absf(c.g - t.g) + absf(c.b - t.b)
		if d < best:
			best = d
			at = i
	set_tint(pal[posmod(at + dir, pal.size())])


## Forme suivante de l'objet sélectionné, sinon du pinceau.
func next_variant() -> void:
	if selected >= 0:
		var n := Catalog.variants(_sel_item["kind"])
		if n < 2:
			return
		var it := _sel_item.duplicate()
		it["variant"] = posmod(int(it["variant"]) + 1, n)
		_edit_selected(it, "Forme d'un objet", false)
	elif tool == Tool.BRUSH and kind != "":
		if Catalog.scatters(kind):
			_roll = {}
		elif Catalog.variants(kind) > 1:
			variant = posmod(variant + 1, Catalog.variants(kind))
			_remember()
		else:
			return
		_refresh_ghost()
		brush_changed.emit()


func delete_selected() -> void:
	if selected < 0 or not layer.has(selected):
		return
	var id := selected
	var before := layer.get_item(id)
	select(-1)
	var changes := [[id, before, null]]
	build.commit_custom("Retirer un objet", layer.apply_changes.bind(changes, true), layer.apply_changes.bind(changes, false))
	build.removed.emit("decor")


## Le pinceau reprend l'objet `id` tel qu'il est posé (pipette).
func pick_up(id: int) -> void:
	var it := layer.get_item(id)
	if it.is_empty():
		return
	_memory[it["kind"]] = {"size": it["scale"], "tint": it["tint"], "variant": it["variant"]}
	set_brush(it["kind"])
	yaw = it["yaw"]
	_place_ghost()


func select(id: int) -> void:
	if id == selected:
		return
	if selected >= 0 and layer.has(selected):
		layer.set_hidden(selected, false)
	if _sel_node:
		_sel_node.queue_free()
		_sel_node = null
	selected = id if layer.has(id) else -1
	_sel_item = {}
	if selected >= 0:
		layer.set_hidden(selected, true)
		_show_selected(layer.get_item(selected))
	selection_changed.emit(selected)
	_hint()


## Pour « Tout retirer » : [[faire, défaire]] qui retire tous les objets.
func clear_actions() -> Array:
	if layer == null or layer.count() == 0:
		return []
	select(-1)
	var changes := []
	for id: int in layer.ids():
		changes.append([id, layer.get_item(id), null])
	return [[layer.apply_changes.bind(changes, true), layer.apply_changes.bind(changes, false)]]


# --- Entrées (transmises par BastideBuildTool en mode DÉCOR) ------------------------

## Molette : Maj + molette tourne le pinceau ou l'objet sélectionné. Renvoie true si
## la molette a servi (sinon la caméra zoome).
func on_wheel(dir: int, shift: bool) -> bool:
	if not _active or not shift:
		return false
	if selected >= 0 or (tool == Tool.BRUSH and kind != "" and not Catalog.scatters(kind)):
		turn(dir)
		return true
	return tool == Tool.BRUSH


## Souris et clavier. Renvoie true si l'événement a servi.
func on_input(event: InputEvent) -> bool:
	if not _active:
		return false
	if event is InputEventMouseMotion:
		_on_motion((event as InputEventMouseMotion).position)
		return false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if mb.pressed:
			_on_press(mb.position, mb.alt_pressed)
		else:
			_on_release(mb.position)
		return true
	if event is InputEventKey and event.pressed:
		return _on_key(event as InputEventKey)
	return false


func _on_key(k: InputEventKey) -> bool:
	if k.ctrl_pressed or k.meta_pressed:
		if k.keycode == KEY_C and not k.echo:
			if selected >= 0:
				pick_up(selected)
			return true
		return k.keycode == KEY_V
	match k.physical_keycode:
		KEY_ESCAPE:
			if _state != _State.IDLE:
				_end_gesture()
			elif selected >= 0:
				select(-1)
			elif tool != Tool.HAND:
				tool = Tool.HAND
			else:
				return false
			return true
		KEY_DELETE, KEY_BACKSPACE:
			delete_selected()
			return true
		KEY_PAGEUP, KEY_KP_ADD, KEY_EQUAL:
			resize(1)
			return true
		KEY_PAGEDOWN, KEY_KP_SUBTRACT, KEY_MINUS, KEY_6:
			resize(-1)
			return true
	if k.echo:
		return true
	match k.keycode:
		KEY_R:
			next_variant()
		KEY_C:
			cycle_tint(-1 if k.shift_pressed else 1)
		KEY_X:
			tool = Tool.HAND if tool == Tool.ERASER else Tool.ERASER
		KEY_V, KEY_G:
			pass   # touches des structures : sans effet ici
		_:
			return false
	return true


func _on_press(screen: Vector2, alt: bool) -> void:
	_mouse = screen
	_update_aim(screen)
	if alt:
		var under := _pick(screen)
		if under >= 0:
			pick_up(under)
		return
	match tool:
		Tool.BRUSH:
			if kind == "" or _aim.is_empty():
				return
			_state = _State.STROKE
			_stroke = []
			_stamp(_aim["pos"], int(_aim["on"]))
			build.placed.emit("decor")
		Tool.ERASER:
			_state = _State.ERASING
			_stroke = []
			_erase_at(screen)
		Tool.HAND:
			_hover = _pick(screen)
			if _hover < 0:
				select(-1)
				return
			select(_hover)
			if selected < 0:
				return
			_state = _State.PRESS_ON
			_press_screen = screen
			var p: Vector3 = _sel_item["pos"]
			_grab = Vector3.ZERO if _aim.is_empty() else Vector3(p.x - (_aim["pos"] as Vector3).x, 0.0, p.z - (_aim["pos"] as Vector3).z)
	_place_ghost()


func _on_motion(screen: Vector2) -> void:
	_mouse = screen
	_update_aim(screen)
	match _state:
		_State.IDLE:
			if tool == Tool.HAND:
				var h := _pick(screen)
				if h != _hover:
					_hover = h
					_hint()
		_State.STROKE:
			_continue_stroke()
		_State.ERASING:
			_erase_at(screen)
		_State.PRESS_ON:
			if screen.distance_to(_press_screen) > DRAG_THRESHOLD and selected >= 0:
				_state = _State.MOVING
				_move_before = _sel_item.duplicate()
				_hint()
		_State.MOVING:
			if not _aim.is_empty() and selected >= 0:
				var a: Vector3 = _aim["pos"]
				var it := _sel_item.duplicate()
				it["pos"] = Vector3(a.x + _grab.x, a.y, a.z + _grab.z)
				it["on"] = int(_aim["on"])
				_show_selected(it)
	_place_ghost()


func _on_release(_screen: Vector2) -> void:
	match _state:
		_State.STROKE:
			_commit_stroke("Poser des objets" if _stroke.size() > 1 else "Poser un objet")
		_State.ERASING:
			_commit_stroke("Gommer des objets")
			if not _stroke.is_empty():
				build.removed.emit("decor")
		_State.MOVING:
			if selected >= 0 and not _move_before.is_empty():
				var after := _sel_item.duplicate()
				_sel_item = _move_before
				_edit_selected(after, "Déplacer un objet", false)
				build.edited.emit()
	_stroke = []
	_move_before = {}
	_state = _State.IDLE
	_hint()


## Abandonne le geste en cours (ce qui était déjà posé ou gommé reste, en une action).
func _end_gesture() -> void:
	match _state:
		_State.STROKE:
			_commit_stroke("Poser des objets")
		_State.ERASING:
			_commit_stroke("Gommer des objets")
		_State.MOVING:
			if selected >= 0 and not _move_before.is_empty():
				_show_selected(_move_before)
	_stroke = []
	_move_before = {}
	_state = _State.IDLE


# --- Pinceau -------------------------------------------------------------------------

## Tirage du prochain objet semé (ce que montre l'aperçu est ce qui sera posé).
func _next() -> Dictionary:
	if not Catalog.scatters(kind):
		return {"yaw": yaw, "size": size, "variant": variant}
	if _roll.is_empty():
		var lim := Catalog.scale_limits(kind)
		_roll = {"yaw": _rng.randf_range(-PI, PI), "size": clampf(size * _rng.randf_range(0.82, 1.18), lim.x, lim.y),
			"variant": _rng.randi() % maxi(Catalog.variants(kind), 1)}
	return _roll


func _stamp(pos: Vector3, on: int) -> void:
	var n := _next()
	var it := BastideDecorLayer.make_item(kind, pos, n["yaw"], n["size"], tint, n["variant"], on)
	var id := layer.new_id()
	layer.apply(id, it)
	_stroke.append([id, null, layer.get_item(id)])
	_stroke_last = pos
	_roll = {}
	if Catalog.scatters(kind):
		_refresh_ghost()


func _continue_stroke() -> void:
	if _aim.is_empty():
		return
	var target: Vector3 = _aim["pos"]
	var gap := Catalog.spacing(kind) * maxf(size / Catalog.default_scale(kind), 0.6)
	var from := Vector2(_stroke_last.x, _stroke_last.z)
	var to := Vector2(target.x, target.z)
	var dist := from.distance_to(to)
	if dist < gap:
		return
	if int(_aim["on"]) > 0:
		# Sur une terrasse ou un muret : un objet là où l'on vise, sans rien entre deux.
		_stamp(target, int(_aim["on"]))
		return
	var dir := (to - from) / dist
	var side := Vector2(-dir.y, dir.x)
	var wobble := gap * 0.3 if Catalog.scatters(kind) else 0.0
	var done := 0
	while dist >= gap and done < 64:
		from += dir * gap
		dist -= gap
		var p := from + side * _rng.randf_range(-wobble, wobble) + dir * _rng.randf_range(-wobble, wobble) * 0.5
		_stamp(Vector3(p.x, 0.0, p.y), 0)
		# Le prochain écart se mesure depuis le point du tracé, pas depuis l'objet décalé.
		_stroke_last = Vector3(from.x, 0.0, from.y)
		done += 1


func _commit_stroke(label: String) -> void:
	if _stroke.is_empty():
		return
	var changes := _stroke.duplicate()
	build.commit_custom(label, layer.apply_changes.bind(changes, true), layer.apply_changes.bind(changes, false), false)


# --- Gomme ---------------------------------------------------------------------------

func _erase_at(screen: Vector2) -> void:
	var gone := {}
	var under := _pick(screen)
	if under >= 0:
		gone[under] = true
	if not _aim.is_empty():
		var a: Vector3 = _aim["pos"]
		for id: int in layer.ids_near(a.x, a.z, erase_radius):
			gone[id] = true
	for id: int in gone:
		var before := layer.get_item(id)
		if before.is_empty():
			continue
		_stroke.append([id, before, null])
		layer.apply(id, null)


# --- Sélection -------------------------------------------------------------------------

## Applique un nouvel état à l'objet sélectionné (une action d'historique).
func _edit_selected(after: Dictionary, label: String, merge: bool) -> void:
	if selected < 0 or not layer.has(selected):
		return
	var id := selected
	var before := layer.get_item(id)
	var changes := [[id, before, after]]
	# L'historique prévient en retour (_on_history) : l'objet tenu se redessine là.
	build.commit_custom(label, layer.apply_changes.bind(changes, true), layer.apply_changes.bind(changes, false), true, merge)


## L'objet tenu, dessiné à part (surligné) pendant que le calque le cache.
func _show_selected(it: Dictionary) -> void:
	var key := Catalog.bucket_key(it["kind"], it["variant"], it["scale"], it["tint"]) + (it["tint"] as Color).to_html(false)
	if _sel_node == null or String(_sel_node.get_meta(&"key", "")) != key:
		if _sel_node:
			_sel_node.queue_free()
		_sel_node = Catalog.make_node(it["kind"], it["variant"], it["tint"], it["scale"], _overlay_sel)
		_sel_node.set_meta(&"key", key)
		_sel_node.top_level = true
		add_child(_sel_node)
	_sel_item = it
	_sel_node.global_transform = layer.world_transform(it)


func _on_history(_can_undo: bool, _can_redo: bool) -> void:
	# Une annulation a pu retirer ou changer l'objet tenu.
	if selected < 0:
		return
	if not layer.has(selected):
		selected = -1
		_sel_item = {}
		if _sel_node:
			_sel_node.queue_free()
			_sel_node = null
		selection_changed.emit(-1)
		_hint()
	elif _state != _State.MOVING:
		layer.set_hidden(selected, true)
		_show_selected(layer.get_item(selected))
		selection_changed.emit(selected)


# --- Visée ---------------------------------------------------------------------------

## Où poserait-on sous ce point de l'écran ? {pos (x, hauteur au-dessus du sol, z), on}
func _update_aim(screen: Vector2) -> void:
	_aim = {}
	var cam := build.camera
	var site := build.site
	if cam == null or site == null:
		return
	var from := cam.project_ray_origin(screen)
	var dir := cam.project_ray_normal(screen)
	var g: Variant = build.ground_under(screen)
	var g_dist := INF
	if g != null:
		g_dist = from.distance_to(build.lifted(g))
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 500.0, site.structure_layer)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and from.distance_to(hit["position"]) < g_dist - 0.05:
		var sid := site.id_of(hit["collider"])
		var rec: Variant = site.get_record(sid) if sid >= 0 else null
		var on_kind := String((rec as Dictionary).get("kind", "")) if rec != null else ""
		var what := _held_kind()
		var small := what != "" and Catalog.size_class(what) == Catalog.SMALL
		var up := (hit["normal"] as Vector3).y >= 0.7
		var l := site.to_local(hit["position"])
		if up and (on_kind in STAND_ANY or (small and on_kind in STAND_SMALL)):
			_aim = {"pos": Vector3(l.x, maxf(l.y - layer.ground_at(l.x, l.z), 0.0), l.z), "on": sid}
			return
		if on_kind in GROUND_LIKE:
			# Dalles d'un chemin, planches d'un potager : l'objet se pose sur leur dessus.
			if up:
				_aim = {"pos": Vector3(l.x, clampf(l.y - layer.ground_at(l.x, l.z), 0.0, 0.5), l.z), "on": 0}
				return
		elif tool != Tool.ERASER:
			return   # un mur, un toit : on ne pose pas là
	if g != null:
		_aim = {"pos": Vector3((g as Vector3).x, 0.0, (g as Vector3).z), "on": 0}


func _held_kind() -> String:
	if _state == _State.MOVING and not _sel_item.is_empty():
		return _sel_item["kind"]
	return kind if tool == Tool.BRUSH else ""


## Objet posé sous la souris (-1 : aucun), sans traverser le sol ni les maisons.
func _pick(screen: Vector2) -> int:
	var cam := build.camera
	if cam == null or layer == null:
		return -1
	var from := cam.project_ray_origin(screen)
	var dir := cam.project_ray_normal(screen)
	var limit := 400.0
	var g: Variant = build.ground_under(screen)
	if g != null:
		limit = from.distance_to(build.lifted(g)) + 0.3
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * limit, build.site.structure_layer)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		limit = minf(limit, from.distance_to(hit["position"]) + 0.6)
	# (l'objet déjà en main compte : on clique dessus pour le glisser)
	var found := layer.pick(from, dir, limit, true)
	return int(found["id"]) if not found.is_empty() else -1


# --- Aperçu ------------------------------------------------------------------------------

func _process(_delta: float) -> void:
	# Souris sur l'interface : l'aperçu s'efface pour ne pas gêner la lecture.
	var over_ui := get_viewport().gui_get_hovered_control() != null
	if _ghost:
		_ghost.visible = not over_ui and not _aim.is_empty() and _state != _State.MOVING and selected < 0
	_ring.visible = not over_ui and _ring_wanted()


func _ring_wanted() -> bool:
	if not _active:
		return false
	if tool == Tool.ERASER:
		return not _aim.is_empty()
	if tool == Tool.HAND:
		return _hover >= 0 and _hover != selected and _state == _State.IDLE and layer.has(_hover)
	return false


func _refresh_ghost() -> void:
	var want := _active and tool == Tool.BRUSH and kind != ""
	var n := _next() if want else {}
	var key := "" if not want else "%s|%s|%.3f" % [Catalog.bucket_key(kind, n["variant"], n["size"], tint), tint.to_html(false), n["size"]]
	if key == _ghost_key and (_ghost != null) == want:
		_place_ghost()
		return
	_ghost_key = key
	if _ghost:
		_ghost.queue_free()
		_ghost = null
	if want:
		_ghost = Catalog.make_node(kind, n["variant"], tint, n["size"], _overlay_ghost)
		_ghost.top_level = true
		_ghost.visible = false
		add_child(_ghost)
	_place_ghost()


func _place_ghost() -> void:
	if not _active:
		_ring.visible = false
		return
	if _ghost and not _aim.is_empty():
		var n := _next()
		var it := BastideDecorLayer.make_item(kind, _aim["pos"], n["yaw"], n["size"], tint, n["variant"], int(_aim["on"]))
		_ghost.global_transform = layer.world_transform(it)
	if tool == Tool.ERASER and not _aim.is_empty():
		_put_ring(_aim["pos"], erase_radius)
	elif tool == Tool.HAND and _hover >= 0 and layer.has(_hover):
		var it := layer.get_item(_hover)
		_put_ring(it["pos"], maxf(Catalog.radius(it["kind"]) * float(it["scale"]), 0.3) * 1.15)


func _put_ring(pos: Vector3, radius: float) -> void:
	var y := layer.ground_at(pos.x, pos.z) + pos.y + 0.05
	var w := layer.global_transform * Vector3(pos.x, y, pos.z)
	_ring.global_transform = Transform3D(Basis().scaled(Vector3(radius, 0.25, radius)), w)


func _remember() -> void:
	if kind != "":
		_memory[kind] = {"size": size, "tint": tint, "variant": variant}


# --- Aide ------------------------------------------------------------------------------

func _hint() -> void:
	if build and _active:
		build.hint_changed.emit(hint())


func hint() -> String:
	if selected >= 0 and not _sel_item.is_empty():
		var k: String = _sel_item["kind"]
		if _state == _State.MOVING:
			return "Glisse pour déplacer  ·  relâche pour poser"
		var parts := [Catalog.display_name(k), "glisser : déplacer", "Maj + molette : tourner", "+ / − : taille"]
		if not Catalog.palette(k).is_empty():
			parts.append("C : couleur")
		if Catalog.variants(k) > 1:
			parts.append("R : autre forme")
		parts.append("Suppr : retirer")
		return "  ·  ".join(parts)
	match tool:
		Tool.BRUSH:
			if kind == "":
				return "Choisis un objet dans le catalogue"
			var parts: Array = []
			if Catalog.scatters(kind):
				parts = ["%s  ·  clic : en poser" % Catalog.display_name(kind), "glisser : en semer", "+ / − : taille"]
			else:
				parts = ["%s  ·  clic : poser" % Catalog.display_name(kind), "glisser : en poser une rangée", "Maj + molette : tourner", "+ / − : taille"]
				if Catalog.variants(kind) > 1:
					parts.append("R : autre forme")
			if not Catalog.palette(kind).is_empty():
				parts.append("C : couleur")
			parts.append("Échap : lâcher")
			return "  ·  ".join(parts)
		Tool.ERASER:
			return "Gomme  ·  clique ou glisse sur les objets à retirer  ·  + / − : largeur  ·  Échap : ranger la gomme"
	if _hover >= 0:
		return "Clic : prendre cet objet  ·  Alt + clic : reprendre le même au pinceau"
	return "Choisis un objet dans le catalogue  ·  ou clique un objet déjà posé pour le retoucher"
