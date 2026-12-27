// A rider's printed kit: designs drawn from where each point stands on the body at rest (COLOR, from make_rider.py),
// in the app's jersey and accent colours, over a knitted weave laid on the body's UVs. Bibs get side stripes.
shader_type spatial;
#include "res://shaders/print.gdshaderinc"
#include "res://shaders/rider_fade.gdshaderinc"

uniform vec3 base : source_color = vec3(0.1, 0.6, 0.55);
uniform vec3 accent : source_color = vec3(1.0);
uniform vec3 third : source_color = vec3(0.05);
// 0 side panels, 1 sash, 2 chest hoop, 3 halftone fade, 4 chevron, 5 yoke.
uniform int design = 0;
uniform bool bibs = false;
// The bibs' colour, drawn below the jersey's hem so the hem is a clean line rather than the mesh's faces.
uniform vec3 shorts : source_color = vec3(0.05);
uniform float roughness = 0.6;
uniform sampler2D weave : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weave_rough : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float weave_scale = 110.0;
uniform bool debug_rest = false;
// Sponsor rows on the lettering sheet: the chest's and the back's.
uniform int sponsor = 3;
uniform int sponsor_back = 4;

varying vec3 rest;

void vertex() {
	// make_rider.py stores x, height and front-back in r, g, b; here they become x, front-back (front < 0) and height.
	vec3 c = COLOR.rgb;
	rest = vec3((c.r - 0.5) * 1.2, (c.b - 0.5) * 0.8, c.g * 2.0);
}

// 1 within `w` of a line at signed distance `d`, softened over a few millimetres.
float band(float d, float w) {
	float aa = max(fwidth(d), 0.002);
	return 1.0 - smoothstep(w - aa, w + aa, abs(d));
}

float over(float d) {
	float aa = max(fwidth(d), 0.002);
	return smoothstep(-aa, aa, d);
}

// Folds where the fabric bunches as the body bends: across the belly, over the hip crease and behind the knee (a
// bent-over back is stretched smooth). Returns a height in metres.
float ridges(float u) {
	return pow(0.5 + 0.5 * cos(u), 6.0);
}

float folds(vec3 p) {
	float wobble = sin(p.x * 41.0) * 0.5 + sin(p.x * 19.0 + p.y * 30.0) * 0.7;
	float belly = smoothstep(1.0, 1.06, p.z) * (1.0 - smoothstep(1.14, 1.22, p.z)) * smoothstep(0.02, -0.04, p.y);
	float crease = smoothstep(0.84, 0.88, p.z) * (1.0 - smoothstep(0.93, 0.98, p.z)) * step(p.y, 0.0);
	float knee = (1.0 - smoothstep(0.55, 0.6, p.z)) * smoothstep(0.48, 0.52, p.z) * step(0.0, p.y);
	float patch = smoothstep(0.2, 0.8, 0.5 + 0.5 * sin(p.x * 29.0 + p.z * 50.0));
	float h = ridges(p.z * 110.0 + wobble) * belly + ridges(p.z * 150.0 + wobble * 1.4) * crease
		+ ridges(p.z * 170.0 + wobble) * knee;
	return h * patch * 0.0007;
}

void fragment() {
	if (rider_faded(FRAGCOORD.xy)) {
		discard;
	}
	vec3 p = rest;
	float ax = abs(p.x);
	float front = p.y < 0.0 ? 1.0 : -1.0;
	vec3 c = base;
	if (bibs) {
		// Plain bibs: the leg grippers carry the accent.
	} else {
		float sleeve = over(ax - 0.205);
		float side = over(ax - 0.135) * (1.0 - sleeve);
		if (design == 0) {
			c = mix(c, accent, max(side, sleeve));
			c = mix(c, third, band(ax - 0.135, 0.004));
		} else if (design == 1) {
			float d = p.x * 0.85 * front + (p.z - 1.24);
			c = mix(c, accent, band(d, 0.055) * (1.0 - sleeve));
			c = mix(c, third, (band(d - 0.062, 0.006) + band(d + 0.062, 0.006)) * (1.0 - sleeve));
		} else if (design == 2) {
			c = mix(c, accent, band(p.z - 1.26, 0.05) * (1.0 - sleeve));
			c = mix(c, third, band(p.z - 1.325, 0.008) * (1.0 - sleeve));
			c = mix(c, third, sleeve);
		} else if (design == 3) {
			// A halftone fade: dots that grow from the hem up into the accent.
			float g = smoothstep(1.02, 1.46, p.z);
			vec2 cell = fract(vec2(p.x, p.z) * 70.0) - 0.5;
			float dots = 1.0 - smoothstep(g * 0.62 - 0.05, g * 0.62 + 0.05, length(cell));
			c = mix(c, accent, max(dots, step(0.97, g)));
		} else if (design == 4) {
			float d = p.z - 1.36 + ax * 0.9;
			c = mix(c, accent, band(d, 0.045) * (1.0 - sleeve));
			c = mix(c, third, band(d + 0.07, 0.01) * (1.0 - sleeve));
		} else {
			float yoke = over(p.z - 1.39 + ax * 0.18);
			c = mix(c, accent, max(yoke, sleeve));
			c = mix(c, third, band(p.z - 1.39 + ax * 0.18, 0.006) * (1.0 - sleeve));
		}
		// Sponsor prints as race kits carry them: a big chest wordmark, a small logo on the other side, words down the
		// sleeves and flanks, and a name band low on the back. Each picks whichever of accent or third reads on it.
		vec3 ink = distance(c, accent) > 0.35 ? accent : third;
		bool side_r = p.x < 0.0;
		c = mix(c, ink, word(vec2(p.x, p.z - 1.29), 0.0135, sponsor, false) * step(0.0, front));
		c = mix(c, ink, word(vec2(p.x - 0.075, p.z - 1.375), 0.0055, 0, false) * step(0.0, front));
		c = mix(c, ink, word(vec2(p.z - 1.32, side_r ? ax - 0.236 : 0.236 - ax), 0.0075, 7, false));
		c = mix(c, ink, word(vec2(p.z - 1.16, side_r ? ax - 0.16 : 0.16 - ax), 0.0095, 5, false) * (1.0 - sleeve));
		c = mix(c, ink, word(vec2(-p.x, p.z - 1.1), 0.0125, sponsor_back, false) * step(front, 0.0));
		c = mix(c, shorts, 1.0 - over(p.z - 0.995));
		// Contrasting sleeve cuffs.
		vec3 cuff_ink = design == 2 ? accent : third;
		float cuff = over(ax - 0.262) * sleeve;
		c = mix(c, cuff_ink, cuff);
	}
	vec2 uv = UV * weave_scale;
	ALBEDO = c;
	if (debug_rest) {
		ALBEDO = vec3(step(0.5, fract(p.z * 10.0)), step(0.5, fract(p.x * 10.0)), step(0.0, -p.y));
	}
	// Bump the folds from their screen-space slope.
	float h = folds(p);
	vec3 dpdx = dFdx(VERTEX), dpdy = dFdy(VERTEX);
	vec3 r1 = cross(dpdy, NORMAL), r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
	NORMAL = normalize(abs(det) * NORMAL - grad);
	NORMAL_MAP = texture(weave, uv).rgb;
	NORMAL_MAP_DEPTH = 0.7;
	ROUGHNESS = roughness * (0.75 + 0.5 * texture(weave_rough, uv).r);
	SPECULAR = bibs ? 0.6 : 0.45;
	// Knit and lycra throw a soft sheen at grazing angles.
	RIM = bibs ? 0.3 : 0.18;
	RIM_TINT = 0.6;
}
