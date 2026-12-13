shader_type canvas_item;

// Stage 19: a vertical gold gradient for the opening title. Godot draws a label's dark outline
// and its glyphs as separate passes; only the light glyph pass is recoloured.

uniform vec4 top_colour : source_color = vec4(1.0, 0.87, 0.56, 1.0);
uniform vec4 bottom_colour : source_color = vec4(0.79, 0.49, 0.18, 1.0);
uniform float top = 0.0;
uniform float height = 100.0;

varying float local_y;

void vertex() {
	local_y = VERTEX.y;
}

void fragment() {
	vec4 base = COLOR;
	if (base.r > 0.5) {
		float t = clamp((local_y - top) / max(height, 1.0), 0.0, 1.0);
		COLOR = vec4(mix(top_colour.rgb, bottom_colour.rgb, t), base.a);
	}
}
