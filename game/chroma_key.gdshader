shader_type canvas_item;

// Cheap magenta-fringe kill for the keyed concept-art placeholders.
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	if (c.r > 0.55 && c.b > 0.55 && c.g < 0.42) {
		c.a = 0.0;
	}
	COLOR = c;
}
