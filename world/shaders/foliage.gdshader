// Grass, flowers and leaves: cut-out cards swaying in the wind, each plant one soft colour mass. The card's photo keeps
// only its silhouette and a hint of its light and dark; a tree's cards (crown_cards) are lit as one rounded crown,
// normals bent out from its middle, darker inside by their depth.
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
// A columnar crown (a poplar's): its widest radius and the heights it runs between, in model metres; x 0 for a round
// crown. Cards reaching past its lobed spindle are drawn in to it, so it reads as one soft column of leaf masses.
uniform vec3 column = vec3(0.0);
// A clipped hedge's half extents (along, up, across; its foot at y 0), x 0 for none: its cards take the normals of a
// rounded box, so the run lights as flat faces and a flat top. `solid` is its opaque core, painted from the leaf
// texture across it.
uniform vec3 box = vec3(0.0);
uniform bool solid = false;
// A roadside shrub's dome: wrapped further and keeping more sun in its own shade, so a bush reads as a lit green mass
// rather than a near-black one, with no pale photo highlights.
uniform bool shrub = false;

// The paint include wants a noise; only its art_green is used here.
float noise(vec2 p) { return 0.5; }
#include "res://shaders/stylized_paint.gdshaderinc"
#define STYLIZED_CROWN crown_cards
// A clipped hedge's face in its own shade still reads leafy green, not a black wall.
#define CROWN_WRAP (box.x > 0.0 ? 0.9 : (shrub ? 0.45 : 0.35))
#define CROWN_KEEP (box.x > 0.0 ? 0.5 : (shrub ? 0.36 : 0.28))
#include "res://shaders/stylized_light.gdshaderinc"

float leaf_hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

varying vec2 lod;
varying vec3 variety;
varying float crease;

// The column's lobed radius at a height and angle: widest a quarter of the way up, to a point at the top, swelling
// in leaf masses a couple of metres across.
float column_radius(float y, float a) {
	float t = clamp((y - column.y) / (column.z - column.y), 0.0, 1.0);
	float r = column.x * sqrt(smoothstep(0.0, 0.12, t)) * pow(max(1.0 - pow(t, 2.4), 0.0), 0.75);
	float lobe = sin(a * 3.0 + y * 0.62) * sin(a * -2.0 + y * 1.35 + 1.0);
	return r * (0.8 + 0.3 * lobe);
}

vec3 column_point(float y, float a) {
	float r = column_radius(y, a);
	return vec3(cos(a) * r, y, sin(a) * r);
}

