// Laid stone (dry-stone walls, quays, parapets), painted: one stone colour per wall brushed on in daubs, each face of
// the coarse stones lit flat and its own shade, so they read as split, faceted rock. Coursed, it's cut stone instead:
// ashlar blocks in running bond up the sides and flagstones on top, each block its own shade, in pale mortared joints.
// Rubble, it's random stone laid by hand: irregular stones of every size and shade up the sides, never repeating, their
// joints dark, under a capping of long flat stones. Joints fade before they're small enough on screen to shimmer.
shader_type spatial;

uniform vec3 stone : source_color = vec3(0.6, 0.6, 0.58);
uniform vec3 tint : source_color = vec3(1.0);
uniform float scale = 2.0;
// How far each triangle's own plane wins over the smoothed normal.
uniform float facet = 0.8;
uniform bool coursed = false;
// Ashlar course height and block length, metres.
uniform vec2 block = vec2(1.15, 0.46);
uniform bool rubble = false;

varying vec3 world_pos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
#include "res://shaders/weather.gdshaderinc"
#include "res://shaders/stylized_paint.gdshaderinc"
#include "res://shaders/stylized_light.gdshaderinc"

// How much of a pattern `freq` cycles per metre to keep: none once a pixel covers more than half a cycle.
float keep(vec2 p, float freq) { return 1.0 - smoothstep(0.2, 0.5, length(fwidth(p)) * freq); }

// For coursed stone: x the block's shade, y how far into a joint (1 in the mortar).
vec2 ashlar(vec2 p, vec2 size) {
	float row = floor(p.y / size.y);
	// Running bond: each course shifted by part of a block, block lengths varying a little course to course.
	float len = size.x * mix(0.8, 1.25, hash(vec2(row, 7.0)));
	float u = p.x / len + 0.5 * row + hash(vec2(row, 3.0));
	vec2 cell = vec2(floor(u), row);
	float du = min(fract(u), 1.0 - fract(u)) * len;
	float dv = min(fract(p.y / size.y), 1.0 - fract(p.y / size.y)) * size.y;
	float joint = (1.0 - smoothstep(0.01, 0.025, min(du, dv))) * keep(p, 1.0 / size.y);
	return vec2(hash(cell), joint);
}

// For rubble: x the stone's shade, y its warmth, z how far into a joint (1 deep in it). Cells on a jittered grid,
// stretched long, so stones lie flat on their beds.
vec3 rubble_stone(vec2 p) {
	vec2 q = p * vec2(3.0, 4.8);
	vec2 cell = floor(q);
	float f1 = 8.0, f2 = 8.0;
	vec2 best = vec2(0.0);
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 c = cell + vec2(float(i), float(j));
			vec2 site = c + vec2(hash(c), hash(c + 17.3)) * 0.8 + 0.1;
			float d = length((q - site) * vec2(1.0, 1.25));
			if (d < f1) { f2 = f1; f1 = d; best = c; } else if (d < f2) { f2 = d; }
		}
	}
	float joint = (1.0 - smoothstep(0.06, 0.18, f2 - f1)) * keep(p, 4.8);
	return vec3(hash(best + 3.1), hash(best + 9.7), joint);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	face *= sign(dot(face, NORMAL));
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(normalize(mix(NORMAL, face, facet)), 0.0)).xyz);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	vec2 side = vec2(abs(n.x) > abs(n.z) ? world_pos.z : world_pos.x, world_pos.y);
	vec2 paint_uv = w.y > 0.5 ? world_pos.xz : side;
	vec3 base = stone * tint;
	// Each split face its own shade by its facing, a warm or cool cast, broad weathering down the wall.
	vec3 q = floor(face * 3.0 + 0.5);
	float facet_shade = mix(1.0, mix(0.84, 1.14, hash(q.xy + q.z * 7.0 + floor(world_pos.xz / scale))), facet);
	vec3 albedo = base * facet_shade * mix(0.88, 1.06, noise(paint_uv / (scale * 3.0)));
	albedo = paint_strokes(albedo, paint_uv / scale * 2.0, pixel_metres(paint_uv));
	float rough = 0.9;
	vec3 bumped = n;
	if (coursed) {
		// Sides along whichever horizontal axis they face across; tops as flagstones.
		vec2 cut = w.y > 0.5 ? ashlar(world_pos.xz, vec2(1.0, 0.75)) : ashlar(side, block);
		albedo = base * mix(0.82, 1.12, cut.x) * mix(0.9, 1.04, noise(paint_uv * 0.4));
		albedo = paint_strokes(albedo, paint_uv * 1.5, pixel_metres(paint_uv));
		albedo = mix(albedo, base * 0.62, cut.y);
	}
	if (rubble) {
		vec3 s = w.y > 0.5 ? vec3(ashlar(world_pos.xz, vec2(0.45, 0.6)), 0.0).xzy : rubble_stone(side);
		vec3 rock = base * mix(vec3(0.96, 0.98, 1.03), vec3(1.05, 1.0, 0.94), s.y);
		albedo = paint_strokes(rock * mix(0.84, 1.1, s.x), paint_uv * 1.5, pixel_metres(paint_uv)) * mix(1.0, 0.6, s.z);
		rough = mix(0.88, 1.0, s.z);
		// Each stone's face bulges a little off the wall's plane, gone where its joints fade.
		vec3 tilt = vec3(hash(vec2(s.x, 1.0)) - 0.5, hash(vec2(s.y, 2.0)) - 0.5, hash(vec2(s.x, s.y)) - 0.5);
		bumped = normalize(n + (tilt - n * dot(tilt, n)) * 0.5 * (1.0 - w.y) * (1.0 - s.z) * keep(side, 4.8));
	}
	// Rain darkens the stone and glosses it a little; walls don't pool it.
	albedo *= mix(1.0, 0.68, wetness);
	rough = mix(rough, 0.45, wetness);
	ALBEDO = albedo;
	ROUGHNESS = rough;
	NORMAL = normalize((VIEW_MATRIX * vec4(bumped, 0.0)).xyz);
}
