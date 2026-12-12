@tool
class_name BastideDecorCatalog
extends RefCounted
## Catalogue des objets de décor que le joueur pose à la main : lanternes, mobilier,
## jardin, arbres et fleurs du kit nature, objets de fête.
##
## Une entrée dit ce qu'est l'objet (nom, rayon, hauteur, palette de teintes, lumière,
## flotte-t-il…) ; `parts()` donne ses maillages, calculés une fois puis partagés par
## toutes ses copies (BastideDecorLayer les pose par groupes d'instances).

const SHADER := preload("res://addons/bastide/shaders/bastide_decor.gdshader")

const SMALL := 0
const MEDIUM := 1
const LARGE := 2
## Portée d'affichage par taille (m, × niveau de détail ; 0 = toujours visible).
const RANGE := [60.0, 110.0, 0.0]
## Tailles de maillage des arbres (× taille de base de l'essence) : la taille choisie
## par le joueur s'arrondit à ces crans, le reste passe dans l'échelle de l'instance.
const TREE_STEPS := [0.4, 0.55, 0.7, 0.85, 1.0]
const PLANT_RANGE := 70.0
## Au-delà : massifs fleuris en version légère.
const SHRUB_NEAR := 22.0

const CATEGORIES := [["lumieres", "Lumières"], ["mobilier", "Mobilier"], ["jardin", "Jardin"],
	["arbres", "Arbres"], ["fleurs", "Fleurs"], ["fete", "Fête"]]

## Rôle du maillage → (matière, part de teinte) pour le shader commun.
const ROLE_UV := {
	&"stone": Vector2(0, 0), &"gravel": Vector2(0, 0), &"wood": Vector2(1, 0), &"paint": Vector2(2, 0),
	&"cloth": Vector2(3, 0), &"paper": Vector2(4, 0), &"metal": Vector2(5, 0), &"foliage": Vector2(6, 0),
	&"water": Vector2(7, 0), &"flame": Vector2(8, 0),
	&"stone_t": Vector2(0, 1), &"wood_t": Vector2(1, 1), &"paint_t": Vector2(2, 1), &"cloth_t": Vector2(3, 1),
	&"paper_t": Vector2(4, 1), &"foliage_t": Vector2(6, 1),
}

## Palettes de teintes proposées au joueur (la première est celle par défaut, sauf "tint").
const PALETTES := {
	"tissu": [Color(0.72, 0.18, 0.14), Color(0.17, 0.24, 0.42), Color(0.93, 0.9, 0.82), Color(0.84, 0.63, 0.2),
		Color(0.42, 0.55, 0.36), Color(0.9, 0.56, 0.62), Color(0.5, 0.36, 0.6), Color(0.2, 0.56, 0.58)],
	"papier": [Color(0.9, 0.22, 0.14), Color(1.0, 0.9, 0.7), Color(0.98, 0.6, 0.2), Color(0.98, 0.62, 0.7),
		Color(0.45, 0.66, 0.95), Color(0.55, 0.85, 0.5), Color(0.72, 0.5, 0.9)],
	"email": [Color(0.2, 0.33, 0.6), Color(0.56, 0.72, 0.62), Color(0.72, 0.42, 0.28), Color(0.92, 0.9, 0.85),
		Color(0.14, 0.13, 0.14), Color(0.4, 0.26, 0.16), Color(0.85, 0.7, 0.3)],
	"fleur": [Color(0.95, 0.55, 0.68), Color(0.98, 0.96, 0.9), Color(0.98, 0.82, 0.3), Color(0.86, 0.22, 0.2),
		Color(0.66, 0.5, 0.86), Color(0.42, 0.56, 0.9), Color(0.97, 0.58, 0.22)],
	"poil": [Color(0.86, 0.55, 0.25), Color(0.95, 0.93, 0.88), Color(0.13, 0.12, 0.12), Color(0.55, 0.55, 0.56),
		Color(0.9, 0.8, 0.62)],
	"peinture": [Color(0.72, 0.18, 0.14), Color(0.93, 0.9, 0.82), Color(0.25, 0.42, 0.62), Color(0.42, 0.55, 0.36),
		Color(0.88, 0.7, 0.25), Color(0.9, 0.56, 0.62)],
	# Touffes peintes : la teinte multiplie la peinture, on reste dans les tons clairs.
	"touffe": [Color(1.0, 1.0, 1.0), Color(1.0, 0.82, 0.88), Color(1.0, 0.93, 0.62), Color(0.8, 0.86, 1.0),
		Color(1.0, 0.8, 0.66), Color(0.9, 0.78, 1.0)],
	"herbe": [Color(1.0, 1.0, 1.0), Color(1.0, 0.86, 0.74), Color(0.62, 0.76, 0.46), Color(0.95, 1.0, 0.78)],
}

