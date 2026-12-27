// A rider's skin: the photographed skin tinted to the rider's tone, pores close up, and from make_rider.py's maps the
// grooves between muscles (COLOR.a), redder lips, light glowing through the thin ears and nose, stubble along the
// jaw, and pale bands where sleeves, shorts and socks ride up (the face mask's r, g, b and a).
shader_type spatial;
render_mode sss_mode_skin;
#include "res://shaders/rider_fade.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D pores : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D face : filter_linear_mipmap;
uniform vec3 tint = vec3(1.0);
uniform vec3 stubble_colour : source_color = vec3(0.1, 0.07, 0.05);
uniform float stubble = 0.0;
uniform float tan_lines = 0.6;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	if (rider_faded(FRAGCOORD.xy)) {
		discard;
	}
	vec4 m = texture(face, UV);
	vec3 c = texture(albedo_tex, UV).rgb * tint;
	// Out of the sun the skin is lighter and pinker.
	c = mix(c, min(c * vec3(1.45, 1.35, 1.3) + vec3(0.04, 0.025, 0.02), vec3(1.0)), m.a * tan_lines);
	c = mix(c, c * vec3(1.05, 0.62, 0.6), m.r * 0.6);
	// Stubble: a dense field of dots in the hair's colour, thicker toward the chin.
	float dots = step(0.55, hash(floor(UV * 2600.0)));
	c = mix(c, stubble_colour, m.b * stubble * (0.35 + 0.4 * dots));
	float hollow = COLOR.a;
	ALBEDO = c * mix(0.8, 1.06, hollow);
	AO = mix(0.6, 1.0, smoothstep(0.1, 0.5, hollow));
	AO_LIGHT_AFFECT = 0.4;
	// Lips and the nose's tip shine; stubble dulls.
	ROUGHNESS = mix(mix(0.55, 0.36, m.r), 0.62, m.b * stubble);
	SPECULAR = 0.4;
	vec3 base = texture(normal_tex, UV).rgb * 2.0 - 1.0;
	vec3 fine = texture(pores, UV * 48.0).rgb * 2.0 - 1.0;
	NORMAL_MAP = normalize(vec3(base.xy + fine.xy * 0.8, base.z * fine.z)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.7;
	SSS_STRENGTH = 0.35 + 0.45 * m.g;
	BACKLIGHT = vec3(0.55, 0.12, 0.06) * m.g * 0.35;
}
