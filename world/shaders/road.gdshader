// The road by surface, from the app's road mesh: UV.x is metres across from the centre (signed) plus 20 per surface
// (RoadProfile.packedU: 0 asphalt, 1 rough asphalt, 2 cobbles, 3 gravel, 4 bricks, 5 boardwalk); UV.y metres along.
// Paved roads have lanes, red cycle lanes, a concrete kerb and a clay-paver footpath; cobbles, bricks, gravel and the
// boardwalk's planks are photographed, their stones and boards standing out by parallax close to the camera.
shader_type spatial;

uniform sampler2D asphalt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_rough : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pavers_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pavers_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pavers_rough : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_rough : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_height : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D gravel_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_height : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D plank_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plank_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plank_rough : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plank_height : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D brick_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_height : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 lane_tint : source_color = vec3(0.62, 0.2, 0.14);
uniform vec3 line_color : source_color = vec3(0.86, 0.86, 0.82);
// Parallax only this close: beyond it the stones are too small on screen to need it.
uniform float parallax_range = 24.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

// Steps down a height map along the view (in texture units per unit depth) and returns where the ray meets it.
vec2 parallax(sampler2D height, vec2 uv, vec2 view_uv, float depth, float steps, vec2 dx, vec2 dy) {
	vec2 delta = view_uv * depth / steps;
	float layer = 1.0 / steps, current = 0.0;
	float h = 1.0 - textureGrad(height, uv, dx, dy).r;
	vec2 ofs = uv;
	for (int i = 0; i < 20 && current < h; i++) {
		ofs -= delta;
		h = 1.0 - textureGrad(height, ofs, dx, dy).r;
		current += layer;
	}
	vec2 prev = ofs + delta;
	float after = h - current;
	float before = (1.0 - textureGrad(height, prev, dx, dy).r) - current + layer;
	return mix(ofs, prev, clamp(after / (after - before + 1e-5), 0.0, 1.0));
}