const ENTRIES := {
	# --- Lumières ---
	"lanterne_pierre": {"name": "Lanterne de pierre", "cat": "lumieres", "size": MEDIUM, "r": 0.5, "h": 1.75,
		"light": Vector3(0, 1.2, 0), "solid": 0.3, "grass": 0.5, "spacing": 4.0},
	"lanterne_neige": {"name": "Lanterne des neiges", "cat": "lumieres", "size": MEDIUM, "r": 0.65, "h": 1.0,
		"light": Vector3(0, 0.56, 0), "solid": 0.4, "grass": 0.6, "spacing": 4.0},
	"lanterne_poteau": {"name": "Lanterne sur poteau", "cat": "lumieres", "size": MEDIUM, "r": 0.3, "h": 2.6,
		"light": Vector3(0, 2.15, 0), "solid": 0.12, "spacing": 5.0},
	"lampion": {"name": "Lampion", "cat": "lumieres", "size": MEDIUM, "r": 0.45, "h": 2.2, "pal": "papier",
		"light": Vector3(0.44, 1.7, 0), "small": true, "spacing": 3.0},
	"andon": {"name": "Lanterne de papier", "cat": "lumieres", "size": SMALL, "r": 0.2, "h": 0.75,
		"light": Vector3(0, 0.37, 0), "small": true, "spacing": 3.0},
	"brasero": {"name": "Brasero", "cat": "lumieres", "size": MEDIUM, "r": 0.4, "h": 1.05,
		"light": Vector3(0, 0.9, 0), "solid": 0.3, "grass": 0.4, "spacing": 4.0},
	"lanterne_flottante": {"name": "Lanterne flottante", "cat": "lumieres", "size": SMALL, "r": 0.2, "h": 0.35, "pal": "papier",
		"tint": 1, "light": Vector3(0, 0.19, 0), "small": true, "float": true, "spacing": 1.5},
	# --- Mobilier ---
	"banc": {"name": "Banc de bois", "cat": "mobilier", "size": MEDIUM, "r": 0.8, "h": 0.5},
	"banc_pierre": {"name": "Banc de pierre", "cat": "mobilier", "size": MEDIUM, "r": 0.8, "h": 0.5, "grass": 0.5},
	"table_basse": {"name": "Table de thé", "cat": "mobilier", "size": MEDIUM, "r": 1.15, "h": 0.5, "pal": "tissu", "grass": 1.0},
	"parasol": {"name": "Ombrelle et banc", "cat": "mobilier", "size": LARGE, "r": 1.4, "h": 2.5, "pal": "tissu", "grass": 0.9},
	"tonneau": {"name": "Tonneau", "cat": "mobilier", "size": MEDIUM, "r": 0.35, "h": 0.75, "solid": 0.3},
	"tonneaux_sake": {"name": "Tonneaux de saké", "cat": "mobilier", "size": MEDIUM, "r": 0.65, "h": 1.15, "pal": "peinture", "solid": 0.55},
	"caisses": {"name": "Caisses", "cat": "mobilier", "size": MEDIUM, "r": 0.6, "h": 0.9, "vars": 3, "solid": 0.5},
	"jarre": {"name": "Jarre", "cat": "mobilier", "size": MEDIUM, "r": 0.35, "h": 0.9, "pal": "email", "vars": 3, "solid": 0.3},
	"seau": {"name": "Seau et louche", "cat": "mobilier", "size": SMALL, "r": 0.25, "h": 0.45},
	"charrette": {"name": "Charrette", "cat": "mobilier", "size": LARGE, "r": 1.2, "h": 1.15, "solid": 0.8},
	"puits": {"name": "Puits", "cat": "mobilier", "size": LARGE, "r": 1.25, "h": 2.8, "solid": 0.8, "grass": 1.0},
	"etal": {"name": "Étal de marché", "cat": "mobilier", "size": LARGE, "r": 1.5, "h": 2.5, "pal": "tissu", "vars": 3, "solid": 1.0, "grass": 1.2},
	"buches": {"name": "Bûcher", "cat": "mobilier", "size": MEDIUM, "r": 0.9, "h": 1.3, "solid": 0.6, "grass": 0.7},
	"panneau": {"name": "Panneau du village", "cat": "mobilier", "size": MEDIUM, "r": 0.6, "h": 1.85},
	"sechoir": {"name": "Linge qui sèche", "cat": "mobilier", "size": MEDIUM, "r": 1.4, "h": 1.8, "pal": "tissu", "tint": 1},
	"epouvantail": {"name": "Épouvantail", "cat": "mobilier", "size": MEDIUM, "r": 0.8, "h": 2.05, "pal": "tissu", "tint": 1},
	"chat": {"name": "Chat", "cat": "mobilier", "size": SMALL, "r": 0.22, "h": 0.4, "pal": "poil", "vars": 2},
	"nichoir": {"name": "Nichoir", "cat": "mobilier", "size": MEDIUM, "r": 0.25, "h": 2.25, "pal": "peinture"},
	# --- Jardin ---
	"rocher": {"name": "Rocher", "cat": "jardin", "size": MEDIUM, "r": 0.6, "h": 0.5, "vars": 3, "scatter": true, "solid": 0.4, "grass": 0.5},
	"rocher_mousse": {"name": "Rocher moussu", "cat": "jardin", "size": MEDIUM, "r": 0.6, "h": 0.5, "vars": 3, "scatter": true, "solid": 0.4, "grass": 0.5},
	"rochers": {"name": "Trois pierres", "cat": "jardin", "size": MEDIUM, "r": 1.1, "h": 0.8, "solid": 0.5, "grass": 0.9},
	"pas_japonais": {"name": "Pas japonais", "cat": "jardin", "size": SMALL, "r": 0.4, "h": 0.08, "vars": 4, "scatter": true, "grass": 0.42, "spacing": 0.85},
	"cairn": {"name": "Cairn", "cat": "jardin", "size": SMALL, "r": 0.3, "h": 0.5},
	"bassin": {"name": "Bassin de pierre", "cat": "jardin", "size": MEDIUM, "r": 0.75, "h": 0.8, "solid": 0.4, "grass": 0.7},
	"shishi": {"name": "Fontaine de bambou", "cat": "jardin", "size": MEDIUM, "r": 0.9, "h": 1.0, "grass": 0.6},
	"pot_fleurs": {"name": "Pot de fleurs", "cat": "jardin", "size": SMALL, "r": 0.22, "h": 0.6, "pal": "fleur", "vars": 3},
	"pot_arbuste": {"name": "Grand pot", "cat": "jardin", "size": MEDIUM, "r": 0.4, "h": 1.3, "pal": "email", "vars": 3, "solid": 0.3},
	"bonsai": {"name": "Bonsaï", "cat": "jardin", "size": SMALL, "r": 0.3, "h": 1.0, "pal": "email", "tint": 1},
	"jardiniere": {"name": "Jardinière", "cat": "jardin", "size": MEDIUM, "r": 0.6, "h": 0.6, "pal": "fleur", "tint": 3},
	"pergola": {"name": "Pergola à glycine", "cat": "jardin", "size": LARGE, "r": 1.9, "h": 2.6, "pal": "fleur", "tint": 4},
	"jizo": {"name": "Statue de Jizō", "cat": "jardin", "size": SMALL, "r": 0.22, "h": 0.72, "pal": "tissu", "vars": 2, "solid": 0.2},
	"hokora": {"name": "Petit sanctuaire", "cat": "jardin", "size": MEDIUM, "r": 0.5, "h": 1.35, "solid": 0.45, "grass": 0.5},
	"meule": {"name": "Meule de paille", "cat": "jardin", "size": MEDIUM, "r": 0.9, "h": 1.9, "solid": 0.75, "grass": 0.8},
	"souche": {"name": "Souche", "cat": "jardin", "size": SMALL, "r": 0.5, "h": 0.4, "solid": 0.3},
	# --- Arbres ---
	"arbre_sakura": {"name": "Cerisier en fleurs", "cat": "arbres", "tree": "sakura", "base": 1.5},
	"arbre_momiji": {"name": "Érable rouge", "cat": "arbres", "tree": "momiji", "base": 1.5},
	"arbre_matsu": {"name": "Pin", "cat": "arbres", "tree": "matsu", "base": 1.2},
	"arbre_chene": {"name": "Chêne", "cat": "arbres", "tree": "chene", "base": 1.5},
	"arbre_hetre": {"name": "Hêtre", "cat": "arbres", "tree": "hetre", "base": 1.5},
	"arbre_cedre": {"name": "Cèdre", "cat": "arbres", "tree": "cedre", "base": 1.8},
	"arbre_camphrier": {"name": "Camphrier", "cat": "arbres", "tree": "camphrier", "base": 1.3},
	"bambous": {"name": "Bambous", "cat": "arbres", "plant": "bamboo", "size": MEDIUM, "scatter": true, "solid": 0.3, "spacing": 1.6},
	"buisson": {"name": "Buisson", "cat": "arbres", "plant": "bush_1", "scatter": true, "spacing": 1.3},
	# --- Fleurs ---
	"fleurs_pres": {"name": "Fleurs des prés", "cat": "fleurs", "tuft": "flower", "tuft_scale": 0.8, "pal": "touffe", "spacing": 0.5},
	"herbes": {"name": "Herbes hautes", "cat": "fleurs", "tuft": "meadow", "tuft_scale": 1.0, "pal": "herbe", "spacing": 0.5},
	"fougere": {"name": "Fougère", "cat": "fleurs", "tuft": "fern", "tuft_scale": 1.2, "spacing": 0.7},
	"roseaux": {"name": "Roseaux", "cat": "fleurs", "tuft": "reed", "tuft_scale": 1.3, "tuft_tint": Color(0.95, 1.0, 0.78), "spacing": 0.6},
	"iris": {"name": "Iris", "cat": "fleurs", "plant": "iris", "spacing": 0.6},
	"fleurs": {"name": "Massif de fleurs", "cat": "fleurs", "plant": "flowers", "spacing": 0.8},
	"fleurs_chaudes": {"name": "Fleurs d'été", "cat": "fleurs", "plant": "flowers_warm", "spacing": 0.8},
	"fleurs_champs": {"name": "Fleurs des champs", "cat": "fleurs", "plant": "flowers_meadow", "spacing": 0.8},
	"azalee_rose": {"name": "Azalée rose", "cat": "fleurs", "plant": "azalea_pink", "spacing": 1.1},
	"azalee_rouge": {"name": "Azalée rouge", "cat": "fleurs", "plant": "azalea_red", "spacing": 1.1},
	"hortensia_bleu": {"name": "Hortensia bleu", "cat": "fleurs", "plant": "hydrangea_blue", "spacing": 1.2},
	"hortensia_rose": {"name": "Hortensia rose", "cat": "fleurs", "plant": "hydrangea_pink", "spacing": 1.2},
	"nenuphar": {"name": "Nénuphars", "cat": "fleurs", "size": SMALL, "r": 0.7, "h": 0.12, "pal": "fleur", "vars": 3, "scatter": true, "float": true, "spacing": 1.3},
	# --- Fête ---
	"nobori": {"name": "Bannière", "cat": "fete", "size": LARGE, "r": 0.4, "h": 4.3, "pal": "tissu", "solid": 0.15, "spacing": 3.0},
	"koinobori": {"name": "Carpes au vent", "cat": "fete", "size": LARGE, "r": 0.9, "h": 5.4, "pal": "tissu", "solid": 0.15, "spacing": 6.0},
	"tambour": {"name": "Tambour de fête", "cat": "fete", "size": MEDIUM, "r": 0.6, "h": 1.1, "solid": 0.5, "grass": 0.5},
	"barque": {"name": "Barque", "cat": "fete", "size": LARGE, "r": 1.3, "h": 0.5, "float": true, "spacing": 4.0},
}

