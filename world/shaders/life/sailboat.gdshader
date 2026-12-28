// A yacht from make_life.py: part in the uv's u (hull, deck, mast, sail), how high up the sail in 1 - v,
// where the cloth luffs a little. INSTANCE_CUSTOM.r picks the hull's colour.
shader_type spatial;
render_mode cull_disabled;

const vec3 HULLS[3] = vec3[](vec3(0.92, 0.92, 0.9), vec3(0.06, 0.12, 0.3), vec3(0.55, 0.08, 0.06));

varying flat int part;
varying flat float pick;

void vertex() {
	part = int(UV.x + 0.5);
	float high = 1.0 - UV.y;
	pick = INSTANCE_CUSTOM.r;
	if (part == 3) {
		VERTEX.x += sin(TIME * 3.0 + VERTEX.y * 0.8 + VERTEX.z) * 0.06 * high;
	}
}

void fragment() {
	vec3 colour = part == 0 ? HULLS[int(pick * 3.0) % 3] : (part == 1 ? vec3(0.55, 0.4, 0.25) : (part == 2 ? vec3(0.7) : vec3(0.95, 0.94, 0.9)));
	ALBEDO = colour;
	ROUGHNESS = part == 0 ? 0.3 : 0.8;
	BACKLIGHT = part == 3 ? vec3(0.4) : vec3(0.0);
}
