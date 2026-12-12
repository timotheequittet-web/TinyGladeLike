extends Node3D
## Démo des étapes 4 à 6 : construire soi-même, en jeu, à la souris.
##
## Le hameau de départ sort de terre au lancement ; ensuite, à toi : dessine des
## murets, tire des maisons, agrandis-les en L, trace des chemins, pose des torii,
## plante des massifs et des arbres, pose des terrasses et des engawa, retouche
## avec les poignées. Un muret traversé par un chemin s'ouvre en portail. Le jardin
## (galets, plantes au pied des murs) pousse tout seul.
## L'interface est construite ici, en code, pour rester légère et discrète.

const JAPANESE := preload("res://addons/bastide/styles/presets/japanese_wood.tres")
const MEDIEVAL := preload("res://addons/bastide/styles/presets/medieval_stone.tres")
const SAVE_PATH := "user://bastide_chantier.json"

@onready var site: BastideBuildSite = $Chantier
@onready var tool: BastideBuildTool = $Outil
@onready var camera: BastideOrbitCamera = $Camera
@onready var ambience: Node = $Ambiance

## Objets de décor posés à la main : le calque qui les dessine, l'outil qui les pose,
## les vignettes du catalogue.
var decor_layer: BastideDecorLayer
var decor_tool: BastideDecorTool
var decor_icons: BastideDecorIcons

var _ui: CanvasLayer
var _hint: Label
var _hint_tween: Tween
var _mode_buttons := {}
var _variant_buttons := {}
var _variant_panel: PanelContainer
var _forest_buttons := {}
var _forest_panel: PanelContainer
var _pond_buttons := {}
var _pond_panel: PanelContainer
var _farm_buttons := {}
var _farm_panel: PanelContainer
var _style_buttons := {}
var _undo_btn: Button
var _redo_btn: Button
var _walk_btn: Button
var _sel_panel: PanelContainer
var _floor_box: HBoxContainer
var _color_row: HBoxContainer
var _color_boxes := {}     # "wall" / "wood" / "roof" -> HBoxContainer des pastilles
var _color_labels := {}    # "wall" / "wood" / "roof" -> Label
var _color_key := ""
var _toast: Label
var _ui_visible := true
var _decor_panel: PanelContainer
var _decor_grid: GridContainer
var _decor_tabs := {}
var _decor_items := {}
var _decor_cat := "lumieres"
var _decor_brush_seen := ""
var _decor_hand: Button
var _decor_eraser: Button
var _decor_opts: HBoxContainer
var _decor_name: Label
var _decor_turn: HBoxContainer
var _decor_shape: Button
var _decor_swatches: HBoxContainer
var _decor_remove: Button
var _decor_tween: Tween
var _hint_margin := 140.0

## Les villes du joueur (« Mes villes », sauvegarde automatique). Null quand la
## scène est pilotée par un script d'outil : captures et parties jouées veulent
## toujours le hameau de départ, jamais la dernière ville de quelqu'un.
var towns: BastideTownStore
var town_name := ""
const AUTOSAVE_EVERY := 120.0
var _dirty := false
var _autosave_wait := AUTOSAVE_EVERY
var _save_task := -1
var _save_result := []
var _save_name := ""
var _saved_at := 0
var _status_wait := 0.0
var _town_title: Label
var _town_status: Label
var _towns_dim: Control
var _towns_rows: VBoxContainer
var _towns_picked := ""
var _town_edit: LineEdit
var _towns_actions: Array[Button] = []
var _town_delete: Button
var _clear_btn: Button


## Le hameau de départ est dessiné un tiers plus grand que ses coordonnées
## d'origine : pièces plus vastes, escaliers qui prennent moins de place.
const VILLAGE_SCALE := 1.3


## Hameau de départ (coordonnées du chantier = monde).
func _starting_village() -> Array:
	# Scripts de captures qui posent leur propre scène : pas de hameau de départ
	# (l'effacer pendant qu'il se construit peut geler sous un rendu lent).
	if OS.has_environment("BASTIDE_NO_VILLAGE"):
		return []
	var out := _village_plan()
	for rec: Dictionary in out:
		rec["points"] = (rec["points"] as Array).map(func(p: Array) -> Array:
			return [p[0] * VILLAGE_SCALE, p[1], p[2] * VILLAGE_SCALE])
	return out


func _village_plan() -> Array:
	var j := JAPANESE.resource_path
	return [
		{"kind": "house", "seed": 12, "floors": 2, "style": j, "door": 2,
			"points": [[-9, 0, -6], [1, 0, -6], [1, 0, 0], [-9, 0, 0]]},
		{"kind": "house", "seed": 31, "floors": 1, "style": j, "door": 2,
			"points": [[6, 0, -11], [14, 0, -11], [14, 0, 3], [9, 0, 3], [9, 0, -5], [6, 0, -5]]},
		# Le grand muret à petit toit : le chemin le traverse, un portail s'y ouvre.
		{"kind": "wall", "seed": 4, "height": 1.9, "style": j, "closed": false,
			"points": [[-13, 0, -1], [-13.5, 0, 5], [-10, 0, 8.5], [-4, 0, 9], [2, 0, 9], [7, 0, 8.4], [10.5, 0, 6.5]]},
		# Engawa le long de la façade de la grande maison, à gauche de la porte.
		{"kind": "terrace", "seed": 8, "style": j, "entry": -1,
			"points": [[-8.7, 0, 0.3], [-4.6, 0, 0.3], [-4.6, 0, 1.8], [-8.7, 0, 1.8]]},
		# Le chemin qui monte vers le hameau, et sa branche vers la seconde maison.
		{"kind": "path", "seed": 5, "style": j,
			"points": [[-1, 0, 26], [0.5, 0, 18], [-0.6, 0, 11], [-2.2, 0, 5], [-4, 0, 2.6]]},
		{"kind": "path", "seed": 6, "style": j,
			"points": [[-1.6, 0, 6.6], [3, 0, 6.4], [8, 0, 5.6], [11.5, 0, 4.8]]},
		{"kind": "torii", "seed": 2, "style": j, "points": [[-1.7, 0, 15.3], [1.35, 0, 14.6]]},
		# Clôture de bambou entre les deux maisons : elle s'ouvre pour le chemin.
		{"kind": "fence", "seed": 3, "variant": 1, "style": j, "closed": false,
			"points": [[3.6, 0, -9], [3.4, 0, -2], [3.8, 0, 3], [3.4, 0, 8.6]]},
		# Muret de pierres sèches au bord du pré.
		{"kind": "fence", "seed": 9, "variant": 0, "style": j, "closed": false,
			"points": [[-5, 0, 17], [-10, 0, 15.5], [-14.5, 0, 12], [-17, 0, 7]]},
		{"kind": "plants", "seed": 21, "style": j, "points": [[5, 0, 12.5], [8.5, 0, 11.5], [12, 0, 9]]},
		{"kind": "plants", "seed": 14, "style": j, "points": [[-9.8, 0, 4.4]]},
		{"kind": "plants", "seed": 27, "style": j, "points": [[4.2, 0, 16.5]]},
		{"kind": "plants", "seed": 33, "style": j, "points": [[-11.5, 0, -4.5]]},
		# Terrasse au bord de l'étang, et le chemin qui y mène.
		{"kind": "terrace", "seed": 17, "style": j, "entry": -1,
			"points": [[-22.8, 0, 13.8], [-18.8, 0, 13.8], [-18.8, 0, 16.8], [-22.8, 0, 16.8]]},
		{"kind": "path", "seed": 19, "style": j,
			"points": [[0.3, 0, 20], [-6, 0, 20.8], [-12, 0, 19.2], [-16.8, 0, 16.4]]},
		# La forêt mêlée qui ferme le hameau au nord (arbres d'Onsen) : on peut s'y promener.
		{"kind": "forest", "seed": 41, "style": j, "closed": true, "forest_kind": 0,
			"points": [[-34, 0, -16], [-12, 0, -15], [4, 0, -17], [22, 0, -16], [36, 0, -20], [38, 0, -44], [10, 0, -52], [-20, 0, -50], [-38, 0, -38]]},
		# Silhouettes : une tour de guet à l'ouest (choisie d'office par sa petite base
		# carrée), un kura à l'est de la longue maison.
		{"kind": "house", "seed": 23, "style": j, "door": 2,
			"points": [[-18.5, 0, -9], [-14.3, 0, -9], [-14.3, 0, -4.8], [-18.5, 0, -4.8]]},
		{"kind": "house", "seed": 44, "style": j, "door": 3, "shape": BastideSilhouette.Kind.KURA,
			"points": [[19.5, 0, -7], [25.5, 0, -7], [25.5, 0, -2.6], [19.5, 0, -2.6]]},
		# (en dernier : les parties scriptées repèrent les autres structures par leur rang)
		# L'étang du jardin, creusé dans le replat à l'ouest : koï, iris, nénuphars.
		{"kind": "pond", "seed": 52, "style": j, "closed": true, "pond_kind": 0,
			"points": [[-35, 0, 12.5], [-31, 0, 9.6], [-25.5, 0, 10.2], [-22, 0, 12.0], [-21.4, 0, 15.2],
				[-22.8, 0, 19.6], [-27.5, 0, 22.2], [-33.5, 0, 20.5], [-36.2, 0, 16.5]]},
		# Le potager du hameau, au sud de l'étang : planches, légumes, clôture de bambou.
		{"kind": "farm", "seed": 58, "style": j, "closed": true, "farm_kind": 0,
			"points": [[-24.5, 0, 26.5], [-12.5, 0, 26.0], [-11.8, 0, 34.0], [-24.0, 0, 34.5]]},
	]