static var _mutex := Mutex.new()
static var _cache := {}
static var _mat: ShaderMaterial
static var _prewarm_task := -1
static var _prewarm_left: Array = []
static var _prewarm_started := false
static var _prewarmed := false


static func has(kind: String) -> bool:
	return ENTRIES.has(kind)


static func entry(kind: String) -> Dictionary:
	return ENTRIES.get(kind, {})


## Sortes d'objets, dans l'ordre du catalogue (d'une catégorie, ou toutes).
static func kinds(cat := "") -> Array:
	var out: Array = []
	for k: String in ENTRIES:
		if cat == "" or String(ENTRIES[k]["cat"]) == cat:
			out.append(k)
	return out


static func display_name(kind: String) -> String:
	return String(entry(kind).get("name", kind))


static func is_tree(kind: String) -> bool:
	return entry(kind).has("tree")


## Nombre de variantes de forme.
static func variants(kind: String) -> int:
	var e := entry(kind)
	if e.has("tree"):
		var sp: Dictionary = BastideKitNature.SPECIES.get(e["tree"], {})
		return clampi((sp.get("models", sp.get("conifer", [])) as Array).size(), 1, 3)
	return int(e.get("vars", 1))


## Teintes proposées pour cet objet (vide : il ne se teinte pas).
static func palette(kind: String) -> Array:
	return PALETTES.get(String(entry(kind).get("pal", "")), [])


