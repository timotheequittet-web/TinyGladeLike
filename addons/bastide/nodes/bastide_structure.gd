@tool
class_name BastideStructure
extends Path3D
## Base commune des structures générées depuis une Path3D (murs, bâtiments).
##
## Elle gère le style, la seed, les collisions, la génération sur un thread de fond
## et la pose du résultat. Une sous-classe n'a qu'à fournir `_make_job()` : une
## fonction pure (sans accès à l'arbre de scène) qui renvoie un BastideBuildResult.

signal rebuilt(stats: Dictionary)

## Style partagé. Vide : style « médiéval pierre » par défaut.
@export var style: BastideStyle:
	set(value):
		if style and style.changed.is_connected(queue_rebuild):
			style.changed.disconnect(queue_rebuild)
		style = value
		if style:
			style.changed.connect(queue_rebuild)
		queue_rebuild()

## Dossier des styles prêts à l'emploi, proposés dans la liste « Style prédéfini ».
## Un .tres de style ajouté ici apparaît automatiquement dans la liste.
const PRESETS_DIR := "res://addons/bastide/styles/presets/"

static var _presets_cache: Array = []  # [[chemin, nom affiché], …]

## Graine de variation : même seed = même résultat, au caillou près.
@export var seed := 1:
	set(value):
		seed = value
		queue_rebuild()

## Génère sur un thread de fond : l'éditeur et le jeu ne figent pas pendant un
## glisser de point, le résultat apparaît dès que le calcul est prêt.
@export var async_build := true

@export_group("Collisions")
@export var generate_collision := true:
	set(value):
		generate_collision = value
		queue_rebuild()
@export_flags_3d_physics var collision_layer := 1:
	set(value):
		collision_layer = value
		queue_rebuild()

@export_group("")
@export_tool_button("Nouvelle seed", "RandomNumberGenerator") var _new_seed_button := _randomize_seed
@export_tool_button("Régénérer", "Reload") var _rebuild_button := rebuild

## Changer de style en un clic : liste des styles du dossier PRESETS_DIR, juste
## sous la propriété `style` dans l'inspecteur. Marche aussi sur plusieurs nœuds
## sélectionnés à la fois. Rien n'est enregistré en plus : c'est `style` qui change.
func _get_property_list() -> Array[Dictionary]:
	var names := PackedStringArray(["Personnalisé"])
	for p in presets():
		names.append(p[1])
	return [{
		"name": "style_preset",
		"type": TYPE_INT,
		"hint": PROPERTY_HINT_ENUM,
		"hint_string": ",".join(names),
		"usage": PROPERTY_USAGE_EDITOR,
	}]


func _get(property: StringName) -> Variant:
	if property == &"style_preset":
		if style == null:
			return 0
		var list := presets()
		for i in list.size():
			if list[i][0] == style.resource_path:
				return i + 1
		return 0
	return null


func _set(property: StringName, value: Variant) -> bool:
	if property == &"style_preset":
		var list := presets()
		var i := int(value) - 1
		if i >= 0 and i < list.size():
			style = load(list[i][0])
		return true
	return false


## Styles prêts à l'emploi : [[chemin, nom affiché], …], triés par nom.
static func presets(refresh := false) -> Array:
	if not _presets_cache.is_empty() and not refresh:
		return _presets_cache
	var out: Array = []
	for file in ResourceLoader.list_directory(PRESETS_DIR):
		if not (file.ends_with(".tres") or file.ends_with(".res")):
			continue
		var path := PRESETS_DIR + file
		var res := load(path)
		if res is BastideStyle:
			out.append([path, (res as BastideStyle).display_name])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	_presets_cache = out
	return out


## Apparence du mesh généré, gardée d'une régénération à l'autre (construction en
## jeu : aperçu fantôme, surbrillance au survol). Sans effet sur le calcul.
var mesh_transparency := 0.0:
	set(value):
		mesh_transparency = value
		_apply_look()
var mesh_overlay: Material:
	set(value):
		mesh_overlay = value
		_apply_look()
var mesh_casts_shadow := true:
	set(value):
		mesh_casts_shadow = value
		_apply_look()


## MeshInstance3D interne posé par la dernière génération (null avant la première).
func get_mesh_instance() -> MeshInstance3D:
	return get_node_or_null(NodePath(BastideResultApplier.MESH_NAME)) as MeshInstance3D


