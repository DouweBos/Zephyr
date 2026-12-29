// Spectators without bones. make_people.py leaves in uv0 each corner's pivot height and its part plus the pivot's
// distance out, in uv1 its forearm or calf share and limb weight (arms right positive, legs ±(2 + weight)), v flipped
// as glTF stores it, and in CUSTOM0 (uv2, uv3) an arm's elbow and its shoulder's depth. INSTANCE_CUSTOM: r the
// gesture (pose / 16), g its phase (a runner's pace), b and a pick skin, hair, clothes, hat and pack. Standing fans
// turn their arms at the shoulder and bend them at the elbow to clap, wave, cheer or hold a flag, harder as the rider
// comes; posed ones are modelled in their gesture; the crowd turns to watch the rider by.
shader_type spatial;
render_mode cull_disabled;

global uniform vec3 life_rider;

// Parts (make_people.py's) and gestures (WorldLife's).
const int SKIN = 0; const int TOP = 1; const int BOTTOM = 2; const int HAIR = 3; const int SHOES = 4; const int CAP = 5; const int SUNHAT = 6; const int BEANIE = 7; const int EYE = 8;
const int IRIS = 9; const int PACK = 11; const int PHONE = 12; const int JACKET = 13; const int KIT = 14; const int BIB = 15; const int JEANS = 16; const int GREY = 17;
const int CLAP = 0; const int WAVE = 1; const int CHEER = 2; const int FLAG = 3; const int CROSSED = 4; const int FILM = 5; const int SHOUT = 6; const int SHOULDERS = 7; const int RUN = 8;

// Palettes, written in sRGB: skin from fair to deep, natural hair, everyday clothes and team kit.
const vec3 SKINS[8] = vec3[](vec3(0.89, 0.7, 0.58), vec3(0.85, 0.64, 0.5), vec3(0.8, 0.58, 0.45), vec3(0.74, 0.53, 0.4),
	vec3(0.65, 0.45, 0.32), vec3(0.54, 0.36, 0.25), vec3(0.42, 0.27, 0.18), vec3(0.3, 0.19, 0.13));
const vec3 HAIRS[6] = vec3[](vec3(0.07, 0.06, 0.05), vec3(0.18, 0.12, 0.08), vec3(0.33, 0.22, 0.13), vec3(0.47, 0.22, 0.1),
	vec3(0.72, 0.58, 0.37), vec3(0.52, 0.4, 0.26));
const vec3 GREYS[3] = vec3[](vec3(0.62, 0.61, 0.59), vec3(0.82, 0.81, 0.79), vec3(0.45, 0.44, 0.43));
const vec3 TOPS[12] = vec3[](vec3(0.78, 0.1, 0.1), vec3(0.97, 0.8, 0.1), vec3(0.12, 0.3, 0.68), vec3(0.94, 0.94, 0.92),
	vec3(0.16, 0.52, 0.27), vec3(0.96, 0.45, 0.1), vec3(0.12, 0.12, 0.14), vec3(0.9, 0.42, 0.62), vec3(0.45, 0.7, 0.9),
	vec3(0.45, 0.2, 0.5), vec3(0.6, 0.6, 0.6), vec3(0.12, 0.16, 0.32));
const vec3 JACKETS[6] = vec3[](vec3(0.12, 0.17, 0.32), vec3(0.18, 0.33, 0.22), vec3(0.72, 0.14, 0.12), vec3(0.1, 0.1, 0.11),
	vec3(0.72, 0.64, 0.5), vec3(0.36, 0.45, 0.55));
const vec3 KITS[6] = vec3[](vec3(0.95, 0.82, 0.1), vec3(0.1, 0.35, 0.75), vec3(0.85, 0.1, 0.12), vec3(0.1, 0.62, 0.4),
	vec3(0.95, 0.95, 0.95), vec3(0.08, 0.08, 0.1));
const vec3 BOTTOMS[6] = vec3[](vec3(0.6, 0.55, 0.42), vec3(0.14, 0.18, 0.3), vec3(0.08, 0.08, 0.09), vec3(0.36, 0.36, 0.38),
	vec3(0.82, 0.78, 0.68), vec3(0.3, 0.34, 0.22));
const vec3 DENIM[3] = vec3[](vec3(0.22, 0.32, 0.5), vec3(0.12, 0.16, 0.27), vec3(0.45, 0.55, 0.68));
const vec3 HATS[8] = vec3[](vec3(0.85, 0.12, 0.1), vec3(0.95, 0.95, 0.93), vec3(0.12, 0.2, 0.45), vec3(0.95, 0.8, 0.1),
	vec3(0.1, 0.1, 0.1), vec3(0.18, 0.5, 0.28), vec3(0.9, 0.85, 0.65), vec3(0.95, 0.5, 0.12));