## Teinte par défaut (alpha 0 : pas de teinte).
static func default_tint(kind: String) -> Color:
	var pal := palette(kind)
	if pal.is_empty():
		return Color(0, 0, 0, 0)
	return pal[clampi(int(entry(kind).get("tint", 0)), 0, pal.size() - 1)]


## Posé au hasard (rotation, taille, variante tirées à chaque pose) : rochers, plantes, arbres.
static func scatters(kind: String) -> bool:
	var e := entry(kind)
	return bool(e.get("scatter", e.has("tree") or e.has("plant") or e.has("tuft")))


## Écart entre deux objets posés en glissant la souris (m).
static func spacing(kind: String) -> float:
	var e := entry(kind)
	if e.has("spacing"):
		return float(e["spacing"])
	if e.has("tree"):
		return 5.0
	return maxf(radius(kind) * 2.3, 0.5)


static func size_class(kind: String) -> int:
	var e := entry(kind)
	if e.has("tree"):
		return LARGE
	return int(e.get("size", SMALL))


static func scale_limits(kind: String) -> Vector2:
	if is_tree(kind):
		return Vector2(TREE_STEPS[0], 1.15)
	return Vector2(0.5, 1.8)


static func default_scale(kind: String) -> float:
	return 0.7 if is_tree(kind) else 1.0


