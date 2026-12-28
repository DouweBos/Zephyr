// The island's ground: photographed meadow at unrelated scales, polder parcels, rock on steep ground, snow up high,
// sand by the sea and bare earth along the road.
// UV.x packs metres to the road (under 100) with the forest share in ninths above it; UV.y is how much is polder,
// or on a climb island negative: -(1 + rock share in ninths + 10 x snow ninths + alpine share), so real altitudes set its zones.
shader_type spatial;

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D meadow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D alpine_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D alpine_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 meadow : source_color = vec3(0.33, 0.43, 0.15);
uniform vec3 meadow_dry : source_color = vec3(0.52, 0.52, 0.24);
uniform vec3 crop : source_color = vec3(0.6, 0.5, 0.2);
uniform vec3 hay_green : source_color = vec3(0.4, 0.47, 0.18);
uniform vec3 woods : source_color = vec3(0.16, 0.22, 0.09);
uniform vec3 sward : source_color = vec3(0.25, 0.4, 0.11);
uniform vec3 clover : source_color = vec3(0.2, 0.36, 0.15);
// Where cattle wear a pasture to mud, by a parcel's corner (x, z), as farm.gd puts its gate and trough.
const vec2 PASTURE_GATE = vec2(5.0, 10.8);
const vec2 PASTURE_TROUGH = vec2(52.0, 14.0);
// Aeolia's regions from Zephyr (Look.land_cover): dunes, marsh, heath and vineyard weights over the rect's x, -z.
uniform sampler2D land_cover : hint_default_black, filter_linear, repeat_disable;
uniform vec4 land_cover_rect = vec4(0.0, 0.0, 1.0, 1.0);
// The open lakeshore in red (Look.lakeshore_image), grazed to a short green sward; sea cliffs in green, bare rock.
uniform sampler2D lakeshore : hint_default_black, filter_linear, repeat_disable;
uniform vec3 peat : source_color = vec3(0.13, 0.1, 0.065);
uniform vec3 reed : source_color = vec3(0.37, 0.42, 0.19);
uniform vec3 heather : source_color = vec3(0.23, 0.23, 0.15);
uniform vec3 bracken : source_color = vec3(0.4, 0.29, 0.15);
uniform vec3 vine_soil : source_color = vec3(0.47, 0.37, 0.26);
// 1 shows the packed inputs: red metres to road / 100, green polder, blue forest share.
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

// A map laid on from all three axes, blended by the normal, so steep faces don't stretch it into stripes.
vec3 triplanar(sampler2D t, vec3 wp, vec3 n, float scale, vec2 offset) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	return texture(t, wp.zy / scale + offset).rgb * w.x + texture(t, wp.xz / scale + offset).rgb * w.y
		+ texture(t, wp.xy / scale + offset).rgb * w.z;
}

// A parcel's crop pick from its integer cell; ground_cover.gd computes the same, so cards and ground agree.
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
	// The maps are laid on by world x and z, so their tangent frame follows those axes; on steep faces, read from the
	// side, it runs across the face and up it instead, so the bumps don't smear down the fall line.
	float level_ground = smoothstep(0.5, 0.8, abs(NORMAL.y));
	vec3 across = cross(vec3(0, 1, 0), NORMAL);
	TANGENT = normalize(mix(across, vec3(1, 0, 0) - NORMAL * NORMAL.x, level_ground) + vec3(1e-4, 0, 0));
	BINORMAL = normalize(mix(cross(NORMAL, TANGENT), vec3(0, 0, 1) - NORMAL * NORMAL.z, level_ground) + vec3(0, 0, 1e-4));
}