## Décor du hameau de départ, posé une fois les maisons sorties de terre : de quoi
## donner des idées (le marché, les lanternes du chemin, la barque sur l'étang…).
## [sorte, x, z, angle en degrés, taille, teinte (rang dans la palette, -1 : celle
## d'origine), forme, posé sur une terrasse]. Coordonnées du monde.
const VILLAGE_DECOR := [
	# Le chemin qui monte au hameau : lanternes de pierre, bannières au torii.
	["lanterne_pierre", -2.9, 30.9, 0, 1.0, -1, 0, false],
	["lanterne_pierre", 2.1, 27.6, 0, 1.0, -1, 0, false],
	["lanterne_pierre", -1.9, 17.4, 0, 1.0, -1, 0, false],
	["lanterne_pierre", 1.3, 13.7, 0, 1.0, -1, 0, false],
	["nobori", -4.0, 20.6, 10, 1.0, 0, 0, false],
	["nobori", 3.5, 18.8, -10, 1.0, 1, 0, false],
	["panneau", 2.7, 23.0, -70, 1.0, -1, 0, false],
	# Le petit marché du pré, autour du puits.
	["puits", 9.0, 22.6, 20, 1.0, -1, 0, false],
	["etal", 9.4, 17.9, -20, 1.0, 0, 0, false],
	["etal", 13.6, 21.6, -80, 1.0, 1, 1, false],
	["etal", 11.2, 26.6, -150, 1.0, 3, 2, false],
	["caisses", 11.7, 18.9, 30, 1.0, -1, 1, false],
	["caisses", 14.6, 24.2, -15, 0.9, -1, 0, false],
	["tonneau", 7.3, 17.1, 0, 1.0, -1, 0, false],
	["tonneau", 7.9, 16.5, 40, 0.9, -1, 0, false],
	["tonneaux_sake", 14.2, 18.6, -40, 1.0, 0, 0, false],
	["jarre", 12.9, 27.4, 0, 1.0, 0, 0, false],
	["jarre", 13.6, 26.7, 0, 0.85, 2, 2, false],
	["charrette", 16.8, 15.4, 35, 1.0, -1, 0, false],
	["banc", 5.4, 20.0, 75, 1.0, -1, 0, false],
	["banc", 6.2, 25.4, 115, 1.0, -1, 0, false],
	["lampion", 7.0, 19.2, 150, 1.0, 0, 0, false],
	["lampion", 12.2, 23.9, 60, 1.0, 2, 0, false],
	["lampion", 8.6, 26.2, -40, 1.0, 1, 0, false],
	["tambour", 6.6, 28.6, 160, 1.0, -1, 0, false],
	["chat", 10.6, 20.3, -120, 1.0, 0, 0, false],
	["fleurs_pres", 7.6, 21.4, 0, 1.0, 0, 0, false],
	["fleurs_pres", 10.9, 24.3, 80, 1.1, 1, 0, false],
	["fleurs_pres", 12.6, 19.9, 200, 0.9, 2, 0, false],
	["fleurs_pres", 15.6, 22.9, 30, 1.0, 0, 0, false],
	["fleurs_pres", 8.3, 28.9, 140, 1.1, 3, 0, false],
	["fleurs_pres", 16.0, 26.3, 260, 1.0, 1, 0, false],
	# Devant la grande maison : pots, seau, bûcher ; sur l'engawa, le chat et sa lanterne.
	["pot_arbuste", -3.3, 0.8, 0, 1.0, 0, 0, false],
	["pot_fleurs", -3.5, 2.1, 40, 1.0, 2, 1, false],
	["seau", -2.5, 0.7, 20, 1.0, -1, 0, false],
	["buches", 2.6, -4.6, 90, 1.0, -1, 0, false],
	["tonneau", 2.2, -1.6, 0, 1.0, -1, 0, false],
	["chat", -9.7, 1.5, 150, 1.0, 1, 1, true],
	["andon", -7.0, 0.9, 0, 1.0, -1, 0, true],
	["bonsai", -10.7, 0.9, 20, 1.0, 1, 0, true],
	["lanterne_neige", -5.6, 8.3, 30, 1.0, -1, 0, false],
	["koinobori", 7.4, 0.6, 200, 1.0, 0, 0, false],
	# La seconde maison : fleurs à la porte, linge qui sèche, nichoir.
	["pot_fleurs", 13.5, 4.7, 0, 1.0, 0, 0, false],
	["pot_fleurs", 16.4, 4.7, 90, 1.0, 3, 2, false],
	["sechoir", 21.6, 0.6, 80, 1.0, 1, 0, false],
	["nichoir", 20.4, 6.8, 190, 1.0, 2, 0, false],
	# Le kura et ses réserves, la tour et ses braseros.
	["tonneaux_sake", 24.0, -4.2, 90, 1.0, 0, 0, false],
	["caisses", 23.9, -8.3, 10, 1.0, -1, 2, false],
	["jarre", 23.5, -7.0, 0, 1.0, 5, 1, false],
	["brasero", -23.0, -4.9, 0, 1.0, -1, 0, false],
	["brasero", -19.7, -4.9, 0, 1.0, -1, 0, false],
	# L'étang : table de thé sur la terrasse, barque, lanternes et nénuphars sur l'eau.
	["table_basse", -27.2, 19.9, 0, 1.0, 1, 0, true],
	["andon", -25.2, 18.5, 0, 1.0, -1, 0, true],
	["pas_japonais", -22.5, 20.9, 30, 1.0, -1, 0, false],
	["pas_japonais", -23.2, 20.3, 110, 1.0, -1, 1, false],
	["lanterne_neige", -26.3, 16.2, 210, 1.0, -1, 0, false],
	["shishi", -29.5, 12.9, 160, 1.0, -1, 0, false],
	["rocher_mousse", -27.5, 14.3, 40, 1.0, -1, 1, false],
	["rocher_mousse", -26.8, 23.8, 200, 0.9, -1, 2, false],
	["barque", -38.0, 20.0, 50, 1.0, -1, 0, false],
	["lanterne_flottante", -34.0, 18.5, 0, 1.0, 1, 0, false],
	["lanterne_flottante", -36.5, 23.0, 40, 1.0, 0, 0, false],
	["lanterne_flottante", -40.2, 17.4, 90, 1.0, 3, 0, false],
	["lanterne_flottante", -41.6, 22.4, 10, 1.0, 1, 0, false],
	["lanterne_flottante", -33.4, 23.8, 70, 1.0, 2, 0, false],
	["nenuphar", -31.9, 17.3, 0, 1.0, 0, 0, false],
	["nenuphar", -32.7, 21.6, 120, 1.1, 1, 1, false],
	["nenuphar", -39.0, 24.6, 240, 1.0, 0, 2, false],
	["nenuphar", -42.6, 19.2, 60, 0.9, 4, 0, false],
	# Le long du chemin de l'étang : petit sanctuaire et ses Jizō.
	["hokora", -9.6, 29.8, 180, 1.0, -1, 0, false],
	["jizo", -8.3, 29.5, 185, 1.0, 0, 0, false],
	["jizo", -10.8, 29.6, 175, 1.0, 0, 1, false],
	["cairn", -17.2, 27.6, 0, 1.0, -1, 0, false],
	# Le potager : épouvantail et meules.
	["epouvantail", -23.5, 39.6, 170, 1.0, 1, 0, false],
	["meule", -12.4, 40.6, 0, 1.0, -1, 0, false],
	["meule", -10.9, 43.2, 90, 0.85, -1, 0, false],
	# Un cerisier et son banc au bout du pré, des bambous derrière le kura.
	["arbre_sakura", 21.0, 28.0, 40, 0.6, -1, 0, false],
	["banc", 19.4, 26.4, 130, 1.0, -1, 0, false],
	["bambous", 34.6, -2.0, 0, 1.0, -1, 0, false],
	["bambous", 35.5, -3.6, 90, 1.1, -1, 0, false],
	["bambous", 34.9, -5.2, 200, 0.9, -1, 0, false],
	["bambous", 35.9, -6.6, 300, 1.0, -1, 0, false],
]

## Vrai une fois le décor de départ posé (ou écarté par un chargement).
var decor_ready := false
var _decor_token := 0