## Rayon au sol (m, à l'échelle 1) : sélection à la souris, écart du pinceau.
static func radius(kind: String) -> float:
	var e := entry(kind)
	if e.has("r"):
		return float(e["r"])
	if e.has("tree"):
		return 1.1
	return _measured(kind).x


## Hauteur utile pour la sélection (m, à l'échelle 1).
static func height(kind: String) -> float:
	var e := entry(kind)
	if e.has("h"):
		return float(e["h"])
	if e.has("tree"):
		return float(BastideKitNature.SPECIES[e["tree"]]["height"]) * float(e.get("base", 1.0)) * 0.6
	return _measured(kind).y


## Rayon de la collision pour le promeneur (0 : on passe au travers).
static func solid_radius(kind: String) -> float:
	var e := entry(kind)
	if e.has("tree"):
		return 0.4
	return float(e.get("solid", 0.0))


static func _measured(kind: String) -> Vector2:
	var key := "size/" + kind
	_mutex.lock()
	var cached: Variant = _cache.get(key)
	_mutex.unlock()
	if cached != null:
		return cached
	var out := Vector2(0.4, 0.6)
	var ps := parts(kind, 0, 1.0)
	if not ps.is_empty() and ps[0]["mesh"] != null:
		var box: AABB = (ps[0]["mesh"] as Mesh).get_aabb()
		out = Vector2(clampf(maxf(maxf(absf(box.position.x), absf(box.end.x)), maxf(absf(box.position.z), absf(box.end.z))) * 0.75, 0.2, 1.5),
				clampf(box.end.y, 0.2, 6.0))
	_mutex.lock()
	_cache[key] = out
	_mutex.unlock()
	return out


## Le matériau commun des objets dessinés (un seul pour tous).
static func material() -> ShaderMaterial:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = SHADER
	return _mat


