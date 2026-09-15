shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;

// Magenta-fringe kill for SNES spell plates in the 3D skill yard.
uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_disable;

void fragment() {
	vec4 c = texture(albedo_tex, UV);
	float mag = min(c.r, c.b);
	bool keyed = mag > 0.50 && c.g < 0.42 && (c.r + c.b) > c.g * 2.2;
	if (keyed || c.a < 0.08) {
		discard;
	}
	ALBEDO = c.rgb;
	ALPHA = c.a;
	EMISSION = c.rgb * 0.45;
}