## Pose le décor de départ quand le hameau est sorti de terre.
func _dress_village(count: int) -> void:
	_decor_token += 1
	var token := _decor_token
	var deadline := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if token != _decor_token:
			return
		var built := site.ids().size() >= count
		for id in site.ids():
			var node := site.node_of(id)
			built = built and node != null and not node.last_stats.is_empty() and node.scale.y > 0.995
		if built:
			break
	if token != _decor_token:
		return
	var rows := []
	for d: Array in VILLAGE_DECOR:
		var kind: String = d[0]
		var support := decor_layer.support_at(d[1], d[2]) if d[7] else {"on": 0, "lift": 0.0}
		var pal := BastideDecorCatalog.palette(kind)
		var tint := ""
		if int(d[5]) >= 0 and not pal.is_empty():
			tint = (pal[mini(int(d[5]), pal.size() - 1)] as Color).to_html(false)
		elif BastideDecorCatalog.default_tint(kind).a > 0.0:
			tint = BastideDecorCatalog.default_tint(kind).to_html(false)
		rows.append([kind, d[1], support["lift"], d[2], deg_to_rad(d[3]), d[4], tint, d[6], support["on"]])
	decor_layer.add_rows(rows)
	decor_ready = true
	# Ce décor fait partie de la ville : il partira avec la prochaine sauvegarde.
	_touch()


func _ready() -> void:
	var folder := _towns_dir()
	if folder != "":
		# Première fois : l'ancienne sauvegarde unique (Ctrl+S) devient une ville.
		var first_time := not DirAccess.dir_exists_absolute(folder)
		towns = BastideTownStore.new(folder)
		if first_time and FileAccess.file_exists(SAVE_PATH):
			var old: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
			if old is Array:
				old = {"version": 2, "structures": old, "decor": []}
			if old is Dictionary:
				towns.save_town("Ancien hameau", old)
	_setup_decor()
	_build_ui()
	_frontier()
	tool.style = JAPANESE
	site.garden_style = JAPANESE
	tool.hint_changed.connect(func(t: String) -> void:
		if not camera.walking:
			_show_hint(t))
	tool.mode_changed.connect(func(_m: int) -> void: _refresh_mode())
	tool.variant_changed.connect(func(_v: int) -> void: _refresh_mode())
	tool.forest_kind_changed.connect(func(_k: int) -> void: _refresh_mode())
	tool.pond_kind_changed.connect(func(_k: int) -> void: _refresh_mode())
	tool.farm_kind_changed.connect(func(_k: int) -> void: _refresh_mode())
	tool.selection_changed.connect(func(_id: int) -> void: _refresh_selection())
	tool.history_changed.connect(func(u: bool, r: bool) -> void:
		_undo_btn.disabled = not u
		_redo_btn.disabled = not r
		# Toute action (construire, décorer, annuler) : la ville est à enregistrer.
		if u or r:
			_touch())
	tool.placed.connect(func(_k: String) -> void: ambience.play_place())
	tool.edited.connect(func() -> void: ambience.play_edit())
	tool.removed.connect(func(_k: String) -> void: ambience.play_remove())
	decor_tool.tool_changed.connect(func(_t: int) -> void: _refresh_decor())
	decor_tool.brush_changed.connect(_refresh_decor)
	decor_tool.selection_changed.connect(func(_id: int) -> void: _refresh_decor())
	site.structure_changed.connect(func(_id: int) -> void: _refresh_selection())
	camera.walking_changed.connect(_on_walking)
	var day := get_node_or_null("JourNuit") as BastideDayNight
	if day:
		day.announced.connect(_toast_msg)
	_refresh_mode()
	_refresh_selection()
	_undo_btn.disabled = true
	_redo_btn.disabled = true
	# Arrivée en douceur : la caméra descend vers le hameau pendant qu'il sort de terre.
	camera.glide_to(Vector3(-1, 0, -1), 36.0, 14.0, 0.9)
	# La dernière ville du joueur revient ; sinon le hameau sort de terre, une
	# maison après l'autre.
	get_tree().create_timer(0.6).timeout.connect(_arrive)
	_show_hint(tool.current_hint())


func _arrive() -> void:
	if towns:
		var last := towns.last()
		var data: Variant = towns.load_town(last) if last != "" else null
		if data != null and load_data(data, 0.3):
			town_name = last
			_saved_at = int(FileAccess.get_modified_time(towns.path_of(last)))
			_refresh_town()
			return
		town_name = towns.unique_name("Mon hameau")
		_refresh_town()
	_raise_village()


## Le hameau de départ et son décor d'exemple.
func _raise_village() -> void:
	var data := _starting_village()
	for i in data.size():
		data[i]["id"] = i + 1
	site.from_data(data, true, 0.3)
	if data.is_empty() or OS.has_environment("BASTIDE_NO_DECOR"):
		decor_ready = true
	else:
		_dress_village(data.size())


## Le flou lointain commence juste derrière ce qu'on regarde : le hameau reste net,
## les collines et la forêt du fond s'adoucissent.
func _process(_delta: float) -> void:
	var attrs := camera.attributes as CameraAttributesPractical
	if attrs:
		var focus := 38.0 if camera.walking else camera.distance + 28.0
		attrs.dof_blur_far_distance = lerpf(attrs.dof_blur_far_distance, focus, 0.1)
	if towns:
		_tick_towns(_delta)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		if k.physical_keycode == KEY_H:
			_ui_visible = not _ui_visible
			for c in _ui.get_children():
				var tw := create_tween()
				tw.tween_property(c, "modulate:a", 1.0 if _ui_visible else 0.0, 0.3)
		elif k.keycode == KEY_TAB and not camera.walking:
			_pick_style(BastideStyleCatalog.next(tool.style, -1 if k.shift_pressed else 1))
			get_viewport().set_input_as_handled()
		elif (k.ctrl_pressed or k.meta_pressed) and k.keycode == KEY_S:
			if towns:
				save_town()
				_toast_msg("« %s » est enregistrée" % town_name)
			else:
				_save()
			get_viewport().set_input_as_handled()
		elif (k.ctrl_pressed or k.meta_pressed) and (k.keycode == KEY_O or k.keycode == KEY_L):
			if towns:
				_show_towns(true)
			else:
				_load()
			get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	# Échap referme « Mes villes », même quand on écrit dans le champ du nom.
	if _towns_dim and _towns_dim.visible and event.is_action_pressed("ui_cancel"):
		_show_towns(false)
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if towns == null:
		return
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		# On ferme le jeu : la ville part sur le disque avant tout le reste.
		_finish_save()
		if _dirty:
			save_town(true)
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		# Le joueur passe à autre chose : c'est le bon moment pour enregistrer.
		if _dirty and _save_task < 0:
			save_town()


## Le monde s'étend quand on construit au bord (voir BastideFrontier).
func _frontier() -> void:
	var fr := BastideFrontier.new()
	fr.name = "Frontiere"
	fr.site = site
	fr.camera = camera
	add_child(fr)
	var decor := get_node_or_null("Decor")
	fr.extended.connect(func(center: Vector2, radius: float) -> void:
		if decor and decor.has_method("open_clearing"):
			decor.open_clearing(center, radius, fr)
		var where := BastideFrontier.cardinal(center)
		_toast_msg("De nouvelles terres s'ouvrent %s%s" % ["à l'" if where in ["est", "ouest"] else "au ", where]))


# --- Sauvegarde -----------------------------------------------------------------

## Tout le hameau en données simples : les structures et les objets de décor.
func save_data() -> Dictionary:
	return {"version": 2, "name": town_name, "view": camera.get_view(),
		"structures": site.to_data(), "decor": decor_layer.to_data()}


## Remet le hameau dans l'état de `data` (format actuel, ou l'ancien : la seule
## liste des structures). Renvoie false si les données sont illisibles.
func load_data(data: Variant, stagger := 0.25) -> bool:
	var structures: Variant = data
	var objects: Variant = []
	if data is Dictionary:
		structures = (data as Dictionary).get("structures")
		objects = (data as Dictionary).get("decor", [])
	if not structures is Array:
		return false
	tool.select(-1)
	decor_tool.select(-1)
	_decor_token += 1   # le décor de départ ne viendra plus se poser par-dessus
	decor_ready = true
	# Une grande ville ne met pas une minute à reparaître : l'arrivée dure 3 s au plus.
	var n := (structures as Array).size()
	var step := minf(stagger, 3.0 / maxf(n, 1.0))
	site.from_data(structures, true, step)
	decor_layer.from_data(objects if objects is Array else [])
	tool.clear_history()
	_dirty = false
	# La caméra retrouve le point de vue enregistré, une fois les terres rouvertes
	# (elles s'ouvrent avec les structures, et la caméra ne sort pas des terres).
	var view: Variant = (data as Dictionary).get("view") if data is Dictionary else null
	if view is Array and (view as Array).size() >= 4:
		var token := _decor_token
		get_tree().create_timer(step * n + 0.4).timeout.connect(func() -> void:
			if token == _decor_token and not camera.walking:
				camera.glide_to(Vector3(float(view[0]), 0, float(view[1])), float(view[2]), float(view[3]), 1.4))
	return true