const vec3 STRAW[3] = vec3[](vec3(0.86, 0.76, 0.52), vec3(0.95, 0.93, 0.88), vec3(0.66, 0.6, 0.44));
const vec3 SHOE[4] = vec3[](vec3(0.93, 0.93, 0.92), vec3(0.1, 0.1, 0.11), vec3(0.45, 0.45, 0.47), vec3(0.42, 0.28, 0.16));
const vec3 PACKS[4] = vec3[](vec3(0.15, 0.17, 0.2), vec3(0.75, 0.2, 0.12), vec3(0.2, 0.35, 0.55), vec3(0.35, 0.4, 0.25));

varying flat float part_v;
varying flat vec4 pick;
varying vec3 local;

mat3 rot_x(float a) { return mat3(vec3(1, 0, 0), vec3(0, cos(a), sin(a)), vec3(0, -sin(a), cos(a))); }
mat3 rot_y(float a) { return mat3(vec3(cos(a), 0, -sin(a)), vec3(0, 1, 0), vec3(sin(a), 0, cos(a))); }
mat3 rot_z(float a) { return mat3(vec3(cos(a), sin(a), 0), vec3(-sin(a), cos(a), 0), vec3(0, 0, 1)); }

// Each gesture's arms, right then left (CLAP to SHOUT, then IDLE for an arm at rest), as joint angles in radians:
// shoulder flex forward, calm then excited; inward; out and up; the upper arm's twist; elbow flex beyond the
// modelled stand, calm then excited; the beat's speed and its swing in flex, inward, out and elbow. A hinge never
// bends back past straight (LifeTests reads this table: elbow 0 to 2.4, hands outside the body).
const int ARM_ROW = 14;
const float ARMS[210] = float[](
	0.45, 0.7, 0.36, 0.44, 0.0, 0.0, 0.0, 1.3, 1.6, 13.0, 0.0, 0.06, 0.0, 0.0, // clap
	0.45, 0.7, 0.36, 0.44, 0.0, 0.0, 0.0, 1.3, 1.6, 13.0, 0.0, 0.06, 0.0, 0.0,
	0.0, 0.0, 0.0, 0.0, 1.6, 1.9, 1.4, 1.0, 1.2, 6.0, 0.0, 0.0, 0.05, 0.3, // wave
	0.05, 0.05, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.7, 0.04, 0.0, 0.0, 0.0,
	0.1, 0.2, 0.0, 0.0, 2.0, 2.6, 1.4, 0.9, 0.2, 9.0, 0.0, 0.0, 0.2, 0.1, // cheer
	0.1, 0.2, 0.0, 0.0, 2.0, 2.6, 1.4, 0.9, 0.2, 9.0, 0.0, 0.0, 0.2, 0.1,
	0.0, 0.0, 0.0, 0.0, 2.7, 2.7, 0.0, 0.0, 0.0, 2.5, 0.0, 0.0, 0.15, 0.0, // flag
	0.05, 0.05, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.7, 0.04, 0.0, 0.0, 0.0,
	0.65, 0.65, 0.1, 0.1, 0.0, 0.0, -1.2, 1.8, 1.8, 0.0, 0.0, 0.0, 0.0, 0.0, // crossed (far models)
	0.45, 0.45, 0.1, 0.1, 0.0, 0.0, -1.2, 1.75, 1.75, 0.0, 0.0, 0.0, 0.0, 0.0,
	1.0, 1.0, 0.35, 0.35, 0.0, 0.0, 0.0, 1.4, 1.4, 0.0, 0.0, 0.0, 0.0, 0.0, // film (far models)
	1.0, 1.0, 0.35, 0.35, 0.0, 0.0, 0.0, 1.4, 1.4, 0.0, 0.0, 0.0, 0.0, 0.0,
	0.65, 0.65, 0.35, 0.35, 0.0, 0.0, 0.0, 2.3, 2.3, 0.0, 0.0, 0.0, 0.0, 0.0, // shout (far models)
	0.65, 0.65, 0.35, 0.35, 0.0, 0.0, 0.0, 2.3, 2.3, 0.0, 0.0, 0.0, 0.0, 0.0,
	0.05, 0.05, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.7, 0.04, 0.0, 0.0, 0.0 // idle
);

// Rodrigues: a turn of `a` about the unit `axis`.
mat3 turn(vec3 axis, float a) {
	float c = cos(a), s = sin(a);
	mat3 k = mat3(vec3(0.0, axis.z, -axis.y), vec3(-axis.z, 0.0, axis.x), vec3(axis.y, -axis.x, 0.0));
	return mat3(1.0) + s * k + (1.0 - c) * k * k;
}