void vertex() {
	vec3 column_n = vec3(0.0);
	crease = 1.0;
	if (column.x > 0.0) {
		// Every card onto the column's lobed shell, the deeper ones a little inside it, so the leaves close into masses
		// lit as the shell's own bumps, darker in the creases between them.
		float r = length(VERTEX.xz);
		float a = atan(VERTEX.z, VERTEX.x);
		float base = column_radius(VERTEX.y, a);
		VERTEX.xz *= mix(r, base * mix(0.62, 1.0, COLOR.r), 0.97) / max(r, 1e-3);
		vec3 dy = column_point(VERTEX.y + 0.3, a) - column_point(VERTEX.y - 0.3, a);
		vec3 da = column_point(VERTEX.y, a + 0.1) - column_point(VERTEX.y, a - 0.1);
		column_n = normalize(cross(dy, da));
		column_n *= sign(dot(column_n, vec3(VERTEX.x, 0.0, VERTEX.z)) + 1e-4);
		float t = clamp((VERTEX.y - column.y) / (column.z - column.y), 0.0, 1.0);
		crease = smoothstep(0.6, 1.0, base / max(column.x * sqrt(smoothstep(0.0, 0.12, t)) * pow(max(1.0 - pow(t, 2.4), 0.0), 0.75), 1e-3));
	}
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = clamp(VERTEX.y / sway_height, 0.0, 1.0);
	float gust = 0.6 + 0.4 * sin(TIME * 0.7 + world.x * 0.05 + world.z * 0.03);
	float reach = crown_cards ? h * (0.2 + 0.8 * COLOR.b * COLOR.b) : h * h;
	// Each plant its own phase and pace from where it stands: copies of one mesh share their cards' colours, and a row
	// planted at an even spacing shares its world phase, so without this they sway and flutter in step. A hedge's
	// segments keep the world phase so a run moves as one.
	float seed = box.x > 0.0 ? 0.0 : leaf_hash(MODEL_MATRIX[3].xz);
	float pace = 0.8 + 0.4 * seed;
	float phase = seed * 6.2832;
	vec2 bend = (vec2(sin(TIME * 1.9 * pace + phase + world.x * 0.4 + world.z * 0.3), cos(TIME * 1.6 * pace + phase * 1.7 + world.z * 0.35)) + wind.xy * 0.6) * gust * sway * reach * wind.z;
	vec3 offset = vec3(bend.x, 0.0, bend.y);
	if (crown_cards) {
		// Leaves flutter on their own, each card at its own phase, the outermost most; mostly sideways, so crowns don't bob.
		offset += vec3(0.6, 0.35, 0.6) * sin(TIME * 7.0 * pace + COLOR.g * 40.0 + phase * 13.0) * 0.025 * COLOR.b * wind.z;
	}
	VERTEX += inverse(mat3(MODEL_MATRIX)) * offset;
	// One rounded mass: a crown's cards face out from its middle (about 0.6 up the tree), a clump's lean up.
	vec3 out_n = crown_cards ? normalize((VERTEX - vec3(0.0, sway_height * 0.6, 0.0)) * vec3(1.0, 0.8, 1.0)) : vec3(0.0, 1.0, 0.0);
	if (column.x > 0.0) {
		out_n = column_n;
	}
	if (box.x > 0.0) {
		vec3 q = (VERTEX - vec3(0.0, box.y, 0.0)) / box;
		// Across and up only, so segments laid end to end light as one run.
		out_n = normalize(vec3(0.0, q.y * q.y * q.y / box.y + 1e-3, q.z * q.z * q.z / box.z));
	}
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
	// Leaves within a couple of metres of the camera dissolve, as riders do, so a roadside shrub never fills the chase
	// view on a narrow lane (the shadow pass's eye is far off, so their shadows stay).
	if (bake == 0 && lod_dither(FRAGCOORD.xy, TIME) > smoothstep(0.8, 2.4, length(VERTEX))) {
		discard;
	}
	// Sampled a mip or two softer: the leaves merge into clusters with soft, clean edges, not a photo's leaf noise. Up
	// close a crown sharpens and its masses' edges break into leaf-sized scallops, so it reads as leaf clusters.
	float near_leaf = crown_cards && column.x == 0.0 && bake == 0 ? 1.0 - smoothstep(6.0, 28.0, length(VERTEX)) : 0.0;
	vec2 uv = solid ? UV * 0.6 : UV;
	vec4 c = texture(albedo_tex, uv, crown_cards ? mix(2.0, 0.6, near_leaf) : 0.75);
	float a = use_alpha_tex ? texture(alpha_tex, uv, 0.75).r : texture(albedo_tex, uv, 0.75).a;
	if (solid) {
		// The core shows only through the cards' gaps: their leaf colour a shade deeper, never cut.
		c.rgb = mix(vec3(dot(c.rgb, vec3(0.3, 0.59, 0.11))), c.rgb, 0.5) * mix(0.8, 1.0, c.a);
		a = 1.0;
	}
	float leafy = 0.5;
	if (near_leaf > 0.0) {
		vec2 q = UV * vec2(55.0, 27.5);
		vec2 cell = floor(q), f = fract(q);
		float d = 1.0;
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec2 o = vec2(float(i), float(j));
				vec2 r = o + vec2(leaf_hash(cell + o), leaf_hash(cell + o + 7.3)) - f;
				d = min(d, dot(r, r));
			}
		}
		leafy = 1.0 - smoothstep(0.12, 0.42, d);
		a = mix(a, a * (0.55 + 0.9 * leafy), near_leaf);
	}
	float depth = crown_cards ? COLOR.r : 1.0;
	vec3 shade = crown_cards ? variety * (0.86 + 0.28 * COLOR.g) * mix(shrub ? 0.8 : 0.62, 1.0, depth) : vec3(1.0);
	shade *= mix(1.0, 0.86 + 0.24 * leafy, near_leaf);
	float l = clamp(dot(c.rgb, vec3(0.3, 0.59, 0.11)) * 3.0, 0.0, 1.5);
	vec3 base = mix(art_green(tint * leaf), c.rgb * tint * 1.6, step(c.g + 0.05, max(c.r, c.b)) * (shrub ? 0.0 : 0.8));
	// A bush's sunlit top stays a rich yellow-green rather than going minty pale through the tonemap.
	base *= shrub ? vec3(0.98, 0.92, 0.7) : vec3(1.0);
	ALBEDO = base * mix(1.0, l, column.x > 0.0 ? photo_detail * 0.3 : photo_detail) * shade;
	ALBEDO *= mix(0.72, 1.0, crease);
	AO = mix(shrub ? 0.75 : 0.35, 1.0, depth) * mix(0.6, 1.0, crease);
	if (crown_cards && !solid) {
		// Cards seen edge-on smear into streaks: they thin away, and the cards behind them that face the eye show.
		float facing = abs(dot(normalize(cross(dFdx(VERTEX), dFdy(VERTEX))), normalize(VERTEX)));
		// A poplar's column takes only cards facing the eye, or its edge-on ones streak across it.
		// A hedge's cards keep more of themselves edge on: they're small and packed, and thinning them bares its core.
		a *= column.x > 0.0 ? smoothstep(0.3, 0.6, facing) : (box.x > 0.0 ? smoothstep(0.0, 0.2, facing) : smoothstep(0.1, 0.4, facing));
	}
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ROUGHNESS = 0.75;
	// Less sheen on tree leaves: cards at grazing angles otherwise mirror the sky in pale flecks.
	SPECULAR = shrub ? 0.04 : (crown_cards ? 0.12 : 0.3);
	// Light through a leaf comes out yellower, and mostly through the outer ones.
	BACKLIGHT = ALBEDO * translucency * vec3(1.05, 1.1, 0.7) * mix(0.3, 1.0, depth);
	if (bake > 0) {
		EMISSION = bake_emission(ALBEDO, NORMAL, FRONT_FACING, INV_VIEW_MATRIX);
		ALBEDO = vec3(0.0);
		BACKLIGHT = vec3(0.0);
	}
}
