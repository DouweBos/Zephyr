// Grass tufts as opaque blades (world/scripts/blades.gd): each blade takes the ground's own colour at its root, a shade
// warmer or cooler, darker at the root and lighter toward the tip, so a verge reads as one soft mass sitting in the
// painted turf. Blades never get thinner than about a pixel, so they hold without shimmer; further out fewer, wider
// tufts stand, and past `fade_from` they sink into the ground's paint.
// COLOR: the ground's colour under the tuft (linear), with the turf's drifts (ground_cover.gd). INSTANCE_CUSTOM: r = region (0 lowland, 1 dunes, 2 heath, 3
// alpine), g = dryness, b = phase (0-1, its place in the thinning), a = 1 for crops (their own colour, no turf drift).
shader_type spatial;
render_mode cull_disabled, world_vertex_coords;

global uniform vec4 wind;
// The rider's camera: the shadow pass's camera is the sun's, which would thin the near tufts.
global uniform vec3 view_position;
uniform vec3 straw_colour : source_color = vec3(0.78, 0.7, 0.42);
uniform float full_to = 12.0;
uniform float fade_from = 56.0;
uniform float fade_to = 72.0;
uniform float thin_pixels = 0.9;
// Radians a pixel spans at 1080p (shadow passes have their own projection, so not read from it).
uniform float pixel_radians = 0.0011;
uniform float sway = 0.085;
// A flower head never drawn smaller than this across, so it can't pop on and off between pixel centres.
uniform float head_pixels = 3.5;

// The paint include wants a noise; only its art_green and luma3 are used here.
float noise(vec2 p) { return 0.5; }
#include "res://shaders/stylized_paint.gdshaderinc"
#define STYLIZED_RAMP_ONLY
#include "res://shaders/stylized_light.gdshaderinc"

varying vec3 tone;
varying float tip;
varying float near;
varying float part;

vec3 flower_colour(float region, float h) {
	// Buttercup, daisy and clover in the lowlands; ragwort and sea campion on the dunes; knapweed and heather on the
	// heath; gentian, edelweiss white and arnica up high.
	vec3 a = vec3(0.92, 0.74, 0.1), b = vec3(0.92, 0.91, 0.84), c = vec3(0.82, 0.45, 0.6);
	if (region > 2.5) { a = vec3(0.25, 0.36, 0.86); c = vec3(0.95, 0.66, 0.14); }
	else if (region > 1.5) { a = vec3(0.55, 0.32, 0.6); c = vec3(0.72, 0.42, 0.66); }
	else if (region > 0.5) { c = vec3(0.92, 0.82, 0.3); }
	return h < 0.45 ? a : (h < 0.85 ? b : c);
}

