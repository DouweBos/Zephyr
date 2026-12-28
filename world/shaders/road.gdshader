// The road by surface, from the app's road mesh: UV.x is metres across from the centre (signed) plus 20 per surface
// (RoadProfile.packedU: 0 asphalt, 1 rough asphalt, 2 cobbles, 3 gravel, 4 bricks, 5 boardwalk) and 160 per road class
// (ZephyrKit's RoadClass: 0 boulevard, 1 country road, 2 lane, 3 pass, 4 coast road, 5 dyke); UV.y metres along.
// Gravel tracks and the boardwalk are always narrow.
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
uniform sampler2D stones_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stones_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plank_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plank_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plank_rough : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plank_height : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D brick_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_height : hint_default_white, filter_linear_mipmap, repeat_enable;
// The terrain's bare earth by the road (terrain.gdshader's dirt at world xz / 3), which a shoulder's outer edge
// becomes so the two meet without a seam.
uniform sampler2D verge_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D verge_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 lane_tint : source_color = vec3(0.62, 0.2, 0.14);
uniform vec3 line_color : source_color = vec3(0.86, 0.86, 0.82);
// Parallax only this close: beyond it the stones are too small on screen to need it.
uniform float parallax_range = 24.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

#include "res://shaders/weather.gdshaderinc"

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
	int cls = int(floor((surface + 0.5) / 8.0));
	bool lane_road = cls != 0;
	int kind = int(mod(surface, 8.0) + 0.5);
	float hw = cls == 0 ? 4.6 : cls == 1 ? 3.0 : cls == 2 ? 2.1 : cls == 3 ? 2.9 : cls == 4 ? 3.3 : 1.9;
	// Kerbs and footpaths: the boulevard's, and a village street's paving on a country road.
	bool kerbed = cls == 0 ? (kind != 3 && kind != 5) : (cls == 1 && (kind == 2 || kind == 4));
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

	if (kind == 4 && across < hw - 0.06) {
		// Bricks: clay klinkers across the carriageway, no lane paint.
		vec2 b_uv = vec2(x, along) / 2.0;
		vec2 bdx = dFdx(b_uv), bdy = dFdy(b_uv);
		if (near) b_uv = parallax(brick_height, b_uv, view_m / 2.0, 0.02, steps, bdx, bdy);
		albedo = textureGrad(brick_albedo, b_uv, bdx, bdy).rgb * mix(0.85, 1.05, noise(vec2(x, along) * 0.3));
		nmap = textureGrad(brick_normal, b_uv, bdx, bdy).rgb;
		rough = 0.82 - 0.1 * tracks;
	} else if (paved && lane_road) {
		// Country roads keep a faded broken centre line; passes and coast roads a brighter one with solid edge lines;
		// lanes and dykes none. The tarmac frays into a stony shoulder, dusty earth and grit with tufts of dry grass,
		// so it sits on meadow, scree and limestone alike.
		float lined = cls == 3 || cls == 4 ? 1.0 : 0.0;
		float centre = smoothstep(0.07, 0.055, across) * step(fract(along / (cls == 1 ? 6.0 : 9.0)), cls == 1 ? 0.3 : 0.45)
			* (cls == 1 ? 0.25 + 0.3 * wear : lined * (0.6 + 0.3 * wear));
		float edge = lined * smoothstep(hw - 0.32, hw - 0.3, across) * smoothstep(hw - 0.18, hw - 0.2, across) * (0.65 + 0.3 * wear);
		albedo = mix(albedo, line_color, max(centre, edge));
		rough = mix(rough, 0.55, max(centre, edge));
		// A broken tarmac edge: bitten back in places, chipped finely along it, but a crisp line, not a blur.
		float bite = (noise(vec2(along * 0.7, x * 2.0)) - 0.5) * 0.35 + (noise(vec2(along * 5.0, x * 9.0)) - 0.5) * 0.12;
		float fray = smoothstep(hw - 0.03, hw + 0.03, across + bite);
		float tufts = smoothstep(0.62, 0.8, noise(vec2(x, along) * 0.9)) * smoothstep(hw + 0.4, hw + 1.2, across);
		// Lanes and dykes run between grass; a pass's shoulder is grey scree.
		float green = cls == 2 || cls == 5 ? 1.0 : 0.0;
		tufts = max(tufts, green * smoothstep(hw + 0.1, hw + 0.6, across));
		// Passes and coast roads: a shoulder of photographed gravel, dulled to the road's dust.
		vec2 g_uv = vec2(x, along) / 2.2 + 0.17;
		vec3 chips = textureGrad(gravel_albedo, g_uv, dFdx(g_uv), dFdy(g_uv)).rgb;
		// Grit the tarmac has shed: photographed stones, dulled to the road's grey dust.
		vec3 grit = mix(vec3(dot(chips, vec3(0.3, 0.5, 0.2))), chips, 0.35) * vec3(0.4, 0.39, 0.37) * (0.8 + 0.3 * noise(vec2(x, along) * 1.5));
		// Past the gravel (a pass's or coast road's) or straight off a lane's tarmac, the shoulder turns into the
		// terrain's own earth, so where the ground rises through it there's no line; dry tufts grow in it.
		float earth_from = cls == 3 || cls == 4 ? hw + 0.9 : hw + 0.15;
		float earth = smoothstep(earth_from, earth_from + 0.9, across + (noise(vec2(along * 0.5, x * 1.3)) - 0.5) * 0.7);
		vec2 e_uv = world_pos.xz / 3.0;
		vec3 verge = mix(grit, textureGrad(verge_albedo, e_uv, dFdx(e_uv), dFdy(e_uv)).rgb * 0.45, earth);
		verge = mix(verge, vec3(0.07, 0.08, 0.035) * (0.7 + 0.6 * wear), tufts * (0.35 + 0.3 * green));
		albedo = mix(albedo, verge, fray);
		vec3 shoulder_n = mix(textureGrad(gravel_normal, g_uv, dFdx(g_uv), dFdy(g_uv)).rgb, vec3(0.5, 0.5, 1.0), green);
		nmap = mix(nmap, mix(shoulder_n, textureGrad(verge_normal, e_uv, dFdx(e_uv), dFdy(e_uv)).rgb, earth), fray);
		rough = mix(rough, 0.95, fray);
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

	if (kind == 2 && across < hw - 0.06) {
		// Cobbles: granite setts, dirt in the joints, darker and mossy toward the gutters.
		vec2 c_uv = vec2(x, along) / 2.4;
		vec2 cdx = dFdx(c_uv), cdy = dFdy(c_uv);
		if (near) c_uv = parallax(cobble_height, c_uv, view_m / 2.4, 0.035, steps, cdx, cdy);
		albedo = textureGrad(cobble_albedo, c_uv, cdx, cdy).rgb * mix(0.82, 1.08, noise(vec2(x, along) * 0.25));
		nmap = textureGrad(cobble_normal, c_uv, cdx, cdy).rgb;
		rough = textureGrad(cobble_rough, c_uv, cdx, cdy).r - 0.12 * tracks;
		float gutter = smoothstep(hw - 0.7, hw - 0.25, across);
		albedo = mix(albedo, albedo * vec3(0.55, 0.55, 0.42), gutter * 0.7);
	}

	if (kind == 3) {
		// Gravel: a compacted track 4.2 m wide, never repeating, two smoother wheel tracks pressed into it, loose stones
		// thrown up along the crown and the edges, fraying into grass past them.
		vec2 g_uv = vec2(x, along) / 2.6;
		vec2 gdx = dFdx(g_uv), gdy = dFdy(g_uv);
		if (near) g_uv = parallax(gravel_height, g_uv, view_m / 2.6, 0.025, steps, gdx, gdy);
		vec3 ga = textureGrad(gravel_albedo, g_uv + off_a, gdx, gdy).rgb;
		vec3 gb = textureGrad(gravel_albedo, g_uv + off_b, gdx, gdy).rgb;
		float gblend = smoothstep(0.2, 0.8, fract(k) - 0.1 * dot(ga - gb, vec3(1.0)));
		albedo = mix(ga, gb, gblend) * mix(0.78, 0.96, noise(vec2(x, along) * 0.35));
		nmap = mix(textureGrad(gravel_normal, g_uv + off_a, gdx, gdy).rgb, textureGrad(gravel_normal, g_uv + off_b, gdx, gdy).rgb, gblend);
		// Wheel tracks: packed smooth and a shade darker, streaked along by tyres.
		float wobble = (noise(vec2(along * 0.15, 2.0)) - 0.5) * 0.25;
		float ruts = smoothstep(0.32, 0.08, abs(abs(x + wobble) - 0.8));
		float streaks = 0.92 + 0.08 * noise(vec2(x * 18.0, along * 0.4));
		albedo = mix(albedo, albedo * 0.84 * streaks, ruts * 0.8);
		nmap = mix(nmap, vec3(0.5, 0.5, 1.0), ruts * 0.6);
		rough = 0.92 - 0.1 * ruts;
		// Loose stones where wheels don't run: the crown and the edges, in drifts.
		float edge = across + (noise(vec2(along * 0.3, x)) - 0.5) * 0.6;
		float drift = smoothstep(0.35, 0.7, noise(vec2(x * 1.5, along * 0.35)) + noise(vec2(x, along) * 6.0) * 0.35);
		float loose = max(smoothstep(0.4, 0.15, across) * 0.7, smoothstep(1.35, 1.9, edge)) * (1.0 - ruts) * mix(0.55, 1.0, drift);
		vec2 s_uv = vec2(x, along) / 1.4;
		vec3 stones = textureGrad(stones_albedo, s_uv, dFdx(s_uv), dFdy(s_uv)).rgb * vec3(0.6, 0.56, 0.49);
		albedo = mix(albedo, stones, loose);
		nmap = mix(nmap, textureGrad(stones_normal, s_uv, dFdx(s_uv), dFdy(s_uv)).rgb, loose);
		rough = mix(rough, 0.96, loose);
		// The verge: dusty earth with tufts of grass, as the ground beside the track.
		vec3 grass = mix(vec3(0.05, 0.065, 0.025), vec3(0.085, 0.1, 0.04), noise(vec2(x, along) * 2.3));
		float tufts = smoothstep(0.45, 0.75, noise(vec2(x, along) * 1.7) * 0.7 + noise(vec2(x, along) * 9.0) * 0.3);
		vec3 verge = mix(mix(ga, gb, gblend) * vec3(0.72, 0.66, 0.56), grass, tufts * 0.75);
		float shoulder = smoothstep(2.15, 2.7, edge);
		albedo = mix(albedo, verge, shoulder);
		nmap = mix(nmap, vec3(0.5, 0.5, 1.0), shoulder * tufts * 0.6);
		rough = mix(rough, 0.97, shoulder);
	}

	if (kind == 5) {
		// The boardwalk: weathered planks across a narrow deck, a dark edge beam, marsh water below it.
		vec2 p_uv = vec2(along, x) / 2.0;
		vec2 pdx = dFdx(p_uv), pdy = dFdy(p_uv);
		if (near) p_uv = parallax(plank_height, p_uv, view_m.yx / 2.0, 0.015, steps, pdx, pdy);
		vec3 wood = textureGrad(plank_albedo, p_uv, pdx, pdy).rgb;
		vec3 n = textureGrad(plank_normal, p_uv, pdx, pdy).rgb;
		albedo = wood * mix(0.85, 1.05, noise(vec2(along * 0.5, 1.0)));
		// The photo's boards are laid along U; across the deck its normal's x and y swap.
		nmap = vec3(n.g, n.r, n.b);
		rough = textureGrad(plank_rough, p_uv, pdx, pdy).r;
		float beam = smoothstep(2.12, 2.16, across);
		albedo = mix(albedo, wood * 0.4, beam);
		// Still, dark water with a sheen of sky, duckweed drifting in it, rising to mud and reeds at the edge.
		float water = smoothstep(2.31, 2.36, across);
		vec2 wp = vec2(x, along);
		vec3 pond = vec3(0.035, 0.05, 0.04) * (0.8 + 0.4 * noise(wp * 0.3));
		float weed = smoothstep(0.55, 0.75, noise(wp * 0.9) * 0.7 + noise(wp * 4.0) * 0.3);
		pond = mix(pond, vec3(0.16, 0.22, 0.06), weed * 0.8);
		float mud = smoothstep(4.8, 5.9, across + (noise(vec2(along * 0.4, 7.0)) - 0.5) * 1.2);
		vec3 bank = mix(vec3(0.12, 0.1, 0.06), vec3(0.17, 0.2, 0.08), smoothstep(5.8, 6.5, across)) * (0.7 + 0.5 * wear);
		pond = mix(pond, bank, mud);
		albedo = mix(albedo, pond, water);
		vec2 ripple = vec2(noise(wp * 2.0 + TIME * 0.15), noise(wp * 2.0 - TIME * 0.12)) - 0.5;
		nmap = mix(nmap, normalize(vec3(ripple * 0.15, 1.0)) * 0.5 + 0.5, water);
		rough = mix(rough, mix(0.08 + 0.6 * weed, 0.9, mud), water);
	}

	if (lane_road && !kerbed && (kind == 2 || kind == 4)) {
		// Setts on a lane out of town give way to the grass verge.
		float fray = smoothstep(hw - 0.1, hw + 0.2, across + (noise(vec2(along * 0.7, x * 2.0)) - 0.5) * 0.3);
		vec3 grass = vec3(0.2, 0.22, 0.11) * (0.7 + 0.6 * wear);
		albedo = mix(albedo, grass, fray);
		nmap = mix(nmap, vec3(0.5, 0.5, 1.0), fray * 0.6);
		rough = mix(rough, 0.95, fray);
	}

	if (kerbed) {
		// Kerb: precast concrete in 1 m blocks with dark joints.
		float kerb = step(hw - 0.06, across) * step(across, hw + 0.24);
		vec2 k_uv = vec2(along, across) / 1.6;
		float joint = smoothstep(0.48, 0.495, abs(fract(along) - 0.5));
		albedo = mix(albedo, texture(concrete_albedo, k_uv).rgb * (1.0 - 0.6 * joint), kerb);
		nmap = mix(nmap, texture(concrete_normal, k_uv).rgb, kerb);
		rough = mix(rough, 0.8, kerb);
		// Footpath: clay pavers.
		float path_end = lane_road ? 4.4 : 6.9;
		float path = step(hw + 0.24, across) * step(across, path_end);
		vec2 p_uv = vec2(along, across) / 2.2;
		albedo = mix(albedo, texture(pavers_albedo, p_uv).rgb, path);
		nmap = mix(nmap, texture(pavers_normal, p_uv).rgb, path);
		rough = mix(rough, texture(pavers_rough, p_uv).r, path);
		// The bevel down to the verge: packed earth.
		float verge = step(path_end, across);
		albedo = mix(albedo, vec3(0.2, 0.16, 0.11) * (0.8 + 0.4 * wear), verge);
		rough = mix(rough, 0.95, verge);
	}

	wet_ground(vec2(x, along), kind == 3 ? 0.55 : 0.0, TIME, albedo, rough, nmap);
	ALBEDO = albedo;
	NORMAL_MAP = nmap;
	ROUGHNESS = rough;
	SPECULAR = 0.4;
}
