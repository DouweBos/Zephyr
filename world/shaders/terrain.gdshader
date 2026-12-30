// The island's ground: its zones, parcels and regions painted in each region's palette with soft low-frequency noise
// instead of photographs, so nothing shimmers; photographed normals only up close and faint. Same packed inputs: UV.x
// metres to the road (under 100) with the forest share in ninths above it; UV.y how much is polder, or on a climb
// island -(1 + rock ninths + 10 x snow ninths + alpine share).
shader_type spatial;

uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// Downs and polder meadow.
uniform vec3 meadow : source_color = vec3(0.4, 0.55, 0.17);
uniform vec3 meadow_light : source_color = vec3(0.5, 0.62, 0.21);
uniform vec3 meadow_dry : source_color = vec3(0.66, 0.68, 0.3);
uniform vec3 sward : source_color = vec3(0.33, 0.5, 0.15);
uniform vec3 clover : source_color = vec3(0.3, 0.52, 0.2);
uniform vec3 crop : source_color = vec3(0.83, 0.7, 0.33);
uniform vec3 potato : source_color = vec3(0.3, 0.48, 0.15);
uniform vec3 hay : source_color = vec3(0.6, 0.68, 0.27);
uniform vec3 soil : source_color = vec3(0.45, 0.34, 0.23);
uniform vec3 woods : source_color = vec3(0.2, 0.32, 0.12);
// Dunes, saltmarsh, heath (the Ridgeway) and vineyards.
uniform vec3 sand : source_color = vec3(0.89, 0.82, 0.63);
uniform vec3 marram : source_color = vec3(0.62, 0.68, 0.43);
uniform vec3 peat : source_color = vec3(0.3, 0.26, 0.18);
uniform vec3 reed : source_color = vec3(0.56, 0.6, 0.28);
uniform vec3 heather : source_color = vec3(0.42, 0.37, 0.3);
uniform vec3 ling_flower : source_color = vec3(0.56, 0.42, 0.52);
uniform vec3 bracken : source_color = vec3(0.63, 0.44, 0.22);
uniform vec3 vine_soil : source_color = vec3(0.66, 0.51, 0.35);
// The massif and climb islands.
uniform vec3 alpine : source_color = vec3(0.54, 0.65, 0.29);
uniform vec3 rock_grey : source_color = vec3(0.6, 0.59, 0.55);
uniform vec3 limestone : source_color = vec3(0.66, 0.64, 0.6);
uniform vec3 snow_white : source_color = vec3(0.95, 0.96, 0.98);
uniform vec3 dirt : source_color = vec3(0.47, 0.38, 0.27);
// The kept verge along every road, as road.gdshader paints the strip it carries.
uniform vec3 verge_green : source_color = vec3(0.36, 0.48, 0.16);
uniform vec3 ditch_water : source_color = vec3(0.1, 0.22, 0.21);
const vec2 PASTURE_GATE = vec2(5.0, 10.8);
const vec2 PASTURE_TROUGH = vec2(52.0, 14.0);
uniform sampler2D land_cover : hint_default_black, filter_linear, repeat_disable;
uniform vec4 land_cover_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform sampler2D lakeshore : hint_default_black, filter_linear, repeat_disable;
uniform int debug_view = 0;

varying vec3 world_pos;
varying vec3 world_normal;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) { return noise(p) * 0.5 + noise(p * 2.03 + 7.1) * 0.3 + noise(p * 4.1 + 3.3) * 0.2; }
float luma(vec3 c) { return dot(c, vec3(0.3, 0.59, 0.11)); }
#include "res://shaders/weather.gdshaderinc"
uniform sampler2D turf_detail : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
vec3 turf_texture(vec2 p) {
	vec3 t = vec3(texture(turf_detail, p / 2.2 + 0.71).r, texture(turf_detail, p / 6.0).r, texture(turf_detail, p / 23.0 + 0.37).r);
	return smoothstep(vec3(0.28), vec3(0.72), t);
}
#include "res://shaders/stylized_paint.gdshaderinc"
#define STYLIZED_GROUND
#include "res://shaders/stylized_light.gdshaderinc"

// How much of a pattern `freq` cycles per metre to keep: none once a pixel covers more than half a cycle.
float keep(vec2 p, float freq) { return 1.0 - smoothstep(0.2, 0.5, length(fwidth(p)) * freq); }

