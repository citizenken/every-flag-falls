shader_type canvas_item;
render_mode unshaded;

uniform sampler2DArray action_textures : filter_nearest, repeat_disable;
uniform float default_fps = 8.0;

varying flat vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
}

void fragment() {
	vec4 c = COLOR;
	int start_layer = int(v_custom.r); // First slice of this action
	int frame_count = int(v_custom.g); // Number of frames in this action
	float phase = v_custom.b;
	float fps_mult = v_custom.a;

	int frame = int(mod(floor((TIME + phase) * default_fps * fps_mult), float(max(frame_count, 1))));
	vec2 uv = UV;
	uv.y = 1.0 - uv.y;
	//uv *= 0.85-1.15
	// Pass UV untouched and index the frame slice directly:
	COLOR = texture(action_textures, vec3(uv, float(start_layer + frame))) * c;
}
