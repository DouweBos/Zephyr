// Cows, sheep and horses (Quaternius, CC0, baked by make_animals.py): each corner carries how far it moves into the
// second pose in its uvs (head down grazing, or lying, the head turned to look round) and its colour code plus tail
// swish in the second uvs, v flipped as glTF stores them, and its normal in the second pose in its colour.
// INSTANCE_CUSTOM: breed, phase, shade, lying.
shader_type spatial;

// 0 cow, 1 sheep, 2 horse.
uniform int species = 0;

varying flat float code;
varying vec3 local;
varying flat vec4 pick;

void vertex() {
	vec3 move = vec3(UV.x, 1.0 - UV.y, UV2.x);
	float packed = 1.0 - UV2.y;
	code = floor(packed + 0.05);
	float tail = clamp((packed - code) / 0.9, 0.0, 1.0);
	pick = INSTANCE_CUSTOM;
	float phase = INSTANCE_CUSTOM.g * 6.2832;
	float cycle = sin(TIME * 0.19 + phase) * 0.5 + 0.5;
	// Standing: grazing most of the time, head up for a look round now and then; lying: now and then looking round.
	float amount = INSTANCE_CUSTOM.a > 0.5
		? smoothstep(0.6, 0.85, cycle)
		: 1.0 - smoothstep(0.75, 0.9, cycle) + sin(TIME * 2.4 + phase) * 0.04;
	VERTEX += move * amount;
	NORMAL = normalize(mix(NORMAL, COLOR.rgb * 2.0 - 1.0, amount));
	VERTEX.x += sin(TIME * 1.9 + phase * 3.0) * 0.14 * tail * tail;
	VERTEX.x *= 1.0 + 0.01 * sin(TIME * 1.3 + phase);
	local = VERTEX;
}

float noise3(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n = 0.0;
	for (int k = 0; k < 8; k++) {
		vec3 o = vec3(float(k & 1), float((k >> 1) & 1), float(k >> 2));
		vec3 w = mix(1.0 - f, f, o);
		n += fract(sin(dot(i + o, vec3(127.1, 311.7, 74.7))) * 43758.5453) * w.x * w.y * w.z;
	}
	return n;
}

vec3 coat(int breed, int c) {
	if (species == 1) {
		vec3 wool = breed == 3 ? vec3(0.1, 0.09, 0.085) : vec3(0.84, 0.8, 0.7);
		return c == 0 ? wool : vec3(0.05, 0.045, 0.045);
	}
	if (species == 2) {
		// Bay, chestnut, grey, black; the mane, tail and hooves.
		vec3 body[4] = vec3[](vec3(0.25, 0.15, 0.09), vec3(0.34, 0.21, 0.13), vec3(0.6, 0.59, 0.56), vec3(0.06, 0.05, 0.045));
		vec3 mane[4] = vec3[](vec3(0.03), vec3(0.34, 0.22, 0.13), vec3(0.22, 0.21, 0.2), vec3(0.03));
		return c == 0 ? body[breed] : mane[breed];
	}
	// Holstein twice, brown, red and white.
	if (breed == 2) return c == 0 ? vec3(0.4, 0.28, 0.18) : c == 1 ? vec3(0.27, 0.17, 0.1) : vec3(0.12, 0.1, 0.09);
	if (breed == 3) return c == 0 ? vec3(0.86, 0.84, 0.8) : c == 1 ? vec3(0.42, 0.14, 0.05) : vec3(0.72, 0.46, 0.44);
	return c == 0 ? vec3(0.88, 0.87, 0.84) : c == 1 ? vec3(0.035, 0.033, 0.033) : vec3(0.74, 0.44, 0.44);
}

void fragment() {
	int c = int(code + 0.5);
	vec3 colour = coat(int(pick.r * 4.0 + 0.01) % 4, c) * (0.92 + 0.16 * pick.b);
	bool wool = species == 1 && c == 0;
	if (wool) {
		float n = noise3(local * 14.0) * 0.6 + noise3(local * 31.0) * 0.4;
		colour *= 0.82 + 0.3 * n;
	} else {
		// A hide: hair lying in soft drifts, a little lighter along the back and darker under the belly.
		float hair = noise3(local * vec3(5.0, 9.0, 5.0)) * 0.6 + noise3(local * 37.0) * 0.4;
		colour *= (0.9 + 0.16 * hair) * mix(0.86, 1.04, smoothstep(0.3, 1.2, local.y));
	}
	// The palette is written as sRGB.
	ALBEDO = pow(colour, vec3(2.2));
	ROUGHNESS = wool ? 0.97 : species == 2 && c == 0 ? 0.5 : 0.75;
	SPECULAR = 0.3;
}