func _save() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		_toast_msg("Impossible d'enregistrer")
		return
	f.store_string(JSON.stringify(save_data(), "\t"))
	_toast_msg("Hameau enregistré")


func _load() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		_toast_msg("Aucun hameau enregistré pour l'instant")
		return
	if not load_data(JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))):
		_toast_msg("Fichier illisible")
		return
	_toast_msg("Hameau rechargé")


# --- Mes villes -------------------------------------------------------------------

## Dossier des villes du joueur ("" : pas de villes). BASTIDE_VILLES le choisit
## (essais) ; sous un script d'outil (godot -s …), il n'y en a pas.
func _towns_dir() -> String:
	if OS.has_environment("BASTIDE_VILLES"):
		return OS.get_environment("BASTIDE_VILLES")
	return "" if get_tree().get_script() != null else "user://villes"


## La ville vient de changer : elle sera enregistrée toute seule.
func _touch() -> void:
	if towns and not _dirty:
		_dirty = true
		_autosave_wait = AUTOSAVE_EVERY
		_refresh_town()


func _tick_towns(delta: float) -> void:
	if _save_task >= 0 and WorkerThreadPool.is_task_completed(_save_task):
		_finish_save()
	if _dirty and _save_task < 0:
		_autosave_wait -= delta
		# Jamais au milieu d'un geste : on attend que la souris soit relâchée.
		if _autosave_wait <= 0.0 and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			save_town()
	_status_wait -= delta
	if _status_wait <= 0.0:
		_status_wait = 15.0
		_refresh_town()


## Enregistre la ville ouverte. D'ordinaire l'écriture part sur un fil de calcul
## (aucun à-coup à l'écran) ; `wait` l'attend, pour la fermeture du jeu.
func save_town(wait := false) -> void:
	if towns == null or town_name == "":
		return
	_finish_save()
	var data := save_data()
	_dirty = false
	_autosave_wait = AUTOSAVE_EVERY
	_save_name = town_name
	if wait:
		_after_save(towns.save_town(_save_name, data))
		return
	var store := towns
	var town := _save_name
	var result := [OK]
	_save_result = result
	_save_task = WorkerThreadPool.add_task(func() -> void: result[0] = store.save_town(town, data))


## Attend la fin de l'écriture en cours, s'il y en a une.
func _finish_save() -> void:
	if _save_task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_save_task)
	_save_task = -1
	_after_save(_save_result[0])


func _after_save(err: Error) -> void:
	if err == OK:
		_saved_at = int(Time.get_unix_time_from_system())
		towns.set_last(_save_name)
	else:
		# Rien n'est perdu : l'ancienne sauvegarde est intacte, on réessaiera.
		_dirty = true
		_autosave_wait = 30.0
		if is_inside_tree():
			_toast_msg("La ville n'a pas pu être enregistrée (disque plein ?)")
	if is_inside_tree():
		_refresh_town()


## Le nom de la ville et l'état de sa sauvegarde, en haut à gauche.
func _refresh_town() -> void:
	if towns == null or _town_title == null:
		return
	_town_title.text = town_name
	if _save_task >= 0:
		_town_status.text = "Enregistrement…"
	elif _saved_at > 0:
		_town_status.text = "Enregistrée %s  ·  sauvegarde automatique" % BastideTownStore.ago(_saved_at)
	else:
		_town_status.text = "Sauvegarde automatique : rien à faire, elle s'enregistre toute seule"


## Ouvre ou referme le panneau « Mes villes ». Ouvert, on ne construit pas.
func _show_towns(on: bool) -> void:
	if towns == null or _towns_dim == null or _towns_dim.visible == on:
		return
	_towns_dim.visible = on
	if on:
		tool.cancel_draft()
		_town_edit.text = town_name
		_towns_picked = ""
		_fill_towns()
	else:
		_town_edit.release_focus()
	var busy := on or camera.walking
	tool.set_process_unhandled_input(not busy)
	decor_tool.set_suspended(busy)


func _fill_towns() -> void:
	for c in _towns_rows.get_children():
		_towns_rows.remove_child(c)
		c.queue_free()
	var others := 0
	for t: Dictionary in towns.list():
		var town: String = t["name"]
		if town.to_lower() == town_name.to_lower():
			continue
		others += 1
		var b := Button.new()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text = "%s      ·      %s" % [town, BastideTownStore.ago(int(t["modified"]))]
		b.button_pressed = town == _towns_picked
		b.pressed.connect(func() -> void:
			_towns_picked = town
			_fill_towns())
		_towns_rows.add_child(b)
	if others == 0:
		var none := Label.new()
		none.text = "Pas encore d'autre ville. Crée-en une juste en dessous."
		none.add_theme_font_size_override("font_size", 15)
		none.add_theme_color_override("font_color", Color(INK, 0.6))
		_towns_rows.add_child(none)
	for b in _towns_actions:
		b.disabled = _towns_picked == ""
	_town_delete.text = "Supprimer"


## Donne à la ville ouverte le nom écrit dans le champ.
func _rename_town() -> void:
	var want := BastideTownStore.clean_name(_town_edit.text)
	if want == "":
		_toast_msg("Donne un nom à ta ville")
		return
	if want == town_name:
		_town_edit.release_focus()
		return
	_finish_save()
	if towns.has(town_name):
		var got := towns.rename(town_name, want)
		if got == "":
			_toast_msg("Une autre ville s'appelle déjà « %s »" % want)
			return
		town_name = got
	elif towns.has(want):
		_toast_msg("Une autre ville s'appelle déjà « %s »" % want)
		return
	else:
		town_name = want
	# Le nouveau nom part aussi dans le fichier.
	save_town()
	_town_edit.text = town_name
	_town_edit.release_focus()
	_refresh_town()
	_toast_msg("Ta ville s'appelle « %s »" % town_name)


## Enregistre la ville ouverte avant de la quitter pour une autre.
func _leave_town() -> void:
	_finish_save()
	if _dirty or not towns.has(town_name):
		save_town(true)


func _open_town(town: String) -> void:
	if town == "":
		return
	_leave_town()
	var data: Variant = towns.load_town(town)
	if data == null or not load_data(data):
		_toast_msg("« %s » est illisible" % town)
		return
	town_name = town
	towns.set_last(town)
	_saved_at = int(FileAccess.get_modified_time(towns.path_of(town)))
	_show_towns(false)
	_refresh_town()
	_toast_msg("Te revoilà à « %s »" % town)


## Une nouvelle ville : avec le hameau de départ, ou sur un pré vide.
func _new_town(with_village: bool) -> void:
	_leave_town()
	load_data({"version": 2, "structures": [], "decor": []})
	town_name = towns.unique_name("Nouvelle ville")
	_saved_at = 0
	camera.glide_to(Vector3(-1, 0, -1), 36.0, 14.0)
	if with_village:
		_raise_village()
	# Elle existe tout de suite dans la liste, même si on n'y a encore rien fait.
	save_town()
	_refresh_town()
	_towns_picked = ""
	_fill_towns()
	# Le joueur peut la nommer aussitôt : le champ est prêt, son nom sélectionné.
	_town_edit.text = town_name
	_town_edit.grab_focus()
	_town_edit.select_all()
	_toast_msg("Nouvelle ville : donne-lui un nom, puis Entrée")


func _copy_town() -> void:
	if _towns_picked == "":
		return
	var copy := towns.duplicate_town(_towns_picked)
	if copy == "":
		_toast_msg("La copie n'a pas pu se faire")
		return
	_fill_towns()
	_toast_msg("Copie faite : « %s »" % copy)


## Deux clics pour supprimer ; la ville part dans la corbeille du jeu.
func _delete_town() -> void:
	if _towns_picked == "":
		return
	if _town_delete.text == "Supprimer":
		_town_delete.text = "Supprimer « %s » ?" % _towns_picked
		get_tree().create_timer(4.0).timeout.connect(func() -> void: _town_delete.text = "Supprimer")
		return
	var gone := _towns_picked
	if towns.remove(gone):
		_toast_msg("« %s » est partie dans la corbeille du jeu" % gone)
	_towns_picked = ""
	_fill_towns()