func _apply_look() -> void:
	for gi in BastideResultApplier.geometry(self):
		gi.transparency = mesh_transparency
		gi.material_overlay = mesh_overlay
		var cast := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if mesh_casts_shadow and mesh_transparency < 0.5 \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if gi is MultiMeshInstance3D:
			# Les groupes gardent leur réglage (couronnes sans ombre, silhouettes d'ombre seules),
			# sauf pour un fantôme : rien ne porte d'ombre.
			if cast == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				gi.cast_shadow = cast
			elif gi.has_meta(&"cast"):
				gi.cast_shadow = gi.get_meta(&"cast")
		elif gi.name == BastideResultApplier.SHADOW_NAME:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if cast == GeometryInstance3D.SHADOW_CASTING_SETTING_ON \
					else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			gi.transparency = 0.0
			gi.material_overlay = null
		else:
			gi.cast_shadow = cast if gi.get_meta(&"mesh_shadow", true) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Statistiques de la dernière génération (triangles, durée…).
var last_stats := {}
## Points remarquables de la dernière génération (portes…), espace local.
var last_anchors := {}

# --- Voisinage ------------------------------------------------------------------
# Les structures se voient entre elles : un chemin rejoint la porte d'une maison,
# une clôture s'ouvre là où passe un chemin, des plantes poussent au pied des murs.
# Chaque structure a un « niveau » et ne dépend que des niveaux inférieurs ou du
# sien : quand l'une change, seules celles de niveau supérieur ou égal peuvent
# avoir à se régénérer (jamais de boucle).
#   0 : maisons · 1 : terrasses (elles se calent sur les maisons) · 2 : chemins,
#   torii (ils rejoignent portes et marches) · 3 : murs (ils s'ouvrent pour les
#   chemins) · 4 : clôtures, massifs · 5 : jardin
# Et seulement autour d'elle : voir « Qui a lu quoi » plus bas.

const GROUP := &"bastide_structures"
const LEVEL_HOUSE := 0
const LEVEL_TERRACE := 1
const LEVEL_PATH := 2
const LEVEL_WALL := 3
const LEVEL_FENCE := 4
const LEVEL_GARDEN := 5

## Portée du voisinage (m) : au-delà, deux structures ne se voient pas. C'est la plus
## grande distance lue par un générateur (la couronne d'un grand arbre qui s'écarte
## d'une maison, une passerelle entre deux maisons : 8 à 10 m), avec de la marge.
const CONTEXT_REACH := 16.0

## Essais et comparaisons : vrai, chaque changement réveille toutes les structures
## de niveau supérieur du monde entier, comme avant (voir _announce).
static var notify_everything := false

## Deux structures de même niveau qui se répondent (deux chemins qui se rejoignent
## l'un l'autre) ne se relancent pas sans fin : après ce nombre de régénérations de
## suite demandées par une voisine de même niveau, on s'arrête là. En pratique,
## une ou deux suffisent pour que plus rien ne change.
const ECHO_MAX := 4
## Un long tracé est couvert par ce nombre de rectangles au plus.
const COVER_MAX := 12

## Ce que cette structure a lu de son voisinage pour sa dernière génération :
## identifiant de chaque voisine à portée -> empreinte de sa description.
var _read := {}
## Où elle regardait alors : ses formes au sol (voir _reach_shapes), et leur contour
## élargi de la portée. `_read_all` : sans emprise à elle (jardin), elle lit tout.
var _read_shapes: Array[Dictionary] = []
var _read_box := Rect2()
var _read_all := false
## Vrai pendant la préparation d'une génération : gather_context note ce qu'il lit.
var _reading := false
## Régénérations de suite demandées par une voisine de même niveau.
var _echo := 0
## Rang d'arrivée dans le monde, et emprise élargie de son tracé : pour passer
## « chacune son tour » entre voisines de même niveau (voir _lower_busy).
static var _ranks := 0
var _rank := 0
var _turn_box := Rect2()
## Rectangles au sol couverts par sa description (gardés tant qu'elle ne change pas).
var _cover_key := 0
var _cover: Array[Rect2] = []
var _cover_box := Rect2()

## Faux pour un aperçu (fantôme) : les autres structures l'ignorent.
var context_enabled := true:
	set(value):
		if context_enabled == value:
			return
		context_enabled = value
		# Dans les deux sens : un voisin qui disparaît (fantôme, suppression) doit
		# aussi être oublié par ceux qui le voyaient (portail qui se referme…).
		_notify_dependents(true)