void fragment() {
	vec2 p = world_pos.xz;
	// The face's own normal: the smoothed vertex normals lie flatter than a cliff's long triangles, so projecting or
	// judging steepness by them would stretch the maps down the face and band it in stripes of turf and rock.
	vec3 face_n = normalize(cross(dFdy(world_pos), dFdx(world_pos)));
	face_n *= sign(face_n.y + 1e-4);
	bool steep = face_n.y < 0.8;
	float slope = max(1.0 - world_normal.y, 1.0 - face_n.y);
	float broad = fbm(p * 0.0035), mid = fbm(p * 0.035), fine = noise(p * 0.9);

	// Two photographed grasses at unrelated scales, each over its own mean brightness so they blend as detail.
	float patches = noise(p * 0.03) * 0.6 + noise(p * 0.11) * 0.4;
	vec3 g1 = texture(grass_albedo, p / 3.3).rgb / 0.25;
	vec3 g2 = texture(meadow_albedo, vec2(p.y, -p.x) / 5.1 + 0.37).rgb / 0.055;
	vec3 detail = mix(g1, g2, smoothstep(0.35, 0.65, patches));
	detail = mix(vec3(luma(detail)), detail, 0.35);
	float broad_photo = luma(texture(grass_albedo, p / 41.0 + 0.71).rgb) / 0.25;
	vec3 base = mix(meadow, meadow_dry, smoothstep(0.55, 0.8, noise(p * 0.006) * 0.7 + noise(p * 0.023) * 0.3));

	bool island = UV.y < 0.0;
	float packed = -UV.y - 1.0;
	float island_rock = island ? mod(floor(packed + 0.001), 10.0) / 9.0 : 0.0;
	float island_snow = island ? floor(floor(packed + 0.001) / 10.0) / 9.0 : 0.0;
	float island_alpine = island ? fract(packed + 0.001) : 0.0;
	// Packed values blend through unrelated ones across a cliff's long triangles, banding it; cliffs take steady ones.
	float cliff = island ? smoothstep(0.4, 0.6, 1.0 - face_n.y) : 0.0;
	island_rock = mix(island_rock, 0.6, cliff);
	island_alpine *= 1.0 - cliff;
	// The Alps' tundra: past the pastures with part of the ground scree (all rock is the Ventoux's moonscape).
	float tundra = island ? step(0.05, island_rock) * (1.0 - smoothstep(0.88, 0.98, island_rock)) * smoothstep(0.85, 0.98, island_alpine) : 0.0;
	// Polders: long parcels of crops, pasture and hay with rows in them, drained by straight ditches.
	float polder = smoothstep(0.05, 0.6, UV.y);
	vec2 parcel = vec2(p.x / 70.0, p.y / 210.0);
	float pick = parcel_pick(floor(parcel));
	// Crops (under 0.35): ripe wheat, green potato rows on dark soil, or fresh plough; hay (over 0.75) mown in stripes.
	vec3 furrow_soil = texture(dirt_albedo, p / 2.5).rgb * vec3(0.7, 0.6, 0.48);
	float furrow = 0.5 + 0.5 * sin(p.x * 8.4);
	vec3 potatoes = mix(furrow_soil, vec3(0.17, 0.29, 0.08), smoothstep(0.3, 0.7, furrow));
	vec3 plough = furrow_soil * mix(0.7, 1.1, furrow);
	vec3 hay = hay_green * mix(0.88, 1.08, step(0.5, fract(p.x / 12.0)));
	vec3 field = pick < 0.15 ? crop : (pick < 0.27 ? potatoes : (pick < 0.35 ? plough : (pick < 0.75 ? meadow * 1.05 : hay)));
	field *= 0.93 + 0.07 * sin(p.x * 2.4 + pick * 30.0);
	vec2 edge = abs(fract(parcel) - 0.5) * vec2(70.0, 210.0);
	field = mix(field, meadow * 0.7, smoothstep(33.5, 34.5, edge.x));
	base = mix(base, field, polder);
	float pasture = polder * step(0.35, pick) * step(pick, 0.75);

	vec3 color = base * clamp(detail, 0.3, 1.8) * mix(1.0, broad_photo, 0.3) * mix(0.85, 1.1, noise(p * 0.017));
	// Beyond the drawn grass a meadow is tufts and their shade: mottle it darker at tuft and clump scales.
	float tufts = noise(p * 0.45) * 0.5 + noise(p * 0.13) * 0.3 + noise(p * 0.04) * 0.2;
	// A meadow photographed from above (15 m across) gives the far field its clumps, bare spots and stones.
	vec3 aerial = texture(alpine_albedo, p / 15.0).rgb;
	color *= mix(0.62, 1.05, tufts) * mix(1.0, luma(aerial) / 0.13, 0.45);
	color = mix(color, vec3(luma(color)), 0.12);
	vec3 nmap = texture(grass_normal, p / 4.0).rgb;
	// Where a point reads the land cover (world x, -z), frayed so no grid cell shows.
	vec2 lc_uv = (vec2(p.x, -p.y) - land_cover_rect.xy + (vec2(mid, fbm(p * 0.035 + 5.0)) - 0.5) * 70.0) / land_cover_rect.zw;
	// Pastures and the open lakeshore: a lush grazed sward, clover in drifts flowering white, worn to mud at the gate and the trough.
	vec3 grazed = sward * clamp(detail, 0.75, 1.3) * mix(0.86, 1.04, tufts) * mix(0.92, 1.06, noise(p * 0.05));
	float clover_drift = smoothstep(0.55, 0.72, noise(p * 0.3) * 0.7 + noise(p * 1.7) * 0.3);
	grazed = mix(grazed, clover * clamp(detail, 0.85, 1.2), clover_drift * 0.75);
	vec2 floret = fract(p * 4.0) - 0.5;
	grazed = mix(grazed, vec3(0.8, 0.8, 0.74), step(0.94, hash(floor(p * 4.0))) * step(length(floret), 0.12) * clover_drift);
	vec2 corner = p - floor(parcel) * vec2(70.0, 210.0);
	float fray = (noise(p * 0.6) - 0.5) * 2.5;
	float worn = max(smoothstep(6.5, 3.0, length(corner - PASTURE_GATE) + fray), smoothstep(5.5, 2.5, length(corner - PASTURE_TROUGH) + fray));
	vec3 mud = texture(dirt_albedo, p / 3.0).rgb * vec3(0.62, 0.55, 0.45);
	grazed = mix(grazed, mud, worn * 0.9 * pasture);
	float shore = island ? 0.0 : smoothstep(0.2, 0.7, texture(lakeshore, lc_uv).r);
	color = mix(color, grazed, max(pasture, shore));
	nmap = mix(nmap, texture(dirt_normal, p / 3.0).rgb, worn * pasture);

	// Each region's own ground under its scenery, edges frayed so no grid cell shows.
	vec4 lc = island ? vec4(0.0) : texture(land_cover, lc_uv);
	float dunes = smoothstep(0.25, 0.65, lc.r), marsh = smoothstep(0.25, 0.65, lc.g);
	float heath = smoothstep(0.25, 0.65, lc.b), vines = smoothstep(0.3, 0.7, lc.a);
	vec3 sand = texture(sand_albedo, p / 4.0).rgb;
	// Dunes: pale sand, marram in grey-green drifts on the backs of the ridges.
	vec3 dune = mix(sand * 1.05, vec3(0.5, 0.52, 0.36) * clamp(detail, 0.6, 1.4), smoothstep(0.45, 0.7, mid + fine * 0.15) * 0.7);
	// Marsh: dark wet peat under reed-green and straw, in broad soft swathes.
	vec3 fen = mix(peat, reed, smoothstep(0.4, 0.75, fbm(p * 0.02) + fine * 0.1)) * clamp(detail, 0.6, 1.5);
	// Heath: dark olive ling flowering muted mauve in drifts, moor grass, bracken rust and the odd dark gorse clump,
	// mottled at tuft scale like the meadow so it never reads as a flat wash.
	vec3 ling = mix(heather, vec3(0.37, 0.27, 0.31), smoothstep(0.5, 0.8, fbm(p * 0.05 + 7.0)) * 0.6);
	vec3 moor = mix(ling, bracken, smoothstep(0.4, 0.7, fbm(p * 0.03 + 2.0)));
	moor = mix(moor, vec3(0.38, 0.38, 0.22), smoothstep(0.45, 0.75, noise(p * 0.12) * 0.7 + fine * 0.3) * 0.55);
	// Each ling bush a darker knot with lit tops.
	moor *= clamp(detail, 0.6, 1.5) * mix(0.62, 1.08, tufts) * mix(0.7, 1.12, noise(p * 1.6)) * mix(1.0, luma(aerial) / 0.13, 0.35);
	moor = mix(moor, woods * 1.2, smoothstep(0.72, 0.8, noise(p * 0.2)) * 0.8);
	// Vineyard: tilled stony soil, grass coming through in the alleys.
	vec3 soil = texture(dirt_albedo, p / 2.5).rgb;
	vec3 vineyard = mix(vine_soil * (soil / max(luma(soil), 0.05)) * 0.9, meadow * clamp(detail, 0.6, 1.4), smoothstep(0.55, 0.8, noise(p * 0.35)) * 0.5);
	// The rows (RegionScenery) lie across the fall line on world lines 1.25 m off every 2.5 m: tilled soil under the
	// vines, a grassy alley between, stony where the grass wears thin. Flat ground shows no rows to follow.
	vec2 fall = abs(world_normal.xz);
	float alley = abs(mod(fall.y >= fall.x ? p.y : p.x, 2.5) - 1.25);
	float rows = smoothstep(0.01, 0.04, max(fall.x, fall.y)) * vines;
	vec3 strip = mix(meadow * 0.9 * clamp(detail, 0.6, 1.4), vec3(0.5, 0.47, 0.42) * (soil / max(luma(soil), 0.05)), smoothstep(0.5, 0.75, noise(p * 0.6)));
	vineyard = mix(vineyard, vineyard * 0.75, smoothstep(0.55, 0.3, alley) * rows);
	vineyard = mix(vineyard, strip, smoothstep(0.65, 0.95, alley) * rows);
	color = mix(color, dune, dunes);
	color = mix(color, fen, marsh);
	color = mix(color, moor, heath);
	color = mix(color, vineyard, vines);
	nmap = mix(nmap, texture(sand_normal, p / 4.0).rgb, dunes);
	nmap = mix(nmap, texture(dirt_normal, p / 2.5).rgb, vines);
	float region = max(max(dunes, marsh), max(heath, vines));

	// Far off, where no grass is drawn, meadows break into darker swathes, scrub and sunlit patches.
	float far = smoothstep(90.0, 450.0, length(VERTEX));
	float swathes = fbm(p * 0.011) * 0.6 + fbm(p * 0.047 + 3.1) * 0.4;
	float macro = mix(0.6, 1.12, smoothstep(0.25, 0.75, swathes)) * pow(luma(texture(alpine_albedo, p / 130.0 + 0.2).rgb) / 0.13, 0.7);
	color = mix(color, color * macro * vec3(0.96, 0.97, 1.02), far * (1.0 - max(polder, region) * 0.5));
	color = mix(color, vec3(luma(color)), far * 0.18);

	// Woods beyond the drawn trees darken the ground.
	float forest = floor(UV.x / 100.0) / 9.0;
	color = mix(color, woods * clamp(detail, 0.5, 1.5), forest * 0.85);

	// Alpine pasture thins to rock; a ragged, fairly crisp edge where turf gives way to the cliff.
	float alpine = island ? smoothstep(0.0, 1.0, island_alpine + (mid - 0.5) * 0.3)
		: smoothstep(950.0, 1250.0, world_pos.y + (mid - 0.5) * 160.0);
	// Alpine pasture: short turf broken by stones, from the aerial photo.
	vec3 turf = (steep ? triplanar(alpine_albedo, world_pos, face_n, 21.0, vec2(0.3))
		: texture(alpine_albedo, vec2(p.y, -p.x) / 21.0 + 0.3).rgb) * 1.1;
	turf = mix(turf, vec3(luma(turf)) * vec3(1.02, 1.03, 0.9), tundra * 0.5);
	color = mix(color, turf, clamp(alpine + smoothstep(0.2, 0.34, slope) * 0.6, 0.0, 1.0));
	nmap = mix(nmap, texture(alpine_normal, p / 21.0).rgb, alpine);
	// Scree fans below the massif's crags: grey stone in tongues down the slope.
	float scree = island ? 0.0 : smoothstep(800.0, 880.0, world_pos.y) * smoothstep(1300.0, 1220.0, world_pos.y)
		* smoothstep(0.5, 0.62, fbm(vec2(p.x * 0.012, world_pos.y * 0.03)) + fine * 0.08) * (1.0 - forest);
	vec3 an = abs(world_normal);
	vec2 rock_uv = an.x > an.z ? world_pos.zy : world_pos.xy;
	rock_uv = world_normal.y > 0.75 ? p : rock_uv;
	vec2 turned = vec2(rock_uv.x * 0.8 - rock_uv.y * 0.6, rock_uv.x * 0.6 + rock_uv.y * 0.8);
	// Two scales of the photo, turned against each other, and broad light and dark drifts hide its repeat; steep faces
	// take the near scale from all three axes, so no seam or stretch shows where the face turns.
	vec3 near_rock = steep ? triplanar(rock_albedo, world_pos, face_n, 24.0, vec2(0.0)) : texture(rock_albedo, rock_uv / 24.0).rgb;
	vec3 far_rock = steep ? triplanar(rock_albedo, world_pos, face_n, 83.0, vec2(0.37)) : texture(rock_albedo, turned / 83.0 + 0.37).rgb;
	vec3 drift = steep ? triplanar(rock_albedo, world_pos, face_n, 61.0, vec2(0.53)) : texture(rock_albedo, turned / 61.0 + 0.53).rgb;
	vec3 rock = mix(near_rock, far_rock, 0.45);
	rock *= mix(1.0, luma(drift) / 0.13, 0.35);
	rock *= 0.75 + 0.45 * fbm(vec2(world_pos.y * 0.35, (world_pos.x + world_pos.z) * 0.02));
	rock *= 0.8 + 0.4 * fbm(p * 0.0045 + 11.0);
	// Pale limestone only where the map says all rock (the Ventoux); the Alps' tundra scree stays grey.
	rock = mix(rock, vec3(luma(rock)) * vec3(1.9, 1.85, 1.75), smoothstep(0.88, 0.98, island_rock) * 0.8);
	rock = mix(rock, vec3(luma(rock)) * vec3(1.4, 1.4, 1.46), tundra * 0.85);
	// A part share of rock (tundra) lies in crisp patches of scree between the turf.
	// The share is how much of the ground: the patch noise, stretched to about 0–1, is cut at 1 − share.
	float patch = clamp((fbm(p * 0.07 + 3.7) - 0.5) * 2.8 + 0.5 + (fine - 0.5) * 0.12, 0.0, 1.0);
	float stony = island_rock > 0.97 ? 1.0 : smoothstep(0.97 - island_rock, 1.03 - island_rock, patch);
	// Where the map says rock the ground is all broken stone (the Ventoux's moonscape), a few tufts holding on.
	float rockiness = clamp(smoothstep(0.36, 0.43, slope + (mid - 0.5) * 0.18 + (fine - 0.5) * 0.1)
		+ alpine * smoothstep(0.15, 0.3, slope) + stony * (0.8 + 0.2 * smoothstep(0.3, 0.6, mid + fine * 0.4)), 0.0, 1.0);
	// Sea cliffs break to bare rock wherever the ground falls away, the turf holding on along their brink.
	float sea_cliff = island ? 0.0 : texture(lakeshore, lc_uv).g;
	rockiness = max(rockiness, sea_cliff * smoothstep(0.07, 0.15, slope + (mid - 0.5) * 0.08 + (fine - 0.5) * 0.06));
	color = mix(color, rock, rockiness);
	color = mix(color, vec3(luma(rock)) * vec3(1.45, 1.45, 1.5), scree * (1.0 - rockiness));
	vec3 scree_bump = steep ? triplanar(rock_normal, world_pos, face_n, 6.0, vec2(0.0)) : texture(rock_normal, p / 6.0).rgb;
	nmap = mix(nmap, scree_bump, max(scree, island_rock * (1.0 - smoothstep(0.3, 0.5, slope))));
	vec3 near_bump = steep ? triplanar(rock_normal, world_pos, face_n, 24.0, vec2(0.0)) : texture(rock_normal, rock_uv / 24.0).rgb;
	vec3 fine_bump = steep ? triplanar(rock_normal, world_pos, face_n, 7.0, vec2(0.0)) : texture(rock_normal, turned / 7.0).rgb;
	nmap = mix(nmap, mix(near_bump, fine_bump, 0.4), rockiness);

	// A climb island's snow comes packed (glaciers and old patches), ragged at its edges, sliding off faces past ~55°
	// (by the face, as a cliff's long triangles would smear its vertices' snow into teeth).
	float snow = island ? smoothstep(0.42, 0.5, island_snow + (fine - 0.5) * 0.12) * smoothstep(0.5, 0.38, 1.0 - face_n.y)
		: smoothstep(1280.0, 1380.0, world_pos.y + (broad - 0.5) * 220.0) * smoothstep(0.55, 0.3, slope);
	vec3 snow_tex = steep ? triplanar(snow_albedo, world_pos, face_n, 4.0, vec2(0.0)) : texture(snow_albedo, p / 4.0).rgb;
	// Climb islands' snow lies bright and cold, a touch blue against the rock, worked by the wind: drift ridges with
	// sharp crests and broad lee hollows across the slope, sastrugi grooved along the wind close by, crust scoured
	// grey-blue and glazed in patches, and rock breaking through where it lies thin on the steeper ground.
	// Only snowy ground pays for the wind's work; the rest of the island skips it.
	float snow_cover = 0.0;
	float scour = 0.0;
	if (snow > 0.002) {
		vec2 wind_dir = vec2(0.83, 0.56);
		vec2 wa = vec2(dot(p, wind_dir), dot(p, vec2(-wind_dir.y, wind_dir.x)));
		float wobble = fbm(p * 0.008) * 9.0;
		float wave = sin(wa.y * 0.07 + wobble) * 0.5 + 0.5;
		float snow_drift = wave * wave;
		float near_eye = 1.0 - smoothstep(40.0, 200.0, length(VERTEX));
		float sastrugi = near_eye > 0.0 ? noise(vec2(wa.x * 0.22, wa.y * 2.6)) * 0.6 + noise(vec2(wa.x * 0.5, wa.y * 6.5)) * 0.4 : 0.5;
		scour = smoothstep(0.58, 0.78, fbm(p * 0.018 + 2.7) + snow_drift * 0.12);
		float thin = island ? smoothstep(0.1, 0.26, slope + (mid - 0.5) * 0.2) * smoothstep(0.4, 0.58, noise(p * 0.07) * 0.6 + fine * 0.4) : 0.0;
		vec3 snow_col = snow_tex * (island ? vec3(0.97, 1.01, 1.09) : vec3(1.0));
		snow_col *= mix(0.78, 1.03, snow_drift) * mix(1.0, mix(0.84, 1.06, sastrugi), near_eye);
		snow_col = mix(snow_col, snow_col * vec3(0.8, 0.86, 0.95), scour * 0.55);
		snow_cover = snow * (1.0 - thin * 0.85);
		color = mix(color, snow_col, snow_cover);
		// The drifts' faces and the grooves tilt the normal (tangent x and y run along world x and z on open ground).
		float tilt = wave * cos(wa.y * 0.07 + wobble) * 0.07 * 22.0;
		vec2 slope_xz = vec2(-wind_dir.y, wind_dir.x) * tilt + vec2(-wind_dir.y, wind_dir.x) * (sastrugi - 0.5) * 0.6 * near_eye;
		nmap = mix(nmap, vec3(0.5 - slope_xz.x * 0.5, 0.5 - slope_xz.y * 0.5, 1.0), snow_cover * (steep ? 0.3 : 1.0));
	}

	float beach = smoothstep(4.0, 1.5, world_pos.y + (mid - 0.5) * 2.0) * smoothstep(0.25, 0.1, slope);
	// The saltmarsh and the polders lie as low as a beach but are peat, reed and fields, not sand.
	beach *= (1.0 - marsh) * (1.0 - polder);
	color = mix(color, texture(sand_albedo, p / 4.0).rgb, beach);
	nmap = mix(nmap, texture(sand_normal, p / 4.0).rgb, beach);
	// Surf where the sea meets the shore: dark wet ground just above the water, broken white foam washing up and back
	// over it, highest against rock where the swell breaks; none on the marsh, the polders or a lake's or river's bank.
	float sea_edge = (1.0 - marsh) * (1.0 - polder) * smoothstep(-0.3, 0.05, world_pos.y);
	if (sea_edge > 0.0 && world_pos.y < 2.2) {
		float reach = mix(0.35, 1.3, smoothstep(0.1, 0.5, slope));
		float swash = (sin(TIME * 0.7 + dot(p, vec2(0.031, 0.047)) + noise(p * 0.05) * 5.0) * 0.5 + 0.5) * reach * 0.6;
		float wet_band = smoothstep(reach * 1.6, 0.0, world_pos.y) * sea_edge;
		color *= mix(1.0, 0.55, wet_band * (1.0 - beach * 0.4));
		float foam_noise = noise(p * vec2(0.9, 0.9) + vec2(TIME * 0.15, 0.0)) * 0.6 + noise(p * 3.1 - TIME * 0.2) * 0.4;
		float foam = smoothstep(reach * 0.45 + swash, swash * 0.6, world_pos.y) * smoothstep(0.38, 0.62, foam_noise) * sea_edge;
		color = mix(color, vec3(0.82, 0.85, 0.86), foam * 0.9);
	}
	// Bare earth against the road's edge, then worn grass.
	float roadside = mod(UV.x, 100.0);
	float bare = smoothstep(8.2, 7.0, roadside + (noise(p * 0.8) - 0.5) * 0.8) * (1.0 - beach) * (1.0 - rockiness * 0.7);
	color = mix(color, texture(dirt_albedo, p / 3.0).rgb, bare);
	nmap = mix(nmap, texture(dirt_normal, p / 3.0).rgb, bare);

	// The ditches between parcels hold still water that mirrors the sky, behind a muddy bank.
	float wet = polder * step(0.5, polder) * smoothstep(9.0, 12.0, roadside);
	float ditch = max(edge.x, edge.y - 70.0) + (noise(p * 0.7) - 0.5) * 0.3;
	float bank = smoothstep(31.8, 32.8, ditch) * wet;
	float water = smoothstep(32.9, 33.1, ditch) * wet;
	color = mix(color, color * 0.55 + vec3(0.03, 0.025, 0.01), bank);
	color = mix(color, vec3(0.02, 0.03, 0.025), water);
	float ripple = noise(vec2(p.x * 3.0, p.y * 0.8 + TIME * 0.4));
	nmap = mix(nmap, vec3(0.5 + (ripple - 0.5) * 0.04, 0.5, 1.0), water);

	float rough = mix(mix(mix(0.95, mix(0.7, 0.45, scour), snow_cover), 0.6, marsh * 0.6), 0.04, water);
	wet_ground(p, 1.0 - water, TIME, color, rough, nmap);
	ALBEDO = color;
	if (debug_view == 1) {
		ALBEDO = vec3(mod(UV.x, 100.0) / 100.0, UV.y, floor(UV.x / 100.0) / 9.0);
	}
	NORMAL_MAP = nmap;
	ROUGHNESS = rough;
	SPECULAR = mix(0.3, 0.5, water);
}
