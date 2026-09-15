shader_type spatial;
render_mode specular_disabled, diffuse_lambert;

// Minecraft cube + light. Bright top, darker sides, AO in corners.
// Dim den: cooler fill, deeper shade. Not plastic. Not desert.

uniform sampler2D albedo_tex : source_color, filter_nearest;
uniform float value_gain : hint_range(0.2, 1.6) = 1.0;
uniform vec3 pair_tint : source_color = vec3(1.0);
uniform vec3 emit_color : source_color = vec3(0.0);
uniform float emit_energy = 0.0;

varying vec3 v_wnormal;

void vertex() {
	v_wnormal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 n = normalize(v_wnormal);
	vec3 tex = texture(albedo_tex, UV).rgb;
	vec2 e = abs(UV * 2.0 - 1.0);
	float ao = 1.0 - 0.46 * pow(e.x, 5.0) * pow(e.y, 5.0);
	float top = clamp(n.y, 0.0, 1.0);
	float bot = clamp(-n.y, 0.0, 1.0);
	vec3 face = vec3(0.56, 0.54, 0.66);
	face = mix(face, vec3(0.92, 0.90, 0.88), top);
	face = mix(face, vec3(0.18, 0.18, 0.26), bot);
	ALBEDO = tex * pair_tint * value_gain * face * ao;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	EMISSION = emit_color * emit_energy;
}

void light() {
	float ndotl = max(dot(NORMAL, LIGHT), 0.0);
	float wrap = max(dot(NORMAL, LIGHT) * 0.52 + 0.22, 0.0);
	vec3 warm = vec3(0.78, 0.80, 0.90);
	vec3 cool = vec3(0.18, 0.20, 0.32);
	vec3 shade = mix(cool, warm, ndotl);
	DIFFUSE_LIGHT += ATTENUATION * LIGHT_COLOR * shade * wrap;
}