## Niveau dans le voisinage (voir plus haut). À surcharger.
func context_level() -> int:
	return 0


## Vrai si la génération lit le voisinage. À surcharger.
func uses_context() -> bool:
	return false


## Vrai si ce que la structure montre à ses voisines dépend de ce qu'elle a construit
## (le tracé final d'un chemin, l'emprise redressée d'une terrasse). À surcharger.
## Deux voisines de ce genre et de même niveau se génèrent l'une après l'autre : en
## même temps, chacune lirait l'ancien état de l'autre et toutes deux
## recommenceraient (voir _lower_busy).
func describes_result() -> bool:
	return false


## Description de la structure pour ses voisins, en coordonnées monde (à surcharger).
## Clés reconnues : kind, points / footprint (PackedVector3Array), doors
## ([{pos, out, width}]), width, thickness, closed, variant.
func describe() -> Dictionary:
	return {}


## Points du tracé (espace local) d'où part la génération. Les sous-classes le
## surchargent : en jeu, le tracé est donné par set_points / set_footprint et la
## courbe du nœud ne sert pas (elle garde sa forme par défaut).
func get_points() -> PackedVector3Array:
	if curve == null or curve.point_count == 0:
		return PackedVector3Array()
	if curve.point_count == 1:
		return PackedVector3Array([curve.get_point_position(0)])
	return curve.tessellate(4, 6)


## Voisinage vu depuis ce nœud : descriptions des autres structures, ramenées dans
## l'espace local de ce nœud. À appeler sur le thread principal (dans _make_job).
func gather_context() -> BastideGardenContext:
	var entries: Array = []
	if is_inside_tree():
		var to_local := global_transform.affine_inverse()
		for n in get_tree().get_nodes_in_group(GROUP):
			if n == self or not n is BastideStructure:
				continue
			var s := n as BastideStructure
			if not s.context_enabled or s.is_queued_for_deletion() or not s.is_inside_tree():
				continue
			var d := s.describe()
			if d.is_empty():
				continue
			if _reading:
				# On retient ce qu'on lit des voisines à portée (voir _announce).
				var key := description_key(d)
				if _looks_at(s._cover_of(d, key), s._cover_box):
					_read[s.get_instance_id()] = key
			entries.append(BastideGardenContext.transform_entry(d, to_local))
	return BastideGardenContext.from_entries(entries)


# --- Qui a lu quoi --------------------------------------------------------------
# Une structure ne lit son voisinage qu'autour d'elle (CONTEXT_REACH), et les autres
# ne lisent d'elle que sa description (describe : contour, portes, largeur…).
# À chaque génération, elle retient donc l'empreinte de la description de chaque
# voisine à portée. Quand une structure change, elle l'annonce : ne se régénèrent
# que celles qui ont lu d'elle autre chose que ce qu'elle montre maintenant, et
# celles qui regardaient là où elle vient d'arriver. Dans une grande ville, une
# retouche ne réveille plus que le coin de rue au lieu de tous les quartiers ; une
# maison repeinte (même description) ne réveille personne.

## Rectangles au sol (monde) couverts par une description : son contour entier pour
## une surface (maison, terrasse, étang), un rectangle par tronçon pour un tracé
## (mur, chemin : un long mur ne « couvre » pas tout ce qu'il entoure).
static func cover_of(d: Dictionary) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var pts: PackedVector3Array = d.get("footprint", d.get("points", PackedVector3Array()))
	if pts.is_empty():
		return out
	if d.has("footprint") or pts.size() < 3:
		out.append(box_of(d))
		return out
	var n := pts.size()
	var segments := n if bool(d.get("closed", false)) else n - 1
	# Tronçons regroupés par paquets : jamais plus de COVER_MAX rectangles.
	var per := ceili(float(segments) / COVER_MAX)
	var i := 0
	while i < segments:
		var r := Rect2(pts[i].x, pts[i].z, 0.0, 0.0)
		for j in range(i + 1, mini(i + per, segments) + 1):
			var q := pts[j % n]
			r = r.expand(Vector2(q.x, q.z))
		out.append(r)
		i += per
	return out


