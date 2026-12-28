// Spectators without bones: make_life.py leaves each corner's shoulder in its uvs, its forearm share and arm weight in its
// second uvs (v flipped, as glTF stores it) and its part as masks in its colour (top, bottom, hair, shoes); each fan's
// gesture, phase and clothes come in INSTANCE_CUSTOM. Arms swing about the
// shoulder to clap, wave or cheer, harder as the rider comes; near ones jump and the crowd turns to watch them by.
shader_type spatial;

global uniform vec3 life_rider;

// The palettes the clothes are picked from: bright shirts, everyday trousers, skin, hair and shoes.
const vec3 TOPS[10] = vec3[](vec3(0.75, 0.05, 0.04), vec3(0.95, 0.75, 0.05), vec3(0.05, 0.25, 0.65), vec3(0.92, 0.92, 0.9),
	vec3(0.1, 0.5, 0.2), vec3(0.95, 0.4, 0.05), vec3(0.08, 0.08, 0.1), vec3(0.85, 0.3, 0.55), vec3(0.3, 0.65, 0.85),
	vec3(0.55, 0.1, 0.35));
const vec3 BOTTOMS[6] = vec3[](vec3(0.12, 0.2, 0.38), vec3(0.06, 0.06, 0.07), vec3(0.5, 0.45, 0.33), vec3(0.3, 0.3, 0.32),
	vec3(0.85, 0.83, 0.78), vec3(0.2, 0.28, 0.18));
const vec3 SKINS[6] = vec3[](vec3(0.87, 0.66, 0.54), vec3(0.8, 0.58, 0.44), vec3(0.66, 0.45, 0.3), vec3(0.46, 0.3, 0.2),
	vec3(0.3, 0.19, 0.13), vec3(0.93, 0.74, 0.62));
const vec3 HAIRS[5] = vec3[](vec3(0.05, 0.04, 0.03), vec3(0.22, 0.13, 0.07), vec3(0.6, 0.45, 0.25), vec3(0.5, 0.48, 0.45),
	vec3(0.4, 0.18, 0.08));

varying vec4 parts;
varying flat vec4 pick;

mat3 rot_x(float a) { return mat3(vec3(1, 0, 0), vec3(0, cos(a), sin(a)), vec3(0, -sin(a), cos(a))); }
mat3 rot_y(float a) { return mat3(vec3(cos(a), 0, -sin(a)), vec3(0, 1, 0), vec3(sin(a), 0, cos(a))); }
mat3 rot_z(float a) { return mat3(vec3(cos(a), sin(a), 0), vec3(-sin(a), cos(a), 0), vec3(0, 0, 1)); }

// An arm's turn about its shoulder: forward (x), inward (y) and out to the side (z), and how much more the forearm bends.
mat3 arm_turn(int pose, float side, float t, float phase, float excite, float fore) {
	float beat = sin(t * 13.0 + phase);
	if (pose == 0) {
		// Clapping: forearms up in front, hands meeting on the beat.
		float a = mix(0.35, 0.8, excite) + fore * 1.1;
		return rot_y(side * (0.35 + 0.2 * beat * excite)) * rot_x(a);
	}
	if (pose == 1 && side > 0.0) {
		// Waving the right arm over the head.
		return rot_z(mix(2.2, 2.7, excite) + sin(t * 6.0 + phase) * 0.3 * (0.4 + fore));
	}
	if (pose == 2) {
		// Both arms up, pumping when the rider's close.
		float up = mix(1.3, 2.6, excite) + sin(t * 9.0 + phase) * 0.25 * excite;
		return rot_z(side * up);
	}
	if (pose == 3 && side > 0.0) {
		// Holding a flag up, swaying it.
		return rot_z(2.7 + sin(t * 2.5 + phase) * 0.15);
	}
	return rot_x(0.05 + 0.04 * sin(t * 0.7 + phase));
}

void vertex() {
	parts = COLOR;
	float fore = UV2.x;
	float weight = 1.0 - UV2.y;
	pick = INSTANCE_CUSTOM;
	int pose = int(INSTANCE_CUSTOM.r * 4.0 + 0.01);
	float phase = INSTANCE_CUSTOM.g * 6.2832;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float dist = distance(origin, life_rider);
	float excite = smoothstep(60.0, 8.0, dist);
	float t = TIME;
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	// Sharpened, so the flanks stay put as the arm swings away from them.
	float arm = smoothstep(0.2, 0.7, abs(weight));
	if (arm > 0.001) {
		float side = sign(weight);
		vec3 shoulder = vec3(side * (1.0 - UV.y), UV.x, 0.0);
		mat3 m = arm_turn(pose, side, t, phase + side, excite, fore);
		v = mix(v, shoulder + m * (v - shoulder), arm);
		n = normalize(mix(n, m * n, arm));
	}
	// Turning to follow the rider by, flag bearers too busy waving.
	vec3 local = transpose(mat3(MODEL_MATRIX)) * (life_rider - origin);
	float look = smoothstep(90.0, 15.0, dist) * (pose == 3 ? 0.3 : 1.0);
	float turn = clamp(atan(-local.x, -local.z), -1.3, 1.3) * look;
	mat3 yaw = rot_y(turn);
	v = yaw * v;
	n = yaw * n;
	// The nearest jump as the rider goes by.
	float close = smoothstep(25.0, 5.0, dist) * (pose == 0 ? 0.3 : (pose == 3 ? 0.0 : 1.0));
	v.y += max(0.0, sin(t * 8.0 + phase)) * 0.22 * close;
	VERTEX = v;
	NORMAL = n;
}

void fragment() {
	// The strongest mask over the middle of the blend, else skin.
	float best = max(max(parts.r, parts.g), max(parts.b, parts.a));
	int part = best < 0.5 ? 0 : (parts.r == best ? 1 : (parts.g == best ? 2 : (parts.b == best ? 3 : 4)));
	vec3 colour;
	if (part == 0) {
		colour = SKINS[int(fract(pick.b * 7.31) * 6.0)];
	} else if (part == 1) {
		colour = TOPS[int(pick.a * 10.0) % 10];
	} else if (part == 2) {
		colour = BOTTOMS[int(fract(pick.a * 13.7) * 6.0)];
	} else if (part == 3) {
		colour = HAIRS[int(fract(pick.b * 3.17) * 5.0)];
	} else {
		colour = mix(vec3(0.9), vec3(0.12), step(0.5, fract(pick.b * 5.3)));
	}
	ALBEDO = colour;
	ROUGHNESS = part == 3 ? 0.6 : 0.85;
	SPECULAR = 0.3;
}
