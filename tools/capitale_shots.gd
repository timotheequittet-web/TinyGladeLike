extends SceneTree
## Contraste civilisation : une CAPITALE (cinq paliers de 7 m, avenue de 6 m aux
## escaliers monumentaux, rempart de 11 m, palais, tours, statues géantes) et, dans
## la plaine devant, un petit HAMEAU paysan (quatre maisons, rizière).
##   godot --path . -s tools/capitale_shots.gd -- <dossier_sortie> [heure]
## Pour s'y promener : godot --path . -s tools/capitale_shots.gd -- explore

const JP := "res://addons/bastide/styles/presets/japanese_wood.tres"
const MED := "res://addons/bastide/styles/presets/medieval_stone.tres"
const FARM := "res://addons/bastide/styles/presets/japanese_farm.tres"

var out_dir := "/tmp/shots"
var hour := 17.6
## « explore » : construit la scène puis rend la main (caméra, promenade, outils).
var explore := false
var _pente_levels: Array = []


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and args[0] == "explore":
		explore = true
		args = args.slice(1)
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		hour = float(args[1])
	OS.set_environment("BASTIDE_NO_VILLAGE", "1")
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	var scene: Node = (load("res://demos/04_runtime/runtime_demo.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	var cam: Camera3D = scene.get_node("Camera")
	var site: BastideBuildSite = scene.get_node("Chantier")
	(scene.get_node("Interface") as CanvasLayer).visible = false
	var gfx: Node = scene.get_node_or_null("Graphismes")
	if OS.has_environment("LIGHT"):
		preload("res://tools/play_light.gd").apply(scene)
	elif gfx:
		gfx.set("auto_apply", false)
		gfx.call("apply", 2, false)
	var day := scene.get_node("JourNuit") as BastideDayNight
	day.running = false
	day.hour = hour
	cam.set_process(false)
	if cam.attributes is CameraAttributesPractical:
		(cam.attributes as CameraAttributesPractical).dof_blur_far_enabled = false
		(cam.attributes as CameraAttributesPractical).dof_blur_near_enabled = false
	# Laisser le hameau de départ finir de se construire avant de tout effacer
	# (effacer pendant que des générations tournent peut geler).
	var n0: int = scene.call("_starting_village").size()
	var tw := Time.get_ticks_msec()
	while site.ids().size() < n0 and Time.get_ticks_msec() - tw < 180000:
		await process_frame
	while Time.get_ticks_msec() - tw < 8000:
		await process_frame
	print("scene prete")
	if site.ids().size() > 0:
		site.clear(false)
	var terrain := BastideTerrain.find(site)
	var g := terrain.base_field.height(0, 0)
	# QUICK : seulement la porte, l'avenue, une rue et le donjon (au sol), pour
	# juger vite ces pièces de près.
	var quick := OS.get_environment("QUICK") != ""
	var ville := OS.get_environment("VILLE") != ""
	var pente := OS.get_environment("PENTE") != ""
	var data := _quick_records() if quick else (_ville_records(g) if ville else _capital_records(g))
	if pente:
		data = _pente_records(g)
	if OS.get_environment("KEEP") != "":
		var keep := OS.get_environment("KEEP").split(",")
		var kept := []
		for i in data.size():
			if str(i) in keep:
				kept.append(data[i])
		data = kept
	for i in data.size():
		# Ids à part : le hameau de départ arrive en décalé (ids 1..N) et ne doit
		# pas écraser la cité si le rendu est lent.
		data[i]["id"] = 1000 + i
	print("from_data")
	site.from_data(data, false)
	print("from_data ok")
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(OS.get_environment("WAIT_S")) * 1000 if OS.has_environment("WAIT_S") else 1500000:
		var ok := site.ids().size() >= data.size()
		for id in site.ids():
			var n := site.node_of(id)
			if n == null or n.last_stats.is_empty():
				ok = false
		if ok:
			break
		if Engine.get_process_frames() % 50 == 0:
			var pend := []
			for id in site.ids():
				var n := site.node_of(id)
				if n == null or n.last_stats.is_empty():
					pend.append(site.get_record(id).get("kind", "?"))
			print("attente ", (Time.get_ticks_msec() - t0) / 1000.0, " s, en cours : ", pend)
		await process_frame
	print("construit en ", (Time.get_ticks_msec() - t0) / 1000.0, " s")
	# Les portes sont connues : un petit chemin de chaque seuil à sa rue.
	var branches := _door_paths(site, 1000 + data.size())
	for b: Dictionary in branches:
		site.apply_record(int(b["id"]), b)
	print("chemins de porte : ", branches.size())
	if OS.has_environment("LAYOUT"):
		for id in site.ids():
			var r: Dictionary = site.get_record(id)
			var nd := site.node_of(id)
			if r.get("kind") == "plateau" and nd:
				print("palier ", r.get("level"), " escaliers ", nd.last_anchors.get("stair_list"))
			if r.get("kind") == "house" and nd:
				var dd: Array = (nd as BastideBuilding).describe().get("doors", [])
				print("maison ", id, " ", r["points"][0], " portes ", dd.map(func(x: Dictionary) -> String: return "%s→%s" % [x["pos"], x["out"]]))
	var tb := Time.get_ticks_msec()
	while Time.get_ticks_msec() - tb < 60000:
		var ok2 := true
		for id in site.ids():
			var n2 := site.node_of(id)
			if n2 == null or n2.last_stats.is_empty() or n2.is_rebuild_pending():
				ok2 = false
		if ok2:
			break
		await process_frame
	for i in int(OS.get_environment("SETTLE")) if OS.has_environment("SETTLE") else 120:
		await process_frame
	if OS.has_environment("REBUILD"):
		for id in site.ids():
			if site.get_record(id).get("kind") == "plateau":
				site.node_of(id).rebuild()
		for i in 200:
			await process_frame
	if OS.has_environment("CHECK"):
		_check_layout(site)
		quit()
		return
	if OS.has_environment("STAIRS"):
		await _stair_views(site, cam, out_dir)
		quit()
		return
	print("sol g = ", g)
	for id in site.ids():
		var n := site.node_of(id) as Node3D
		var r: Dictionary = site.get_record(id)
		var aabb := AABB()
		var first := true
		if n:
			for mi in n.find_children("*", "MeshInstance3D", true, false):
				var b: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
				aabb = b if first else aabb.merge(b)
				first = false
		print(id, " ", r.get("kind"), " noeud=", n != null, " stats=", n.last_stats if n else {}, " aabb=", aabb)
	if OS.has_environment("STATS"):
		_scene_stats(scene)
		var lod_n := 0
		var lod_ms := 0.0
		for id in site.ids():
			var nd := site.node_of(id)
			if nd and nd.last_stats.has("lods"):
				lod_n += 1
				lod_ms += float(nd.last_stats.get("lod_ms", 0.0))
		print("STATS niveaux de détail : %d structures, %.0f ms au total" % [lod_n, lod_ms])
	if OS.has_environment("PERF"):
		# Mesure : temps de script par image et reconstructions, scène construite.
		var counts := {}
		for id in site.ids():
			var nd := site.node_of(id)
			if nd:
				nd.rebuilt.connect(func(_st: Dictionary) -> void:
					var kk := String(site.get_record(id).get("kind", "?"))
					counts[kk] = int(counts.get(kk, 0)) + 1)
		cam.set_process(true)
		day.running = true
		BastideWildEdge.PROF.clear()
		var worst := 0.0
		var sum := 0.0
		var spikes := 0
		var frames := int(OS.get_environment("PERF"))
		var orbit := cam as BastideOrbitCamera
		var route := [Vector3(0, g, 60), Vector3(-30, g + 7, 0), Vector3(30, g + 14, -30), Vector3(0, g + 34, -85), Vector3(-25, g, 100)]
		var off_names := ["", "Herbe", "Vie", "Habillage", "Graphismes", "Lisiere", "JourNuit", "Ambiance", "Decor", "Outil", "Camera"]
		var per := {}
		var split := {}
		var split_nodes: Array = []
		for i in frames:
			if i % 60 == 0 and orbit:
				orbit.glide_to(route[(i / 60) % route.size()], 40.0 + 30.0 * ((i / 60) % 3), 30.0 * (i / 60))
			var slot := (i * off_names.size()) / frames
			var off_name: String = off_names[slot]
			if OS.has_environment("PERF_OFF"):
				off_name = OS.get_environment("PERF_OFF")
			for nm: String in off_names + [off_name]:
				var nn := scene.get_node_or_null(nm)
				if nm != "" and nn:
					nn.process_mode = Node.PROCESS_MODE_DISABLED if nm in off_name.split(",") else Node.PROCESS_MODE_INHERIT
			if OS.has_environment("PERF_SPLIT"):
				# Chaque nœud appelé à la main, chronométré (les nœuds restent désactivés).
				if split_nodes.is_empty():
					for nd in [scene] + scene.find_children("*", "", true, false):
						if nd.get_script() != null and (nd.is_processing() or nd.is_physics_processing()) and nd.has_method("_process") and nd != cam:
							split_nodes.append(nd)
					print("PERF nœuds à _process : ", split_nodes.size())
				for nn: Node in split_nodes:
					var nm := String(nn.get_path()).trim_prefix(String(scene.get_path()))
					nn.process_mode = Node.PROCESS_MODE_DISABLED
					var tq := Time.get_ticks_usec()
					nn.call("_process", 1.0 / 60.0)
					split[nm] = int(split.get(nm, 0)) + Time.get_ticks_usec() - tq
			await process_frame
			var ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			per[off_name] = (per.get(off_name, []) as Array) + [ms]
			sum += ms
			worst = maxf(worst, ms)
			if ms > 16.0:
				spikes += 1
		print("PERF process moyen %.2f ms, pire %.1f ms, images > 16 ms : %d / %d" % [sum / frames, worst, spikes, frames])
		print("PERF reconstructions pendant la mesure : ", counts)
		print("PERF lisière (µs cumulées) : ", BastideWildEdge.PROF)
		var keys := split.keys()
		keys.sort_custom(func(a2: String, b2: String) -> bool: return split[a2] > split[b2])
		for nm: String in keys.slice(0, 12):
			print("PERF nœud %s : %.2f ms par image" % [nm, split[nm] / 1000.0 / frames])
		for k: String in per:
			var arr: Array = per[k]
			var tot := 0.0
			var mx := 0.0
			for v: float in arr:
				tot += v
				mx = maxf(mx, v)
			print("PERF sans '%s' : moyenne %.2f ms, pire %.1f ms" % [k, tot / arr.size(), mx])
		quit()
		return
	if explore:
		cam.set_process(true)
		cam.look_at_from_position(Vector3(40, g + 45, 130), Vector3(0, g + 12, -20))
		(scene.get_node("Interface") as CanvasLayer).visible = true
		day.running = true
		return
	if DisplayServer.get_name() == "headless":
		quit()
		return
	var views := [
		# Le hameau au premier plan, la capitale derrière : le contraste d'échelle.
		[Vector3(-70, g + 16, 150), Vector3(-4, g + 18, -20), 50.0, "contraste"],
		[Vector3(70, g + 75, 120), Vector3(0, g + 12, -35), 50.0, "capitale_ensemble"],
		# De haut, dans l'axe : escaliers alignés sur l'avenue, rues et chemins des portes.
		[Vector3(0, g + 120, -10), Vector3(0, g, -30), 55.0, "axe_dessus"],
		# À hauteur d'homme sur l'avenue, devant la porterie puis sous la voûte.
		[Vector3(1.5, g + 1.6, 64), Vector3(0, g + 6, 40), 70.0, "promenade_porte"],
		[Vector3(-1.2, g + 1.6, 49), Vector3(0, g + 4, 20), 70.0, "sous_la_voute"],
		# Une rue du premier palier : chemins jusqu'aux portes.
		[Vector3(-14, g + 11, 14), Vector3(-34, g + 7, -2), 60.0, "rue_palier1"],
		# Jardins d'eau et champs dans l'enceinte ; rizières hors les murs.
		[Vector3(-40, g + 30, -10), Vector3(-62, g + 7, -50), 55.0, "jardin_eau"],
		[Vector3(60, g + 22, 110), Vector3(30, g, 70), 55.0, "rizieres"],
	]
	if ville:
		views = [
			[Vector3(170, g + 120, 240), Vector3(0, g, 10), 55.0, "v_ensemble"],
			[Vector3(0, g + 300, 20), Vector3(0, g, 0), 62.0, "v_dessus"],
			[Vector3(2.5, g + 2.6, 138), Vector3(0, g + 5, 40), 70.0, "v_avenue"],
			[Vector3(34, g + 16, 44), Vector3(-6, g + 2, -6), 65.0, "v_place"],
			[Vector3(80, g + 26, 150), Vector3(80, g + 1, 96), 60.0, "v_marche"],
			[Vector3(-30, g + 28, 40), Vector3(-96, g + 2, -40), 60.0, "v_temple"],
			[Vector3(4, g + 9, 2), Vector3(0, g + 14, -110), 60.0, "v_palais"],
			[Vector3(-60, g + 14, 128), Vector3(-80, g + 2, 84), 62.0, "v_quartier"],
		]
	if pente:
		# Ville en pente (BastideCityPlanner) : porte au sud (+z), palais en haut.
		var lv: Array = _pente_levels
		var t: float = lv[lv.size() - 1]
		views = [
			[Vector3(150, g + 90, 260), Vector3(0, g + 10, 0), 55.0, "p_ensemble"],
			[Vector3(0, g + 330, 30), Vector3(0, g, 0), 62.0, "p_dessus"],
			[Vector3(2.0, g + 2.4, 168), Vector3(0, g + 12, 90), 68.0, "p_porte"],
			[Vector3(3.0, lv[1] + 3.5, 92), Vector3(0, t, 10), 68.0, "p_grande_rue"],
			[Vector3(-50, lv[1] + 16, 112), Vector3(-20, lv[1], 76), 60.0, "p_place"],
			[Vector3(-84, lv[0] + 3.5, 76), Vector3(-104, lv[0] + 4.0, 30), 70.0, "p_rue_palier"],
			[Vector3(70, t + 14, 70), Vector3(20, lv[1], 20), 62.0, "p_toits"],
			[Vector3(8, t + 8, 30), Vector3(0, t + 6, -20), 62.0, "p_palais"],
		]
	if quick:
		views = [
			[Vector3(1.5, g + 1.6, 64), Vector3(0, g + 6, 40), 70.0, "q_porte"],
			[Vector3(14, g + 9, 62), Vector3(0, g + 8, 46), 55.0, "q_porte_biais"],
			[Vector3(2, g + 1.7, 30), Vector3(0, g + 0.5, 12), 65.0, "q_avenue"],
			[Vector3(30, g + 14, 20), Vector3(0, g + 14, -20), 50.0, "q_donjon"],
			[Vector3(12, g + 4, -2), Vector3(0, g + 16, -20), 60.0, "q_donjon_bas"],
		]
	if OS.get_environment("ONLY") != "":
		views = views.filter(func(v3: Array) -> bool: return String(v3[3]) in OS.get_environment("ONLY").split(","))
	for v2: Array in views:
		cam.fov = v2[2]
		cam.look_at_from_position(v2[0], v2[1])
		for i in int(OS.get_environment("VIEW_FRAMES")) if OS.has_environment("VIEW_FRAMES") else 20:
			await process_frame
		root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(v2[3] + ".png"))
		var vp_rid := root.get_viewport().get_viewport_rid()
		print("capture ", v2[3], " : appels de dessin ", RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
			" + ombres ", RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
			", objets ", RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME))
		if OS.has_environment("CALLS_SPLIT"):
			# Part de chaque groupe de la scène : on le cache, on recompte.
			var calls := func() -> int:
				return RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME) \
					+ RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
			var tris := func() -> int:
				return RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME) \
					+ RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
			var total: int = calls.call()
			var total_t: int = tris.call()
			print("  triangles : %d k (dont ombres %d k)" % [total_t / 1000, RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME) / 1000])
			var groups: Array = []
			for ch in scene.get_children():
				if ch is Node3D and ch != site:
					groups.append([String(ch.name), [ch]])
			var by_kind := {}
			for id in site.ids():
				var nd := site.node_of(id)
				if nd:
					var kk := String(site.get_record(id).get("kind", "?"))
					if not by_kind.has(kk):
						by_kind[kk] = []
					(by_kind[kk] as Array).append(nd)
			for kk: String in by_kind:
				groups.append(["site/" + kk, by_kind[kk]])
			for c in site.get_children():
				if not site.ids().any(func(i: int) -> bool: return site.node_of(i) == c) and c is Node3D:
					groups.append(["site/" + String(c.name), [c]])
			for gr: Array in groups:
				for nd: Node3D in gr[1]:
					nd.visible = false
				for f in 2:
					await process_frame
				print("  appels sans %s : -%d, triangles -%d k" % [gr[0], total - int(calls.call()), (total_t - int(tris.call())) / 1000])
				for nd: Node3D in gr[1]:
					nd.visible = true
			for f in 2:
				await process_frame
	quit()


