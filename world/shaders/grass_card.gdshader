// Grass cards: crossed quads showing a row of the photoscanned grass atlas (tools/make_grass_atlas.py). Lit like the
// field they stand in (normals lean up), darker at the root, lit through from behind, swaying at the tips.
// INSTANCE_CUSTOM: r = atlas row (0-3), g = tint variation, b = phase.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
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
uniform float thin_from = 40.0;
uniform float thin_to = 100.0;
uniform float thin_keep = 0.4;

varying float row_v;
varying float variation;

void vertex() {
	// Far off, a meadow needs fewer, wider cards: the rest shrink into the ground across a band of instances.
	float far = smoothstep(thin_from, thin_to, distance((MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz, view_position));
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
}

void fragment() {
	// UV.y runs 0 at the root to 1 at the top of the cropped strip.
	vec2 uv = vec2(UV.x, (row_v + 1.0 - UV.y * crop) / rows);
	vec4 c = textureLod(atlas, uv, clamp(textureQueryLod(atlas, uv).y - 1.0, 0.0, 2.0));
	vec3 colour = c.rgb * mix(tint, tint_dry, variation);
	colour *= mix(0.6, 1.1, smoothstep(0.0, 0.5, UV.y));
	ALBEDO = colour;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ROUGHNESS = 0.8;
	SPECULAR = 0.25;
	BACKLIGHT = colour * translucency;
}