## Contour au sol (monde) d'une description.
static func box_of(d: Dictionary) -> Rect2:
	var pts: PackedVector3Array = d.get("footprint", d.get("points", PackedVector3Array()))
	if pts.is_empty():
		return Rect2()
	var r := Rect2(pts[0].x, pts[0].z, 0.0, 0.0)
	for p in pts:
		r = r.expand(Vector2(p.x, p.z))
	return r


## Empreinte d'une description : deux descriptions de même empreinte montrent la
## même chose aux voisines (0 : rien à montrer).
static func description_key(d: Dictionary) -> int:
	if d.is_empty():
		return 0
	var h := hash(d)
	return h if h != 0 else 1


## Rectangles couverts par la description `d` de cette structure, d'empreinte `key`
## (recalculés seulement quand elle change). Remplit aussi `_cover_box`.
func _cover_of(d: Dictionary, key: int) -> Array[Rect2]:
	if key != _cover_key:
		_cover_key = key
		_cover = cover_of(d)
		_cover_box = box_of(d)
	return _cover


## Formes au sol (monde) autour desquelles cette structure lit son voisinage :
## [{pts: PackedVector2Array, closed: bool, area: bool}]. Sa description (ce qu'elle
## a construit) et son tracé (ce qu'elle va construire : après une retouche, la
## description a une génération de retard). `area` : elle lit sur toute sa surface
## (forêt, étang, champ) et pas seulement le long de son tracé (mur, chemin).
## Aucune forme : pas d'emprise à elle (jardin automatique), elle lit tout.
func _reach_shapes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := describe()
	var closed := false
	var area := false
	var known := false
	if d.has("footprint"):
		closed = true
		area = true
		known = true
		out.append({"pts": _flat(d["footprint"]), "closed": true, "area": true})
	elif d.has("points"):
		area = String(d.get("kind", "")) == "forest" or bool(d.get("plateau", false))
		closed = bool(d.get("closed", false)) or area
		known = true
		out.append({"pts": _flat(d["points"]), "closed": closed, "area": area})
	var pts3 := _to_world(get_points())
	if not pts3.is_empty():
		if not known:
			# Pas encore générée (un étang décrit sa rive une fois creusé) : son
			# tracé, pris comme une surface par prudence.
			closed = true
			area = true
		var wide := pts3.size() >= 3
		out.append({"pts": _flat(pts3), "closed": closed and wide, "area": area and wide})
	return out


static func _flat(pts3: PackedVector3Array) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(pts3.size())
	for i in pts3.size():
		pts[i] = Vector2(pts3[i].x, pts3[i].z)
	return pts


## Avant une génération : on repart d'une lecture vide, et on note où l'on regarde.
func _look_around() -> void:
	_read = {}
	_read_shapes = _reach_shapes()
	_read_all = true
	_read_box = Rect2()
	for shape in _read_shapes:
		for p: Vector2 in shape["pts"]:
			if _read_all:
				_read_box = Rect2(p, Vector2.ZERO)
				_read_all = false
			else:
				_read_box = _read_box.expand(p)
	_read_box = _read_box.grow(CONTEXT_REACH)


## Vrai si les rectangles `cover` (de contour `box`) tombent là où cette structure
## regardait pour sa dernière génération : à portée de l'une de ses formes.
func _looks_at(cover: Array[Rect2], box: Rect2) -> bool:
	if _read_all:
		return true
	if cover.is_empty() or not _read_box.intersects(box, true):
		return false
	for shape in _read_shapes:
		for r in cover:
			if shape_touches_rect(shape["pts"], shape["closed"], shape["area"], r.grow(CONTEXT_REACH)):
				return true
	return false


## Vrai si la forme (points, tracé ouvert ou fermé, ou surface) touche le rectangle.
static func shape_touches_rect(pts: PackedVector2Array, closed: bool, area: bool, rect: Rect2) -> bool:
	var n := pts.size()
	if n == 0:
		return false
	var box := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		if rect.has_point(p):
			return true
		box = box.expand(p)
	if n == 1 or not box.intersects(rect, true):
		return false
	# Un tronçon peut traverser le rectangle sans y avoir de sommet.
	var c0 := rect.position
	var c1 := Vector2(rect.end.x, rect.position.y)
	var c2 := rect.end
	var c3 := Vector2(rect.position.x, rect.end.y)
	for i in (n if closed and n > 2 else n - 1):
		var a := pts[i]
		var b := pts[(i + 1) % n]
		if Geometry2D.segment_intersects_segment(a, b, c0, c1) != null \
				or Geometry2D.segment_intersects_segment(a, b, c1, c2) != null \
				or Geometry2D.segment_intersects_segment(a, b, c2, c3) != null \
				or Geometry2D.segment_intersects_segment(a, b, c3, c0) != null:
			return true
	# Le rectangle est tout entier à l'intérieur d'une surface (maison au cœur d'une forêt).
	return area and n > 2 and Geometry2D.is_point_in_polygon(rect.get_center(), pts)


