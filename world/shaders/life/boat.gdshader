// Boats from make_boats.py: each corner's colour code in its uv's u, how much it flutters in 1 - v (a sail's free
// edge). INSTANCE_CUSTOM.r picks the hull's paint. Sails are one-sided, so both sides draw.
shader_type spatial;
render_mode cull_disabled;

global uniform vec4 wind;

// Navy, red, green, white, sky blue, black; written as sRGB.
const vec3 HULLS[6] = vec3[](vec3(0.08, 0.16, 0.32), vec3(0.55, 0.1, 0.08), vec3(0.1, 0.3, 0.2), vec3(0.9, 0.9, 0.88),
	vec3(0.35, 0.55, 0.7), vec3(0.06, 0.06, 0.07));
// White, antifouling, teak, steel, glass and tyres, rope, sailcloth.
const vec3 PAINT[8] = vec3[](vec3(0.0), vec3(0.9, 0.9, 0.88), vec3(0.42, 0.1, 0.08), vec3(0.55, 0.4, 0.25),
	vec3(0.7, 0.7, 0.72), vec3(0.04, 0.05, 0.06), vec3(0.16, 0.15, 0.14), vec3(0.94, 0.93, 0.89));

varying flat int code;
varying flat float pick;

void vertex() {
	code = int(UV.x);
	pick = INSTANCE_CUSTOM.r;
	float flutter = 1.0 - UV.y;
	float strength = clamp(wind.z, 0.3, 2.5);
	VERTEX.x += sin(TIME * (4.0 + strength * 2.0) + VERTEX.y * 1.3 + VERTEX.z * 0.9) * 0.05 * strength * flutter;
}

void fragment() {
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	vec3 colour = code == 0 ? HULLS[int(pick * 6.0) % 6] : PAINT[min(code, 7)];
	ALBEDO = pow(colour, vec3(2.2));
	ROUGHNESS = code == 0 ? 0.3 : code == 5 ? 0.12 : code == 4 ? 0.35 : 0.8;
	METALLIC = code == 4 ? 0.7 : 0.0;
	BACKLIGHT = code == 7 ? vec3(0.45) : vec3(0.0);
}
