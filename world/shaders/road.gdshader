// The road's cross-section (the app's TerrainTiles.across) by uv.x (metres from the centre, signed) and uv.y (metres
// along): asphalt lanes with lines, red cycle lanes, a concrete kerb and a clay-paver footpath, from photographed maps.
shader_type spatial;

uniform sampler2D asphalt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_rough : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pavers_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pavers_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pavers_rough : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 lane_tint : source_color = vec3(0.62, 0.2, 0.14);
uniform vec3 line_color : source_color = vec3(0.86, 0.86, 0.82);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void fragment() {
	float across = abs(UV.x), along = UV.y;
	vec2 a_uv = vec2(UV.x, along) / 3.5;
	// The asphalt never repeats: each stretch samples the photo at its own offset, blended along a noise.
	float k = noise(a_uv * 0.21) * 8.0;
	vec2 off_a = sin(vec2(3.0, 7.0) * floor(k)), off_b = sin(vec2(3.0, 7.0) * (floor(k) + 1.0));
	vec2 dx = dFdx(a_uv), dy = dFdy(a_uv);
	vec3 col_a = textureGrad(asphalt_albedo, a_uv + off_a, dx, dy).rgb;
	vec3 col_b = textureGrad(asphalt_albedo, a_uv + off_b, dx, dy).rgb;
	float blend = smoothstep(0.2, 0.8, fract(k) - 0.1 * dot(col_a - col_b, vec3(1.0)));
	vec3 albedo = mix(col_a, col_b, blend);
	vec3 nmap = mix(textureGrad(asphalt_normal, a_uv + off_a, dx, dy).rgb, textureGrad(asphalt_normal, a_uv + off_b, dx, dy).rgb, blend);
	float rough = mix(textureGrad(asphalt_rough, a_uv + off_a, dx, dy).r, textureGrad(asphalt_rough, a_uv + off_b, dx, dy).r, blend);
	// Resurfaced patches and polished wheel tracks.
	albedo *= mix(0.86, 1.08, noise(vec2(UV.x * 0.4, along * 0.03)));
	float tracks = smoothstep(0.5, 0.0, abs(across - 1.5)) * (0.6 + 0.4 * noise(vec2(along * 0.1, UV.x)));
	albedo *= 1.0 - 0.07 * tracks;
	rough -= 0.08 * tracks;
	float wear = noise(vec2(UV.x, along) * 0.6);

	// Red cycle lanes: the same asphalt, coloured through.
	float lane = smoothstep(3.02, 3.06, across) * smoothstep(4.53, 4.5, across);
	float lum = dot(albedo, vec3(0.3, 0.59, 0.11));
	albedo = mix(albedo, lane_tint * lum * 2.6, lane);

	// Edge lines and a dashed centre line, worn in places.
	float edge = smoothstep(2.84, 2.86, across) * smoothstep(3.0, 2.98, across);
	float centre = smoothstep(0.075, 0.06, across) * step(fract(along / 9.0), 0.4);
	float paint = max(edge, centre) * (0.75 + 0.25 * wear);
	albedo = mix(albedo, line_color * (0.85 + 0.3 * lum), paint);
	rough = mix(rough, 0.55, paint);

	// Kerb: precast concrete in 1 m blocks with dark joints.
	float kerb = step(4.54, across) * step(across, 4.84);
	vec2 k_uv = vec2(along, across) / 1.6;
	float joint = smoothstep(0.48, 0.495, abs(fract(along) - 0.5));
	albedo = mix(albedo, texture(concrete_albedo, k_uv).rgb * (1.0 - 0.6 * joint), kerb);
	nmap = mix(nmap, texture(concrete_normal, k_uv).rgb, kerb);
	rough = mix(rough, 0.8, kerb);

	// Footpath: clay pavers.
	float path = step(4.84, across) * step(across, 6.9);
	vec2 p_uv = vec2(along, across) / 2.2;
	albedo = mix(albedo, texture(pavers_albedo, p_uv).rgb, path);
	nmap = mix(nmap, texture(pavers_normal, p_uv).rgb, path);
	rough = mix(rough, texture(pavers_rough, p_uv).r, path);

	// The bevel down to the verge: packed earth.
	float verge = step(6.9, across);
	albedo = mix(albedo, vec3(0.2, 0.16, 0.11) * (0.8 + 0.4 * wear), verge);
	rough = mix(rough, 0.95, verge);

	ALBEDO = albedo;
	NORMAL_MAP = nmap;
	ROUGHNESS = rough;
	SPECULAR = 0.4;
}