// An arm vertex posed as a two-joint chain: the forearm (share `fore`) bent about the elbow's hinge, the arm twisted
// about the upper arm and turned at the shoulder (share `arm`); partial shares turn by part of the angle, so skin
// round the armpit and elbow stays on its sphere about the joint instead of collapsing between two poses.
vec3 pose_arm(vec3 v, inout vec3 n, vec3 shoulder, vec3 elbow, int pose, float side, float t, float phase, float excite,
		float arm, float fore) {
	int row = (pose <= SHOUT ? pose * 2 + (side > 0.0 ? 0 : 1) : 14) * ARM_ROW;
	float beat = sin(t * ARMS[row + 9] + phase) * mix(0.3, 1.0, excite);
	float flex = mix(ARMS[row], ARMS[row + 1], excite) + beat * ARMS[row + 10];
	float inward = mix(ARMS[row + 2], ARMS[row + 3], excite) + beat * ARMS[row + 11];
	float out_up = mix(ARMS[row + 4], ARMS[row + 5], excite) + beat * ARMS[row + 12];
	float bend = clamp(mix(ARMS[row + 7], ARMS[row + 8], excite) + beat * ARMS[row + 13], 0.0, 2.4);
	vec3 upper = normalize(elbow - shoulder);
	vec3 hinge = normalize(vec3(-upper.y, upper.x, 0.0));
	mat3 e = turn(hinge, bend * fore);
	mat3 s = rot_z(side * out_up * arm) * rot_y(side * inward * arm) * rot_x(flex * arm) * turn(upper, side * ARMS[row + 6] * arm);
	vec3 p = elbow + e * (v - elbow);
	n = s * (e * n);
	return shoulder + s * (p - shoulder);
}

// Whether an instance wears an optional part: one hat in two (caps most), a pack in two of those built with one.
bool wears(int part, vec4 p) {
	float h = fract(p.b * 7.7 + p.a * 3.3);
	if (part == CAP) return h < 0.26;
	if (part == SUNHAT) return h >= 0.26 && h < 0.4;
	if (part == BEANIE) return h >= 0.4 && h < 0.48;
	if (part == PACK) return fract(p.a * 5.1) < 0.5;
	return true;
}

void vertex() {
	float coded = 1.0 - UV.y;
	float code = floor(coded + 0.001);
	float out_x = coded - code;
	float fore = UV2.x;
	float limb = 1.0 - UV2.y;
	int part = int(code) % 20;
	pick = INSTANCE_CUSTOM;
	// A child on a parent's shoulders dresses differently from them.
	if (code >= 19.5) pick = fract(pick * vec4(1.0, 1.0, 3.71, 5.13) + vec4(0.0, 0.0, 0.37, 0.61));
	part_v = float(part);
	local = VERTEX;
	int pose = int(INSTANCE_CUSTOM.r * 16.0);
	float phase = INSTANCE_CUSTOM.g * 6.2832;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float dist = distance(origin, life_rider);
	float excite = smoothstep(60.0, 8.0, dist);
	float t = TIME;
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	if (!wears(part, pick)) {
		// Folded away inside the body.
		v = vec3(0.0, UV.x, 0.0);
	} else if (pose == RUN) {
		// A runner's stride: legs swinging about the hips with the knee bending on the back swing, arms against them.
		float run = INSTANCE_CUSTOM.g;
		float cycle = t * 9.0;
		float w = abs(limb);
		float side = sign(limb);
		if (w > 1.5) {
			float k = clamp(w - 2.0, 0.0, 1.0);
			float swing = sin(cycle + (side > 0.0 ? 0.0 : 3.1416));
			vec3 hip = vec3(side * out_x, UV.x, 0.0);
			mat3 thigh = rot_x(swing * 0.55 * run);
			vec3 knee = hip + thigh * vec3(0.0, -UV.x * 0.47, 0.0);
			mat3 calf = rot_x(-(0.25 + 0.75 * max(0.0, -cos(cycle + (side > 0.0 ? 0.0 : 3.1416)))) * run * 1.3);
			vec3 moved = hip + thigh * (v - hip);
			moved = mix(moved, knee + calf * (moved - knee), smoothstep(0.3, 0.7, fore));
			v = mix(v, moved, k);
			n = normalize(mix(n, thigh * n, k));
		} else if (w > 0.001) {
			vec3 shoulder = vec3(side * out_x, UV.x, 0.0);
			mat3 m = rot_x(sin(cycle + (side > 0.0 ? 3.1416 : 0.0)) * 0.6 * run);
			float arm = smoothstep(0.2, 0.7, w);
			v = mix(v, shoulder + m * (v - shoulder), arm);
		}
		v = rot_x(-0.12 * run) * v;
		v.y += abs(sin(cycle)) * 0.05 * run;
	} else {
		float w = abs(limb);
		// Sharpened, so the flanks stay put as the arm swings away from them.
		float arm = w > 1.5 ? 0.0 : smoothstep(0.2, 0.7, w);
		if (arm > 0.001) {
			float side = sign(limb);
			vec3 shoulder = vec3(side * out_x, UV.x, 1.0 - CUSTOM0.w);
			vec3 elbow = vec3(CUSTOM0.x, 1.0 - CUSTOM0.y, CUSTOM0.z);
			// A clap's hands meet in time; other arms beat out of step.
			float beat_phase = phase + (pose == CLAP ? 0.0 : side);
			v = pose_arm(v, n, shoulder, elbow, pose, side, t, beat_phase, excite, arm, smoothstep(0.0, 1.0, fore));
			n = normalize(n);
		}
	}
	// Turning to follow the rider by; flag bearers too busy waving, runners looking ahead.
	vec3 rel = transpose(mat3(MODEL_MATRIX)) * (life_rider - origin);
	float look = smoothstep(90.0, 15.0, dist) * (pose == FLAG ? 0.3 : (pose == RUN ? 0.0 : 1.0));
	mat3 yaw = rot_y(clamp(atan(-rel.x, -rel.z), -1.3, 1.3) * look);
	v = yaw * v;
	n = yaw * n;
	// The nearest jump as the rider goes by; those filming or with a child up hold still.
	float hops = pose == CLAP ? 0.3 : ((pose == FLAG || pose == FILM || pose == SHOULDERS || pose == CROSSED || pose == RUN) ? 0.0 : 1.0);
	v.y += max(0.0, sin(t * 8.0 + phase)) * 0.22 * smoothstep(25.0, 5.0, dist) * hops;
	VERTEX = v;
	NORMAL = n;
}

