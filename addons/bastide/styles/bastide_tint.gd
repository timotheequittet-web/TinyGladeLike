class_name BastideTint
extends RefCounted
## Couleurs au choix du joueur pour une maison : murs, bois, toit.
##
## Les couleurs des maisons sont écrites dans les sommets de leurs maillages. Une
## maison recolorée est donc simplement bâtie avec une variante du style dont
## seules les couleurs changent : elle garde les matériaux du style d'origine et ne
## coûte rien de plus à la carte graphique.
## Chaque style garde lui-même ses variantes recolorées (BastideStyle._tints), et
## une variante ne retient pas son style d'origine (lien faible) : elles
## disparaissent avec lui. Pas de cache en variable statique ici : des styles
## gardés dans une variable statique et portés par des structures font planter
## Godot à la fermeture du jeu.

## Teintes proposées au joueur : des tons de campagne qui vont ensemble.
const WALLS := [Color(0.94, 0.92, 0.86), Color(0.9, 0.83, 0.68), Color(0.82, 0.66, 0.42), Color(0.84, 0.67, 0.6),
	Color(0.71, 0.77, 0.65), Color(0.72, 0.78, 0.83), Color(0.72, 0.45, 0.34), Color(0.3, 0.29, 0.29)]
const WOODS := [Color(0.27, 0.19, 0.14), Color(0.42, 0.27, 0.16), Color(0.62, 0.44, 0.24), Color(0.6, 0.16, 0.12),
	Color(0.13, 0.12, 0.12), Color(0.5, 0.47, 0.43), Color(0.2, 0.31, 0.25)]
const ROOFS := [Color(0.32, 0.34, 0.38), Color(0.3, 0.38, 0.5), Color(0.62, 0.32, 0.22), Color(0.5, 0.18, 0.15),
	Color(0.31, 0.41, 0.29), Color(0.15, 0.15, 0.17), Color(0.72, 0.6, 0.36), Color(0.41, 0.27, 0.37)]
const PARTS := ["wall", "wood", "roof"]


## `base` avec d'autres couleurs. `colors` : {"wall", "wood", "roof"} → Color ou
## texte « rrggbb » ; une clé absente garde la couleur d'origine. Une même
## combinaison n'est calculée qu'une fois. À appeler sur le thread principal.
static func of(base: BastideStyle, colors: Dictionary) -> BastideStyle:
	var wall: Variant = as_color(colors.get("wall"))
	var wood: Variant = as_color(colors.get("wood"))
	var top: Variant = as_color(colors.get("roof"))
	if base == null or (wall == null and wood == null and top == null):
		return base
	var key := "%s|%s|%s" % [(wall as Color).to_html(false) if wall != null else "", (wood as Color).to_html(false) if wood != null else "",
			(top as Color).to_html(false) if top != null else ""]
	if base._tints.has(key):
		return base._tints[key]
	base.prepare()
	# Le style d'origine est retouché (éditeur) : ses variantes sont à refaire.
	if not base.changed.is_connected(base._drop_tints):
		base.changed.connect(base._drop_tints)
	var v := base.duplicate(false) as BastideStyle
	var b0 := base.get_building_style()
	var bs := b0.duplicate() as BastideBuildingStyle
	var rs := base.get_roof_style().duplicate() as BastideRoofStyle
	var kept := {}
	if wall != null:
		var w: Color = wall
		bs.plaster_color = w
		bs.plaster_color_alt = w.darkened(0.05)
		kept["wall"] = w.to_html(false)
	if wood != null:
		# Chaque bois garde son écart de clarté avec l'ossature (huisseries un peu plus
		# claires, soubassement plus sombre…), dans la nouvelle teinte.
		var ref := b0.timber_color
		var c: Color = wood
		bs.timber_color = c
		bs.wood_color = _shade(b0.wood_color, ref, c)
		bs.door_color = _shade(b0.door_color, ref, c)
		bs.wainscot_color = _shade(b0.wainscot_color, ref, c)
		rs.underside_color = _shade(rs.underside_color, ref, c)
		rs.gable_color = _shade(rs.gable_color, ref, c)
		# Terriers : la porte ronde tirait sa couleur au sort ; elle suit le choix.
		if not bs.door_colors.is_empty():
			bs.door_colors = PackedColorArray([c.lightened(0.12)])
		kept["wood"] = c.to_html(false)
	if top != null:
		var t: Color = top
		var ref := rs.roof_colors[0] if not rs.roof_colors.is_empty() else t
		rs.ridge_color = _shade(rs.ridge_color, ref, t)
		rs.roof_colors = PackedColorArray([t])
		kept["roof"] = t.to_html(false)
	v.building = bs
	v.roof = rs
	v.share_materials(base)
	v._source_path = base.source_path()
	v._tint_of = weakref(base)
	v._tint_colors = kept
	base._tints[key] = v
	return v


## Color ou texte « rrggbb » → Color ; null pour tout le reste.
static func as_color(v: Variant) -> Variant:
	if v is Color:
		return v
	if v is String and Color.html_is_valid(v):
		return Color.html(v)
	return null


## `c` à la clarté relative de `x` par rapport à `ref`.
static func _shade(x: Color, ref: Color, c: Color) -> Color:
	var k := clampf(x.get_luminance() / maxf(ref.get_luminance(), 0.03), 0.45, 2.2)
	return Color(minf(c.r * k, 1.0), minf(c.g * k, 1.0), minf(c.b * k, 1.0))