## Taille de maillage (arbres : cran le plus proche ; le reste : 1).
static func mesh_scale(kind: String, scale: float) -> float:
	if not is_tree(kind):
		return 1.0
	var best: float = TREE_STEPS[0]
	for s: float in TREE_STEPS:
		if absf(s - scale) < absf(best - scale):
			best = s
	return best


## Échelle à donner à l'instance pour un objet de taille `scale`.
static func instance_scale(kind: String, scale: float) -> float:
	return scale / mesh_scale(kind, scale)


## Clé du groupe d'instances : deux objets de même clé partagent leurs maillages.
static func bucket_key(kind: String, variant: int, scale: float, tint: Color) -> String:
	var e := entry(kind)
	var v := posmod(variant, variants(kind))
	if e.has("tree"):
		return "%s/%d/%.2f" % [kind, v, mesh_scale(kind, scale)]
	if e.has("tuft") and e.has("pal"):
		return "%s/%s" % [kind, tint.to_html(false)]
	return "%s/%d" % [kind, v]


## Maillages de l'objet : [{mesh, mat (null : celui du maillage), shadow, vis: Vector2
## (début, fin), tinted (reçoit la teinte par instance)}].
static func parts(kind: String, variant := 0, scale := 1.0, tint := Color(0, 0, 0, 0)) -> Array:
	var e := entry(kind)
	if e.is_empty():
		return []
	var key := bucket_key(kind, variant, scale, tint)
	_mutex.lock()
	var cached: Variant = _cache.get(key)
	_mutex.unlock()
	if cached != null:
		return cached
	var v := posmod(variant, variants(kind))
	var off := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var out: Array = []
	if e.has("tree"):
		var sz := maxf(snappedf(float(e.get("base", 1.0)) * mesh_scale(kind, scale), 0.1), 0.1)
		var near := BastideKitNature.tree(e["tree"], v, sz)
		var far := BastideKitNature.tree(e["tree"], v, sz, true)
		var bark := BastideKitNature.trunk_material()
		out.append({"mesh": near["trunk"], "mat": bark, "shadow": off, "vis": Vector2.ZERO, "tinted": false})
		out.append({"mesh": near["crown"], "mat": near["crown_mat"], "shadow": off,
			"vis": Vector2(0, BastideForestBuilder.NEAR_CROWN), "tinted": false})
		out.append({"mesh": far["crown"], "mat": far["crown_mat"], "shadow": off,
			"vis": Vector2(BastideForestBuilder.NEAR_CROWN, 0), "tinted": false})
		out.append({"mesh": near["shadow"], "mat": bark, "shadow": GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
			"vis": Vector2(0, BastideForestBuilder.SHADOW_RANGE), "tinted": false})
	elif e.has("plant"):
		var p := BastideKitNature.plant(e["plant"])
		var vis := Vector2(0, RANGE[MEDIUM] if int(e.get("size", SMALL)) >= MEDIUM else PLANT_RANGE)
		if p.has("mesh") and p["mesh"] != null:
			if p.get("trunk") != null:
				# Massif en petites cartes (des milliers de triangles) : entier de près,
				# trois fois plus léger au-delà de SHRUB_NEAR.
				var lite := BastideKitNature.plant(e["plant"], 1.0, true)
				out.append({"mesh": p["mesh"], "mat": p["mat"], "shadow": off, "vis": Vector2(0, SHRUB_NEAR), "tinted": false})
				out.append({"mesh": lite["mesh"], "mat": lite["mat"], "shadow": off, "vis": Vector2(SHRUB_NEAR, vis.y), "tinted": false})
				out.append({"mesh": p["trunk"], "mat": BastideKitNature.trunk_material(), "shadow": off, "vis": vis, "tinted": false})
			else:
				out.append({"mesh": p["mesh"], "mat": p["mat"], "shadow": off, "vis": vis, "tinted": false})
	elif e.has("tuft"):
		var t: Color = e.get("tuft_tint", Color.WHITE)
		if e.has("pal") and tint.a > 0.0:
			t = Color(tint.r, tint.g, tint.b)
		var p := BastideKitNature.tuft(e["tuft"], t, float(e.get("tuft_scale", 1.0)))
		if p.is_empty():
			p = BastideKitNature.plant("fern")
		if p.has("mesh") and p["mesh"] != null:
			out.append({"mesh": p["mesh"], "mat": p["mat"], "shadow": off, "vis": Vector2(0, PLANT_RANGE), "tinted": false})
	else:
		var size := int(e.get("size", SMALL))
		var mesh := BastideDecorMesher.build(kind, v).commit_merged(ROLE_UV, material())
		out.append({"mesh": mesh, "mat": null,
			"shadow": GeometryInstance3D.SHADOW_CASTING_SETTING_ON if size >= MEDIUM else off,
			"vis": Vector2(0, RANGE[size]), "tinted": true})
	out = out.filter(func(p: Dictionary) -> bool:
		return p["mesh"] != null and (p["mesh"] as Mesh).get_surface_count() > 0)
	_mutex.lock()
	_cache[key] = out
	_mutex.unlock()
	return out


