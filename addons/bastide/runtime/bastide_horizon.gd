@tool
class_name BastideHorizon
extends MeshInstance3D
## Montagnes lointaines tout autour du monde : un anneau de relief bas en
## polygones (quelques milliers de triangles) qui ferme l'horizon là où le terrain
## s'arrête. La brume du jour (BastideDayNight) les teinte et les adoucit ; elles ne
## projettent pas d'ombre et ne sont jamais touchées par la caméra ou l'outil.

## Rayon intérieur (doit passer sous le bord du terrain) et extérieur de l'anneau (m).
@export var inner_radius := 236.0:
	set(value):
		inner_radius = value
		_rebuild()
@export var outer_radius := 1100.0:
	set(value):
		outer_radius = value
		_rebuild()
## Hauteur des sommets (min, max) au-dessus du sol (m).
@export var peak_height := Vector2(70.0, 210.0):
	set(value):
		peak_height = value
		_rebuild()
@export var seed := 5:
	set(value):
		seed = value
		_rebuild()
@export var low_color := Color(0.4, 0.47, 0.36):
	set(value):
		low_color = value
		_rebuild()
@export var high_color := Color(0.52, 0.57, 0.66):
	set(value):
		high_color = value
		_rebuild()

const SECTORS := 220
const RINGS := 12


func _ready() -> void:
	_rebuild()


func _rebuild() -> void:
	if not is_inside_tree():
		return
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	noise.frequency = 0.55
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	verts.resize((SECTORS + 1) * RINGS)
	cols.resize(verts.size())
	for i in SECTORS + 1:
		var a := TAU * float(i) / SECTORS
		var dir := Vector3(cos(a), 0.0, sin(a))
		# Coordonnées sur un cercle : le bruit se referme sans couture.
		var cx := cos(a) * 3.0
		var cz := sin(a) * 3.0
		for k in RINGS:
			var t := float(k) / (RINGS - 1)
			# Anneaux serrés près du bord du terrain, espacés au loin.
			var r := lerpf(inner_radius, outer_radius, t * t)
			# Profil : collines basses d'abord, sommets loin (on les voit petits et
			# bleutés dans la brume), léger retombé au fond.
			var prof := 0.12 * smoothstep(0.0, 0.3, t) + 0.88 * smoothstep(0.35, 0.85, t) - 0.25 * smoothstep(0.9, 1.0, t)
			var n := (noise.get_noise_3d(cx, float(k) * 0.35, cz) + 1.0) * 0.5
			var h := lerpf(peak_height.x, peak_height.y, n) * prof
			if k == 0:
				h = -6.0
			var v := dir * r + Vector3(0.0, h, 0.0)
			verts[i * RINGS + k] = v
			var c := low_color.lerp(high_color, clampf(h / peak_height.y, 0.0, 1.0))
			cols[i * RINGS + k] = c.darkened(0.08 * (1.0 - t))
	var idx := PackedInt32Array()
	for i in SECTORS:
		for k in RINGS - 1:
			var a0 := i * RINGS + k
			var b0 := (i + 1) * RINGS + k
			idx.append_array([a0, b0, a0 + 1, a0 + 1, b0, b0 + 1])
	# Orientation : faces avant vers le haut (Godot : sens horaire vu de face).
	for j in range(0, idx.size(), 3):
		var p0 := verts[idx[j]]
		if (verts[idx[j + 1]] - p0).cross(verts[idx[j + 2]] - p0).y > 0.0:
			var tmp := idx[j + 1]
			idx[j + 1] = idx[j + 2]
			idx[j + 2] = tmp
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var st := SurfaceTool.new()
	st.create_from_arrays(arr)
	st.generate_normals()
	var m := st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.surface_set_material(0, mat)
	mesh = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