## Maison rectangulaire, porte côté +z (façade 2 : points dans cet ordre).
func _house(seed: int, x0: float, z0: float, x1: float, z1: float, floors := 2, shape := 1, door := 2) -> Dictionary:
	return {"kind": "house", "seed": seed, "style": JP, "floors": floors, "shape": shape, "door": door,
		"points": [[x0, 0, z0], [x1, 0, z0], [x1, 0, z1], [x0, 0, z1]]}


## Rangée de maisons le long d'une rue (portes vers la rue, au sud), symétrique.
func _row(out: Array, seed: int, xs: Array, z0: float, z1: float, floors := 2) -> void:
	for i in xs.size():
		var a: Vector2 = xs[i]
		var sh := 1 if (a.y - a.x) >= 11.0 else 0
		out.append(_house(seed + i * 2, a.x, z0, a.y, z1, floors, sh))
		out.append(_house(seed + i * 2 + 1, -a.y, z0, -a.x, z1, floors, sh))


## La capitale (cinq paliers, rues, maisons, jardins, champs) et le hameau paysan.
## Chaque maison a sa porte sur une rue ; les petits chemins jusqu'aux seuils sont
## ajoutés après la construction (voir _door_paths), quand les portes sont connues.
## Maison quelconque (style, étages, silhouette, côté de la porte : 0 nord, 1 est,
## 2 sud, 3 ouest pour un rectangle).
func _h(seed: int, x0: float, z0: float, x1: float, z1: float, floors := 2, shape := 0, door := 2, style := JP) -> Dictionary:
	return {"kind": "house", "seed": seed, "style": style, "floors": floors, "shape": shape, "door": door,
		"points": [[x0, 0, z0], [x1, 0, z0], [x1, 0, z1], [x0, 0, z1]]}


