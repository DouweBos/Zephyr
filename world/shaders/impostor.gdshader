// A far tree as a card carrying its picture: the tree's own colour and, from a second picture, its surfaces' normals,
// so it is lit by the hour's sun, sky and shadows as the full model is, cut out by its alpha.
shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/tree_lod.gdshaderinc"

uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D normals : filter_linear_mipmap, repeat_disable;
// Leaves let a little of the light behind them through.
uniform float translucency = 0.35;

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
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	// Normals were pictured in the tree's own space; the instance turns and scales it.
	vec3 n = texture(normals, UV).xyz * 2.0 - 1.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(mat3(MODEL_MATRIX) * n), 0.0)).xyz);
	// The crown shades its own inside and underside, which a flat card can't: darker toward the foot in the sky's light.
	AO = mix(0.3, 0.85, smoothstep(1.0, 0.2, UV.y));
}

// The sun or moon on the crown: wrapped round it as light through foliage is, dimmed where the crown would shade itself,
// and a little let through from behind.
void light() {
	float facing = dot(NORMAL, LIGHT);
	float self_shade = mix(0.4, 1.0, smoothstep(0.95, 0.15, UV.y));
	float lit = max((facing + 0.35) / 1.35, 0.0) * self_shade + max(-facing, 0.0) * translucency;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * lit / PI;
}
