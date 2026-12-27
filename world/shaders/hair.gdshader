// A rider's hair: MakeHuman's hair cards in grey (make_skin.py), tinted to the rider's colour, with a sheen along the
// strands; a ponytail's free length (uv2.x) swings across the back with the pedal stroke, wider out of the saddle.
shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/rider_fade.gdshaderinc"

uniform sampler2D cards : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 colour : source_color = vec3(0.16, 0.1, 0.06);
uniform float crank = 0.0;
uniform float swing = 0.03;

void vertex() {
	// The body's space is the rider's: x to their right, z back.
	float w = UV2.x;
	VERTEX.x += sin(crank) * swing * w;
	VERTEX.y += (cos(2.0 * crank) * 0.25 - 0.25) * swing * w;
}

void fragment() {
	if (rider_faded(FRAGCOORD.xy)) {
		discard;
	}
	vec4 t = texture(cards, UV);
	// The cards' darker roots and lighter tips, kept from the grey, around the rider's colour.
	ALBEDO = colour * mix(0.55, 1.6, t.r);
	ALPHA = t.a;
	ALPHA_HASH_SCALE = 1.0;
	ROUGHNESS = 0.5;
	SPECULAR = 0.35;
	ANISOTROPY = 0.6;
	ANISOTROPY_FLOW = vec2(0.0, 1.0);
	BACKLIGHT = colour * 0.5;
}