## Annonce aux voisines ce que cette structure leur montre maintenant.
func _notify_dependents(force := false) -> void:
	if not is_inside_tree() or (not context_enabled and not force):
		return
	_announce(describe() if context_enabled else {})


## `d` : la description montrée désormais (vide : la structure disparaît, ou devient
## un fantôme). Se régénèrent, parmi les structures de niveau supérieur ou égal qui
## lisent leur voisinage :
##   - celles qui ont lu d'elle autre chose que `d` (elle a changé, bougé, disparu) ;
##   - celles qui ne l'avaient pas lue et qui regardaient là où elle se trouve.
## Chacune fera de même une fois régénérée : la retouche se propage de proche en
## proche et s'arrête dès que plus rien ne change.
func _announce(d: Dictionary) -> void:
	var lvl := context_level()
	var id := get_instance_id()
	var key := description_key(d)
	var cover := _cover_of(d, key)
	for n in get_tree().get_nodes_in_group(GROUP):
		if n == self or not n is BastideStructure:
			continue
		var s := n as BastideStructure
		if not s.uses_context():
			continue
		var l := s.context_level()
		if notify_everything:
			if l > lvl:
				s.queue_rebuild()
			continue
		if l < lvl or s.is_queued_for_deletion():
			continue
		var seen: int = s._read.get(id, 0)
		if seen == key:
			continue
		if seen == 0 and not s._looks_at(cover, _cover_box):
			continue
		if l > lvl:
			s.queue_rebuild()
		else:
			s._queue_echo()


