class_name BastideDecorIcons
extends Node
## Vignettes du catalogue des objets de décor.
##
## Tous les objets sont dessinés une seule fois, côte à côte, dans une image commune
## (un petit monde à part, caméra sans perspective) ; chaque vignette n'est ensuite
## qu'une région de cette image. Coût : une image de rendu au lancement, puis rien.
## Les objets se préparent d'abord en arrière-plan (BastideDecorCatalog.prewarm) :
## les vignettes arrivent une fraction de seconde après, sans à-coup.

## Les vignettes sont dessinées (avant : elles sont vides).
signal rendered

const Catalog := preload("res://addons/bastide/core/decor/bastide_decor_catalog.gd")
## Côté d'une vignette dans l'image commune (pixels).
const CELL := 128
const COLUMNS := 10
## Part de la case occupée par l'objet.
const FILL := 0.84

var is_rendered := false
var _viewport: SubViewport
var _stage: Node3D
var _camera: Camera3D
var _slots := {}     # sorte -> Rect2 (pixels)
var _frames := -1


func _ready() -> void:
	var kinds := Catalog.kinds()
	var rows := ceili(kinds.size() / float(COLUMNS))
	for i in kinds.size():
		_slots[kinds[i]] = Rect2((i % COLUMNS) * CELL, (i / COLUMNS) * CELL, CELL, CELL)
	_viewport = SubViewport.new()
	_viewport.name = "Vignettes"
	_viewport.size = Vector2i(COLUMNS * CELL, rows * CELL)
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	_stage = Node3D.new()
	_viewport.add_child(_stage)
	# Vue de trois quarts, un peu plongeante, sans perspective : une case par objet.
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = float(rows)
	_camera.near = 0.1
	_camera.far = 200.0
	_camera.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-24.0), deg_to_rad(32.0), 0.0)), Vector3.ZERO)
	_camera.position = _camera.transform.basis.z * 100.0
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 0.97, 0.92)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_camera.environment = env
	_stage.add_child(_camera)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 1.25
	sun.shadow_enabled = false
	sun.rotation = Vector3(deg_to_rad(-48.0), deg_to_rad(-25.0), 0.0)
	_stage.add_child(sun)
	Catalog.prewarm()


func _process(_delta: float) -> void:
	if _frames < 0:
		if not Catalog.prewarm_done():
			return
		_populate(float(_viewport.size.y) / CELL)
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		_frames = 0
		return
	_frames += 1
	if _frames >= 3:
		# L'image est faite : la scène des vignettes n'a plus besoin d'exister.
		_stage.queue_free()
		_stage = null
		is_rendered = true
		set_process(false)
		rendered.emit()


## Vignette d'un objet (région de l'image commune).
func texture(kind: String) -> Texture2D:
	var at := AtlasTexture.new()
	at.atlas = _viewport.get_texture()
	at.region = _slots.get(kind, Rect2(0, 0, CELL, CELL))
	return at


func _populate(rows: float) -> void:
	var b := _camera.global_transform.basis
	for kind: String in _slots:
		var slot: Rect2 = _slots[kind]
		var scale := Catalog.default_scale(kind)
		var node := Catalog.make_node(kind, 0, Catalog.default_tint(kind), scale)
		# Étendue de l'objet vu par la caméra : les huit coins de sa boîte.
		var box := Catalog.bounds(kind, 0)
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for i in 8:
			var c := box.position + Vector3(box.size.x * (i & 1), box.size.y * ((i >> 1) & 1), box.size.z * ((i >> 2) & 1))
			var v := Vector2(c.dot(b.x), c.dot(b.y))
			lo = lo.min(v)
			hi = hi.max(v)
		var span := maxf(maxf(hi.x - lo.x, hi.y - lo.y), 0.05)
		var fit := FILL / span
		var mid := (lo + hi) * 0.5 * fit
		# Centre de la case dans le plan de la caméra (une case = 1 m).
		var cx := (slot.position.x + CELL * 0.5) / CELL - COLUMNS * 0.5
		var cy := rows * 0.5 - (slot.position.y + CELL * 0.5) / CELL
		node.transform = Transform3D(Basis().scaled(Vector3.ONE * fit * Catalog.instance_scale(kind, scale) / scale),
				b.x * (cx - mid.x) + b.y * (cy - mid.y))
		_stage.add_child(node)