func _build_towns_ui(root: Control) -> void:
	# Voile : pendant qu'on choisit une ville, les clics ne construisent rien.
	var dim := ColorRect.new()
	dim.color = Color(0.1, 0.08, 0.06, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.visible = false
	root.add_child(dim)
	_towns_dim = dim
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style(0.97))
	panel.custom_minimum_size = Vector2(620, 0)
	center.add_child(panel)
	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 14)
	panel.add_child(pad)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	pad.add_child(vb)
	var title := Label.new()
	title.text = "Mes villes"
	title.add_theme_font_size_override("font_size", 24)
	vb.add_child(title)

	var small := func(text: String) -> Label:
		var l := Label.new()
		l.text = text
		l.add_theme_font_size_override("font_size", 14)
		l.add_theme_color_override("font_color", Color(INK, 0.62))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		return l

	# La ville ouverte : son nom se change ici.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	vb.add_child(row)
	var lab := Label.new()
	lab.text = "Ville ouverte"
	row.add_child(lab)
	_town_edit = LineEdit.new()
	_town_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_town_edit.max_length = BastideTownStore.MAX_NAME
	_town_edit.placeholder_text = "Le nom de ta ville"
	_town_edit.select_all_on_focus = true
	_town_edit.text_submitted.connect(func(_t: String) -> void: _rename_town())
	row.add_child(_town_edit)
	_button(row, "Renommer", _rename_town)
	vb.add_child(small.call("Elle s'enregistre toute seule : toutes les deux minutes, et quand tu quittes le jeu."))

	vb.add_child(HSeparator.new())
	var other := Label.new()
	other.text = "Autres villes"
	vb.add_child(other)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 190)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)
	_towns_rows = VBoxContainer.new()
	_towns_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_towns_rows.add_theme_constant_override("separation", 3)
	scroll.add_child(_towns_rows)
	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 6)
	vb.add_child(acts)
	_towns_actions = [_button(acts, "Ouvrir", func() -> void: _open_town(_towns_picked)),
		_button(acts, "Faire une copie", _copy_town)]
	_town_delete = _button(acts, "Supprimer", _delete_town)
	_towns_actions.append(_town_delete)

	vb.add_child(HSeparator.new())
	var fresh := Label.new()
	fresh.text = "Nouvelle ville"
	vb.add_child(fresh)
	var news := HBoxContainer.new()
	news.add_theme_constant_override("separation", 6)
	vb.add_child(news)
	_button(news, "Avec le hameau de départ", func() -> void: _new_town(true))
	_button(news, "Sur un pré vide", func() -> void: _new_town(false))
	vb.add_child(small.call("La ville ouverte est enregistrée avant d'en ouvrir ou d'en créer une autre."))

	vb.add_child(HSeparator.new())
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	vb.add_child(foot)
	_button(foot, "Ouvrir le dossier des villes", func() -> void: OS.shell_open(ProjectSettings.globalize_path(towns.dir)))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(gap)
	_button(foot, "Fermer  Échap", func() -> void: _show_towns(false))


# --- Objets de décor ------------------------------------------------------------

func _setup_decor() -> void:
	decor_layer = BastideDecorLayer.new()
	decor_layer.name = "Objets"
	decor_layer.site = site
	add_child(decor_layer)
	decor_tool = BastideDecorTool.new()
	decor_tool.name = "OutilDecor"
	decor_tool.build = tool
	decor_tool.layer = decor_layer
	add_child(decor_tool)
	decor_icons = BastideDecorIcons.new()
	decor_icons.name = "Vignettes"
	add_child(decor_icons)
	# Les lanternes posées éclairent, l'herbe s'écarte sous les objets.
	var life := get_node_or_null("Vie") as BastideLife
	if life:
		life.decor = decor_layer
	var grass := get_node_or_null("Herbe") as BastideGrass
	if grass:
		grass.decor = decor_layer


## Panneau du catalogue : gestes (main, gomme), catégories, vignettes, réglages.
func _build_decor_ui(root: Control) -> void:
	_decor_panel = PanelContainer.new()
	_decor_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_KEEP_SIZE, 84)
	_decor_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_decor_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_decor_panel.visible = false
	_decor_panel.modulate.a = 0.0
	root.add_child(_decor_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_decor_panel.add_child(vb)
	# Ligne 1 : les gestes, puis les catégories.
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 4)
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(top)
	_decor_hand = _button(top, "Main", func() -> void: decor_tool.tool = BastideDecorTool.Tool.HAND, true)
	_decor_hand.tooltip_text = "Prendre un objet posé : le déplacer, le tourner, le recolorer"
	_decor_eraser = _button(top, "Gomme  X", func() -> void: decor_tool.tool = BastideDecorTool.Tool.ERASER, true)
	_decor_eraser.tooltip_text = "Retirer les objets en passant dessus"
	_sep(top)
	for c: Array in BastideDecorCatalog.CATEGORIES:
		var key: String = c[0]
		_decor_tabs[key] = _button(top, c[1], func() -> void: _show_decor_cat(key), true)
	# Ligne 2 : les vignettes de la catégorie.
	_decor_grid = GridContainer.new()
	_decor_grid.columns = 12
	_decor_grid.add_theme_constant_override("h_separation", 4)
	_decor_grid.add_theme_constant_override("v_separation", 4)
	_decor_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(_decor_grid)
	# Ligne 3 : réglages de l'objet en main ou sélectionné.
	_decor_opts = HBoxContainer.new()
	_decor_opts.add_theme_constant_override("separation", 4)
	_decor_opts.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(_decor_opts)
	_decor_name = Label.new()
	_decor_name.add_theme_font_size_override("font_size", 16)
	_decor_opts.add_child(_decor_name)
	_button(_decor_opts, "−", func() -> void: decor_tool.resize(-1)).tooltip_text = "Plus petit"
	_button(_decor_opts, "+", func() -> void: decor_tool.resize(1)).tooltip_text = "Plus grand"
	_decor_turn = HBoxContainer.new()
	_decor_turn.add_theme_constant_override("separation", 4)
	_decor_opts.add_child(_decor_turn)
	var turn_label := Label.new()
	turn_label.text = "   Tourner"
	_decor_turn.add_child(turn_label)
	_button(_decor_turn, "‹", func() -> void: decor_tool.turn(1)).tooltip_text = "Vers la gauche (Maj + molette)"
	_button(_decor_turn, "›", func() -> void: decor_tool.turn(-1)).tooltip_text = "Vers la droite (Maj + molette)"
	_decor_shape = _button(_decor_opts, "Autre forme  R", decor_tool.next_variant)
	_decor_swatches = HBoxContainer.new()
	_decor_swatches.add_theme_constant_override("separation", 5)
	_decor_opts.add_child(_decor_swatches)
	_decor_remove = _button(_decor_opts, "Retirer", decor_tool.delete_selected)
	_show_decor_cat(_decor_cat)


func _show_decor_cat(key: String) -> void:
	_decor_cat = key
	for k: String in _decor_tabs:
		(_decor_tabs[k] as Button).set_pressed_no_signal(k == key)
	for c in _decor_grid.get_children():
		_decor_grid.remove_child(c)
		c.queue_free()
	_decor_items.clear()
	for kind: String in BastideDecorCatalog.kinds(key):
		var b := Button.new()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(66, 66)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.tooltip_text = BastideDecorCatalog.display_name(kind)
		# Un fond à peine teinté : les objets clairs (pierre, papier) se détachent.
		var back := StyleBoxFlat.new()
		back.bg_color = Color(INK, 0.07)
		back.set_corner_radius_all(11)
		b.add_theme_stylebox_override("normal", back)
		var pic := TextureRect.new()
		pic.texture = decor_icons.texture(kind)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.set_anchors_preset(Control.PRESET_FULL_RECT)
		pic.offset_left = 3
		pic.offset_top = 3
		pic.offset_right = -3
		pic.offset_bottom = -3
		b.add_child(pic)
		b.pressed.connect(func() -> void: decor_tool.set_brush(kind))
		_decor_grid.add_child(b)
		_decor_items[kind] = b
	_refresh_decor()


## Une pastille de couleur de la palette.
func _swatch(c: Color, current: bool, on_pick: Callable = Callable()) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(26, 26)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = c
		sb.set_corner_radius_all(13)
		sb.set_content_margin_all(0)
		sb.set_border_width_all(3 if current else 1)
		sb.border_color = INK if current else Color(INK, 0.25)
		if state == "hover" and not current:
			sb.set_border_width_all(2)
			sb.border_color = Color(INK, 0.6)
		b.add_theme_stylebox_override(state, sb)
	b.pressed.connect(on_pick if on_pick.is_valid() else func() -> void: decor_tool.set_tint(c))
	return b


