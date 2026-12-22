shader_type canvas_item;

// --- driven from code ---
uniform float wind : hint_range(0.0, 1.0) = 1.0;     // 0 = slow and short, 1 = full speed
uniform float lean : hint_range(-1.0, 1.0) = 0.0;    // smoothed strafe: positive = strafing right, tail trails left

// --- the texture layout (update these if your canvas changes) ---
uniform float cloth_rows = 84.0;    // rows the cloth fills, measured from the top of the texture
uniform float cloth_px = 16.0;      // cloth width in texels

// --- length ---
uniform float min_length : hint_range(0.2, 1.0) = 0.55;   // fraction of full length at zero wind

// --- sway ---
uniform float sway_px = 6.0;        // tail sway at full wind (texels)
uniform float wave_freq = 9.0;
uniform float wave_speed = 8.0;
uniform float lean_px = 5.0;        // how far the tail swings at full lean (texels)
uniform float ramp_power = 0.75;    // 1 = linear build-up toward the tail, lower = moves sooner near the pole
uniform float drape = 0.10;         // extra tail drop at full lean (fraction of cloth length)

// --- twist (the top-down illusion) ---
uniform float twist_freq = 11.0;
uniform float twist_speed = 9.6;
uniform float twist_amount : hint_range(0.0, 1.0) = 0.55;   // 0 = flat ribbon, 1 = pinches to a thread
uniform float min_squeeze = 0.4;
uniform float shade_amount = 0.15;

// --- pixel look ---
uniform float band_rows = 2.0;      // rows that move together (2 or 4 for chunky pixels, 1 for smooth)

void fragment() {
	vec2 tex_size = vec2(textureSize(TEXTURE, 0));
	float row = floor(UV.y * tex_size.y);
	float band_row = floor(row / band_rows) * band_rows + band_rows * 0.5;

	// Length: the whole cloth is compressed toward the pole as wind drops
	float length_scale = mix(min_length, 1.0, wind);
	float len_rows = cloth_rows * length_scale;
	float t = band_row / len_rows;                       // 0 at the pole, 1 at the (shortened) tail
	float tc = clamp(t, 0.0, 1.0);

	// Sway: normalized to the cloth, so it begins right under the pole
	float ramp = pow(tc, ramp_power);
	float amp = sway_px * mix(0.4, 1.0, wind);
	float spd = wave_speed * mix(0.5, 1.0, wind);
	float phase = tc * wave_freq;
	float wave = sin(phase - TIME * spd) + 0.4 * sin(phase * 2.2 - TIME * spd * 1.3);
	float shift_px = floor((wave * amp - lean * lean_px) * ramp + 0.5);   // + = cloth moves right

	// Twist: narrow where the cloth turns edge-on, shade by which way it faces
	float mask = clamp(tc * 3.0, 0.0, 1.0);              // keeps the top rows steady
	float tw = sin(tc * twist_freq - TIME * twist_speed);
	float squeeze = 1.0 - twist_amount * mix(0.5, 1.0, wind) * (1.0 - abs(tw)) * mask;
	squeeze = max(squeeze, min_squeeze);
	float w_px = max(floor(cloth_px * squeeze * 0.5 + 0.5) * 2.0, 2.0);   // even texel widths stay centered
	squeeze = w_px / cloth_px;

	// Sample: compress vertically for wind, drop the tail for drape, squeeze and shift horizontally
	float src_row = (row + 0.5) / length_scale - drape * cloth_rows * abs(lean) * ramp;
	float v = (floor(src_row) + 0.5) / tex_size.y;
	float u = 0.5 + (UV.x - 0.5 - shift_px / tex_size.x) / squeeze;

	vec4 c = texture(TEXTURE, vec2(u, v));
	float facing = step(0.35, tw) - step(0.35, -tw);     // +1 faces up, -1 faces away, 0 in between
	c.rgb *= 1.0 + facing * shade_amount * mask * mix(0.5, 1.0, wind);
	c.a *= (1.0 - step(len_rows, float(row))) * step(0.0, u) * step(u, 1.0);   // nothing below the shortened tail
	COLOR = c;
}
