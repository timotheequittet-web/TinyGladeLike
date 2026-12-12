// Objets de décor posés à la main (BastideDecorLayer) : un seul matériau et une
// seule surface par objet, quelle que soit sa matière. Des centaines d'objets
// différents coûtent alors un appel de dessin par sorte d'objet et par case.
//
// Par sommet : COLOR.rgb = couleur (sRGB), COLOR.a = souplesse au vent (0 rigide,
// 1 tissu libre) ; UV.x = matière (voir M_*), UV.y = part de la teinte du joueur.
// Par instance (INSTANCE_CUSTOM) : rgb = teinte choisie (sRGB), a = phase (0..1).
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

const float M_STONE = 0.0;
const float M_WOOD = 1.0;
const float M_PAINT = 2.0;
const float M_CLOTH = 3.0;
const float M_PAPER = 4.0;   // papier éclairé de l'intérieur
const float M_METAL = 5.0;
const float M_LEAF = 6.0;
const float M_WATER = 7.0;
const float M_FLAME = 8.0;

// 0 en plein jour, 1 lanternes allumées à fond (suit BastideGlow).
uniform float lamp : hint_range(0.0, 1.0) = 0.0;
uniform float wind : hint_range(0.0, 2.0) = 1.0;
uniform vec4 moss_color : source_color = vec4(0.36, 0.45, 0.22, 1.0);

varying vec3 world_pos;
varying vec3 world_nrm;
varying vec3 tint;
varying float phase;
varying float matter;

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i + vec3(0, 0, 0)), hash3(i + vec3(1, 0, 0)), f.x),
				   mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
			   mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x),
				   mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

vec3 to_linear(vec3 c) {
	c = clamp(c, vec3(0.0), vec3(1.0));
	return mix(pow((c + vec3(0.055)) / 1.055, vec3(2.4)), c / 12.92, step(c, vec3(0.04045)));
}

void vertex() {
	matter = UV.x;
	phase = INSTANCE_CUSTOM.a;
	// Sans teinte (aperçu hors MultiMesh : INSTANCE_CUSTOM nul), la couleur reste telle quelle.
	vec3 t = INSTANCE_CUSTOM.rgb;
	tint = mix(vec3(1.0), dot(t, vec3(1.0)) > 0.001 ? t : vec3(1.0), UV.y);
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Tissus, bannières, feuillages, flammes : ils respirent avec le vent. Le reste
	// (pierre, bois, papier, métal…) ne bouge jamais, quelle que soit la souplesse écrite.
	bool supple = abs(UV.x - M_CLOTH) < 0.5 || abs(UV.x - M_LEAF) < 0.5 || abs(UV.x - M_FLAME) < 0.5;
	float soft = supple ? COLOR.a : 0.0;
	if (soft > 0.001) {
		float t0 = TIME * 1.3 + wp.x * 0.35 + wp.z * 0.27 + phase * 6.283;
		vec3 push = vec3(sin(t0) * 0.6 + sin(t0 * 2.3 + 1.7) * 0.25, 0.0, cos(t0 * 0.8) * 0.45 + sin(t0 * 1.9) * 0.2);
		// Le souffle est donné dans le monde : on le ramène dans le repère de l'objet.
		vec3 local = (inverse(MODEL_MATRIX) * vec4(push, 0.0)).xyz;
		VERTEX += local * soft * 0.085 * wind;
		VERTEX.y += sin(t0 * 2.1) * soft * 0.012 * wind;
	}
	world_pos = wp;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz + vec3(0.0, 1e-5, 0.0));
}

void fragment() {
	vec3 base = to_linear(COLOR.rgb * tint);
	vec3 col = base;
	float rough = 0.85;
	float spec = 0.3;
	float metal = 0.0;
	vec3 glow = vec3(0.0);
	if (matter < M_STONE + 0.5) {
		float grain = vnoise(world_pos * 7.0) * 0.6 + vnoise(world_pos * 17.0) * 0.4;
		float blotch = vnoise(world_pos * 1.3 + vec3(13.1));
		col = base * (1.0 + (grain - 0.5) * 0.4) * (1.0 + (blotch - 0.5) * 0.22);
		// Mousse en plaques sur les faces tournées vers le ciel.
		float up = smoothstep(0.55, 0.95, world_nrm.y);
		float patches = smoothstep(0.5, 0.72, vnoise(world_pos * 1.9 + vec3(4.2)) + (grain - 0.5) * 0.5);
		col = mix(col, moss_color.rgb * (0.75 + grain * 0.45), up * patches * 0.3);
		rough = 0.92 - grain * 0.1;
	} else if (matter < M_WOOD + 0.5) {
		vec3 s = abs(world_nrm.y) > 0.6 ? vec3(1.0, 1.0, 1.0 / 14.0) : vec3(1.0, 1.0 / 14.0, 1.0);
		vec3 p = world_pos * 9.0 * s;
		float grain = vnoise(p) * 0.65 + vnoise(p * 2.7) * 0.35;
		float rings = sin(grain * 18.0) * 0.5 + 0.5;
		col = base * (1.0 + (rings - 0.5) * 0.22) * (1.0 + (vnoise(world_pos * 1.1 + vec3(7.3)) - 0.5) * 0.2);
		rough = 0.75 + (rings - 0.5) * 0.1;
		spec = 0.35;
	} else if (matter < M_PAINT + 0.5) {
		col = base * (1.0 + (vnoise(world_pos * 3.0) - 0.5) * 0.08);
		rough = 0.5;
		spec = 0.45;
	} else if (matter < M_CLOTH + 0.5) {
		// Trame fine du tissu, un peu de lumière qui passe au travers.
		float weave = vnoise(world_pos * vec3(60.0, 60.0, 60.0));
		col = base * (0.94 + weave * 0.1);
		rough = 1.0;
		spec = 0.1;
		BACKLIGHT = base * 0.35;
	} else if (matter < M_PAPER + 0.5) {
		float flick = 0.9 + 0.07 * sin(TIME * 7.3 + phase * 40.0) + 0.04 * sin(TIME * 13.1 + phase * 71.0);
		col = base;
		rough = 1.0;
		glow = base * mix(0.22, 2.4, lamp) * flick;
	} else if (matter < M_METAL + 0.5) {
		col = base * (0.9 + vnoise(world_pos * 9.0) * 0.2);
		metal = 0.75;
		rough = 0.42;
		spec = 0.6;
	} else if (matter < M_LEAF + 0.5) {
		float shade = clamp(world_nrm.y * 0.5 + 0.5, 0.0, 1.0);
		col = base * (0.8 + shade * 0.28);
		rough = 0.88;
		BACKLIGHT = base * 0.4;
	} else if (matter < M_WATER + 0.5) {
		float ripple = vnoise(vec3(world_pos.x * 9.0, TIME * 0.6, world_pos.z * 9.0));
		col = base * (0.85 + ripple * 0.3);
		rough = 0.06;
		spec = 0.8;
	} else {
		// Flamme : toujours lumineuse, elle danse.
		float flick = 0.8 + 0.2 * sin(TIME * 9.0 + phase * 40.0 + world_pos.y * 9.0);
		col = base;
		glow = base * mix(1.2, 3.2, lamp) * flick;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
	METALLIC = metal;
	EMISSION = glow;
}