## Rangée de maisons de ville le long d'une rue est-ouest, de xa à xb, entre z0 et
## z1, largeurs tirées entre wmin et wmax, petit jour entre elles, trou au droit des
## rues nord-sud (gaps). Étages : `p2` de chances d'en avoir 2 (`p3` pour 3).
func _street_row(out: Array, seed: int, xa: float, xb: float, z0: float, z1: float, door: int,
		wmin: float, wmax: float, gap: float, p2: float, p3: float, gaps: Array) -> void:
	var x := xa
	var k := 0
	while x < xb - wmin:
		var w := lerpf(wmin, wmax, BastideRng.randf_at(seed, "rw", k))
		var blocked := false
		for gx: float in gaps:
			if x < gx + 4.5 and x + w > gx - 4.5:
				blocked = true
				x = gx + 4.5
				break
		if blocked:
			continue
		if x + w > xb:
			break
		var u := BastideRng.randf_at(seed, "rf", k)
		var fl := 3 if u < p3 else (2 if u < p3 + p2 else 1)
		var dz := BastideRng.randf_at(seed, "rd", k) * 1.5
		var za := z0 + (dz if door == 0 else 0.0)
		var zb := z1 - (dz if door == 2 else 0.0)
		out.append(_h(seed * 100 + k, x, za, x + w, zb, fl, 0, door))
		x += w + gap * (0.6 + BastideRng.randf_at(seed, "rg", k) * 0.8)
		k += 1


## Plantation d'arbres (bosquet) sur un rectangle.
func _grove(seed: int, x0: float, z0: float, x1: float, z1: float, kind: int, scale := 0.7, density := 1.0) -> Dictionary:
	return {"kind": "forest", "seed": seed, "style": JP, "forest_kind": kind, "tree_scale": scale, "density": density,
		"points": [[x0, 0, z0], [x1, 0, z0], [x1, 0, z1], [x0, 0, z1]]}


## VILLE EN TERRASSES tirée d'une seed (BastideCityPlanner) : env SEED_VILLE, AGE.
func _pente_records(g: float) -> Array:
	var sd := int(OS.get_environment("SEED_VILLE")) if OS.get_environment("SEED_VILLE") != "" else 7
	var age := float(OS.get_environment("AGE")) if OS.get_environment("AGE") != "" else 1.0
	var pl := BastideCityPlanner.plan(sd, {"base_y": g + 0.8, "style": JP, "age": age})
	_pente_levels = pl["levels"]
	print("VILLE seed %d, âge %.2f : %d maisons, %d potagers, %d records" % [sd, age, pl["houses"], pl["gardens"], (pl["records"] as Array).size()])
	var d: Array = pl["records"]
	# Hors les murs : rizières devant la porte, bois sur le dos de la colline.
	d.append({"kind": "farm", "seed": 9001, "style": JP, "farm_kind": 1,
		"points": [[-90, 0, 150], [-14, 0, 150], [-14, 0, 200], [-90, 0, 200]]})
	d.append({"kind": "farm", "seed": 9002, "style": JP, "farm_kind": 1,
		"points": [[14, 0, 150], [90, 0, 150], [90, 0, 196], [14, 0, 196]]})
	d.append(_grove(9003, -175, -190, 175, -140, 1, 0.9))
	d.append(_grove(9004, -190, -140, -140, 120, 0, 0.85))
	d.append(_grove(9005, 140, -140, 190, 120, 0, 0.85))
	return d