## Nombre de triangles d'un objet (suivi des performances).
static func triangles(kind: String, variant := 0) -> int:
	var n := 0
	for p: Dictionary in parts(kind, variant, default_scale(kind), default_tint(kind)):
		var m: Mesh = p["mesh"]
		for s in m.get_surface_count():
			var arr := m.surface_get_arrays(s)
			var idx: Variant = arr[Mesh.ARRAY_INDEX]
			n += (idx as PackedInt32Array).size() / 3 if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return n


## Un objet seul, hors du calque (aperçu sous la souris, objet sélectionné, vignette) :
## un nœud qui porte un petit groupe d'une instance par maillage. Comme dans le
## calque, c'est au nœud de porter l'échelle instance_scale(kind, scale).
static func make_node(kind: String, variant := 0, tint := Color(0, 0, 0, 0), scale := 1.0, overlay: Material = null) -> Node3D:
	var root := Node3D.new()
	for p: Dictionary in parts(kind, variant, scale, tint):
		var vis: Vector2 = p["vis"]
		if int(p["shadow"]) == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY or vis.x > 0.0:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = bool(p["tinted"])
		mm.mesh = p["mesh"]
		mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D.IDENTITY)
		if mm.use_custom_data:
			mm.set_instance_custom_data(0, Color(tint.r, tint.g, tint.b, 0.37))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = p["mat"]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.material_overlay = overlay
		root.add_child(mmi)
	return root


## Boîte englobante de l'objet à l'échelle 1 (parties visibles de près).
static func bounds(kind: String, variant := 0) -> AABB:
	var box := AABB()
	var first := true
	var scale := default_scale(kind)
	var k := instance_scale(kind, scale) / scale
	for p: Dictionary in parts(kind, variant, scale, default_tint(kind)):
		if int(p["shadow"]) == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY or (p["vis"] as Vector2).x > 0.0:
			continue
		var b: AABB = (p["mesh"] as Mesh).get_aabb()
		b = AABB(b.position * k, b.size * k)
		box = b if first else box.merge(b)
		first = false
	return box


## Prépare en arrière-plan tous les objets à leur taille par défaut (les arbres du
## kit coûtent quelques dixièmes de seconde : autant que ce soit avant le premier
## clic, et jamais pendant une image). À appeler sur le fil principal.
static func prewarm() -> void:
	if _prewarm_started:
		return
	_prewarm_started = true
	# Modèles du kit et matériaux : créés ici, jamais dans le fil de calcul.
	BastideWarmup.prepare()
	material()
	_prewarm_left = ENTRIES.keys()
	_prewarm_next()


## Un objet par tâche, l'une après l'autre : une longue tâche unique occuperait à
## elle seule une place de tâche de fond (il n'y en a qu'une sur un processeur à
## 4 fils) et ferait attendre les maisons en construction et le moteur.
static func _prewarm_next() -> void:
	if _prewarm_left.is_empty():
		_prewarmed = true
		return
	var k: String = _prewarm_left.pop_front()
	_prewarm_task = WorkerThreadPool.add_task(func() -> void:
		parts(k, 0, default_scale(k), default_tint(k))
		_prewarm_advance.call_deferred())


## Sur le fil principal, quand un objet est prêt : on passe au suivant.
static func _prewarm_advance() -> void:
	if _prewarm_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_prewarm_task)
		_prewarm_task = -1
	_prewarm_next()


## Les objets sont-ils tous prêts ?
static func prewarm_done() -> bool:
	return _prewarmed