## Points en coordonnées monde.
func _to_world(points: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	var xf := global_transform
	for p in points:
		out.append(xf * p)
	return out

## Vrai pendant un geste d'édition en jeu (poignée tirée) : chaque génération reste
## légère (pas de collisions, les voisins ne sont pas prévenus) ; la génération
## complète est relancée à la fin du geste (BastideBuildSite.end_live).
var live_edit := false

var _queued := false
var _task_id := -1
## Pose sur le relief à appliquer au prochain résultat (voir _prepare_job).
var _pending_drape := {}
var _dirty_while_running := false
var _fallback_style: BastideStyle


func _enter_tree() -> void:
	add_to_group(GROUP)
	if _rank == 0:
		_ranks += 1
		_rank = _ranks
	if Engine.is_editor_hint():
		# Déplacer le nœud dans l'éditeur prévient aussi les voisins (chemins, jardin).
		set_notify_transform(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		_notify_dependents()


func _ready() -> void:
	# Modèles et matériaux partagés : prêts avant le premier calcul en arrière-plan.
	BastideWarmup.prepare()
	if curve == null:
		curve = _default_curve()
	if not curve_changed.is_connected(queue_rebuild):
		curve_changed.connect(queue_rebuild)
	queue_rebuild()


func _exit_tree() -> void:
	# Ne jamais laisser un calcul en vol référencer un nœud qui disparaît.
	if _task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
	# Les voisins se recalculent sans nous (à la frame suivante, nous serons partis).
	if context_enabled and is_inside_tree():
		_announce({})


## Courbe créée quand on ajoute le nœud sans en donner une.
func _default_curve() -> Curve3D:
	return Curve3D.new()


## À surcharger : renvoie un Callable sans argument, exécutable sur n'importe quel
## thread, qui calcule et renvoie un BastideBuildResult. Toutes les données
## nécessaires doivent être copiées ici, sur le thread principal.
func _make_job() -> Callable:
	return func() -> BastideBuildResult: return BastideBuildResult.new()


## Regroupe les demandes : une seule génération à la fois, et une seule relance
## même si la courbe change dix fois pendant un glisser de point.
## Vrai tant qu'une génération est en file ou en cours.
## Vrai : une version très simplifiée est préparée pour la fusion des maisons
## lointaines (BastideCityLod).
func wants_far_mesh() -> bool:
	return false


func is_rebuild_pending() -> bool:
	return _queued or _task_id >= 0


func queue_rebuild() -> void:
	# Une vraie raison de se régénérer (son propre tracé, une structure dont elle
	# dépend) : le compteur d'échos repart de zéro.
	_echo = 0
	_queue_build()


## Régénération demandée par une voisine de même niveau : ECHO_MAX de suite au plus
## (voir ECHO_MAX).
func _queue_echo() -> void:
	if _queued or (_task_id >= 0 and _dirty_while_running):
		return   # déjà prévue : elle lira ce qui vient de changer
	if _echo >= ECHO_MAX:
		return
	_echo += 1
	_queue_build()


func _queue_build() -> void:
	if not is_inside_tree():
		return
	if describes_result():
		_turn_box = track_box().grow(CONTEXT_REACH)
	if _task_id >= 0:
		_dirty_while_running = true
		return
	if _queued:
		return
	_queued = true
	_start_build.call_deferred()


func _start_build() -> void:
	if is_inside_tree() and _lower_busy():
		# Un voisin dont on dépend se calcule encore : on attend qu'il ait fini,
		# sinon on se recalculerait une fois par voisin (le jardin cinq fois de suite
		# quand on pose une maison). _queued reste vrai : les demandes se regroupent.
		get_tree().process_frame.connect(_start_build, CONNECT_ONE_SHOT)
		return
	_queued = false
	if not is_inside_tree():
		return
	if not async_build:
		rebuild()
		return
	var job := _prepare_job()
	var self_ref := weakref(self)
	var drape := _pending_drape
	# Pas de niveaux de détail pendant un geste (aperçu refait à chaque image).
	var lods := not live_edit
	var far := lods and wants_far_mesh()
	_task_id = WorkerThreadPool.add_task(func() -> void:
		var result := _timed(job)
		# Pose sur le relief ici, sur le thread, quand le maillage est gardé côté
		# processeur (sinon elle se fera sur le thread principal, voir _drape_result).
		var placed := drape.is_empty()   # rien à poser (paliers, jardin…) : prêt tel quel
		if not drape.is_empty() and BastideDrape.cpu_ready(result):
			_drape_now(result, drape)
			result.stats["drape_thread"] = true
			placed = true
		if lods and placed:
			var t1 := Time.get_ticks_usec()
			if BastideMeshLod.apply(result, far):
				result.stats["lod_ms"] = snappedf((Time.get_ticks_usec() - t1) / 1000.0, 0.1)
		var me: Object = self_ref.get_ref()
		if me:
			me.call_deferred(&"_finish_build", result)
	, false, "Bastide : génération")


## Vrai si cette structure doit attendre avant de se générer :
##   - une structure d'un niveau inférieur (qu'elle regarde) est en attente ou en
##     cours de génération ;
##   - ou une voisine de même niveau, arrivée avant elle, quand toutes deux montrent
##     ce qu'elles construisent (describes_result) : chacune son tour, la plus
##     ancienne d'abord.
func _lower_busy() -> bool:
	if not uses_context():
		return false
	var lvl := context_level()
	var turn := describes_result() and not notify_everything
	for n in get_tree().get_nodes_in_group(GROUP):
		if n == self or not n is BastideStructure:
			continue
		var s := n as BastideStructure
		if not s.context_enabled or not s.is_building():
			continue
		var l := s.context_level()
		if l < lvl:
			return true
		if turn and l == lvl and s._rank < _rank and s.describes_result() and s.uses_context() \
				and _turn_box.intersects(s._turn_box, true):
			return true
	return false


## Contour au sol (monde) de son tracé (vide : pas de tracé).
func track_box() -> Rect2:
	var pts := get_points()
	if pts.is_empty():
		return Rect2()
	var xf := global_transform
	var p0 := xf * pts[0]
	var box := Rect2(p0.x, p0.z, 0.0, 0.0)
	for i in range(1, pts.size()):
		var p := xf * pts[i]
		box = box.expand(Vector2(p.x, p.z))
	return box


## Génération demandée ou en cours.
func is_building() -> bool:
	return _queued or _task_id >= 0


func _prepare_job() -> Callable:
	var st := get_effective_style()
	# Volets du style et matériaux créés ici, sur le thread principal.
	st.prepare()
	_look_around()
	_reading = true
	var job := _make_job()
	_reading = false
	# Relief : la génération se fait à plat, puis elle est posée sur le sol. La pose
	# se fait sur le thread principal (voir _drape_result) : elle relit les maillages,
	# et une relecture depuis un autre thread attend le serveur de rendu, donc le
	# thread principal, qui peut lui-même attendre ce calcul (_exit_tree).
	_pending_drape = {}
	var field := _drape_field()
	var mode := terrain_mode()
	if field != null and mode != BastideDrape.Mode.NONE:
		# Sans échelle : le chantier fait « sortir de terre » une structure en animant
		# son échelle verticale, ce qui ne doit pas changer sa pose sur le sol.
		_pending_drape = {"field": field, "mode": mode, "min_lift": _terrain_min_lift(),
				"xf": Transform3D(global_transform.basis.orthonormalized(), global_transform.origin)}
	return job


func _drape_result(result: BastideBuildResult, drape: Dictionary) -> void:
	if result == null or drape.is_empty() or result.stats.get("drape_thread", false):
		return
	_drape_now(result, drape)
	result.stats["drape_thread"] = false


static func _drape_now(result: BastideBuildResult, drape: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	BastideDrape.apply(result, drape["field"], drape["xf"], drape["mode"], drape["min_lift"])
	result.stats["drape_ms"] = snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)


## Relief sur lequel la structure se pose (une structure qui modifie elle-même le
## relief, comme un terrier, se pose sur le relief d'origine).
func _drape_field() -> BastideHeightField:
	return BastideTerrain.field_for(self)


## Comment la structure se pose sur le relief (voir BastideDrape) : par défaut elle
## épouse la pente ; maisons, terrasses et torii restent d'aplomb.
func terrain_mode() -> int:
	return BastideDrape.Mode.FOLLOW


## Hauteur de pose minimale (structures d'aplomb) : -INF si aucune.
func _terrain_min_lift() -> float:
	return -INF


static func _timed(job: Callable) -> BastideBuildResult:
	var t0 := Time.get_ticks_usec()
	var result: BastideBuildResult = job.call()
	if result == null:
		result = BastideBuildResult.new()
	result.stats["build_ms"] = snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)
	return result


func _finish_build(result: BastideBuildResult) -> void:
	if _task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
	if is_inside_tree():
		_drape_result(result, _pending_drape)
		_apply(result)
	if _dirty_while_running:
		_dirty_while_running = false
		_queue_build()


func _apply(result: BastideBuildResult) -> void:
	if result.is_empty():
		BastideResultApplier.clear(self)
		last_stats = {}
		last_anchors = {}
		_tell_neighbours()
		return
	BastideMeshLod.finish(result)
	BastideResultApplier.apply(self, result, generate_collision, collision_layer, live_edit)
	_apply_look()
	last_stats = result.stats
	last_anchors = result.anchors
	rebuilt.emit(last_stats)
	if not live_edit:
		_tell_neighbours()


## Après une génération : annonce aux voisines. Sauf si une autre génération est
## déjà demandée : ce résultat est dépassé, c'est la suivante qui annoncera (sinon
## les voisines se régénéreraient une fois pour rien sur un état intermédiaire).
func _tell_neighbours() -> void:
	if _dirty_while_running and not notify_everything:
		return
	_notify_dependents()


func get_effective_style() -> BastideStyle:
	if style:
		return style
	if _fallback_style == null:
		_fallback_style = BastideStyle.create_default()
	return _fallback_style


## Génération immédiate et synchrone (bouton « Régénérer », scripts, tests).
func rebuild() -> void:
	if not is_inside_tree():
		return
	var r := _timed(_prepare_job())
	_drape_result(r, _pending_drape)
	_apply(r)


func _randomize_seed() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var new_seed := rng.randi_range(1, 99999)
	# EditorInterface est récupéré dynamiquement : ce script doit aussi tourner dans un jeu exporté.
	var editor := Engine.get_singleton(&"EditorInterface") if Engine.has_singleton(&"EditorInterface") else null
	if Engine.is_editor_hint() and editor:
		var ur: Object = editor.call(&"get_editor_undo_redo")
		ur.call(&"create_action", "Nouvelle seed")
		ur.call(&"add_do_property", self, &"seed", new_seed)
		ur.call(&"add_undo_property", self, &"seed", seed)
		ur.call(&"commit_action")
	else:
		seed = new_seed