## VRAIE CAPITALE (plan Gemini, 300 × 300 m, nord = z négatif) : avenue de la porte
## sud à la grande place, palais au nord sur deux terrasses, temple et jardin d'eau
## à l'ouest, villas et onsen à l'est, quartier populaire au sud-ouest, marché au
## sud-est ; rizières et hameau paysan hors les murs.
func _ville_records(g: float) -> Array:
	var b := g + 0.8
	var d: Array = [
		# Sol de la ville, aplani ; terrasse des villas ; deux terrasses du palais.
		{"kind": "plateau", "seed": 1, "style": JP, "closed": true, "level": b,
			"points": [[-153, 0, -153], [153, 0, -153], [153, 0, 153], [-153, 0, 153]]},
		{"kind": "plateau", "seed": 2, "style": JP, "closed": true, "level": b + 2.0,
			"points": [[50, 0, -80], [148, 0, -80], [148, 0, 24], [50, 0, 24]]},
		{"kind": "plateau", "seed": 3, "style": JP, "closed": true, "level": b + 5.0,
			"points": [[-86, 0, -148], [86, 0, -148], [86, 0, -20], [-86, 0, -20]]},
		{"kind": "plateau", "seed": 4, "style": JP, "closed": true, "level": b + 10.0,
			"points": [[-62, 0, -148], [62, 0, -148], [62, 0, -82], [-62, 0, -82]]},
		# Enceinte : mur enduit à petit toit (pas un rempart), portes où passent les rues.
		{"kind": "wall", "seed": 5, "style": JP, "closed": true, "height": 4.5,
			"points": [[-150, 0, -150], [150, 0, -150], [150, 0, 150], [-150, 0, 150]]},
		# --- Rues --------------------------------------------------------------------
		{"kind": "path", "seed": 10, "style": JP, "width": 10.0, "points": [[0, 0, 172], [0, 0, 120], [0, 0, 70], [0, 0, 26]]},
		{"kind": "path", "seed": 11, "style": JP, "width": 38.0, "points": [[-44, 0, 5], [0, 0, 5], [44, 0, 5]]},
		{"kind": "path", "seed": 12, "style": JP, "width": 12.0, "points": [[-146, 0, 32], [-60, 0, 32], [0, 0, 32], [60, 0, 32], [146, 0, 32]]},
		{"kind": "path", "seed": 13, "style": JP, "width": 14.0, "points": [[0, 0, -14], [0, 0, -50], [0, 0, -98]]},
		# Quartier populaire (sud-ouest).
		{"kind": "path", "seed": 14, "style": JP, "width": 5.0, "points": [[-146, 0, 62], [-80, 0, 62], [-12, 0, 62]]},
		{"kind": "path", "seed": 15, "style": JP, "width": 5.0, "points": [[-146, 0, 104], [-80, 0, 104], [-12, 0, 104]]},
		{"kind": "path", "seed": 16, "style": JP, "width": 5.0, "points": [[-78, 0, 38], [-78, 0, 100], [-78, 0, 146]]},
		# Quartier marchand (sud-est) : rue, place du marché.
		{"kind": "path", "seed": 17, "style": JP, "width": 5.0, "points": [[12, 0, 62], [80, 0, 62], [146, 0, 62]]},
		{"kind": "path", "seed": 18, "style": JP, "width": 5.0, "points": [[32, 0, 38], [32, 0, 100], [32, 0, 146]]},
		{"kind": "path", "seed": 19, "style": JP, "width": 36.0, "points": [[50, 0, 97], [80, 0, 97], [110, 0, 97]]},
		{"kind": "path", "seed": 20, "style": JP, "width": 5.0, "points": [[12, 0, 136], [80, 0, 136], [146, 0, 136]]},
		# Villas (est) : rue de la terrasse.
		{"kind": "path", "seed": 21, "style": JP, "width": 5.0, "points": [[44, 0, -26], [96, 0, -26], [146, 0, -26]]},
		# Allée du temple (ouest), bordée de torii.
		{"kind": "path", "seed": 22, "style": JP, "width": 3.5, "points": [[-44, 0, 5], [-62, 0, -18], [-80, 0, -40], [-96, 0, -50]]},
	]
	# Torii le long de l'allée du temple.
	var ta := Vector2(-44, 5)
	var tb := Vector2(-80, -40)
	var td := (tb - ta).normalized()
	var tp := Vector2(-td.y, td.x)
	for i in 4:
		var c := ta.lerp(tb, 0.2 + 0.2 * i)
		var p0 := c + tp * 2.7
		var p1 := c - tp * 2.7
		d.append({"kind": "torii", "seed": 30 + i, "style": JP, "points": [[p0.x, 0, p0.y], [p1.x, 0, p1.y]]})
	# --- Palais (nord) ------------------------------------------------------------
	d.append(_h(40, -26, -132, 26, -104, 2, 1, 2))
	d.append(_h(41, -54, -128, -36, -102, 2, 1, 1))
	d.append(_h(42, 36, -128, 54, -102, 2, 1, 3))
	d.append(_h(43, -46, -44, -24, -30, 2, 1, 1))
	d.append(_h(44, 24, -44, 46, -30, 2, 1, 3))
	d.append(_h(45, -46, -70, -24, -56, 2, 1, 1))
	d.append(_h(46, 24, -70, 46, -56, 2, 1, 3))
	d.append({"kind": "pond", "seed": 47, "style": JP, "closed": true, "pond_kind": 0,
		"points": [[-56, 0, -96], [-34, 0, -98], [-30, 0, -88], [-52, 0, -86]]})
	d.append(_grove(48, 34, -98, 58, -88, 5, 0.6))
	d.append(_grove(49, -82, -146, -66, -24, 5, 0.65))
	d.append(_grove(50, 66, -146, 82, -84, 5, 0.65))
	d.append({"kind": "statue", "seed": 51, "style": JP, "height": 12.0, "points": [[-22, 0, -11], [-22, 0, 5]]})
	d.append({"kind": "statue", "seed": 52, "style": JP, "height": 12.0, "points": [[22, 0, -11], [22, 0, 5]]})
	# --- Grande place : pavillons de garde à l'est, massifs ------------------------
	d.append(_h(55, 48, -10, 60, 2, 2, 1, 3))
	d.append(_h(56, 48, 8, 60, 20, 2, 1, 3))
	d.append({"kind": "plants", "seed": 57, "style": JP, "points": [[-40, 0, -17], [-10, 0, -17]]})
	d.append({"kind": "plants", "seed": 58, "style": JP, "points": [[10, 0, -17], [40, 0, -17]]})
	# --- Temple et jardin d'eau (ouest) -----------------------------------------------
	d.append(_h(60, -120, -74, -82, -54, 2, 1, 2))
	d.append(_h(61, -74, -72, -66, -64, 3, 4, 2))
	d.append({"kind": "pond", "seed": 62, "style": JP, "closed": true, "pond_kind": 0,
		"points": [[-128, 0, -40], [-104, 0, -46], [-82, 0, -30], [-70, 0, -6], [-86, 0, 12], [-112, 0, 8], [-130, 0, -12]]})
	d.append(_grove(63, -146, -146, -96, -82, 1, 0.8))
	d.append(_grove(64, -146, 4, -120, 26, 4, 0.7))
	d.append(_grove(65, -64, -80, -50, -60, 3, 0.65))
	d.append({"kind": "plants", "seed": 66, "style": JP, "points": [[-118, 0, -50], [-90, 0, -50]]})
	# --- Villas et onsen (est, terrasse +2 m) -------------------------------------------
	d.append(_h(70, 56, -70, 80, -48, 2, 1, 2))
	d.append(_h(71, 56, -16, 80, 6, 2, 1, 0))
	d.append(_h(72, 96, -18, 118, 4, 1, 1, 0))
	d.append(_h(73, 126, -16, 144, 2, 2, 1, 0))
	d.append(_h(74, 88, -40, 96, -33, 1, 2, 2))
	d.append({"kind": "pond", "seed": 75, "style": JP, "closed": true, "pond_kind": 1,
		"points": [[98, 0, -62], [128, 0, -66], [134, 0, -40], [104, 0, -34]]})
	d.append(_grove(76, 84, -78, 146, -70, 3, 0.65))
	d.append(_grove(77, 84, 8, 146, 20, 3, 0.6))
	d.append({"kind": "wall", "seed": 78, "style": JP, "closed": false, "height": 2.4,
		"points": [[52, 0, -44], [84, 0, -44], [84, 0, -74]]})
	d.append({"kind": "plants", "seed": 79, "style": JP, "points": [[60, 0, 12], [80, 0, 12]]})
	# --- Avenue : cerisiers sur les bas-côtés -------------------------------------------
	for e: float in [-1.0, 1.0]:
		for zz in [[40.0, 58.0], [68.0, 98.0], [110.0, 146.0]]:
			d.append(_grove(80 + int(e > 0.0) * 10 + int(zz[0]), minf(e * 6.0, e * 11.0), zz[0], maxf(e * 6.0, e * 11.0), zz[1], 4, 0.5, 1.4))
	# --- Quartier populaire (sud-ouest) : bandes serrées de maisons ---------------------
	_street_row(d, 101, -144, -16, 44, 58.5, 2, 9.0, 15.0, 1.0, 0.3, 0.0, [-78.0])
	_street_row(d, 102, -144, -16, 65.5, 78, 0, 9.0, 15.0, 1.0, 0.3, 0.0, [-78.0])
	_street_row(d, 103, -144, -16, 88, 100.5, 2, 9.0, 15.0, 1.0, 0.3, 0.0, [-78.0])
	_street_row(d, 104, -144, -16, 107.5, 120, 0, 9.0, 15.0, 1.0, 0.3, 0.0, [-78.0])
	d.append({"kind": "farm", "seed": 105, "style": JP, "closed": true, "farm_kind": 0,
		"points": [[-144, 0, 126], [-90, 0, 126], [-90, 0, 146], [-144, 0, 146]]})
	d.append({"kind": "farm", "seed": 106, "style": JP, "closed": true, "farm_kind": 0,
		"points": [[-66, 0, 126], [-18, 0, 126], [-18, 0, 146], [-66, 0, 146]]})
	# --- Quartier marchand (sud-est) ------------------------------------------------------
	_street_row(d, 111, 36, 144, 44, 58.5, 2, 12.0, 17.0, 2.5, 0.6, 0.25, [])
	_street_row(d, 112, 36, 144, 120, 132.5, 2, 12.0, 17.0, 2.5, 0.6, 0.25, [])
	# Échoppes autour de la place du marché (petites, portes vers la place).
	for i in 7:
		var x := 52.0 + i * 8.4
		d.append(_h(120 + i, x, 69, x + 5.5, 75, 1, 2, 2))
		d.append(_h(130 + i, x, 119.5, x + 5.5, 124.5, 1, 2, 0))
	for k in 4:
		var z := 68.0 + k * 15.0
		d.append(_h(140 + k, 116, z, 130, z + 12, 2 if k % 2 == 0 else 3, 1, 3))
		d.append(_h(145 + k, 36, z, 46, z + 12, 2, 0, 1))
	d.append({"kind": "plants", "seed": 150, "style": JP, "points": [[134, 0, 72], [134, 0, 126]]})
	# --- Hors les murs (sud) : rizières, thé, hameau paysan ------------------------------
	d.append({"kind": "farm", "seed": 160, "style": JP, "closed": true, "farm_kind": 1,
		"points": [[16, 0, 162], [70, 0, 160], [72, 0, 196], [18, 0, 198]]})
	d.append({"kind": "farm", "seed": 161, "style": JP, "closed": true, "farm_kind": 2,
		"points": [[-40, 0, 162], [-14, 0, 162], [-14, 0, 190], [-40, 0, 190]]})
	d.append({"kind": "path", "seed": 162, "style": JP, "points": [[-98, 0, 196], [-80, 0, 186], [-60, 0, 178], [-30, 0, 172], [0, 0, 172]]})
	d.append(_h(163, -96, 176, -90, 181, 1, 2, 0, FARM))
	d.append(_h(164, -82, 192, -76, 197, 1, 2, 0, FARM))
	d.append(_h(165, -70, 168, -65, 172, 1, 3, 2, FARM))
	d.append(_h(166, -58, 186, -52, 191, 1, 2, 0, FARM))
	d.append({"kind": "farm", "seed": 167, "style": JP, "closed": true, "farm_kind": 0,
		"points": [[-90, 0, 200], [-74, 0, 200], [-74, 0, 212], [-90, 0, 212]]})
	# --- Forêts autour --------------------------------------------------------------------
	d.append(_grove(170, 158, -150, 200, 120, 1, 1.0))
	d.append(_grove(171, -200, -150, -158, 120, 0, 1.0))
	d.append(_grove(172, -150, -200, 150, -158, 5, 1.0))
	return d