func _refresh_decor() -> void:
	if _decor_panel == null or _hint == null:
		return
	var on := tool.mode == BastideBuildTool.Mode.DECOR and not camera.walking
	if on != (_decor_panel.visible and _decor_panel.modulate.a > 0.5) or (_decor_tween and _decor_tween.is_running()):
		if _decor_tween:
			_decor_tween.kill()
		_decor_tween = create_tween()
		if on:
			_decor_panel.visible = true
			_decor_tween.tween_property(_decor_panel, "modulate:a", 1.0, 0.2)
		else:
			_decor_tween.tween_property(_decor_panel, "modulate:a", 0.0, 0.15)
			_decor_tween.tween_callback(func() -> void: _decor_panel.visible = false)
	var cur := decor_tool.current()
	var kind: String = cur["kind"]
	_decor_hand.set_pressed_no_signal(decor_tool.tool == BastideDecorTool.Tool.HAND)
	_decor_eraser.set_pressed_no_signal(decor_tool.tool == BastideDecorTool.Tool.ERASER)
	var brush := decor_tool.tool == BastideDecorTool.Tool.BRUSH
	# L'objet en main vient d'un autre onglet (pipette, raccourci) : on l'ouvre.
	if brush and decor_tool.kind != _decor_brush_seen:
		_decor_brush_seen = decor_tool.kind
		var cat := String(BastideDecorCatalog.entry(decor_tool.kind).get("cat", _decor_cat))
		if cat != _decor_cat and _decor_tabs.has(cat):
			_show_decor_cat(cat)
			return
	for k: String in _decor_items:
		(_decor_items[k] as Button).set_pressed_no_signal(brush and k == decor_tool.kind)
	# Réglages : seulement quand il y a quelque chose à régler.
	var has := kind != ""
	_decor_opts.modulate.a = 1.0 if has else 0.0
	for b in _decor_opts.find_children("*", "Button", true, false):
		(b as Button).disabled = not has
	if has:
		var selected: bool = cur["selected"]
		var scatter := BastideDecorCatalog.scatters(kind) and not selected
		_decor_name.text = "%s  ·  %d %%  " % [BastideDecorCatalog.display_name(kind),
				roundi(float(cur["size"]) / BastideDecorCatalog.default_scale(kind) * 100.0)]
		_decor_turn.visible = not scatter
		_decor_shape.visible = BastideDecorCatalog.variants(kind) > 1 or scatter
		_decor_shape.text = "Autre tirage  R" if scatter else "Autre forme  R"
		_decor_remove.visible = selected
		for c in _decor_swatches.get_children():
			_decor_swatches.remove_child(c)
			c.queue_free()
		var t: Color = cur["tint"]
		for c: Color in BastideDecorCatalog.palette(kind):
			var same := t.a > 0.0 and absf(c.r - t.r) + absf(c.g - t.g) + absf(c.b - t.b) < 0.02
			_decor_swatches.add_child(_swatch(c, same))
	_place_hint.call_deferred()


## L'aide contextuelle se range au-dessus du panneau ouvert.
func _place_hint() -> void:
	var margin := 140.0
	if tool.mode == BastideBuildTool.Mode.DECOR and not camera.walking:
		margin = 84.0 + _decor_panel.get_combined_minimum_size().y + 14.0
	elif tool.selected >= 0 and site.has(tool.selected):
		# Une maison sélectionnée a deux rangées (réglages, couleurs) : l'aide monte.
		margin = maxf(margin, 84.0 + _sel_panel.get_combined_minimum_size().y + 10.0)
	if is_equal_approx(margin, _hint_margin):
		return
	_hint_margin = margin
	var h := _hint.size.y
	var tw := create_tween().set_parallel()
	tw.tween_property(_hint, "offset_bottom", -margin, 0.2)
	tw.tween_property(_hint, "offset_top", -margin - h, 0.2)


# --- Interface ------------------------------------------------------------------

const INK := Color(0.24, 0.2, 0.17)
const PAPER := Color(0.98, 0.96, 0.91, 0.84)
const ACCENT := Color(0.78, 0.3, 0.2)


func _panel_style(alpha := 0.84) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(PAPER, alpha)
	sb.set_corner_radius_all(16)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.shadow_color = Color(0.2, 0.15, 0.1, 0.12)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 3)
	return sb


