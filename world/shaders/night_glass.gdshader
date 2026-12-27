// Window glass that mirrors the sky by day and, once the lamps come on, glows warm in about half the windows of each
// house (picked by where each pane is); with `lamp` on, a street lamp's globe, lit all night.
shader_type spatial;

global uniform float night_lights;
uniform bool lamp = false;

varying vec3 world_pos;
varying vec2 house;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	house = floor(INSTANCE_CUSTOM.xz);
}

void fragment() {
	if (lamp) {
		ALBEDO = vec3(0.9, 0.88, 0.82);
		ROUGHNESS = 0.4;
		EMISSION = vec3(1.0, 0.78, 0.5) * 9.0 * night_lights;
	} else {
		vec2 pane = floor(world_pos.xz * 0.7) + floor(world_pos.y * 0.55) * 17.0 + house;
		float lit = step(0.5, hash(pane));
		ALBEDO = vec3(0.05, 0.06, 0.07);
		ROUGHNESS = 0.05;
		EMISSION = vec3(1.0, 0.7, 0.4) * (1.6 + 1.2 * hash(pane + 3.1)) * lit * night_lights;
	}
}
