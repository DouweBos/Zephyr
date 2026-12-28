// Birds: wings flap about the body (|x| from the middle), gulls and buzzards gliding between beats, small birds fast.
// INSTANCE_CUSTOM: r the kind (0 gull, 1 small bird, 2 bird of prey), g its phase.
shader_type spatial;
render_mode cull_disabled;

varying flat int kind;

void vertex() {
	kind = int(INSTANCE_CUSTOM.r * 4.0 + 0.01);
	float phase = INSTANCE_CUSTOM.g * 6.2832;
	float rate = kind == 1 ? 22.0 : (kind == 0 ? 5.5 : 3.0);
	float beat = sin(TIME * rate + phase);
	// Gulls and buzzards glide most of the time, wings held a little up.
	float glide = kind == 1 ? 1.0 : smoothstep(0.2, 0.6, sin(TIME * 0.4 + phase * 3.0));
	float lift = mix(0.3, beat * 0.6, glide);
	VERTEX.y += abs(VERTEX.x) * lift;
}

void fragment() {
	vec3 colour = kind == 0 ? vec3(0.92, 0.92, 0.9) : (kind == 1 ? vec3(0.12, 0.1, 0.09) : vec3(0.35, 0.24, 0.14));
	// A gull's grey wings with black tips, its body white.
	if (kind == 0 && abs(UV.x) > 0.15) {
		colour = abs(UV.x) > 0.8 ? vec3(0.08) : vec3(0.62, 0.64, 0.66);
	}
	ALBEDO = colour;
	ROUGHNESS = 0.9;
	// Seen from below, sunlight through the wings.
	BACKLIGHT = kind == 0 ? vec3(0.6) : vec3(0.15);
}