func _quick_records() -> Array:
	return [
		{"kind": "path", "seed": 7, "style": JP, "width": 6.0, "points": [[0, 0, 70], [0, 0, 50], [0, 0, 30], [0, 0, 10], [0, 0, -6]]},
		{"kind": "path", "seed": 101, "style": JP, "width": 3.0, "points": [[-30, 0, 20.5], [0, 0, 20.5], [30, 0, 20.5]]},
		{"kind": "wall", "seed": 3, "style": JP, "closed": false, "height": 11.0,
			"points": [[-50, 0, 44], [0, 0, 46], [50, 0, 44]]},
		{"kind": "keep", "seed": 7, "style": JP, "storeys": 5, "points": [[0, 0, -20], [0, 0, -3]]},
	]


func _capital_records(g: float) -> Array:
	var d: Array = [
		# --- Paliers ------------------------------------------------------------
		{"kind": "plateau", "seed": 4, "style": JP, "closed": true, "level": g + 7.0,
			"points": [[-70, 0, -95], [70, 0, -95], [72, 0, 4], [40, 0, 10], [-40, 0, 11], [-71, 0, 5]]},
		{"kind": "plateau", "seed": 5, "style": JP, "closed": true, "level": g + 14.0,
			"points": [[-56, 0, -95], [55, 0, -95], [54, 0, -20], [30, 0, -15], [-30, 0, -15], [-55, 0, -19]]},
		{"kind": "plateau", "seed": 6, "style": JP, "closed": true, "level": g + 21.0,
			"points": [[-41, 0, -95], [40, 0, -95], [40, 0, -38], [-40, 0, -38]]},
		{"kind": "plateau", "seed": 8, "style": JP, "closed": true, "level": g + 28.0,
			"points": [[-27, 0, -95], [26, 0, -95], [26, 0, -58], [-26, 0, -58]]},
		{"kind": "plateau", "seed": 9, "style": JP, "closed": true, "level": g + 34.0,
			"points": [[-16, 0, -95], [16, 0, -95], [16, 0, -78], [-16, 0, -78]]},
		# --- Grande avenue droite : un escalier monumental à chaque palier --------
		{"kind": "path", "seed": 7, "style": JP, "width": 6.0,
			"points": [[0, 0, 70], [0, 0, 50], [0, 0, 30], [0, 0, 10], [0, 0, -10], [0, 0, -30], [0, 0, -50], [0, 0, -70], [0, 0, -78.5]]},
		# --- Rues de chaque palier, parallèles au front, qui croisent l'avenue ----
		{"kind": "path", "seed": 101, "style": JP, "width": 3.0, "points": [[-64, 0, 4.5], [-30, 0, 4.5], [0, 0, 4.5], [30, 0, 4.5], [64, 0, 4.5]]},
		{"kind": "path", "seed": 102, "style": JP, "width": 3.0, "points": [[-46, 0, -20.5], [-20, 0, -20.5], [0, 0, -20.5], [20, 0, -20.5], [46, 0, -20.5]]},
		{"kind": "path", "seed": 103, "style": JP, "width": 3.0, "points": [[-36, 0, -43.5], [-16, 0, -43.5], [0, 0, -43.5], [16, 0, -43.5], [36, 0, -43.5]]},
		# --- Rempart de 11 m (porterie et tours automatiques) ----------------------
		{"kind": "wall", "seed": 3, "style": JP, "closed": false, "height": 11.0,
			"points": [[-84, 0, -70], [-86, 0, 20], [-50, 0, 44], [0, 0, 46], [50, 0, 44], [86, 0, 20], [84, 0, -70]]},
		# --- Palais au sommet, tours d'angle du palier 4 ------------------------------
		{"kind": "keep", "seed": 7, "style": JP, "storeys": 5, "points": [[0, 0, -87], [0, 0, -70]]},
		_house(81, -25, -93, -18, -86, 5, 4),
		_house(82, 18, -93, 25, -86, 5, 4),
		# --- Colosses de part et d'autre du dernier escalier (palier 4) ---------------
		{"kind": "statue", "seed": 5, "style": JP, "height": 16.0, "points": [[-15, 0, -67], [-15, 0, -50]]},
		{"kind": "statue", "seed": 6, "style": JP, "height": 16.0, "points": [[15, 0, -67], [15, 0, -50]]},
		# --- Gardiens au pied des escaliers ---------------------------------------
		{"kind": "statue", "seed": 1, "style": JP, "height": 12.0, "points": [[-11, 0, 31], [-11, 0, 44]]},
		{"kind": "statue", "seed": 2, "style": JP, "height": 12.0, "points": [[11, 0, 31], [11, 0, 44]]},
		{"kind": "statue", "seed": 3, "style": JP, "height": 8.0, "points": [[-8.5, 0, -1], [-8.5, 0, 10]]},
		{"kind": "statue", "seed": 4, "style": JP, "height": 8.0, "points": [[8.5, 0, -1], [8.5, 0, 10]]},
		# --- Jardins et champs dans l'enceinte --------------------------------------
		# Palier 1, flanc gauche : jardin d'eau ; flanc droit : champ de thé.
		{"kind": "pond", "seed": 110, "style": JP, "closed": true, "pond_kind": 0,
			"points": [[-68, 0, -60], [-58, 0, -62], [-57, 0, -40], [-67, 0, -36]]},
		{"kind": "plants", "seed": 111, "style": JP, "points": [[-63, 0, -30]]},
		{"kind": "farm", "seed": 112, "style": JP, "closed": true, "farm_kind": 2,
			"points": [[58, 0, -88], [68, 0, -88], [68, 0, -30], [58, 0, -30]]},
		# Palier 2, flancs : potager et bassin.
		{"kind": "farm", "seed": 113, "style": JP, "closed": true, "farm_kind": 0,
			"points": [[-53, 0, -88], [-43, 0, -88], [-43, 0, -50], [-53, 0, -50]]},
		{"kind": "pond", "seed": 114, "style": JP, "closed": true, "pond_kind": 0,
			"points": [[43, 0, -80], [52, 0, -82], [52, 0, -60], [44, 0, -58]]},
		# Palier 3, flancs : petits jardins d'érables.
		{"kind": "plants", "seed": 115, "style": JP, "points": [[-33, 0, -70], [-33, 0, -82]]},
		{"kind": "plants", "seed": 116, "style": JP, "points": [[33, 0, -70], [33, 0, -82]]},
		# --- Hors les murs : rizières et thé entre la plaine et le rempart -----------
		{"kind": "farm", "seed": 120, "style": JP, "closed": true, "farm_kind": 1,
			"points": [[14, 0, 58], [44, 0, 56], [46, 0, 84], [16, 0, 86]]},
		{"kind": "farm", "seed": 121, "style": JP, "closed": true, "farm_kind": 2,
			"points": [[-60, 0, 54], [-34, 0, 56], [-36, 0, 78], [-62, 0, 76]]},
		{"kind": "pond", "seed": 122, "style": JP, "closed": true, "pond_kind": 2,
			"points": [[22, 0, 96], [32, 0, 94], [34, 0, 104], [24, 0, 106]]},
		# --- Forêts autour ----------------------------------------------------------
		{"kind": "forest", "seed": 70, "style": JP, "forest_kind": 3,
			"points": [[-130, 0, -90], [-92, 0, -90], [-92, 0, 30], [-130, 0, 30]]},
		{"kind": "forest", "seed": 71, "style": JP, "forest_kind": 5,
			"points": [[92, 0, -90], [130, 0, -90], [130, 0, 30], [92, 0, 30]]},
		# --- Hameau paysan dans la plaine ---------------------------------------------
		{"kind": "path", "seed": 90, "style": JP, "points": [[-40, 0, 112], [-26, 0, 104], [-10, 0, 90], [0, 0, 78], [0, 0, 70]]},
		{"kind": "house", "seed": 91, "style": FARM, "floors": 1, "door": 2, "shape": 2, "points": [[-36, 0, 96], [-30, 0, 96], [-30, 0, 101], [-36, 0, 101]]},
		{"kind": "house", "seed": 92, "style": FARM, "floors": 1, "door": 0, "shape": 2, "points": [[-22, 0, 108], [-16, 0, 108], [-16, 0, 113], [-22, 0, 113]]},
		{"kind": "house", "seed": 93, "style": FARM, "floors": 1, "door": 2, "shape": 3, "points": [[-20, 0, 90], [-15, 0, 90], [-15, 0, 94], [-20, 0, 94]]},
		{"kind": "house", "seed": 94, "style": FARM, "floors": 1, "door": 2, "points": [[-46, 0, 104], [-39, 0, 104], [-39, 0, 110], [-46, 0, 110]]},
		{"kind": "house", "seed": 99, "style": FARM, "floors": 1, "door": 0, "shape": 3, "points": [[-31, 0, 113], [-27, 0, 113], [-27, 0, 117], [-31, 0, 117]]},
		{"kind": "farm", "seed": 95, "style": JP, "closed": true, "farm_kind": 0,
			"points": [[-6, 0, 98], [10, 0, 98], [10, 0, 112], [-6, 0, 112]]},
		{"kind": "fence", "seed": 96, "style": JP, "variant": 1, "closed": false,
			"points": [[-50, 0, 92], [-38, 0, 88], [-26, 0, 86]]},
		{"kind": "plants", "seed": 97, "style": JP, "points": [[-28, 0, 98]]},
		{"kind": "plants", "seed": 98, "style": JP, "points": [[-48, 0, 98]]},
	]
	# Faubourg au pied du premier palier : une rue marchande parallèle au rempart,
	# maisons serrées des deux côtés (portes sur la rue).
	d.append({"kind": "path", "seed": 104, "style": JP, "width": 3.0,
		"points": [[-62, 0, 24.5], [-30, 0, 24.5], [0, 0, 24.5], [30, 0, 24.5], [62, 0, 24.5]]})
	var nth := [Vector2(6, 13), Vector2(15, 22), Vector2(24, 32), Vector2(34, 41), Vector2(43, 50), Vector2(52, 59)]
	for i in nth.size():
		var a: Vector2 = nth[i]
		var fl := 2 if i % 3 != 2 else 1
		d.append(_house(300 + i * 2, a.x, 14.0, a.y, 21.5, fl, 0, 2))
		d.append(_house(301 + i * 2, -a.y, 14.0, -a.x, 21.5, fl, 0, 2))
	var sth := [Vector2(18, 25), Vector2(27, 34), Vector2(36, 43)]
	for i in sth.size():
		var a: Vector2 = sth[i]
		var fl := 1 if i == 2 else 2
		d.append(_house(330 + i * 2, a.x, 27.5, a.y, 34.0, fl, 0, 0))
		d.append(_house(331 + i * 2, -a.y, 27.5, -a.x, 34.0, fl, 0, 0))
	# Coins du faubourg : greniers (kura), petites maisons, bosquets d'érables, massifs.
	for e: float in [-1.0, 1.0]:
		var kx := func(a: float, b: float) -> Array: return [minf(a * e, b * e), maxf(a * e, b * e)]
		var k1: Array = kx.call(74.0, 79.0)
		d.append({"kind": "house", "seed": 350 + int(e > 0.0), "style": JP, "floors": 2, "shape": 3, "door": 2,
			"points": [[k1[0], 0, 6.5], [k1[1], 0, 6.5], [k1[1], 0, 12.5], [k1[0], 0, 12.5]]})
		var k2: Array = kx.call(66.0, 71.0)
		d.append({"kind": "house", "seed": 352 + int(e > 0.0), "style": JP, "floors": 2, "shape": 3, "door": 0,
			"points": [[k2[0], 0, 27.0], [k2[1], 0, 27.0], [k2[1], 0, 31.5], [k2[0], 0, 31.5]]})
		var h1: Array = kx.call(64.0, 70.5)
		d.append({"kind": "house", "seed": 354 + int(e > 0.0), "style": FARM, "floors": 1, "shape": 2, "door": 2,
			"points": [[h1[0], 0, 14.0], [h1[1], 0, 14.0], [h1[1], 0, 20.0], [h1[0], 0, 20.0]]})
		var f1: Array = kx.call(72.0, 81.0)
		d.append({"kind": "forest", "seed": 356 + int(e > 0.0), "style": JP, "forest_kind": 3,
			"points": [[f1[0], 0, 15.0], [f1[1], 0, 15.0], [f1[1], 0, 23.0], [f1[0], 0, 23.0]]})
		d.append({"kind": "plants", "seed": 358 + int(e > 0.0), "style": JP, "points": [[e * 56.0, 0, 31.0], [e * 48.0, 0, 36.0]]})
		d.append({"kind": "plants", "seed": 360 + int(e > 0.0), "style": JP, "points": [[e * 4.0, 0, 12.0], [e * 4.0, 0, 21.0]]})
	# Bandes entre le rempart et le premier palier : potagers et jardins.
	d.append({"kind": "farm", "seed": 340, "style": JP, "closed": true, "farm_kind": 0,
		"points": [[-80, 0, -62], [-74, 0, -62], [-74, 0, -22], [-80, 0, -22]]})
	d.append({"kind": "farm", "seed": 341, "style": JP, "closed": true, "farm_kind": 2,
		"points": [[74, 0, -62], [80, 0, -62], [80, 0, -22], [74, 0, -22]]})
	d.append({"kind": "plants", "seed": 342, "style": JP, "points": [[-77, 0, -12], [-77, 0, -2]]})
	d.append({"kind": "plants", "seed": 343, "style": JP, "points": [[77, 0, -12], [77, 0, -2]]})
	# --- Verdure de capitale : allées plantées, bosquets, jardins, sanctuaire ----
	# Allée de cerisiers puis de pins le long de l'avenue, sur le plat de chaque palier
	# (pas sur les escaliers) : bandes étroites de petits arbres.
	var alley := [[14.0, 38.0, 4], [-14.0, -5.0, 4], [-34.0, -26.0, 5], [-55.0, -42.0, 5], [-74.0, -60.0, 5]]
	for i in alley.size():
		var z0: float = alley[i][0]
		var z1: float = alley[i][1]
		for e: float in [-1.0, 1.0]:
			var xa := minf(e * 4.2, e * 8.0)
			var xb := maxf(e * 4.2, e * 8.0)
			d.append({"kind": "forest", "seed": 400 + i * 2 + int(e > 0.0), "style": JP, "forest_kind": alley[i][2],
				"tree_scale": 0.55, "density": 1.3, "points": [[xa, 0, minf(z0, z1)], [xb, 0, minf(z0, z1)], [xb, 0, maxf(z0, z1)], [xa, 0, maxf(z0, z1)]]})
	# Arbres qui débordent du rempart, derrière le faubourg (vus de la plaine).
	for e: float in [-1.0, 1.0]:
		d.append({"kind": "forest", "seed": 420 + int(e > 0.0), "style": JP, "forest_kind": 3, "tree_scale": 0.75, "density": 1.1,
			"points": [[minf(e * 14.0, e * 60.0), 0, 36.5], [maxf(e * 14.0, e * 60.0), 0, 36.5], [maxf(e * 14.0, e * 60.0), 0, 41.5], [minf(e * 14.0, e * 60.0), 0, 41.5]]})
	# Bosquets aux angles des paliers et le long des enceintes intérieures.
	var groves := [[-70, -8, -60, 0, 4], [60, -8, 70, 0, 3], [-54, -34, -46, -24, 3], [46, -34, 54, -24, 4],
		[-40, -56, -30, -46, 5], [30, -56, 40, -46, 3], [-26, -76, -19, -62, 3], [19, -76, 26, -62, 4]]
	for i in groves.size():
		var gq: Array = groves[i]
		d.append({"kind": "forest", "seed": 430 + i, "style": JP, "forest_kind": gq[4], "tree_scale": 0.7, "density": 1.0,
			"points": [[gq[0], 0, gq[1]], [gq[2], 0, gq[1]], [gq[2], 0, gq[3]], [gq[0], 0, gq[3]]]})
	# Massifs fleuris le long des rues de palier.
	var beds := [[-4.5], [-24.0], [-46.5]]
	for i in beds.size():
		var z: float = beds[i][0]
		for e: float in [-1.0, 1.0]:
			d.append({"kind": "plants", "seed": 450 + i * 2 + int(e > 0.0), "style": JP,
				"points": [[e * 10.0, 0, z], [e * 22.0, 0, z], [e * 34.0, 0, z]]})
	# Jardin d'eau dans la cour du palier 3 et sanctuaire (torii) au bord de l'avenue.
	d.append({"kind": "pond", "seed": 460, "style": JP, "closed": true, "pond_kind": 0,
		"points": [[-24, 0, -42], [-14, 0, -41], [-13, 0, -35], [-23, 0, -34]]})
	d.append({"kind": "plants", "seed": 461, "style": JP, "points": [[-26, 0, -38], [-20, 0, -32]]})
	d.append({"kind": "torii", "seed": 462, "style": JP, "points": [[-3.8, 0, 40.0], [3.8, 0, 40.0]]})
	# Rangées de maisons, portes sur la rue de leur palier.
	_row(d, 200, [Vector2(14, 28), Vector2(32, 46), Vector2(50, 62)], -12.0, 1.0, 2)
	_row(d, 220, [Vector2(10, 24), Vector2(28, 40)], -35.0, -24.0, 2)
	_row(d, 240, [Vector2(8, 20), Vector2(24, 36)], -55.0, -47.0, 3)
	return d


