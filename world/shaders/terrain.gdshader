// Meadow ground: photographed grass and rock at two scales so it doesn't tile, bare earth along the road.
shader_type spatial;

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D meadow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float road_half = 7.0;
uniform vec3 meadow : source_color = vec3(0.36, 0.48, 0.17);
uniform vec3 meadow_dry : source_color = vec3(0.52, 0.52, 0.24);

varying vec3 world_pos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	// Two photographed grasses at unrelated scales, blended in broad patches, so the meadow neither tiles nor goes flat.
	float patches = noise(p * 0.03) * 0.6 + noise(p * 0.11) * 0.4;
	// Each photo over its own mean brightness (linear), so they blend as detail around 1.
	vec3 g1 = texture(grass_albedo, p / 3.3).rgb / 0.25;
	vec3 g2 = texture(meadow_albedo, vec2(p.y, -p.x) / 5.1 + 0.37).rgb / 0.055;
	vec3 broad = texture(grass_albedo, p / 41.0 + 0.71).rgb;
	vec3 detail = mix(g1, g2, smoothstep(0.35, 0.65, patches));
	// The photos give the detail; the meadow's colour comes from the palette, so distance doesn't turn it brown.
	detail = mix(vec3(dot(detail, vec3(0.3, 0.59, 0.11))), detail, 0.35);
	vec3 base = mix(meadow, meadow_dry, smoothstep(0.55, 0.8, noise(p * 0.006) * 0.7 + noise(p * 0.023) * 0.3));
	vec3 grass = base * clamp(detail, 0.3, 1.8);
	grass *= mix(1.0, dot(broad, vec3(0.3, 0.59, 0.11)) / 0.25, 0.3);
	grass *= mix(0.85, 1.1, noise(p * 0.017));
	vec3 dirt = texture(dirt_albedo, p / 3.0).rgb;
	float verge = UV2.x; // metres from the road's centre, set per vertex
	float bare = smoothstep(8.2, 7.0, verge + (noise(p * 0.8) - 0.5) * 0.8);
	ALBEDO = mix(grass, dirt, bare);
	NORMAL_MAP = mix(texture(grass_normal, p / 4.0).rgb, texture(dirt_normal, p / 3.0).rgb, bare);
	ROUGHNESS = 0.95;
	SPECULAR = 0.3;
}
