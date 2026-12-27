// Grass, flowers and leaves: the photo's colour under a tint, cut out by alpha, lit through from behind,
// swaying with the wind more at the tips than at the root.
shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/tree_lod.gdshaderinc"
#include "res://shaders/impostor_bake.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D alpha_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_alpha_tex = false;
uniform vec3 tint : source_color = vec3(1.0);
uniform float alpha_cut = 0.4;
// The wind atmosphere.gd sets: where it blows (xy, world x and z) and how hard the plants sway (z, 1 a breeze).
global uniform vec4 wind;
uniform float sway = 0.05;
uniform float sway_height = 1.0;
uniform float translucency = 0.5;

varying vec2 lod;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = clamp(VERTEX.y / sway_height, 0.0, 1.0);
	float gust = 0.6 + 0.4 * sin(TIME * 0.7 + world.x * 0.05 + world.z * 0.03);
	vec2 bend = (vec2(sin(TIME * 1.9 + world.x * 0.4 + world.z * 0.3), cos(TIME * 1.6 + world.z * 0.35)) + wind.xy * 0.6) * gust * sway * h * h * wind.z;
	VERTEX.xz += (inverse(mat3(MODEL_MATRIX)) * vec3(bend.x, 0.0, bend.y)).xz;
	lod = lod_range(INSTANCE_CUSTOM.xyz, CAMERA_POSITION_WORLD);
	if (lod_hidden(lod)) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (lod_discard(lod, FRAGCOORD.xy, TIME)) {
		discard;
	}
	vec4 c = texture(albedo_tex, UV);
	float a = use_alpha_tex ? texture(alpha_tex, UV).r : c.a;
	ALBEDO = c.rgb * tint;
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	ROUGHNESS = 0.75;
	SPECULAR = 0.3;
	BACKLIGHT = c.rgb * tint * translucency;
	if (bake > 0) {
		EMISSION = bake_emission(ALBEDO, NORMAL, FRONT_FACING, INV_VIEW_MATRIX);
		ALBEDO = vec3(0.0);
		BACKLIGHT = vec3(0.0);
	}
}
