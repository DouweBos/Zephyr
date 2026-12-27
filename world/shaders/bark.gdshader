// A tree's bark: the photographed surface's colour, normal and roughness, given way to the impostor far off. The
// limbs are darker in the crown's shade (vertex colour).
shader_type spatial;

#include "res://shaders/tree_lod.gdshaderinc"
#include "res://shaders/impostor_bake.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec2 lod;

void vertex() {
	lod = lod_range(INSTANCE_CUSTOM.xyz, CAMERA_POSITION_WORLD);
	if (lod_hidden(lod)) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (lod_discard(lod, FRAGCOORD.xy, TIME)) {
		discard;
	}
	ALBEDO = texture(albedo_tex, UV).rgb * COLOR.r;
	AO = COLOR.r;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	ROUGHNESS = texture(roughness_tex, UV).r;
	// Thin limbs glint as bright scratches through the leaves unless their sheen goes with the shade.
	SPECULAR = 0.5 * COLOR.r;
	if (bake > 0) {
		EMISSION = bake_emission(ALBEDO, NORMAL, FRONT_FACING, INV_VIEW_MATRIX);
		ALBEDO = vec3(0.0);
	}
}