vec3 linear(vec3 c) { return pow(c, vec3(2.2)); }

void fragment() {
	int part = int(part_v + 0.5);
	vec4 p = pick;
	vec3 colour;
	float rough = 0.85;
	float spec = 0.3;
	if (part == SKIN) {
		// Most of a European roadside fair to olive, some brown to deep.
		float s = fract(p.b * 7.31);
		colour = SKINS[s < 0.75 ? int(s / 0.75 * 5.0) : 5 + int((s - 0.75) / 0.25 * 3.0)];
		rough = 0.6;
		spec = 0.35;
	} else if (part == HAIR) {
		colour = HAIRS[int(fract(p.b * 3.17) * 6.0)];
		rough = 0.55;
	} else if (part == GREY) {
		colour = GREYS[int(fract(p.b * 3.17) * 3.0)];
		rough = 0.55;
	} else if (part == TOP) {
		colour = TOPS[int(p.a * 12.0) % 12];
	} else if (part == JACKET) {
		colour = JACKETS[int(p.a * 6.0) % 6];
		rough = 0.6;
	} else if (part == KIT) {
		// A team jersey: its colour, a band across the chest and side panels in the second.
		int team = int(fract(p.a * 2.9) * 6.0);
		vec3 second = KITS[(team + 2) % 6];
		float band = step(abs(local.y - 1.25), 0.05) + step(0.13, abs(local.x)) * step(local.y, 1.4);
		colour = mix(KITS[team], second, clamp(band, 0.0, 1.0));
		rough = 0.45;
	} else if (part == BIB) {
		colour = vec3(0.05);
		rough = 0.5;
	} else if (part == BOTTOM) {
		colour = BOTTOMS[int(fract(p.a * 13.7) * 6.0)];
	} else if (part == JEANS) {
		colour = DENIM[int(fract(p.a * 13.7) * 3.0)];
	} else if (part == SHOES) {
		colour = SHOE[int(fract(p.b * 5.3) * 4.0)];
	} else if (part == CAP || part == BEANIE) {
		colour = HATS[int(fract(p.a * 9.1 + p.b) * 8.0)];
	} else if (part == SUNHAT) {
		colour = STRAW[int(fract(p.a * 4.3) * 3.0)];
	} else if (part == EYE) {
		colour = vec3(0.86, 0.84, 0.8);
		rough = 0.2;
	} else if (part == IRIS) {
		colour = mix(vec3(0.16, 0.1, 0.06), vec3(0.2, 0.32, 0.42), step(0.7, fract(p.b * 11.3)));
		rough = 0.2;
	} else if (part == PACK) {
		colour = PACKS[int(fract(p.a * 6.7) * 4.0)];
	} else {
		colour = vec3(0.06);
		rough = 0.3;
	}
	ALBEDO = linear(colour);
	ROUGHNESS = rough;
	SPECULAR = spec;
}