float parcel_pick(vec2 cell) {
	uint h = uint(int(cell.x)) * 73856093u ^ uint(int(cell.y)) * 19349663u;
	h ^= h >> 13u;
	h *= 1274126177u;
	h ^= h >> 16u;
	return float(h & 65535u) / 65535.0;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	float level_ground = smoothstep(0.5, 0.8, abs(NORMAL.y));
	vec3 across = cross(vec3(0, 1, 0), NORMAL);
	TANGENT = normalize(mix(across, vec3(1, 0, 0) - NORMAL * NORMAL.x, level_ground) + vec3(1e-4, 0, 0));
	BINORMAL = normalize(mix(cross(NORMAL, TANGENT), vec3(0, 0, 1) - NORMAL * NORMAL.z, level_ground) + vec3(0, 0, 1e-4));
}

void fragment() {
	vec2 p = world_pos.xz;
	vec3 face_n = normalize(cross(dFdy(world_pos), dFdx(world_pos)));
	face_n *= sign(face_n.y + 1e-4);
	float slope = max(1.0 - world_normal.y, 1.0 - face_n.y);
	float broad = fbm(p * 0.0035), mid = fbm(p * 0.035), fine = noise(p * 0.9);
	float dist = length(VERTEX);
	// Photographed bumps fade in only within a few metres, and faint.
	float close = (1.0 - smoothstep(10.0, 40.0, dist)) * 0.4;
	vec3 flat_n = vec3(0.5, 0.5, 1.0);
	// Soft mottling at clump scale, gone before it could alias.
	float clumps = mix(0.5, noise(p * 0.45), keep(p, 0.45));

	// Meadow: broad drifts of fresh and sun-dried green.
	float drift = fbm(p * 0.004) * 0.6 + fbm(p * 0.021 + 3.0) * 0.4;
	vec3 base = mix(meadow, meadow_light, smoothstep(0.35, 0.7, drift));
	base = mix(base, meadow_dry, smoothstep(0.6, 0.82, fbm(p * 0.012 + 9.0)) * 0.55);
	base *= 0.93 + 0.1 * noise(p * 0.08) + 0.06 * (clumps - 0.5);

	bool island = UV.y < 0.0;
	float packed = -UV.y - 1.0;
	float island_rock = island ? mod(floor(packed + 0.001), 10.0) / 9.0 : 0.0;
	float island_snow = island ? floor(floor(packed + 0.001) / 10.0) / 9.0 : 0.0;
	float island_alpine = island ? fract(packed + 0.001) : 0.0;
	float cliff = island ? smoothstep(0.4, 0.6, 1.0 - face_n.y) : 0.0;
	island_rock = mix(island_rock, 0.6, cliff);
	island_alpine *= 1.0 - cliff;
	float tundra = island ? step(0.05, island_rock) * (1.0 - smoothstep(0.88, 0.98, island_rock)) * smoothstep(0.85, 0.98, island_alpine) : 0.0;

	// Polders: each parcel one clean colour, its rows soft and only where they can't shimmer.
	float polder = smoothstep(0.05, 0.6, UV.y);
	vec2 parcel = vec2(p.x / 70.0, p.y / 210.0);
	float pick = parcel_pick(floor(parcel));
	float furrow = mix(0.5, 0.5 + 0.5 * sin(p.x * 8.4), keep(p, 1.34));
	vec3 potatoes = mix(soil, potato, mix(0.65, smoothstep(0.3, 0.7, furrow), keep(p, 1.34)));
	vec3 plough = soil * mix(0.85, 1.05, furrow);
	// Hay: mown in stripes twelve metres wide, a shade apart, and on some parcels raked into windrows of drying grass.
	float stripe = smoothstep(0.46, 0.54, abs(fract(p.x / 12.0) - 0.5) * 2.0);
	vec3 mown = hay * mix(0.88, 1.08, mix(0.5, stripe, keep(p, 0.083)));
	float windrow = 1.0 - smoothstep(0.2, 0.55, abs(fract(p.x / 6.0) - 0.5) * 6.0);
	mown = mix(mown, meadow_dry * vec3(1.12, 1.06, 0.9), windrow * 0.75 * keep(p, 0.5) * step(0.87, pick));
	vec3 field = pick < 0.15 ? crop : (pick < 0.27 ? potatoes : (pick < 0.35 ? plough : (pick < 0.75 ? sward : mown)));
	field *= 0.94 + 0.08 * noise(p * 0.05 + pick * 9.0);
	vec2 edge = abs(fract(parcel) - 0.5) * vec2(70.0, 210.0);
	field = mix(field, meadow * 0.85, smoothstep(33.5, 34.5, edge.x));
	base = mix(base, field, polder);
	float pasture = polder * step(0.35, pick) * step(pick, 0.75);
	vec3 color = base;
	vec3 nmap = mix(flat_n, texture(grass_normal, p / 4.0).rgb, close);

	vec2 lc_uv = (vec2(p.x, -p.y) - land_cover_rect.xy + (vec2(mid, fbm(p * 0.035 + 5.0)) - 0.5) * 70.0) / land_cover_rect.zw;
	// Pastures and the open lakeshore: a deeper grazed green, clover in soft drifts, mud at the gate and trough.
	vec3 grazed = sward * (0.95 + 0.08 * noise(p * 0.05));
	grazed = mix(grazed, clover, smoothstep(0.55, 0.72, noise(p * 0.3) * 0.7 + noise(p * 1.7) * 0.3 * keep(p, 1.7)) * 0.6);
	// Rush tussocks the cattle leave, dark clumps a couple of metres across.
	grazed = mix(grazed, sward * vec3(0.6, 0.66, 0.58), smoothstep(0.7, 0.82, noise(p * 0.45 + 2.0)) * 0.75 * keep(p, 0.45));
	vec2 corner = p - floor(parcel) * vec2(70.0, 210.0);
	float fray = (noise(p * 0.6) - 0.5) * 2.5;
	float worn = max(smoothstep(6.5, 3.0, length(corner - PASTURE_GATE) + fray), smoothstep(5.5, 2.5, length(corner - PASTURE_TROUGH) + fray));
	grazed = mix(grazed, soil * 0.85, worn * 0.9 * pasture);
	float shore = island ? 0.0 : smoothstep(0.2, 0.7, texture(lakeshore, lc_uv).r);
	color = mix(color, grazed, max(pasture, shore));

	vec4 lc = island ? vec4(0.0) : texture(land_cover, lc_uv);
	float dunes = smoothstep(0.25, 0.65, lc.r), marsh = smoothstep(0.25, 0.65, lc.g);
	float heath = smoothstep(0.25, 0.65, lc.b), vines = smoothstep(0.3, 0.7, lc.a);
	vec3 dune = mix(sand * (0.96 + 0.06 * noise(p * 0.07)), marram, smoothstep(0.45, 0.7, mid + fine * 0.1 * keep(p, 0.9)) * 0.75);
	vec3 fen = mix(peat, reed, smoothstep(0.35, 0.7, fbm(p * 0.02))) * (0.94 + 0.1 * noise(p * 0.1));
	vec3 moor = mix(heather, ling_flower, smoothstep(0.5, 0.8, fbm(p * 0.05 + 7.0)) * 0.6);
	moor = mix(moor, bracken, smoothstep(0.45, 0.72, fbm(p * 0.03 + 2.0)));
	moor *= 0.9 + 0.14 * clumps;
	moor = mix(moor, woods, smoothstep(0.72, 0.8, noise(p * 0.2)) * 0.8);
	vec3 vineyard = mix(vine_soil, meadow, smoothstep(0.55, 0.8, noise(p * 0.35)) * 0.45);
	vec2 fall = abs(world_normal.xz);
	float alley = abs(mod(fall.y >= fall.x ? p.y : p.x, 2.5) - 1.25);
	float rows = smoothstep(0.01, 0.04, max(fall.x, fall.y)) * vines * keep(p, 0.4);
	vineyard = mix(vineyard, vineyard * 0.8, smoothstep(0.55, 0.3, alley) * rows);
	vineyard = mix(vineyard, meadow * 0.95, smoothstep(0.65, 0.95, alley) * rows);
	color = mix(color, dune, dunes);
	color = mix(color, fen, marsh);
	color = mix(color, moor, heath);
	color = mix(color, vineyard, vines);
	nmap = mix(nmap, mix(flat_n, texture(sand_normal, p / 4.0).rgb, close), dunes);
	float region = max(max(dunes, marsh), max(heath, vines));

	// Far off, broad swathes of light and shade, as fields read from a distance, and on open grass dark masses of scrub
	// a few tens of metres across, painted in where the ground cover's own shrubs have long stopped.
	float far = smoothstep(60.0, 400.0, dist);
	float swathes = fbm(p * 0.011) * 0.6 + fbm(p * 0.047 + 3.1) * 0.4;
	color = mix(color, color * mix(0.74, 1.12, smoothstep(0.25, 0.75, swathes)), far * (1.0 - max(polder, region) * 0.5));
	float open_grass = (1.0 - polder) * (1.0 - region) * (1.0 - floor(UV.x / 100.0) / 9.0) * smoothstep(70.0, 200.0, dist);
	if (open_grass > 0.0) {
		float masses = smoothstep(0.6, 0.68, fbm(p * 0.04 + 8.3) * 0.8 + noise(p * 0.21) * 0.2);
		color = mix(color, color * vec3(0.6, 0.68, 0.58), masses * open_grass * 0.85);
	}

	float forest = floor(UV.x / 100.0) / 9.0;
	color = mix(color, woods * (0.9 + 0.2 * noise(p * 0.06)), forest * 0.85);

	float alp = island ? smoothstep(0.0, 1.0, island_alpine + (mid - 0.5) * 0.3)
		: smoothstep(950.0, 1250.0, world_pos.y + (mid - 0.5) * 160.0);
	vec3 turf = alpine * (0.9 + 0.16 * noise(p * 0.06)) * (0.94 + 0.1 * clumps);
	turf = mix(turf, vec3(luma(turf)) * vec3(1.02, 1.03, 0.9), tundra * 0.5);
	color = mix(color, turf, clamp(alp + smoothstep(0.2, 0.34, slope) * 0.6, 0.0, 1.0));
	float scree = island ? 0.0 : smoothstep(800.0, 880.0, world_pos.y) * smoothstep(1300.0, 1220.0, world_pos.y)
		* smoothstep(0.5, 0.62, fbm(vec2(p.x * 0.012, world_pos.y * 0.03)) + fine * 0.08) * (1.0 - forest);
	// Rock: a flat grey in soft bands along its strata, broad light and dark drifts across a face.
	vec3 rock = rock_grey * (0.78 + 0.34 * fbm(vec2(world_pos.y * 0.25, (world_pos.x + world_pos.z) * 0.02)));
	rock *= 0.86 + 0.24 * fbm(p * 0.0045 + 11.0);
	rock = mix(rock, limestone * (0.9 + 0.12 * fbm(p * 0.02)), smoothstep(0.88, 0.98, island_rock) * 0.85);
	rock = mix(rock, rock_grey * 1.25, tundra * 0.7);
	// Broken stone a stride to a hand across, lit tops and darker gaps, so a limestone slope never reads as snow.
	float stones = noise(p * 1.8 + 4.1) * 0.6 + noise(p * 5.3) * 0.4 * keep(p, 5.3);
	rock *= mix(1.0, mix(0.72, 1.1, smoothstep(0.25, 0.7, stones)), keep(p, 1.8) * 0.8 + 0.2);
	float patch = clamp((fbm(p * 0.07 + 3.7) - 0.5) * 2.8 + 0.5 + (fine - 0.5) * 0.12, 0.0, 1.0);
	float stony = island_rock > 0.97 ? 1.0 : smoothstep(0.97 - island_rock, 1.03 - island_rock, patch);
	// A roadside bank's close wall stays turf up to about 63 degrees; elsewhere ground that steep breaks into rock.
	float bank_turf = island ? 0.0 : smoothstep(18.0, 14.0, mod(UV.x, 100.0)) * 0.19;
	float rockiness = clamp(smoothstep(0.36 + bank_turf, 0.43 + bank_turf, slope + (mid - 0.5) * 0.18 + (fine - 0.5) * 0.1)
		+ alp * smoothstep(0.15, 0.3, slope) + stony * (0.8 + 0.2 * smoothstep(0.3, 0.6, mid + fine * 0.4)), 0.0, 1.0);
	float sea_cliff = island ? 0.0 : texture(lakeshore, lc_uv).g;
	rockiness = max(rockiness, sea_cliff * smoothstep(0.07, 0.15, slope + (mid - 0.5) * 0.08 + (fine - 0.5) * 0.06));
	color = mix(color, rock, rockiness);
	color = mix(color, rock_grey * 1.3, scree * (1.0 - rockiness));
	vec3 an = abs(face_n);
	vec2 rock_uv = an.y > 0.75 ? p : (an.x > an.z ? world_pos.zy : world_pos.xy);
	nmap = mix(nmap, mix(flat_n, texture(rock_normal, rock_uv / 8.0).rgb, max(close, 0.25)), rockiness);

	float snow = island ? smoothstep(0.42, 0.5, island_snow + (fine - 0.5) * 0.12) * smoothstep(0.5, 0.38, 1.0 - face_n.y)
		: smoothstep(1280.0, 1380.0, world_pos.y + (broad - 0.5) * 220.0) * smoothstep(0.55, 0.3, slope);
	// Snow lies bright and cold, a touch blue on the climb islands, worked by the wind: drift ridges with broad lee
	// hollows across the slope, sastrugi grooved along the wind close by, crust scoured grey-blue and glazed in patches,
	// and rock breaking through where it lies thin. Only snowy ground pays for the wind's work.
	float snow_cover = 0.0;
	float scour = 0.0;
	if (snow > 0.002) {
		vec2 wind_dir = vec2(0.83, 0.56);
		vec2 wa = vec2(dot(p, wind_dir), dot(p, vec2(-wind_dir.y, wind_dir.x)));
		float wobble = fbm(p * 0.008) * 9.0;
		float wave = sin(wa.y * 0.07 + wobble) * 0.5 + 0.5;
		float snow_drift = wave * wave;
		float near_eye = 1.0 - smoothstep(40.0, 200.0, dist);
		float sastrugi = near_eye > 0.0 ? mix(0.5, noise(vec2(wa.x * 0.22, wa.y * 2.6)) * 0.6
			+ noise(vec2(wa.x * 0.5, wa.y * 6.5)) * 0.4, keep(p, 2.6)) : 0.5;
		scour = smoothstep(0.58, 0.78, fbm(p * 0.018 + 2.7) + snow_drift * 0.12);
		float thin = island ? smoothstep(0.1, 0.26, slope + (mid - 0.5) * 0.2) * smoothstep(0.4, 0.58, noise(p * 0.07) * 0.6 + fine * 0.4) : 0.0;
		vec3 snow_col = art_white(snow_white * (island ? vec3(0.97, 1.0, 1.05) : vec3(1.0)));
		snow_col *= mix(0.84, 1.02, snow_drift) * mix(1.0, mix(0.9, 1.04, sastrugi), near_eye);
		snow_col = mix(snow_col, snow_col * vec3(0.84, 0.89, 0.97), scour * 0.55);
		snow_cover = snow * (1.0 - thin * 0.85);
		color = mix(color, snow_col, snow_cover);
		// The drifts' faces and the grooves tilt the normal (tangent x and y run along world x and z on open ground).
		float tilt = wave * cos(wa.y * 0.07 + wobble) * 0.07 * 22.0;
		vec2 slope_xz = vec2(-wind_dir.y, wind_dir.x) * (tilt + (sastrugi - 0.5) * 0.6 * near_eye);
		bool steep = face_n.y < 0.8;
		nmap = mix(nmap, vec3(0.5 - slope_xz.x * 0.5, 0.5 - slope_xz.y * 0.5, 1.0), snow_cover * (steep ? 0.3 : 1.0));
	}

	float beach = smoothstep(4.0, 1.5, world_pos.y + (mid - 0.5) * 2.0) * smoothstep(0.25, 0.1, slope);
	beach *= (1.0 - marsh) * (1.0 - polder);
	color = mix(color, sand * (0.96 + 0.06 * noise(p * 0.07)), beach);
	// Surf where the sea meets the shore, highest against rock; only the shoreline pays for it.
	float sea_edge = (1.0 - marsh) * (1.0 - polder) * smoothstep(-0.3, 0.05, world_pos.y);
	if (sea_edge > 0.0 && world_pos.y < 2.2) {
		float reach = mix(0.35, 1.3, smoothstep(0.1, 0.5, slope));
		float swash = (sin(TIME * 0.7 + dot(p, vec2(0.031, 0.047)) + noise(p * 0.05) * 5.0) * 0.5 + 0.5) * reach * 0.6;
		float wet_band = smoothstep(reach * 1.6, 0.0, world_pos.y) * sea_edge;
		color *= mix(1.0, 0.62, wet_band * (1.0 - beach * 0.4));
		float foam_noise = noise(p * 0.9 + vec2(TIME * 0.15, 0.0)) * 0.6 + noise(p * 3.1 - TIME * 0.2) * 0.4;
		float foam = smoothstep(reach * 0.45 + swash, swash * 0.6, world_pos.y) * smoothstep(0.38, 0.62, foam_noise) * sea_edge;
		color = mix(color, vec3(0.9, 0.93, 0.93), foam * 0.9);
	}
	// A kept verge along the road, the same green the road's own strip ends in, giving way to the land over a dozen
	// metres in ragged clumps, so no band shows where it ends.
	float roadside = mod(UV.x, 100.0);
	float beyond = max(roadside - 8.0, 0.0);
	float ragged = noise(p * 0.17) * 0.65 + noise(p * 0.7 + 2.0) * 0.35;
	float kept = (1.0 - smoothstep(0.0, 1.0, beyond / 13.0 + (ragged - 0.5) * 1.3 * min(beyond / 3.0, 1.0)))
		* (1.0 - beach) * (1.0 - rockiness) * (1.0 - snow_cover);
	color = mix(color, verge_green, kept);
	// Painted turf wherever it's green: tufts and straw, drifts and patches, deeper near the eye; brushwork elsewhere.
	float green = smoothstep(0.02, 0.16, (color.g - max(color.r, color.b)) / max(color.g, 1e-4));
	float down = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).y;
	// Each only where it shows: most ground is all turf or all brushwork.
	vec2 tilt = vec2(0.0);
	// Flowers by land: buttercups on the lowland meadows, white clover on the pastures, none in the crops or on the
	// dunes' turf, a purple and white haze on the alpine meadows.
	vec4 bloom = mix(vec4(0.88, 0.8, 0.28, 0.2), vec4(0.86, 0.88, 0.8, 0.2), max(pasture, shore));
	bloom = mix(bloom, vec4(0.7, 0.58, 0.8, 0.26), clamp(alp, 0.0, 1.0) * (1.0 - tundra));
	bloom.a *= (1.0 - dunes * 0.7) * (1.0 - polder * (1.0 - pasture) * 0.8) * (1.0 - forest);
	vec3 painted = green > 0.0 ? turf_paint(p, art_green(color), dist, down, 0.0, bloom, turf_texture(p), tilt) : color;
	vec3 brushed = green < 1.0 ? paint_strokes(color, p, pixel_metres(p)) : color;
	color = mix(brushed, painted, green);
	nmap = mix(nmap, normalize(vec3(tilt * 0.6, 1.0)) * 0.5 + 0.5, green * (1.0 - smoothstep(30.0, 90.0, dist)));

	float wet = polder * step(0.5, polder) * smoothstep(9.0, 12.0, roadside);
	float ditch = max(edge.x, edge.y - 70.0) + (noise(p * 0.7) - 0.5) * 0.3;
	float bank = smoothstep(31.8, 32.8, ditch) * wet;
	float water = smoothstep(32.9, 33.1, ditch) * wet;
	color = mix(color, color * 0.7, bank);
	color = mix(color, ditch_water, water);
	nmap = mix(nmap, flat_n, water);

	float rough = mix(mix(mix(0.95, mix(0.7, 0.45, scour), snow_cover), 0.6, marsh * 0.6), 0.05, water);
	wet_ground(p, 1.0 - water, TIME, color, rough, nmap);
	ALBEDO = color;
	if (debug_view == 1) {
		ALBEDO = vec3(mod(UV.x, 100.0) / 100.0, UV.y, floor(UV.x / 100.0) / 9.0);
	}
	NORMAL_MAP = nmap;
	ROUGHNESS = rough;
	SPECULAR = mix(0.3, 0.5, water);
}
