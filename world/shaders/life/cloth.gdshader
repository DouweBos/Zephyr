// Flags and bunting in the wind atmosphere.gd sets. A flag's cloth (uv.x out from the pole) turns downwind about its
// pole and ripples, harder and faster the stronger it blows; bunting's pennants swing about their line. The pattern
// comes from INSTANCE_CUSTOM.r: 0 sprint green, 1 climb dots, then tricolours.
shader_type spatial;
render_mode cull_disabled;

global uniform vec4 wind;
uniform bool bunting = false;

varying vec2 cloth;
varying flat float scheme;
varying vec3 tint;

void vertex() {
	cloth = UV;
	scheme = INSTANCE_CUSTOM.r * 8.0;
	tint = COLOR.rgb;
	float phase = INSTANCE_CUSTOM.g * 6.2832;
	float strength = clamp(wind.z, 0.3, 2.5);
	if (bunting) {
		// UV.y: how far below the line; pennants swing out downwind and flutter.
		vec3 down = transpose(mat3(MODEL_MATRIX)) * vec3(wind.x, 0.0, wind.y);
		float swing = (0.25 + 0.2 * sin(TIME * 3.0 * strength + VERTEX.z * 9.0 + phase)) * strength * UV.y;
		VERTEX.x += sign(down.x + 0.001) * swing * 0.35;
		VERTEX.y += abs(swing) * 0.08;
	} else {
		// Out from the pole downwind, rippling along its length.
		vec3 down = transpose(mat3(MODEL_MATRIX)) * vec3(wind.x, 0.0, wind.y);
		float yaw = atan(-down.z, down.x) + sin(TIME * 0.6 + phase) * 0.15;
		float u = UV.x;
		float wave = sin(u * 9.0 - TIME * (4.0 + 3.0 * strength) + phase) * u * (0.06 + 0.06 * strength);
		float droop = (1.0 - min(strength, 1.0)) * u * u * 0.35;
		vec3 p = vec3(VERTEX.x, VERTEX.y - droop, VERTEX.z + wave);
		float c = cos(yaw), s = sin(yaw);
		VERTEX = vec3(p.x * c + p.z * s, p.y, -p.x * s + p.z * c);
		NORMAL = vec3(s, 0.0, c) * sign(NORMAL.z + 0.0001);
	}
}

void fragment() {
	vec3 colour = tint;
	if (!bunting) {
		int k = int(scheme + 0.5);
		vec2 uv = cloth;
		if (k == 0) {
			colour = abs(uv.y - 0.5) > 0.36 ? vec3(0.95) : vec3(0.05, 0.55, 0.2);
		} else if (k == 1) {
			vec2 cell = fract(uv * vec2(5.0, 3.5)) - 0.5;
			colour = length(cell) < 0.28 ? vec3(0.8, 0.05, 0.05) : vec3(0.95);
		} else {
			vec3 schemes[12] = vec3[](vec3(0.8, 0.1, 0.1), vec3(0.95), vec3(0.1, 0.25, 0.6),
				vec3(0.95, 0.45, 0.05), vec3(0.95), vec3(0.1, 0.5, 0.2),
				vec3(0.05, 0.05, 0.05), vec3(0.95, 0.8, 0.1), vec3(0.8, 0.1, 0.1),
				vec3(0.1, 0.3, 0.7), vec3(0.95, 0.85, 0.2), vec3(0.1, 0.3, 0.7));
			int band = int(clamp(uv.x * 3.0, 0.0, 2.99));
			colour = schemes[((k - 2) % 4) * 3 + band];
		}
	}
	ALBEDO = colour;
	ROUGHNESS = 0.8;
	BACKLIGHT = vec3(0.35);
}
