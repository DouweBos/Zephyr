// Cows and sheep grazing: make_life.py leaves the neck's pivot in the uvs, and how much a corner moves with the head and
// its coat (patch plus twice dark) in the second uvs (v flipped, as glTF stores it). Heads go down to graze and come
// up now and then, each animal on its own time; INSTANCE_CUSTOM carries its breed and phase.
shader_type spatial;

uniform bool sheep = false;

// Each breed's coat and patches: black and white, red and white, all brown, all black.
const vec3 COWS[8] = vec3[](vec3(0.9, 0.9, 0.87), vec3(0.04, 0.035, 0.035), vec3(0.9, 0.88, 0.84), vec3(0.32, 0.12, 0.05),
	vec3(0.2, 0.1, 0.045), vec3(0.16, 0.08, 0.04), vec3(0.05, 0.045, 0.045), vec3(0.08, 0.07, 0.065));

varying vec4 paint;
varying flat vec4 pick;

void vertex() {
	float code = 1.0 - UV2.y;
	paint = vec4(mod(code, 2.0) > 0.5 ? 1.0 : 0.0, code > 1.5 ? 1.0 : 0.0, 0.0, 0.0);
	pick = INSTANCE_CUSTOM;
	float phase = INSTANCE_CUSTOM.g * 6.2832;
	// Mostly grazing, head up for a look round every half minute or so.
	float up = smoothstep(0.75, 0.9, sin(TIME * 0.21 + phase) * 0.5 + 0.5);
	float angle = mix(-0.75, 0.15, up) + sin(TIME * 2.3 + phase) * 0.04 * (1.0 - up);
	vec3 pivot = vec3(0.0, UV.x, -(1.0 - UV.y));
	float w = UV2.x;
	mat3 nod = mat3(vec3(1, 0, 0), vec3(0, cos(angle), sin(angle)), vec3(0, -sin(angle), cos(angle)));
	VERTEX = mix(VERTEX, pivot + nod * (VERTEX - pivot), w);
	NORMAL = normalize(mix(NORMAL, nod * NORMAL, w));
	// Breathing.
	VERTEX.x *= 1.0 + 0.012 * sin(TIME * 1.4 + phase) * (1.0 - w);
}

void fragment() {
	int breed = int(pick.r * 4.0 + 0.01);
	vec3 colour;
	if (sheep) {
		vec3 face = breed == 1 ? vec3(0.06, 0.05, 0.05) : vec3(0.78, 0.72, 0.64);
		colour = mix(face, vec3(0.86, 0.83, 0.74) * (0.9 + 0.1 * pick.b), paint.r);
	} else {
		colour = mix(COWS[breed * 2], COWS[breed * 2 + 1], paint.r);
		colour = mix(colour, vec3(0.2, 0.15, 0.13), paint.g * 0.8);
	}
	ALBEDO = colour;
	ROUGHNESS = sheep ? 0.95 : 0.7;
	SPECULAR = 0.25;
}