## `margin` : marge à gauche et à droite du texte des boutons (la barre d'outils,
## très garnie, en prend une plus étroite).
func _theme(margin := 14) -> Theme:
	var t := Theme.new()
	t.default_font_size = 16
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(1, 1, 1, 0)
	normal.set_corner_radius_all(11)
	normal.content_margin_left = margin
	normal.content_margin_right = margin
	normal.content_margin_top = 7
	normal.content_margin_bottom = 7
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(1, 1, 1, 0.55)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(ACCENT, 0.16)
	pressed.border_color = Color(ACCENT, 0.55)
	pressed.set_border_width_all(1)
	var disabled := normal.duplicate() as StyleBoxFlat
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("hover_pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		t.set_color(c, "Button", INK)
	t.set_color("font_pressed_color", "Button", ACCENT.darkened(0.2))
	t.set_color("font_hover_pressed_color", "Button", ACCENT.darkened(0.2))
	t.set_color("font_disabled_color", "Button", Color(INK, 0.3))
	t.set_color("font_color", "Label", INK)
	t.set_stylebox("panel", "PanelContainer", _panel_style())
	# Champ de texte (nom de la ville) : papier clair, liseré à la couleur d'accent.
	var field := StyleBoxFlat.new()
	field.bg_color = Color(1, 1, 1, 0.7)
	field.set_corner_radius_all(9)
	field.set_border_width_all(1)
	field.border_color = Color(INK, 0.25)
	field.content_margin_left = 10
	field.content_margin_right = 10
	field.content_margin_top = 6
	field.content_margin_bottom = 6
	var field_on := field.duplicate() as StyleBoxFlat
	field_on.border_color = Color(ACCENT, 0.8)
	field_on.set_border_width_all(2)
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", field_on)
	t.set_color("font_color", "LineEdit", INK)
	t.set_color("font_placeholder_color", "LineEdit", Color(INK, 0.4))
	t.set_color("caret_color", "LineEdit", INK)
	t.set_color("selection_color", "LineEdit", Color(ACCENT, 0.3))
	t.set_color("font_selected_color", "LineEdit", INK)
	var line := StyleBoxLine.new()
	line.color = Color(INK, 0.15)
	t.set_stylebox("separator", "HSeparator", line)
	return t


func _button(parent: Control, text: String, cb: Callable, toggle := false) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


## Carte du sélecteur de styles : icône dessinée et nom.
func _style_card(parent: Control, i: int) -> Button:
	var e: Dictionary = BastideStyleCatalog.ENTRIES[i]
	var st := BastideStyleCatalog.style(i)
	var b := Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(104, 92)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.tooltip_text = "%s : %s" % [e["name"], e["blurb"]]
	b.pressed.connect(func() -> void: _pick_style(st))
	var icon := Control.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 14
	icon.offset_right = -14
	icon.offset_top = 8
	icon.offset_bottom = -28
	icon.draw.connect(func() -> void:
		BastideStyleCatalog.draw_icon(icon, e["icon"], Rect2(Vector2.ZERO, icon.size), INK, e["color"]))
	b.add_child(icon)
	var lab := Label.new()
	lab.text = e["name"]
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lab.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	lab.offset_top = -27
	lab.offset_bottom = -5
	lab.add_theme_font_size_override("font_size", 15)
	b.add_child(lab)
	parent.add_child(b)
	return b


func _sep(parent: Control) -> void:
	var s := VSeparator.new()
	var sb := StyleBoxLine.new()
	sb.color = Color(INK, 0.15)
	sb.vertical = true
	s.add_theme_stylebox_override("separator", sb)
	parent.add_child(s)


func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.name = "Interface"
	add_child(_ui)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _theme()
	_ui.add_child(root)

	# Barre d'outils, en bas au centre.
	var bar := PanelContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_KEEP_SIZE, 22)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(bar)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 2)
	hb.theme = _theme(9)
	bar.add_child(hb)
	_mode_buttons[BastideBuildTool.Mode.WALL] = _button(hb, "Muret  1", func() -> void: tool.mode = BastideBuildTool.Mode.WALL, true)
	_mode_buttons[BastideBuildTool.Mode.HOUSE] = _button(hb, "Maison  2", func() -> void: tool.mode = BastideBuildTool.Mode.HOUSE, true)
	_mode_buttons[BastideBuildTool.Mode.PATH] = _button(hb, "Chemin  3", func() -> void: tool.mode = BastideBuildTool.Mode.PATH, true)
	_mode_buttons[BastideBuildTool.Mode.TORII] = _button(hb, "Torii  4", func() -> void: tool.mode = BastideBuildTool.Mode.TORII, true)
	_mode_buttons[BastideBuildTool.Mode.PLANTS] = _button(hb, "Plantes  5", func() -> void: tool.mode = BastideBuildTool.Mode.PLANTS, true)
	_mode_buttons[BastideBuildTool.Mode.TERRACE] = _button(hb, "Terrasse  T", func() -> void: tool.mode = BastideBuildTool.Mode.TERRACE, true)
	_mode_buttons[BastideBuildTool.Mode.FOREST] = _button(hb, "Forêt  B", func() -> void: tool.mode = BastideBuildTool.Mode.FOREST, true)
	_mode_buttons[BastideBuildTool.Mode.POND] = _button(hb, "Étang  J", func() -> void: tool.mode = BastideBuildTool.Mode.POND, true)
	_mode_buttons[BastideBuildTool.Mode.FARM] = _button(hb, "Champ  H", func() -> void: tool.mode = BastideBuildTool.Mode.FARM, true)
	_mode_buttons[BastideBuildTool.Mode.HILL] = _button(hb, "Colline  K", func() -> void: tool.mode = BastideBuildTool.Mode.HILL, true)
	_mode_buttons[BastideBuildTool.Mode.PLATEAU] = _button(hb, "Palier  L", func() -> void: tool.mode = BastideBuildTool.Mode.PLATEAU, true)
	_mode_buttons[BastideBuildTool.Mode.DECOR] = _button(hb, "Décor  O", func() -> void: tool.mode = BastideBuildTool.Mode.DECOR, true)
	(_mode_buttons[BastideBuildTool.Mode.DECOR] as Button).tooltip_text = "Poser des objets : lanternes, bancs, pots, arbres, fleurs…"
	_sep(hb)
	_undo_btn = _button(hb, "Annuler", tool.undo)
	_redo_btn = _button(hb, "Rétablir", tool.redo)
	_sep(hb)
	_walk_btn = _button(hb, "Promenade  P", func() -> void: camera.set_walking(not camera.walking), true)
	var day := get_node_or_null("JourNuit") as BastideDayNight
	if day:
		_button(hb, "Heure  N", day.skip_to_next)

	# Sélecteur de styles, en colonne à gauche : une carte illustrée par style du
	# catalogue (Tab : style suivant).
	var sp := PanelContainer.new()
	sp.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT, Control.PRESET_MODE_KEEP_SIZE, 16)
	sp.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(sp)
	var svb := VBoxContainer.new()
	svb.add_theme_constant_override("separation", 6)
	sp.add_child(svb)
	var stitle := Label.new()
	stitle.text = "Style  ·  Tab"
	stitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stitle.add_theme_font_size_override("font_size", 13)
	stitle.add_theme_color_override("font_color", Color(INK, 0.7))
	svb.add_child(stitle)
	for i in BastideStyleCatalog.size():
		_style_buttons[BastideStyleCatalog.style(i)] = _style_card(svb, i)

	# Variantes du muret (touche V), juste au-dessus quand le mode Muret est actif.
	_variant_panel = PanelContainer.new()
	_variant_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_KEEP_SIZE, 84)
	_variant_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_variant_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_variant_panel)
	var vhb := HBoxContainer.new()
	vhb.add_theme_constant_override("separation", 4)
	_variant_panel.add_child(vhb)
	_variant_buttons[BastideBuildTool.WallVariant.ROOFED] = _button(vhb, "Muret à petit toit",
			func() -> void: tool.wall_variant = BastideBuildTool.WallVariant.ROOFED, true)
	_variant_buttons[BastideBuildTool.WallVariant.DRY_STONE] = _button(vhb, "Pierres sèches",
			func() -> void: tool.wall_variant = BastideBuildTool.WallVariant.DRY_STONE, true)
	_variant_buttons[BastideBuildTool.WallVariant.BAMBOO] = _button(vhb, "Bambou",
			func() -> void: tool.wall_variant = BastideBuildTool.WallVariant.BAMBOO, true)
	_variant_buttons[BastideBuildTool.WallVariant.WOOD] = _button(vhb, "Barrière en bois",
			func() -> void: tool.wall_variant = BastideBuildTool.WallVariant.WOOD, true)

	# Sortes de forêt (touche V en mode Forêt), au même endroit.
	_forest_panel = PanelContainer.new()
	_forest_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_KEEP_SIZE, 84)
	_forest_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_forest_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_forest_panel)
	var fhb := HBoxContainer.new()
	fhb.add_theme_constant_override("separation", 4)
	_forest_panel.add_child(fhb)
	var fnames := ["Mêlée", "Cèdres", "Chênaie", "Érables", "Cerisiers", "Pinède"]
	for k in fnames.size():
		_forest_buttons[k] = _button(fhb, fnames[k], func() -> void: tool.forest_kind = k as BastideForestBuilder.Kind, true)

	# Sortes d'étang (touche V en mode Étang), au même endroit.
	_pond_panel = PanelContainer.new()
	_pond_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_KEEP_SIZE, 84)
	_pond_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pond_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_pond_panel)
	var phb := HBoxContainer.new()
	phb.add_theme_constant_override("separation", 4)
	_pond_panel.add_child(phb)
	var pnames := ["Étang de jardin", "Source chaude", "Mare sauvage"]
	for k in pnames.size():
		_pond_buttons[k] = _button(phb, pnames[k], func() -> void: tool.pond_kind = k as BastidePondBuilder.Kind, true)

	# Sortes de champ (touche V en mode Champ), au même endroit.
	_farm_panel = PanelContainer.new()
	_farm_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_KEEP_SIZE, 84)
	_farm_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_farm_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_farm_panel)
	var chb := HBoxContainer.new()
	chb.add_theme_constant_override("separation", 4)
	_farm_panel.add_child(chb)
	var cnames := ["Potager", "Rizière", "Champ de thé"]
	for k in cnames.size():
		_farm_buttons[k] = _button(chb, cnames[k], func() -> void: tool.farm_kind = k as BastideFarmBuilder.Kind, true)

	# Panneau de la structure sélectionnée, juste au-dessus.
	_sel_panel = PanelContainer.new()
	_sel_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_KEEP_SIZE, 84)
	_sel_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_sel_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_sel_panel)
	var svb2 := VBoxContainer.new()
	svb2.add_theme_constant_override("separation", 4)
	_sel_panel.add_child(svb2)
	var shb := HBoxContainer.new()
	shb.add_theme_constant_override("separation", 4)
	shb.alignment = BoxContainer.ALIGNMENT_CENTER
	svb2.add_child(shb)
	# Couleurs de la maison sélectionnée : murs, bois, toit.
	_color_row = HBoxContainer.new()
	_color_row.add_theme_constant_override("separation", 5)
	_color_row.alignment = BoxContainer.ALIGNMENT_CENTER
	svb2.add_child(_color_row)
	for part: Array in [["wall", "Murs"], ["wood", "   Bois"], ["roof", "   Toit"]]:
		var lab := Label.new()
		lab.text = part[1]
		lab.add_theme_font_size_override("font_size", 15)
		_color_row.add_child(lab)
		_color_labels[part[0]] = lab
		var box := HBoxContainer.new()
		box.add_theme_constant_override("separation", 5)
		_color_row.add_child(box)
		_color_boxes[part[0]] = box
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(8, 0)
	_color_row.add_child(gap)
	_button(_color_row, "Couleurs d'origine", tool.reset_colors)
	_floor_box = HBoxContainer.new()
	shb.add_child(_floor_box)
	_button(_floor_box, "Étage −", func() -> void: tool.change_floors(-1))
	_button(_floor_box, "Étage +", func() -> void: tool.change_floors(1))
	_button(_floor_box, "Silhouette  G", tool.cycle_silhouette)
	_button(shb, "Autre variation  R", tool.reroll_selected)
	_button(shb, "Retirer", tool.delete_selected)

	_build_decor_ui(root)

	# Aide contextuelle, au-dessus de tout le reste.
	_hint = Label.new()
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_KEEP_SIZE, 140)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_color_override("font_color", Color(1, 0.98, 0.94))
	_hint.add_theme_color_override("font_shadow_color", Color(0.15, 0.1, 0.05, 0.55))
	_hint.add_theme_constant_override("shadow_offset_y", 1)
	_hint.add_theme_constant_override("shadow_outline_size", 6)
	_hint.add_theme_font_size_override("font_size", 17)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hint)

	# Titre discret et rappel des commandes de la caméra.
	# Un voile chaud et discret derrière le texte, lisible sur un ciel clair comme sur les cerisiers.
	var card := PanelContainer.new()
	card.position = Vector2(16, 12)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var veil := StyleBoxFlat.new()
	veil.bg_color = Color(0.13, 0.1, 0.07, 0.32)
	veil.set_corner_radius_all(12)
	veil.set_content_margin_all(12)
	veil.content_margin_left = 14
	veil.content_margin_right = 16
	card.add_theme_stylebox_override("panel", veil)
	root.add_child(card)
	var card_box := VBoxContainer.new()
	card_box.add_theme_constant_override("separation", 4)
	card_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(card_box)
	var title := Label.new()
	title.text = "Bastide · hameau de campagne"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(1, 0.98, 0.94))
	title.add_theme_color_override("font_shadow_color", Color(0.15, 0.1, 0.05, 0.5))
	title.add_theme_constant_override("shadow_outline_size", 6)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_box.add_child(title)
	if towns:
		# Le titre devient le nom de la ville, avec l'état de sa sauvegarde dessous.
		_town_title = title
		_town_status = Label.new()
		_town_status.add_theme_font_size_override("font_size", 13)
		_town_status.add_theme_color_override("font_color", Color(1, 0.93, 0.78, 0.95))
		_town_status.add_theme_color_override("font_shadow_color", Color(0.15, 0.1, 0.05, 0.5))
		_town_status.add_theme_constant_override("shadow_outline_size", 5)
		_town_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_box.add_child(_town_status)
	var keys := Label.new()
	keys.text = "Clic droit + souris : tourner   ·   molette : zoomer\nZQSD : glisser   ·   A / E : pivoter   ·   F : recentrer\n1 à 5, T, B : outils   ·   O : décor   ·   Tab : style   ·   V : variante (muret, forêt)   ·   G : silhouette   ·   P : promenade\n%s   ·   M : son   ·   H : masquer" % (
			"Ctrl+S : enregistrer   ·   Ctrl+O : mes villes" if towns else "Ctrl+S / Ctrl+O : enregistrer / recharger")
	keys.add_theme_font_size_override("font_size", 13)
	keys.add_theme_color_override("font_color", Color(1, 0.98, 0.94, 0.92))
	keys.add_theme_color_override("font_shadow_color", Color(0.15, 0.1, 0.05, 0.5))
	keys.add_theme_constant_override("shadow_outline_size", 5)
	keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_box.add_child(keys)

	# En haut à droite : « Mes villes » et le petit bouton « tout retirer » (deux
	# clics : une ville ne se vide pas par mégarde).
	var tr := PanelContainer.new()
	tr.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_KEEP_SIZE, 18)
	tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root.add_child(tr)
	var trb := HBoxContainer.new()
	trb.add_theme_constant_override("separation", 4)
	tr.add_child(trb)
	if towns:
		var mv := _button(trb, "Mes villes", func() -> void: _show_towns(true))
		mv.tooltip_text = "Changer de ville, en créer une, la renommer (Ctrl+O)"
	_clear_btn = _button(trb, "Tout retirer", _clear_all)

	_toast = Label.new()
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_KEEP_SIZE, 26)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_font_size_override("font_size", 18)
	_toast.add_theme_color_override("font_color", Color(1, 0.98, 0.94))
	_toast.add_theme_color_override("font_shadow_color", Color(0.15, 0.1, 0.05, 0.55))
	_toast.add_theme_constant_override("shadow_outline_size", 6)
	_toast.modulate.a = 0.0
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toast)
	if towns:
		_build_towns_ui(root)
		# Les messages restent lisibles par-dessus le panneau des villes.
		root.move_child(_toast, -1)