void fragment() {
	float surface = floor((UV.x + 10.0) / 20.0);
	float x = UV.x - 20.0 * surface;
	int kind = int(surface + 0.5);
	float across = abs(x), along = UV.y;
	float dist = length(VERTEX);
	// The view in the road's tangent space (UV metres), for parallax, fading out with distance.
	vec3 view_ts = normalize(normalize(-VERTEX) * mat3(TANGENT, -BINORMAL, NORMAL));
	vec2 view_m = view_ts.xy / max(0.3, view_ts.z) * smoothstep(parallax_range, parallax_range * 0.6, dist);
	float steps = mix(6.0, 16.0, 1.0 - abs(view_ts.z));
	bool near = dist < parallax_range;

	vec2 a_uv = vec2(x, along) / 3.5;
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
	albedo *= mix(0.86, 1.08, noise(vec2(x * 0.4, along * 0.03)));
	float tracks = smoothstep(0.5, 0.0, abs(across - 1.5)) * (0.6 + 0.4 * noise(vec2(along * 0.1, x)));
	albedo *= 1.0 - 0.07 * tracks;
	rough -= 0.08 * tracks;
	float wear = noise(vec2(x, along) * 0.6);
	bool paved = kind == 0 || kind == 1 || kind == 4;

	if (kind == 1) {
		// Rough asphalt: a coarse chip seal, dark sunken patches and tar-filled cracks.
		vec2 s_uv = a_uv * 1.7 + 0.3;
		vec3 chips = textureGrad(gravel_albedo, s_uv, dx * 1.7, dy * 1.7).rgb;
		albedo = mix(albedo, albedo * 0.55 + chips * 0.3, 0.6);
		nmap = mix(nmap, textureGrad(gravel_normal, s_uv, dx * 1.7, dy * 1.7).rgb, 0.65);
		vec2 cell = floor(vec2(along / 6.0, (x + 8.0) / 2.2));
		float patch = step(0.6, hash(cell)) * step(0.15, fract(along / 6.0)) * step(fract((x + 8.0) / 2.2), 0.85);
		albedo = mix(albedo, albedo * 0.6, patch);
		float crack = smoothstep(0.025, 0.0, abs(noise(vec2(x, along) * 1.3) - 0.5)) * step(across, 4.4);
		albedo *= 1.0 - 0.6 * crack;
		rough = mix(rough, 0.95, 0.4);
	}

	if (kind == 4 && across < 4.54) {
		// Bricks: clay klinkers across the carriageway, no lane paint.
		vec2 b_uv = vec2(x, along) / 2.0;
		vec2 bdx = dFdx(b_uv), bdy = dFdy(b_uv);
		if (near) b_uv = parallax(brick_height, b_uv, view_m / 2.0, 0.02, steps, bdx, bdy);
		albedo = textureGrad(brick_albedo, b_uv, bdx, bdy).rgb * mix(0.85, 1.05, noise(vec2(x, along) * 0.3));
		nmap = textureGrad(brick_normal, b_uv, bdx, bdy).rgb;
		rough = 0.82 - 0.1 * tracks;
	} else if (paved) {
		// Red cycle lanes: the same asphalt, coloured through.
		float lane = smoothstep(3.02, 3.06, across) * smoothstep(4.53, 4.5, across);
		float lum = dot(albedo, vec3(0.3, 0.59, 0.11));
		albedo = mix(albedo, lane_tint * lum * 2.6, lane);
		// Edge lines and a dashed centre line, worn in places.
		float edge = smoothstep(2.84, 2.86, across) * smoothstep(3.0, 2.98, across);
		float centre = smoothstep(0.075, 0.06, across) * step(fract(along / 9.0), 0.4);
		float paint = max(edge, centre) * (0.75 + 0.25 * wear) * (kind == 1 ? 0.6 : 1.0);
		albedo = mix(albedo, line_color * (0.85 + 0.3 * lum), paint);
		rough = mix(rough, 0.55, paint);
	}

	if (kind == 2 && across < 4.54) {
		// Cobbles: granite setts, dirt in the joints, darker and mossy toward the gutters.
		vec2 c_uv = vec2(x, along) / 2.4;
		vec2 cdx = dFdx(c_uv), cdy = dFdy(c_uv);
		if (near) c_uv = parallax(cobble_height, c_uv, view_m / 2.4, 0.035, steps, cdx, cdy);
		albedo = textureGrad(cobble_albedo, c_uv, cdx, cdy).rgb * mix(0.82, 1.08, noise(vec2(x, along) * 0.25));
		nmap = textureGrad(cobble_normal, c_uv, cdx, cdy).rgb;
		rough = textureGrad(cobble_rough, c_uv, cdx, cdy).r - 0.12 * tracks;
		float gutter = smoothstep(3.9, 4.35, across);
		albedo = mix(albedo, albedo * vec3(0.55, 0.55, 0.42), gutter * 0.7);
	}

	if (kind == 3) {
		// Gravel: a dusty lane, two packed wheel tracks, loose stones and grass between and beside them.
		vec2 g_uv = vec2(x, along) / 2.0;
		vec2 gdx = dFdx(g_uv), gdy = dFdy(g_uv);
		if (near) g_uv = parallax(gravel_height, g_uv, view_m / 2.0, 0.03, steps, gdx, gdy);
		vec3 g = textureGrad(gravel_albedo, g_uv, gdx, gdy).rgb;
		vec3 g2 = textureGrad(gravel_albedo, vec2(along, -x) / 3.1 + 0.37, gdx * 1.5, gdy * 1.5).rgb;
		albedo = mix(g, g2, smoothstep(0.35, 0.65, noise(vec2(x, along) * 0.15))) * mix(0.8, 1.0, noise(vec2(x, along) * 0.4));
		// Pale limestone dust over the trail's brown photo.
		albedo = mix(albedo, vec3(dot(albedo, vec3(0.3, 0.59, 0.11))) * vec3(1.08, 1.02, 0.9) * 1.25, 0.55);
		nmap = textureGrad(gravel_normal, g_uv, gdx, gdy).rgb;
		float ruts = max(smoothstep(0.4, 0.0, abs(across - 1.4)), smoothstep(0.45, 0.0, abs(across - 3.6)));
		albedo = mix(albedo, albedo * 0.85 + 0.03, ruts * 0.6);
		nmap = mix(nmap, vec3(0.5, 0.5, 1.0), ruts * 0.45);
		rough = 0.93 - 0.08 * ruts;
		// Tufts of grass at the crown and creeping in from the shoulders, broken up by the photo's own stones.
		vec3 grass = vec3(0.16, 0.2, 0.07) * (0.6 + 0.8 * noise(vec2(x, along) * 2.3)) * (0.7 + 0.6 * g.g / max(0.05, dot(g, vec3(0.33))));
		float tufts = smoothstep(0.5, 0.75, noise(vec2(x * 3.0, along * 0.5)) + noise(vec2(x, along) * 7.0) * 0.3);
		float crown = smoothstep(0.5, 0.0, abs(across - 2.5)) * tufts;
		float shoulder = smoothstep(4.3, 5.1, across + (noise(vec2(along * 0.3, x)) - 0.5) * 0.9) * (0.6 + 0.4 * tufts);
		albedo = mix(albedo, grass, max(crown * 0.3, shoulder));
	}

	if (kind == 5) {
		// The boardwalk: weathered planks laid across the deck, a dark edge beam, the marsh below.
		vec2 p_uv = vec2(along, x) / 2.0;
		vec2 pdx = dFdx(p_uv), pdy = dFdy(p_uv);
		if (near) p_uv = parallax(plank_height, p_uv, view_m.yx / 2.0, 0.015, steps, pdx, pdy);
		vec3 wood = textureGrad(plank_albedo, p_uv, pdx, pdy).rgb;
		vec3 n = textureGrad(plank_normal, p_uv, pdx, pdy).rgb;
		albedo = wood * mix(0.85, 1.05, noise(vec2(along * 0.5, 1.0)));
		// The photo's boards are laid along U; across the deck its normal's x and y swap.
		nmap = vec3(n.g, n.r, n.b);
		rough = textureGrad(plank_rough, p_uv, pdx, pdy).r;
		float beam = smoothstep(4.46, 4.5, across);
		albedo = mix(albedo, wood * 0.45, beam);
		float marsh = smoothstep(4.72, 4.85, across);
		albedo = mix(albedo, vec3(0.13, 0.12, 0.08) * (0.7 + 0.5 * wear), marsh);
		rough = mix(rough, 0.6, marsh);
	}

	if (paved || kind == 2) {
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
	}

	ALBEDO = albedo;
	NORMAL_MAP = nmap;
	ROUGHNESS = rough;
	SPECULAR = 0.4;
}