## Un petit chemin de chaque porte de la capitale jusqu'à la rue la plus proche.
func _door_paths(site: BastideBuildSite, first_id: int) -> Array:
	var streets: Array = []
	for id in site.ids():
		var r: Dictionary = site.get_record(id)
		if r.get("kind") == "path" and (float(r.get("width", 0.0)) > 2.0 or int(r.get("seed", 0)) == 90):
			streets.append(r)
	# Un chemin de porte ne franchit jamais le mur d'un palier (il passerait par-dessus).
	var plateaus: Array = []
	for id in site.ids():
		var r: Dictionary = site.get_record(id)
		if r.get("kind") == "plateau":
			var poly := PackedVector2Array()
			for q: Variant in r.get("points", []):
				var v: Vector3 = q if q is Vector3 else Vector3(q[0], q[1], q[2])
				poly.append(Vector2(v.x, v.z))
			plateaus.append(poly)
	var same_level := func(a: Vector3, b: Vector3) -> bool:
		for poly: PackedVector2Array in plateaus:
			if Geometry2D.is_point_in_polygon(Vector2(a.x, a.z), poly) != Geometry2D.is_point_in_polygon(Vector2(b.x, b.z), poly):
				return false
		return true
	var out: Array = []
	var n := 0
	for id in site.ids():
		var r: Dictionary = site.get_record(id)
		if r.get("kind") != "house":
			continue
		var node := site.node_of(id) as BastideBuilding
		if node == null:
			continue
		var desc := node.describe()
		for dd: Dictionary in desc.get("doors", []):
			var dpos: Vector3 = dd["pos"]
			var dout: Vector3 = dd["out"]
			# Point de rue le plus proche, droit devant la porte.
			var best := Vector3.INF
			for sr: Dictionary in streets:
				var pts: PackedVector3Array = sr["points"]
				for k in pts.size() - 1:
					var q := Geometry3D.get_closest_point_to_segment(dpos, Vector3(pts[k].x, dpos.y, pts[k].z), Vector3(pts[k + 1].x, dpos.y, pts[k + 1].z))
					if (q - dpos).dot(dout) > 0.5 and q.distance_to(dpos) < best.distance_to(dpos) and same_level.call(dpos, q):
						best = q
			if best == Vector3.INF or best.distance_to(dpos) > 14.0:
				continue
			var start := dpos + dout * 0.9
			out.append({"kind": "path", "seed": 300 + n, "style": JP, "id": first_id + n,
				"points": PackedVector3Array([Vector3(best.x, 0, best.z), Vector3(start.x, 0, start.z)])})
			n += 1
			break
	return out