void vertex() {
	// world_vertex_coords: VERTEX and NORMAL arrive in world space.
	vec3 origin = MODEL_MATRIX[3].xyz;
	float dist = distance(origin, view_position);
	float phase = INSTANCE_CUSTOM.b;
	// Fewer tufts the further out, each wider: by 1/distance past full_to, sunk into the ground past fade_from.
	float kept = min(1.0, full_to / max(dist, 0.01));
	float keep_k = kept * (1.0 - smoothstep(fade_from, fade_to, dist));
	float stand = clamp((keep_k - phase) / 0.06, 0.0, 1.0);
	part = CUSTOM0.x;
	// Flower heads and seed stalks only near; beyond, the ground's painted bloom carries them.
	stand *= part > 1.5 ? 1.0 - smoothstep(22.0, 34.0, dist) : 1.0;
	tip = UV.y;
	// How fully a flower head shows its own colour: held to head_pixels, it melts into the grass as it falls below.
	float bloom = 1.0;
	if (stand <= 0.0) {
		VERTEX = vec3(0.0);
	} else {
		float scale = length(MODEL_MATRIX[0].xyz);
		vec3 across = normalize(cross(vec3(0.0, 1.0, 0.0), NORMAL) + vec3(1e-4, 0.0, 0.0));
		vec3 local = VERTEX - origin;
		local.xz *= min(inversesqrt(kept), 2.0);
		local.y *= stand;
		if (part > 1.5) {
			vec3 off = mat3(MODEL_MATRIX) * vec3(UV2.x, CUSTOM0.w, UV2.y);
			float px = CUSTOM0.z * scale / max(dist * pixel_radians, 1e-5);
			local += off * (max(1.0, head_pixels / px) - 1.0);
			bloom = smoothstep(0.15, 0.6, px / head_pixels);
		}
		// At least thin_pixels wide, so a blade never breaks into sub-pixel flicker.
		float least = 0.5 * thin_pixels * distance(origin + local, view_position) * pixel_radians;
		local += across * UV.x * max(0.0, least - CUSTOM0.z * scale);
		// Wind: a gust rolling along the wind about fourteen metres long, a cross ripple and each blade's own flutter,
		// bending the tips along an arc: they swing out at most two thirds of their height and drop to keep length.
		vec2 w = normalize(wind.xy + vec2(1e-4, 0.0));
		vec2 c = vec2(-w.y, w.x);
		float along = dot(origin.xz, w), side = dot(origin.xz, c);
		float gust = sin(along * 0.45 - TIME * 1.6);
		float ripple = sin(along * 0.9 + side * 0.55 - TIME * 2.4 + gust * 0.4);
		float flutter = sin(TIME * 3.3 + (phase + CUSTOM0.y) * 6.283);
		vec2 push = w * (0.45 + 0.6 * gust + 0.3 * ripple + 0.18 * flutter) + c * (0.25 * ripple + 0.12 * flutter);
		float height = max(local.y, 0.0);
		vec2 bend = push * sway * wind.z * tip * tip * min(height * 2.5, 1.0);
		bend *= min(1.0, 0.66 * height / max(length(bend), 1e-4));
		local.xz += bend;
		local.y -= height - sqrt(max(height * height - dot(bend, bend), 0.0));
		VERTEX = origin + local;
	}
	near = 1.0 - smoothstep(18.0, 55.0, dist);
	// Lit mostly as the ground is, a little by its own face.
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.35));

	float dry = INSTANCE_CUSTOM.g;
	float own = fract(CUSTOM0.y * 13.7 + phase * 7.31);
	vec3 base = art_green(COLOR.rgb);
	// More saturated than the ground under it; each blade a touch cooler or warmer, some gone to straw.
	float l = luma3(base);
	base = max(vec3(0.0), vec3(l) + (base - vec3(l)) * 1.3);
	base *= mix(vec3(0.84, 1.0, 0.94), vec3(1.08, 1.02, 0.84), own);
	float strawy = step(own, mix(0.05, 0.4, dry)) * (1.0 - INSTANCE_CUSTOM.a);
	base = mix(base, straw_colour * mix(0.85, 1.1, own), strawy * 0.8);
	if (part > 0.5 && part < 1.5) {
		base = mix(base * 0.8, straw_colour * vec3(1.05, 1.0, 0.9), smoothstep(0.3, 0.9, UV.y));
	}
	tone = part > 1.5 ? mix(base, flower_colour(INSTANCE_CUSTOM.r, CUSTOM0.y), bloom) : base;
}

void fragment() {
	// Darker down in the sward, warmer and lighter at the tips.
	// Interpolation leaves `tip` a hair below 0 at a blade's root, where pow() is NaN and glow blooms it into a flash.
	float lift = part > 1.5 ? 1.0 : mix(0.46, 1.0, pow(max(tip, 0.0), 0.7));
	vec3 c = tone * lift * mix(vec3(1.0), vec3(1.04, 1.04, 0.88), smoothstep(0.6, 1.0, tip));
	ALBEDO = c;
	// A back face's flipped normal points down into the dark lower sky: mirror it up, so a shaded blade takes the
	// sky's fill as the turf under it does rather than going near black.
	vec3 up = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	vec3 n = NORMAL - 2.0 * min(dot(NORMAL, up), 0.0) * up;
	NORMAL = normalize(mix(n, up, 0.5));
	// Flower heads take only part of the sky's fill, so in shade they sit in the grass instead of glowing.
	if (part > 1.5) {
		AO = 0.55;
		AO_LIGHT_AFFECT = 0.0;
	}
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
}

void light() {
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * max(dot(NORMAL, LIGHT), 0.0) / PI;
	} else {
		// The ground's own light (the sun's height on the ramp), shaded a little by the blade's face up close.
		float flat_nl = dot((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, LIGHT);
		float anchor = stylized_ramp(flat_nl);
		float nl = dot(NORMAL, LIGHT);
		float front = clamp((nl + 0.3) / 1.3, 0.0, 1.0);
		float face = mix(1.0, 0.55 + 0.6 * front, near);
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * anchor * face / PI;
		DIFFUSE_LIGHT -= LIGHT_COLOR * (1.0 - ATTENUATION) * smoothstep(0.0, 0.3, flat_nl) * vec3(0.046, 0.042, 0.035) / PI;
		// Light through the thin blades when looking toward the sun, yellower.
		float toward = max(dot(-VIEW, LIGHT), 0.0);
		float through = mix(0.35 * toward * toward, 0.9 * clamp(-nl, 0.0, 1.0) * toward, near) * mix(0.3, 1.0, tip);
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * anchor * through * vec3(1.2, 1.12, 0.45) / PI;
		// A soft sheen along the tips toward the sun.
		vec3 h = normalize(LIGHT + VIEW);
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * 0.35 * pow(max(dot(NORMAL, h), 0.0), 14.0) * near * tip * anchor / PI;
	}
}
