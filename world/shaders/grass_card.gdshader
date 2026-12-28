// Grass cards: crossed quads showing a row of the photoscanned grass atlas (tools/make_grass_atlas.py). Lit like the
// field they stand in (normals lean up), darker at the root, lit through from behind, swaying at the tips.
// INSTANCE_CUSTOM: r = atlas row (0-3), g = tint variation, b = phase, a = lush (a grazed pasture's deep green sward).
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform float rows = 4.0;
uniform float crop = 0.72;
uniform vec3 tint : source_color = vec3(0.72, 1.0, 0.5);
uniform vec3 tint_dry : source_color = vec3(0.95, 0.98, 0.58);
uniform float alpha_cut = 0.35;
// The wind atmosphere.gd sets: where it blows (xy, world x and z) and how hard the plants sway (z, 1 a breeze).
global uniform vec4 wind;
uniform float sway = 0.08;
uniform float translucency = 0.55;
// The rider's camera, set each frame: the shadow passes' own camera is the sun's, which would thin the near cards.
global uniform vec3 view_position;
uniform float thin_from = 24.0;
uniform float thin_to = 100.0;
uniform float thin_keep = 0.3;
// Past single_from (across a band of instances single_band deep) each card is one quad turned to the eye, wider,
// instead of three crossed: a third of the overdraw for the same cover.
uniform float single_from = 14.0;
uniform float single_band = 8.0;
uniform float single_widen = 1.6;

varying float row_v;
varying float variation;
varying float lush;

void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float single = step(fract(INSTANCE_CUSTOM.b * 7.31), (distance(origin, view_position) - single_from) / single_band);
	if (single > 0.5) {
		if (VERTEX_ID >= 6) {
			VERTEX = vec3(0.0);
		} else {
			vec2 to_eye = normalize(view_position.xz - origin.xz + vec2(1e-4));
			vec3 right = normalize(inverse(mat3(MODEL_MATRIX)) * vec3(-to_eye.y, 0.0, to_eye.x));
			VERTEX.xz = right.xz * VERTEX.x * single_widen;
		}
	}
	// Far off, a meadow needs fewer, wider cards: the rest shrink into the ground across a band of instances.
	float far = smoothstep(thin_from, thin_to, distance(origin, view_position));
	float kept = mix(1.0, thin_keep, far);
	float shrink = clamp((kept - INSTANCE_CUSTOM.b) / 0.08, 0.0, 1.0);
	VERTEX.y *= shrink;
	VERTEX.xz *= mix(1.0, inversesqrt(kept), far) * step(0.001, shrink);
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = UV.y;
	float phase = INSTANCE_CUSTOM.b * 6.283;
	float gust = 0.6 + 0.4 * sin(TIME * 0.6 + world.x * 0.04 + world.z * 0.03);
	vec2 bend = (vec2(sin(TIME * 1.7 + phase + world.x * 0.3), cos(TIME * 1.4 + phase + world.z * 0.3)) + wind.xy * 0.6) * gust * sway * h * h * wind.z;
	VERTEX.xz += (inverse(mat3(MODEL_MATRIX)) * vec3(bend.x, 0.0, bend.y)).xz;
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.75));
	row_v = INSTANCE_CUSTOM.r;
	variation = INSTANCE_CUSTOM.g;
	lush = INSTANCE_CUSTOM.a;
}

void fragment() {
	// UV.y runs 0 at the root to 1 at the top of the cropped strip.
	vec2 uv = vec2(UV.x, (row_v + 1.0 - UV.y * crop) / rows);
	vec4 c = textureLod(atlas, uv, clamp(textureQueryLod(atlas, uv).y - 1.0, 0.0, 2.0));
	vec3 colour = c.rgb * mix(tint, tint_dry, variation);
	// The atlas strip's dense root band would draw a card's crossed quads as a dark star on the ground seen from
	// above: it thins and lightens the more the eye looks down, leaving the blades as a tuft.
	float down = smoothstep(0.06, 0.45, (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).y);
	float root = smoothstep(0.0, 0.4, UV.y);
	colour *= mix(mix(mix(0.6, 0.85, lush), 0.95, down), 1.1, smoothstep(0.0, 0.5, UV.y));
	colour *= mix(vec3(1.0), vec3(0.72, 0.82, 0.66), lush);
	ALBEDO = colour;
	ALPHA = c.a * mix(0.6 + 0.4 * root, root, down);
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ROUGHNESS = 0.8;
	SPECULAR = 0.25;
	BACKLIGHT = colour * translucency;
}