## « Tout retirer » demande un second clic (et s'annule avec Ctrl+Z).
func _clear_all() -> void:
	if _clear_btn.text == "Tout retirer":
		_clear_btn.text = "Vraiment tout retirer ?"
		get_tree().create_timer(4.0).timeout.connect(func() -> void: _clear_btn.text = "Tout retirer")
		return
	_clear_btn.text = "Tout retirer"
	tool.clear_all()


func _pick_style(st: BastideStyle) -> void:
	tool.set_style(st)
	_refresh_mode()
	var i := BastideStyleCatalog.index_of(st)
	if i >= 0:
		_toast_msg("Style : %s" % BastideStyleCatalog.ENTRIES[i]["name"])


func _refresh_style_buttons() -> void:
	for st: BastideStyle in _style_buttons:
		(_style_buttons[st] as Button).set_pressed_no_signal(st == tool.style)


func _refresh_mode() -> void:
	for m: int in _mode_buttons:
		(_mode_buttons[m] as Button).set_pressed_no_signal(m == tool.mode)
	for v: int in _variant_buttons:
		(_variant_buttons[v] as Button).set_pressed_no_signal(v == tool.wall_variant)
	# La variante légère du muret dépend du style : bambou, ou haie fleurie.
	var hedge := tool.style != null and tool.style.get_garden_style().soft_fence == BastideGardenStyle.FenceKind.HEDGE
	(_variant_buttons[BastideBuildTool.WallVariant.BAMBOO] as Button).text = "Haie fleurie" if hedge else "Bambou"
	for k: int in _forest_buttons:
		(_forest_buttons[k] as Button).set_pressed_no_signal(k == int(tool.forest_kind))
	for k: int in _pond_buttons:
		(_pond_buttons[k] as Button).set_pressed_no_signal(k == int(tool.pond_kind))
	for k: int in _farm_buttons:
		(_farm_buttons[k] as Button).set_pressed_no_signal(k == int(tool.farm_kind))
	_refresh_style_buttons()
	_refresh_selection()
	_refresh_decor()


func _refresh_selection() -> void:
	var has := tool.selected >= 0 and site.has(tool.selected)
	# Le panneau des variantes cède la place à celui de la sélection.
	var show_variants := tool.mode == BastideBuildTool.Mode.WALL and not has
	var tv := create_tween()
	tv.tween_property(_variant_panel, "modulate:a", 1.0 if show_variants else 0.0, 0.25)
	_variant_panel.mouse_filter = Control.MOUSE_FILTER_STOP if show_variants else Control.MOUSE_FILTER_IGNORE
	for b in _variant_panel.find_children("*", "Button", true, false):
		(b as Button).disabled = not show_variants
	var show_forests := tool.mode == BastideBuildTool.Mode.FOREST and not has
	var tf := create_tween()
	tf.tween_property(_forest_panel, "modulate:a", 1.0 if show_forests else 0.0, 0.25)
	_forest_panel.mouse_filter = Control.MOUSE_FILTER_STOP if show_forests else Control.MOUSE_FILTER_IGNORE
	for b in _forest_panel.find_children("*", "Button", true, false):
		(b as Button).disabled = not show_forests
	var show_ponds := tool.mode == BastideBuildTool.Mode.POND and not has
	var tp := create_tween()
	tp.tween_property(_pond_panel, "modulate:a", 1.0 if show_ponds else 0.0, 0.25)
	_pond_panel.mouse_filter = Control.MOUSE_FILTER_STOP if show_ponds else Control.MOUSE_FILTER_IGNORE
	for b in _pond_panel.find_children("*", "Button", true, false):
		(b as Button).disabled = not show_ponds
	var show_farms := tool.mode == BastideBuildTool.Mode.FARM and not has
	var tc := create_tween()
	tc.tween_property(_farm_panel, "modulate:a", 1.0 if show_farms else 0.0, 0.25)
	_farm_panel.mouse_filter = Control.MOUSE_FILTER_STOP if show_farms else Control.MOUSE_FILTER_IGNORE
	for b in _farm_panel.find_children("*", "Button", true, false):
		(b as Button).disabled = not show_farms
	var tw := create_tween()
	tw.tween_property(_sel_panel, "modulate:a", 1.0 if has else 0.0, 0.25)
	_sel_panel.mouse_filter = Control.MOUSE_FILTER_STOP if has else Control.MOUSE_FILTER_IGNORE
	for b in _sel_panel.find_children("*", "Button", true, false):
		(b as Button).disabled = not has
	if has:
		var rec: Dictionary = site.get_record(tool.selected)
		_floor_box.visible = rec["kind"] == "house"
		_color_row.visible = rec["kind"] == "house"
		if _color_row.visible:
			_refresh_colors(rec)
		# Le style de la structure sélectionnée s'affiche dans la barre.
		var st := site.style_of(rec)
		if st:
			for s: BastideStyle in _style_buttons:
				(_style_buttons[s] as Button).set_pressed_no_signal(s.resource_path == st.source_path())
	else:
		_color_key = ""
		_refresh_style_buttons()
	_place_hint.call_deferred()


## Pastilles de couleurs de la maison sélectionnée (refaites seulement si elles changent).
func _refresh_colors(rec: Dictionary) -> void:
	var colors: Dictionary = rec.get("colors", {})
	var key := "%d|%s|%s" % [tool.selected, colors, rec.get("style", "")]
	if key == _color_key:
		return
	_color_key = key
	# Un terrier n'a pas de toit à peindre : sa butte est en herbe.
	var st := site.style_of(rec)
	var burrow := st != null and st.get_building_style().form == BastideBuildingStyle.Form.BURROW
	(_color_labels["roof"] as Label).visible = not burrow
	(_color_boxes["roof"] as HBoxContainer).visible = not burrow
	var palettes := {"wall": BastideTint.WALLS, "wood": BastideTint.WOODS, "roof": BastideTint.ROOFS}
	for part: String in _color_boxes:
		var box: HBoxContainer = _color_boxes[part]
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
		var chosen := String(colors.get(part, ""))
		for c: Color in palettes[part]:
			box.add_child(_swatch(c, chosen == c.to_html(false), func() -> void: tool.set_color(part, c)))


## En promenade, on ne construit pas : l'outil se tait et la barre s'efface un peu.
func _on_walking(on: bool) -> void:
	_walk_btn.set_pressed_no_signal(on)
	if on:
		tool.cancel_draft()
		tool.select(-1)
	var busy := on or (_towns_dim != null and _towns_dim.visible)
	tool.set_process_unhandled_input(not busy)
	decor_tool.set_suspended(busy)
	_refresh_decor()
	if on:
		_show_hint("Promenade : ZQSD pour marcher (Maj pour courir) · clic droit + souris pour regarder · P ou Échap pour remonter")
	else:
		_show_hint(tool.current_hint())


func _show_hint(text: String) -> void:
	if _hint.text == text:
		return
	if _hint_tween:
		_hint_tween.kill()
	_hint_tween = create_tween()
	_hint_tween.tween_property(_hint, "modulate:a", 0.0, 0.12)
	_hint_tween.tween_callback(func() -> void: _hint.text = text)
	_hint_tween.tween_property(_hint, "modulate:a", 1.0, 0.25)


func _toast_msg(text: String) -> void:
	_toast.text = text
	var tw := create_tween()
	tw.tween_property(_toast, "modulate:a", 1.0, 0.25)
	tw.tween_interval(1.6)
	tw.tween_property(_toast, "modulate:a", 0.0, 0.6)