## Compte ce qui coûte au GPU : objets, surfaces, triangles, lumières, particules,
## instances de MultiMesh, rangés par catégorie (nom du premier ancêtre utile).
func _scene_stats(root: Node) -> void:
	var cat := {}
	var add := func(k: String, field: String, v: int) -> void:
		if not cat.has(k):
			cat[k] = {"obj": 0, "surf": 0, "tri": 0, "light": 0, "part": 0, "mm": 0, "shadow": 0}
		cat[k][field] += v
	for nd in root.find_children("*", "", true, false):
		var k := ""
		var a: Node = nd
		while a and a.get_parent() != root:
			a = a.get_parent()
		k = String(a.name) if a else "?"
		if a and a.get_script() and str(a.get_script().resource_path).contains("build_site"):
			# Un cran plus bas : le genre du record.
			var b: Node = nd
			while b and b.get_parent() != a:
				b = b.get_parent()
			k = "site/" + (b.get_class() if b else "?") + "/" + (String(b.get_script().get_global_name()) if b and b.get_script() else "")
		if nd is MeshInstance3D and (nd as MeshInstance3D).mesh and (nd as MeshInstance3D).visible:
			var m := (nd as MeshInstance3D).mesh
			add.call(k, "obj", 1)
			add.call(k, "surf", m.get_surface_count())
			var t := 0
			for si in m.get_surface_count():
				var arr := m.surface_get_arrays(si)
				var ix = arr[Mesh.ARRAY_INDEX]
				t += (ix.size() if ix != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
			add.call(k, "tri", t)
			if (nd as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				add.call(k, "shadow", t)
		elif nd is MultiMeshInstance3D and (nd as MultiMeshInstance3D).multimesh:
			var mm := (nd as MultiMeshInstance3D).multimesh
			add.call(k, "obj", 1)
			add.call(k, "mm", mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count)
			if mm.mesh:
				add.call(k, "surf", mm.mesh.get_surface_count())
		elif nd is Light3D and (nd as Light3D).visible:
			add.call(k, "light", 1)
			if (nd as Light3D).shadow_enabled:
				add.call(k, "part", 1000)
		elif nd is GPUParticles3D or nd is CPUParticles3D:
			add.call(k, "part", 1)
	var keys := cat.keys()
	keys.sort_custom(func(x, y) -> bool: return cat[x]["tri"] > cat[y]["tri"])
	for k in keys:
		print("STATS ", k, " ", cat[k])


## Contrôle : escaliers qui mordent une maison, maisons qui se chevauchent, chemins
## qui traversent une maison (un PNJ doit pouvoir passer partout).
func _check_layout(site: BastideBuildSite) -> void:
	var houses: Array = []   # [id, PackedVector2Array]
	var stairs: Array = []   # [id palier, PackedVector2Array]
	var paths: Array = []    # [id, PackedVector2Array centre, largeur]
	var walls: Array = []    # contours des paliers
	for id in site.ids():
		var r: Dictionary = site.get_record(id)
		var nd := site.node_of(id)
		var poly := PackedVector2Array()
		for q: Variant in r.get("points", []):
			var v: Vector3 = q if q is Vector3 else Vector3(q[0], q[1], q[2])
			poly.append(Vector2(v.x, v.z))
		match String(r.get("kind", "")):
			"house":
				houses.append([id, poly])
			"path":
				paths.append([id, poly, float(r.get("width", 1.5))])
			"plateau":
				walls.append(poly)
				if nd:
					for st: Dictionary in nd.last_anchors.get("stair_list", []):
						var x: Vector2 = st["x"]
						var n: Vector2 = st["n"]
						var t := Vector2(-n.y, n.x) * (float(st["hw"]) + BastidePlateauShape.GUARD_THICK)
						var lo := x - n * BastidePlateauShape.INNER
						var hi := x + n * (BastidePlateauShape._offset(int(st["count"]), int(st["count"]), float(st["hw"])) + 0.3)
						stairs.append([id, PackedVector2Array([lo - t, lo + t, hi + t, hi - t]), st])
	# Chemins qui passent sur un mur de palier ailleurs que par un escalier (leurs
	# bords coulent sur la pente du relief : « rochers » et vides à côté des marches).
	var over_wall := 0
	for pa: Array in paths:
		var pts: PackedVector2Array = pa[1]
		var hwp := float(pa[2]) * 0.5
		var hits := 0
		for i in range(pts.size() - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var L := a.distance_to(b)
			if L < 0.01:
				continue
			var dir := (b - a) / L
			var side := Vector2(-dir.y, dir.x)
			var steps := int(L)
			for kk in steps + 1:
				for off in [-hwp, hwp]:
					var q: Vector2 = a + dir * (L * kk / maxf(steps, 1)) + side * off
					var near_wall := false
					for w: PackedVector2Array in walls:
						for j in w.size():
							if Geometry2D.get_closest_point_to_segment(q, w[j], w[(j + 1) % w.size()]).distance_to(q) < 0.6:
								near_wall = true
								break
						if near_wall:
							break
					if not near_wall:
						continue
					var in_stair := false
					for st: Array in stairs:
						var sp: PackedVector2Array = st[1]
						var grown := Geometry2D.offset_polygon(sp, 1.0)
						if not grown.is_empty() and Geometry2D.is_point_in_polygon(q, grown[0]):
							in_stair = true
							break
					if not in_stair:
						hits += 1
						if hits == 1:
							print("  premier point : %s (segment %d)" % [q, i])
		if hits > 0:
			over_wall += 1
			print("CHECK chemin %d (largeur %.1f) passe sur un mur sans escalier : %d points, vers %s" % [pa[0], pa[2], hits, pts[0]])
	print("CHECK chemins sur un mur sans escalier : %d" % over_wall)
	var bad_stair := 0
	for st: Array in stairs:
		for h: Array in houses:
			var inter := Geometry2D.intersect_polygons(h[1], st[1])
			var a := 0.0
			for ip: PackedVector2Array in inter:
				a += absf(BastidePolygon.signed_area(ip))
			if a > 0.05:
				bad_stair += 1
				print("CHECK escalier (palier %d) dans maison %d : %.2f m², vers %s ; escalier %s" % [st[0], h[0], a, h[1][0], st[2]])
	var bad_house := 0
	for i in houses.size():
		for j in range(i + 1, houses.size()):
			var inter := Geometry2D.intersect_polygons(houses[i][1], houses[j][1])
			var a := 0.0
			for ip: PackedVector2Array in inter:
				a += absf(BastidePolygon.signed_area(ip))
			if a > 0.3:
				bad_house += 1
				print("CHECK maisons %d et %d se chevauchent : %.2f m²" % [houses[i][0], houses[j][0], a])
	var bad_path := 0
	for pa: Array in paths:
		var line: PackedVector2Array = pa[1]
		for h: Array in houses:
			var core := Geometry2D.offset_polygon(h[1], -0.6)
			if core.is_empty():
				continue
			var hit := false
			for k in range(line.size() - 1):
				if not Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([line[k], line[k + 1]]), core[0]).is_empty():
					hit = true
					break
			if hit:
				bad_path += 1
				print("CHECK chemin %d traverse la maison %d vers %s" % [pa[0], h[0], h[1][0]])
	var far_door := 0
	for h: Array in houses:
		var node := site.node_of(int(h[0])) as BastideBuilding
		if node == null:
			continue
		for dd: Dictionary in node.describe().get("doors", []):
			var dp: Vector3 = dd["pos"]
			var d2 := Vector2(dp.x, dp.z)
			var best := INF
			for pa: Array in paths:
				var line: PackedVector2Array = pa[1]
				for k in range(line.size() - 1):
					best = minf(best, d2.distance_to(Geometry2D.get_closest_point_to_segment(d2, line[k], line[k + 1])) - float(pa[2]) * 0.5)
			if best > 1.5:
				far_door += 1
				print("CHECK porte loin d'une rue : maison %d, %.1f m, porte %s vers %s" % [h[0], best, dp, dd["out"]])
	print("CHECK portes à plus d'1,5 m d'un chemin : %d" % far_door)
	print("CHECK bilan : %d maisons, %d escaliers ; escalier dans une maison : %d, maisons qui se chevauchent : %d, chemins dans une maison : %d" \
		% [houses.size(), stairs.size(), bad_stair, bad_house, bad_path])



## Une vue par escalier de palier : d'en bas (comme en promenade) et d'en haut, pour
## repérer à l'œil les raccords ratés (marches sous le palier, rochers, vides).
func _stair_views(site: BastideBuildSite, cam: Camera3D, out_dir: String) -> void:
	var terrain := get_root().find_children("*", "BastideTerrain", true, false)
	var field: BastideHeightField = (terrain[0] as BastideTerrain).field if not terrain.is_empty() else null
	var k := 0
	for id in site.ids():
		var r: Dictionary = site.get_record(id)
		var nd := site.node_of(id)
		if r.get("kind") != "plateau" or nd == null:
			continue
		var level := float(r.get("level", 0.0))
		for st: Dictionary in nd.last_anchors.get("stair_list", []):
			var x: Vector2 = st["x"]
			var n: Vector2 = st["n"]
			var run := int(st["count"]) * BastidePlateauShape.RUN
			var g := float(st["ground"])
			var up := field.height(x.x - n.x * 3.0, x.y - n.y * 3.0) if field else level
			var low := field.height(x.x + n.x * (run + 2.0), x.y + n.y * (run + 2.0)) if field else g
			print("escalier %d (palier %d) : haut %.2f, sol au-dessus %.2f, bas %.2f, sol au pied %.2f, %d marches" % [k, id, level, up, g, low, int(st["count"])])
			if OS.has_environment("STAIR_ONLY") and not str(k) in OS.get_environment("STAIR_ONLY").split(","):
				k += 1
				continue
			var tt := Vector2(-n.y, n.x)
			if OS.has_environment("STAIR_WHO"):
				for side in [-1.0, 1.0]:
					for dn in [-1.5, 0.5, 2.0]:
						var q: Vector2 = x + n * dn + tt * side * (float(st["hw"]) + 1.2)
						var who: Array = []
						for id2 in site.ids():
							var nd2 := site.node_of(id2)
							if nd2 == null:
								continue
							for gi in BastideResultApplier.geometry(nd2):
								var bb: AABB = gi.global_transform * gi.get_aabb()
								if bb.position.x <= q.x and q.x <= bb.end.x and bb.position.z <= q.y and q.y <= bb.end.z and bb.size.x < 60.0:
									who.append("%s:%d" % [site.get_record(id2).get("kind"), id2])
									break
						print("  autour (côté %d, n %.1f) %s sol %.2f : %s" % [side, dn, q, field.height(q.x, q.y) if field else 0.0, who])
			for v in (4 if OS.has_environment("STAIR_SIDES") else 2):
				var eye: Vector2 = [x + n * (run + 4.0), x - n * 5.0, x + n * (run * 0.5) + tt * 9.0, x + n * (run * 0.5) - tt * 9.0][v]
				var ey: float = [low + 1.7, up + 2.2, level + 5.0, level + 5.0][v]
				var at: Vector2 = [x - n * 2.0, x + n * (run * 0.6), x + n * (run * 0.4), x + n * (run * 0.4)][v]
				var ay: float = [level + 0.6, g + 0.3, g + 0.5, g + 0.5][v]
				cam.fov = 62.0
				if v == 2 and OS.has_environment("STAIR_TOP"):
					# Vue de dessus (nord de l'image = vers le haut de l'escalier).
					var mid: Vector2 = x + n * (run * 0.4)
					cam.look_at_from_position(Vector3(mid.x, level + 22.0, mid.y), Vector3(mid.x, level, mid.y), Vector3(-n.x, 0, -n.y))
				else:
					cam.look_at_from_position(Vector3(eye.x, ey, eye.y), Vector3(at.x, ay, at.y))
				for f in int(OS.get_environment("VIEW_FRAMES")) if OS.has_environment("VIEW_FRAMES") else 10:
					await process_frame
				get_root().get_viewport().get_texture().get_image().save_png(out_dir.path_join("esc_%02d_%s.png" % [k, ["bas", "haut", "cote_a", "cote_b"][v]]))
			k += 1
