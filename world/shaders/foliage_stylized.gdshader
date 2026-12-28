// Grass, flowers and leaves in the stylized look (Look.stylized): foliage.gdshader's cut-outs and sway, but each
// plant one soft colour mass. The card's photo keeps only its silhouette and a hint of its light and dark; a tree's
// cards (crown_cards) are lit as one rounded crown, normals bent out from its middle, darker inside by their depth.
shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/tree_lod.gdshaderinc"
#include "res://shaders/impostor_bake.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D alpha_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_alpha_tex = false;
uniform vec3 tint : source_color = vec3(1.0);
uniform float alpha_cut = 0.4;
// The wind atmosphere.gd sets: where it blows (xy, world x and z) and how hard the plants sway (z, 1 a breeze).
global uniform vec4 wind;
uniform float sway = 0.05;
uniform float sway_height = 1.0;
uniform float translucency = 0.5;
uniform bool crown_cards = false;
// The species' green under `tint` (whose photographed-leaf multipliers would leave it dull).
uniform vec3 leaf : source_color = vec3(0.62, 0.74, 0.46);
// How much of the photo's own light and dark is left.
uniform float photo_detail = 0.5;

// The paint include wants a noise; only its art_green is used here.
float noise(vec2 p) { return 0.5; }
#include "res://shaders/stylized_paint.gdshaderinc"
#define STYLIZED_CROWN crown_cards
#include "res://shaders/stylized_light.gdshaderinc"

varying vec2 lod;
varying vec3 variety;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = clamp(VERTEX.y / sway_height, 0.0, 1.0);
	float gust = 0.6 + 0.4 * sin(TIME * 0.7 + world.x * 0.05 + world.z * 0.03);
	float reach = crown_cards ? h * (0.2 + 0.8 * COLOR.b * COLOR.b) : h * h;
	vec2 bend = (vec2(sin(TIME * 1.9 + world.x * 0.4 + world.z * 0.3), cos(TIME * 1.6 + world.z * 0.35)) + wind.xy * 0.6) * gust * sway * reach * wind.z;
	vec3 offset = vec3(bend.x, 0.0, bend.y);
	if (crown_cards) {
		// Leaves flutter on their own, each card at its own phase, the outermost most.
		offset += vec3(0.3, 1.0, 0.3) * sin(TIME * 7.0 + COLOR.g * 40.0) * 0.025 * COLOR.b * wind.z;
	}
	VERTEX += inverse(mat3(MODEL_MATRIX)) * offset;
	// One rounded mass: a crown's cards face out from its middle (about 0.6 up the tree), a clump's lean up.
	vec3 out_n = crown_cards ? normalize((VERTEX - vec3(0.0, sway_height * 0.6, 0.0)) * vec3(1.0, 0.8, 1.0)) : vec3(0.0, 1.0, 0.0);
	NORMAL = normalize(mix(NORMAL, out_n, crown_cards ? 0.85 : 0.6));
	variety = crown_cards && bake == 0 ? tree_variety(INSTANCE_CUSTOM.xyz) : vec3(1.0);
	lod = lod_range(INSTANCE_CUSTOM.xyz, CAMERA_POSITION_WORLD);
	if (lod_hidden(lod)) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (lod_discard(lod, FRAGCOORD.xy, TIME)) {
		discard;
	}
	// Sampled a mip or two softer: the leaves merge into clusters with soft, clean edges, not a photo's leaf noise.
	vec4 c = texture(albedo_tex, UV, crown_cards ? 2.0 : 0.75);
	float a = use_alpha_tex ? texture(alpha_tex, UV, 0.75).r : texture(albedo_tex, UV, 0.75).a;
	float depth = crown_cards ? COLOR.r : 1.0;
	vec3 shade = crown_cards ? variety * (0.86 + 0.28 * COLOR.g) * mix(0.62, 1.0, depth) : vec3(1.0);
	float l = clamp(dot(c.rgb, vec3(0.3, 0.59, 0.11)) * 3.0, 0.0, 1.5);
	vec3 base = mix(art_green(tint * leaf), c.rgb * tint * 1.6, step(c.g + 0.05, max(c.r, c.b)) * 0.8);
	ALBEDO = base * mix(1.0, l, photo_detail) * shade;
	AO = mix(0.35, 1.0, depth);
	if (crown_cards) {
		// Cards seen edge-on smear into streaks: they thin away, and the cards behind them that face the eye show.
		float facing = abs(dot(normalize(cross(dFdx(VERTEX), dFdy(VERTEX))), normalize(VERTEX)));
		a *= smoothstep(0.1, 0.4, facing);
	}
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ROUGHNESS = 0.75;
	// Less sheen on tree leaves: cards at grazing angles otherwise mirror the sky in pale flecks.
	SPECULAR = crown_cards ? 0.12 : 0.3;
	// Light through a leaf comes out yellower, and mostly through the outer ones.
	BACKLIGHT = ALBEDO * translucency * vec3(1.05, 1.1, 0.7) * mix(0.3, 1.0, depth);
	if (bake > 0) {
		EMISSION = bake_emission(ALBEDO, NORMAL, FRONT_FACING, INV_VIEW_MATRIX);
		ALBEDO = vec3(0.0);
		BACKLIGHT = vec3(0.0);
	}
}
