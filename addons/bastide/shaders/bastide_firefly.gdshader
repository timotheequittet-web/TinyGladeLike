// Lucioles (MultiMesh de petits quads) : tout le mouvement est dans le shader, le
// processeur ne fait rien image après image. INSTANCE_CUSTOM : x = phase,
// y = vitesse de dérive, z = rythme du clignotement, w = rayon de dérive (m).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float strength = 0.0;
uniform vec4 tint : source_color = vec4(0.78, 1.0, 0.42, 1.0);

varying float blink;

void vertex() {
	float ph = INSTANCE_CUSTOM.x * 6.2831;
	float t = TIME * INSTANCE_CUSTOM.y;
	vec3 drift = vec3(sin(t + ph) + 0.5 * sin(t * 2.3 + ph * 1.7),
		0.45 * sin(t * 1.3 + ph * 2.1),
		cos(t * 0.8 + ph) + 0.5 * cos(t * 1.9 + ph * 0.6)) * INSTANCE_CUSTOM.w;
	// Panneau toujours face à la caméra, centré sur la luciole qui dérive.
	vec3 center = (MODEL_MATRIX * vec4(drift, 1.0)).xyz;
	vec3 view_center = (VIEW_MATRIX * vec4(center, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(view_center + vec3(VERTEX.xy, 0.0), 1.0);
	float b = sin(TIME * INSTANCE_CUSTOM.z + ph * 3.0);
	blink = smoothstep(0.1, 0.9, b) * strength;
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float core = exp(-d * d * 9.0) + 0.35 * exp(-d * d * 2.2);
	ALBEDO = tint.rgb * core * blink * 2.2;
	ALPHA = 1.0;
}
