// Window glass in the stylized look (Look.stylized): night_glass.gdshader's lamps and lit windows, but by day a
// painted sky reflection over a dim warm room, brighter toward the sky and at grazing angles, never a black hole.
shader_type spatial;

global uniform float night_lights;
uniform bool lamp = false;
uniform vec3 sky_tint : source_color = vec3(0.55, 0.68, 0.8);
uniform vec3 room : source_color = vec3(0.2, 0.17, 0.14);

varying vec3 world_pos;
varying vec2 house;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void vertex() {
	// A centimetre proud, so a shop's pane wins over the frame it sits flush in.
	VERTEX += NORMAL * 0.012;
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
		vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
		float sky = smoothstep(-0.25, 0.5, r.y);
		float grazing = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		// A pale band of reflected sky across each pane, the room showing through below it.
		float band = smoothstep(0.35, 0.6, fract(world_pos.y * 0.55 + hash(pane) * 0.3));
		vec3 day = mix(room * (0.8 + 0.4 * hash(pane + 1.7)), sky_tint, clamp(0.25 + 0.45 * sky + 0.3 * grazing + 0.15 * band, 0.0, 0.9));
		ALBEDO = day * (1.0 - night_lights * 0.8);
		ROUGHNESS = 0.2;
		SPECULAR = 0.5;
		EMISSION = day * 0.35 * (1.0 - night_lights) + vec3(1.0, 0.7, 0.4) * (1.6 + 1.2 * hash(pane + 3.1)) * lit * night_lights;
	}
}
