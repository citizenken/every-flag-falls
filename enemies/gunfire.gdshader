shader_type canvas_item;
render_mode blend_add; // Optional: makes overlapping bullets glow nicely

uniform vec4 bullet_color : source_color = vec4(1.0, 0.8, 0.2, 1.0);
uniform float glow_strength : hint_range(1.0, 10.0) = 2.5;
uniform float speed : hint_range(0.1, 20.0) = 3.0;
uniform float tail_length : hint_range(0.01, 1.0) = 0.2;
uniform float edge_softness : hint_range(0.0, 0.5) = 0.25;
uniform bool loop = false;
uniform float progress : hint_range(0.0, 1.5) = 0.0; // Used when loop is false

void fragment() {
	// Drive position with TIME for continuous fire, or 'progress' for a single shot
	float head = loop ? fract(TIME * speed) : progress;

	// Distance behind the bullet head along the line
	float dist = head - UV.x;
	if (loop && dist < 0.0) {
		dist += 1.0;
	}

	// Cut off everything in front of the head and fade out the tail
	float length_mask = step(0.0, dist) * (1.0 - smoothstep(0.0, tail_length, dist));

	// Soften the top and bottom edges of the Line2D
	float width_mask = 1.0 - smoothstep(0.5 - edge_softness, 0.5, abs(UV.y - 0.5));

	float alpha = length_mask * width_mask * bullet_color.a;
	COLOR = vec4(bullet_color.rgb * glow_strength, alpha);
}
