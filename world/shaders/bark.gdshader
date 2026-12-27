// A tree's bark: the photographed surface's colour, normal and roughness, given way to the impostor far off.
shader_type spatial;

#include "res://shaders/tree_lod.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;

varying float full;

void vertex() {
	full = lod_full(INSTANCE_CUSTOM.xyz, CAMERA_POSITION_WORLD);
	if (full <= 0.0) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (lod_dither(FRAGCOORD.xy, TIME) >= full) {
		discard;
	}
	ALBEDO = texture(albedo_tex, UV).rgb;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	ROUGHNESS = texture(roughness_tex, UV).r;
}
