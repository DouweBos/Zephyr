// A rider's printed kit: designs drawn from where each point stands on the body at rest (COLOR, from make_rider.py),
// in the app's jersey and accent colours, over a knitted weave laid on the body's UVs. Bibs get side stripes.
shader_type spatial;

uniform vec3 base : source_color = vec3(0.1, 0.6, 0.55);
uniform vec3 accent : source_color = vec3(1.0);
uniform vec3 third : source_color = vec3(0.05);
// 0 side panels, 1 sash, 2 chest hoop, 3 halftone fade, 4 chevron, 5 yoke.
uniform int design = 0;
uniform bool bibs = false;
uniform float roughness = 0.6;
uniform sampler2D weave : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weave_rough : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float weave_scale = 110.0;
uniform bool debug_rest = false;

varying vec3 rest;

void vertex() {
	// Godot's importer turned glTF's linear vertex colours into sRGB: undo it to get the stored numbers back.
	vec3 c = COLOR.rgb;
	c = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
	rest = vec3((c.r - 0.5) * 1.2, c.g * 2.0, (c.b - 0.5) * 0.8);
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

void fragment() {
	vec3 p = rest;
	float ax = abs(p.x);
	float front = p.y < 0.0 ? 1.0 : -1.0;
	vec3 c = base;
	if (bibs) {
		// A stripe down the outside of each thigh, and a contrasting band round the waist at the back.
		float t = clamp((0.96 - p.z) / 0.44, 0.0, 1.0);
		float centre = 0.11 + t * 0.04;
		float radius = mix(0.085, 0.058, t);
		float stripe = over(ax - centre - radius * 0.62) * (1.0 - over(ax - centre - radius * 0.9)) * step(0.5, p.z);
		c = mix(c, accent, stripe);
		c = mix(c, third, band(ax - centre - radius * 0.6, 0.003) * step(0.5, p.z));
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
		// A wordmark across the chest and a name band low on the back, as printed blocks.
		float chest = step(abs(p.x + 0.07), 0.045) * step(abs(p.z - 1.31), 0.012) * step(0.0, front);
		float letters = step(0.35, fract(p.x * 95.0)) * step(abs(p.z - 1.31), 0.009);
		c = mix(c, third, chest * letters);
		float back = step(abs(p.x), 0.09) * step(abs(p.z - 1.09), 0.014) * step(front, 0.0);
		c = mix(c, third, back * step(0.3, fract(p.x * 80.0)));
	}
	vec2 uv = UV * weave_scale;
	ALBEDO = c;
	if (debug_rest) {
		ALBEDO = vec3(step(0.5, fract(p.z * 10.0)), step(0.5, fract(p.x * 10.0)), step(0.0, -p.y));
	}
	NORMAL_MAP = texture(weave, uv).rgb;
	NORMAL_MAP_DEPTH = 0.7;
	ROUGHNESS = roughness * (0.75 + 0.5 * texture(weave_rough, uv).r);
	SPECULAR = bibs ? 0.6 : 0.45;
	// Knit and lycra throw a soft sheen at grazing angles.
	RIM = bibs ? 0.3 : 0.18;
	RIM_TINT = 0.6;
}
