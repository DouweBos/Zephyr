// A far tree as a card carrying its picture: the tree's own colour and, from a second picture, its surfaces' normals,
// so it is lit by the hour's sun, sky and shadows as the full model is, cut out by its alpha.
shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/tree_lod.gdshaderinc"

uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D normals : filter_linear_mipmap, repeat_disable;
// Lit as the near trees' crowns are (stylized_light.gdshaderinc), so nothing changes as a tree crosses over.
#define STYLIZED_CROWN true
#include "res://shaders/stylized_light.gdshaderinc"

varying vec2 lod;
varying vec3 variety;

void vertex() {
	lod = lod_range(INSTANCE_CUSTOM.xyz, CAMERA_POSITION_WORLD);
	variety = tree_variety(INSTANCE_CUSTOM.xyz);
	if (lod_hidden(lod)) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (lod_discard(lod, FRAGCOORD.xy, TIME)) {
		discard;
	}
	vec4 c = texture(picture, UV);
	ALBEDO = c.rgb * variety;
	// Each card thins away edge-on, so the crossed one doesn't show as a lit or dark seam down the crown.
	float facing = abs(dot(normalize(cross(dFdx(VERTEX), dFdy(VERTEX))), normalize(VERTEX)));
	ALPHA = c.a * smoothstep(0.12, 0.4, facing);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	// Normals were pictured in the tree's own space; the instance turns and scales it.
	vec3 n = texture(normals, UV).xyz * 2.0 - 1.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(mat3(MODEL_MATRIX) * n), 0.0)).xyz);
	// The crown shades its own inside and underside, which a flat card can't: darker toward the foot in the sky's light.
	AO = mix(0.3, 0.85, smoothstep(1.0, 0.2, UV.y));
}

