// The island's ground (terrain.gdshader): zones, parcels and regions in each region's palette with soft low-frequency
// noise. UV.x metres to the road (under 100) with the forest share in ninths above it; UV.y how much is polder, or on a
// climb island -(1 + rock hundredths + 100 x snow
// hundredths + alpine share), the shares in 99ths. Palettes are Godot's source colours, in linear.

const MEADOW = vec3<f32>(0.1329, 0.2633, 0.0245);
const MEADOW_LIGHT = vec3<f32>(0.2140, 0.3424, 0.0363);
const MEADOW_DRY = vec3<f32>(0.3931, 0.4200, 0.0732);
const SWARD = vec3<f32>(0.0890, 0.2140, 0.0196);
const CLOVER = vec3<f32>(0.0732, 0.2330, 0.0331);
const CROP = vec3<f32>(0.4700, 0.3150, 0.0640);
const BARLEY = vec3<f32>(0.3900, 0.3550, 0.1100);
const MAIZE = vec3<f32>(0.0560, 0.1500, 0.0200);
const BEET = vec3<f32>(0.0420, 0.1280, 0.0260);
const POTATO = vec3<f32>(0.0732, 0.1960, 0.0196);
const HAY = vec3<f32>(0.3185, 0.4200, 0.0593);
const SOIL = vec3<f32>(0.1706, 0.0946, 0.0432);
const WOODS = vec3<f32>(0.0331, 0.0835, 0.0134);
const SAND = vec3<f32>(0.7678, 0.6383, 0.3547);
const MARRAM = vec3<f32>(0.3424, 0.4200, 0.1549);
const PEAT = vec3<f32>(0.0732, 0.0550, 0.0272);
const REED = vec3<f32>(0.2738, 0.3185, 0.0637);
const HEATHER = vec3<f32>(0.1473, 0.1128, 0.0732);
const LING_FLOWER = vec3<f32>(0.2738, 0.1473, 0.2330);
const BRACKEN = vec3<f32>(0.3547, 0.1626, 0.0397);
const VINE_SOIL = vec3<f32>(0.3931, 0.2234, 0.1005);
const ALPINE = vec3<f32>(0.2530, 0.3801, 0.0684);
const ROCK_GREY = vec3<f32>(0.3185, 0.3070, 0.2633);
const LIMESTONE = vec3<f32>(0.3931, 0.3672, 0.3185);
const GRANITE = vec3<f32>(0.0850, 0.0840, 0.0800);
const SCREE = vec3<f32>(0.1800, 0.1780, 0.1700);
const ALPINE_HIGH = vec3<f32>(0.1500, 0.1700, 0.0600);
const SNOW_WHITE = vec3<f32>(0.8900, 0.9114, 0.9551);
const DIRT = vec3<f32>(0.1873, 0.1193, 0.0593);
const IVY = vec3<f32>(0.0190, 0.0620, 0.0120);
const FERN = vec3<f32>(0.1300, 0.2800, 0.0300);
const MOSS = vec3<f32>(0.0450, 0.1100, 0.0150);
const LOESS = vec3<f32>(0.3000, 0.2150, 0.1150);
const ROOT = vec3<f32>(0.0800, 0.0560, 0.0380);
const VERGE_GREEN = vec3<f32>(0.0880, 0.1900, 0.0300);
const DITCH_WATER = vec3<f32>(0.028, 0.055, 0.050);
const PASTURE_GATE = vec2<f32>(5.0, 10.8);
const PASTURE_TROUGH = vec2<f32>(52.0, 14.0);

// The ground repainted in a climate's palette: its greens take the climate's grass (and dry grass in drifts) at their
// own lightness, bare soil opens between them by its aridity, rock and sand take its colours; snow stays snow.
fn climate_ground(color: vec3<f32>, p: vec2<f32>, px: f32, slope: f32, uv: vec2<f32>, rockiness: f32, snow: f32, beach: f32) -> vec3<f32> {
    let grass = textureSampleLevel(climate, linear_clamp, uv, 0, 0.0).rgb;
    let dry = textureSampleLevel(climate, linear_clamp, uv, 1, 0.0);
    let soil = textureSampleLevel(climate, linear_clamp, uv, 2, 0.0).rgb;
    let rock_plane = textureSampleLevel(climate, linear_clamp, uv, 3, 0.0);
    let rock = rock_plane.rgb;
    let sand = textureSampleLevel(climate, linear_clamp, uv, 4, 0.0).rgb;
    // Compressed, so a bright green (a kept verge) doesn't bleach the climate's grass into pale sand.
    let lightness = clamp(sqrt(luma(color) / luma(MEADOW)), 0.5, 1.3);
    var veg = grass * lightness;
    veg = mix(veg, dry.rgb * mix(0.8, 1.05, smoothstep(0.2, 0.8, lightness)), smoothstep(0.5, 0.75, fbm(p * 0.015 + 4.2)) * (0.35 + 0.5 * dry.a));
    // Dry grass grows in streaky tussocks with shadow between, and stones lie in it, so it never reads as flat sand.
    let tussock = noise(p * vec2<f32>(1.1, 2.3) + 3.1) * 0.6 + noise(p * vec2<f32>(0.4, 0.9) + 8.0) * 0.4;
    veg *= mix(1.0, mix(0.6, 1.1, tussock), clamp(dry.a * 2.2, 0.0, 1.0) * mix(0.35, 1.0, fade(px, 1.1)));
    let stones = smoothstep(0.78, 0.88, noise(p * 0.5 + 7.0) * 0.7 + noise(p * 1.9) * 0.3) * smoothstep(0.1, 0.4, dry.a) * fade(px, 0.5);
    veg = mix(veg, rock * (0.75 + 0.35 * noise(p * 3.1)), stones * 0.85);
    // Bare ground showing through in fine patches, more of it the drier the climate and the steeper the ground: red
    // earth on the flatter ground, grey rock on the steeper, speckled with grass so it never reads as painted blobs.
    let patches = fbm(p * 0.03 + 1.7) * 0.14 + noise(p * 0.09 + 4.0) * 0.3 + noise(p * 0.33 + 2.2) * 0.4 * mix(0.5, 1.0, fade(px, 0.33))
        + noise(p * 1.1 + 0.7) * 0.2 * fade(px, 1.1) + smoothstep(0.03, 0.3, slope) * 0.4 + 0.11;
    let bare = smoothstep(1.0 - dry.a - 0.04, 1.0 - dry.a + 0.04, patches) * step(0.001, dry.a)
        * mix(1.0, mix(0.45, 1.0, noise(p * 0.9 + 6.0)), fade(px, 0.9)) * mix(0.6, 1.0, fade(px, 0.33));
    let earth_bare = soil * (0.82 + 0.3 * noise(p * 0.11));
    let rock_bare = rock * (0.78 + 0.3 * noise(p * 0.6 + 1.3));
    veg = mix(veg, mix(earth_bare, rock_bare, smoothstep(0.1, 0.32, slope + (noise(p * 0.05) - 0.5) * 0.1)), bare);
    // The biome's own bare earth (vineyard soil, ploughed fields) stays earth, in the climate's soil at its lightness.
    let earth = mix(color, soil * clamp(luma(color) / max(luma(soil), 0.02), 0.6, 1.2), 0.7);
    let green = smoothstep(-0.01, 0.05, color.g - max(color.r, color.b));
    var out = mix(color, mix(earth, veg, green), (1.0 - rockiness) * (1.0 - snow) * (1.0 - beach));
    // Outcrops (limestone pavement, lava fields): the baked patches, their edges broken up by noise, in the climate's
    // rock colour with its own slabs and cracks.
    let crag = rock_plane.a + (fbm(p * 0.045 + 9.1) - 0.5) * 0.55 + (noise(p * 0.4) - 0.5) * 0.12;
    let bare_rock = smoothstep(0.42, 0.56, crag) * step(0.004, rock_plane.a);
    let slab = rock * (0.72 + 0.45 * noise(p * 0.5)) * mix(0.78, 1.12, fbm(p * 0.09 + 2.3)) * mix(1.15, 1.0, smoothstep(0.42, 0.7, crag));
    out = mix(out, slab, bare_rock * (1.0 - snow) * (1.0 - beach));
    let rocky = rock * clamp(luma(color) / luma(ROCK_GREY), 0.35, 1.8);
    out = mix(out, rocky, rockiness * (1.0 - snow));
    out = mix(out, sand * (0.94 + 0.08 * noise(p * 0.07)), beach * (1.0 - snow));
    return out;
}

fn parcel_pick(cell: vec2<f32>) -> f32 {
    var h = (u32(i32(cell.x)) * 73856093u) ^ (u32(i32(cell.y)) * 19349663u);
    h ^= h >> 13u;
    h *= 1274126177u;
    h ^= h >> 16u;
    return f32(h & 65535u) / 65535.0;
}

// The land cover's and lakeshore's pictures at a point (wobbled by the caller), by world x and z.
fn land_uv(p: vec2<f32>, wobble: vec2<f32>) -> vec2<f32> {
    // Before the stream sends the regions the rect is empty: keep the uv finite.
    return (vec2<f32>(p.x, -p.y) - land.xy + wobble) / max(land.zw, vec2<f32>(1e-3));
}

// The cover unpacked per vertex, so each share interpolates on its own: flooring an interpolated pack banded every
// triangle whose corners differed. color: rock, snow and alpine shares, forest; uv: metres to the road, polder or -1.
@vertex
fn vs_terrain(v: VertexIn) -> VertexOut {
    var out = vertex_out(v);
    let island = v.uv.y < 0.0;
    let whole = floor(-v.uv.y - 1.0 + 0.001);
    let rock = gmod(whole, 100.0) / 99.0;
    let snow = floor(whole / 100.0) / 99.0;
    let alpine = fract(-v.uv.y - 1.0 + 0.001);
    out.color = vec4<f32>(select(vec3<f32>(0.0), vec3<f32>(rock, snow, alpine), island), floor(v.uv.x / 100.0) / 9.0);
    out.uv = vec2<f32>(gmod(v.uv.x, 100.0), select(v.uv.y, -1.0, island));
    return out;
}

@fragment
fn fs_terrain(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let p = in.world.xz;
    let wn = normalize(in.normal);
    var face_n = normalize(cross(dpdy(in.world), dpdx(in.world)));
    face_n *= sign(face_n.y + 1e-4);
    let fp = footprint(p);
    let px = fp.px;
    // Metres a pixel covers on the surface itself, for what's painted on steep faces (the plan's footprint shrinks there).
    let px_face = length(fwidth(in.world));
    let dwx = dpdx(in.world);
    let dwy = dpdy(in.world);
    let faces = face_weights(wn);
    let tex = turf_faces(in.world, faces, dwx, dwy);
    let island = in.uv.y < 0.0;
    // A climb island's coarse far tiles would draw their facets' slope as flat polygons: there the smooth normal.
    let slope = select(max(1.0 - wn.y, 1.0 - face_n.y), 1.0 - wn.y, island);
    let broad = fbm(p * 0.0035);
    let mid = fbm(p * 0.035);
    let fine = noise(p * 0.9);
    let to_eye = g.camera.xyz - in.world;
    let dist = length(to_eye);
    let flat_n = vec3<f32>(0.5, 0.5, 1.0);
    let clumps = mix(0.5, noise(p * 0.45), fade(px, 0.45));

    // Meadow: broad drifts of fresh and sun-dried green.
    let drift = fbm(p * 0.004) * 0.6 + fbm(p * 0.021 + 3.0) * 0.4;
    var base = mix(MEADOW, MEADOW_LIGHT, smoothstep(0.35, 0.7, drift));
    base = mix(base, MEADOW_DRY, smoothstep(0.6, 0.82, fbm(p * 0.012 + 9.0)) * 0.55);
    base *= 0.93 + 0.1 * noise(p * 0.08) + 0.06 * (clumps - 0.5);

    let cliff = select(0.0, smoothstep(0.4, 0.6, 1.0 - face_n.y), island);
    let island_rock = mix(in.color.x, 0.6, cliff);
    let island_snow = in.color.y;
    let island_alpine = in.color.z * (1.0 - cliff);
    // Tundra starts at the first ninth of rock: cut where the interpolated share crosses it, wobbled so the cut curves
    // through the grid's cells instead of stepping along them.
    let first_rock = smoothstep(0.045, 0.065, island_rock + (mid - 0.5) * 0.15 + (fine - 0.5) * 0.03);
    let tundra = select(0.0, first_rock * (1.0 - smoothstep(0.88, 0.98, island_rock)) * smoothstep(0.85, 0.98, island_alpine), island);

    // Polders: each parcel one clean colour, its rows soft and only where they can't shimmer.
    let polder = smoothstep(0.05, 0.6, in.uv.y);
    let parcel = vec2<f32>(p.x / 70.0, p.y / 210.0);
    let pick = parcel_pick(floor(parcel));
    let edge = abs(fract(parcel) - 0.5) * vec2<f32>(70.0, 210.0);
    // Only polder ground pays for its fields.
    if (polder > 0.0) {
        // Each parcel drilled along or across its length, its own crop and shade, so the drone sees a patchwork.
        let cell = floor(parcel);
        let pick2 = parcel_pick(cell + vec2<f32>(17.0, 31.0));
        let along = select(p.x, p.y, pick2 > 0.6);
        let k_rows = fade(px, 1.34);
        let furrow = mix(0.5, 0.5 + 0.5 * sin(along * 8.4), k_rows);
        let potatoes = mix(SOIL, POTATO, mix(0.65, smoothstep(0.3, 0.7, furrow), k_rows));
        let plough = SOIL * mix(0.85, 1.05, furrow) * mix(0.8, 1.1, pick2);
        // Hay mown in stripes twelve metres wide, on some parcels raked into windrows.
        let stripe = smoothstep(0.46, 0.54, abs(fract(p.x / 12.0) - 0.5) * 2.0);
        var mown = HAY * mix(0.88, 1.08, mix(0.5, stripe, fade(px, 0.083)));
        let windrow = 1.0 - smoothstep(0.2, 0.55, abs(fract(p.x / 6.0) - 0.5) * 6.0);
        mown = mix(mown, MEADOW_DRY * vec3<f32>(1.12, 1.06, 0.9), windrow * 0.75 * fade(px, 0.5) * step(0.87, pick));
        // Cereals: wheat, barley, maize or beet by the second pick, each in rows that hold out as a soft grain.
        let rows_far = mix(0.5, 0.5 + 0.5 * sin(along * 2.1), fade(px, 0.34));
        var cereal = select(select(select(CROP, BARLEY, pick2 < 0.55), MAIZE, pick2 < 0.32), BEET, pick2 < 0.14);
        let leafy = step(pick2, 0.32);
        cereal = mix(cereal, mix(SOIL, cereal, mix(0.55, smoothstep(0.25, 0.75, furrow), k_rows)), leafy);
        cereal *= mix(0.92, 1.06, rows_far) * (0.9 + 0.16 * noise(p * 0.11 + pick2 * 13.0));
        cereal = mix(cereal, cereal * vec3<f32>(0.82, 0.86, 0.8), smoothstep(0.55, 0.8, fbm(p * 0.02 + pick * 5.0)) * (1.0 - leafy));
        var field = select(select(select(select(mown, SWARD, pick < 0.75), plough, pick < 0.35), potatoes, pick < 0.27), cereal, pick < 0.15);
        // Tramlines every 24 m on the arable parcels: tractor wheelings, box filtered so they thin into a shade far off.
        let arable = step(pick, 0.35) * step(0.27, pick) + step(pick, 0.15);
        let lane = abs(gmod(along, 24.0) - 12.0);
        let wheel = abs(lane - 11.05);
        let line = clamp((0.3 - wheel) / max(px, 0.05) + 0.5, 0.0, 1.0) * min(1.0, 0.6 / max(px, 0.05));
        field = mix(field, field * 0.5, line * arable * 0.85);
        field *= 0.9 + 0.16 * pick2;
        field *= 0.94 + 0.08 * noise(p * 0.05 + pick * 9.0);
        field = mix(field, MEADOW * 0.85, smoothstep(33.5, 34.5, edge.x));
        base = mix(base, field, polder);
    }
    let pasture = polder * step(0.35, pick) * step(pick, 0.75);
    var color = base;
    var nmap = flat_n;

    let lc_uv = land_uv(p, (vec2<f32>(mid, fbm(p * 0.035 + 5.0)) - 0.5) * 70.0);
    let shore_px = textureSampleLevel(lakeshore, linear_clamp, lc_uv, 0.0);
    let shore = select(smoothstep(0.2, 0.7, shore_px.r), 0.0, island);
    if (max(pasture, shore) > 0.0) {
        // Pastures and the open lakeshore: a deeper grazed green, clover in drifts, mud at the gate and trough.
        var grazed = SWARD * (0.95 + 0.08 * noise(p * 0.05));
        grazed = mix(grazed, CLOVER, smoothstep(0.55, 0.72, noise(p * 0.3) * 0.7 + noise(p * 1.7) * 0.3 * fade(px, 1.7)) * 0.6);
        grazed = mix(grazed, SWARD * vec3<f32>(0.6, 0.66, 0.58), smoothstep(0.7, 0.82, noise(p * 0.45 + 2.0)) * 0.75 * fade(px, 0.45));
        let corner = p - floor(parcel) * vec2<f32>(70.0, 210.0);
        let fray = (noise(p * 0.6) - 0.5) * 2.5;
        let worn = max(smoothstep(6.5, 3.0, length(corner - PASTURE_GATE) + fray), smoothstep(5.5, 2.5, length(corner - PASTURE_TROUGH) + fray));
        grazed = mix(grazed, SOIL * 0.85, worn * 0.9 * pasture);
        color = mix(color, grazed, max(pasture, shore));
    }

    let lc = select(textureSampleLevel(land_cover, linear_clamp, lc_uv, 0.0), vec4<f32>(0.0), island);
    // The climates (aeolia-climates.md): none on temperate ground, where every height below is the same as before.
    let clim = select(textureSampleLevel(climate, linear_clamp, lc_uv, 0, 0.0), vec4<f32>(0.0), island);
    let clim_share = clim.a;
    var clim_lift = 0.0;
    if (clim_share > 0.0) {
        // The snowline and the tree line below it move with the climate's snowline (4 km where it has none).
        let snowline = textureSampleLevel(climate, linear_clamp, lc_uv, 2, 0.0).a * 4000.0;
        clim_lift = (snowline - 1330.0) * clim_share;
    }
    let clim_y = in.world.y - clim_lift;
    let dunes = smoothstep(0.25, 0.65, lc.r);
    let marsh = smoothstep(0.25, 0.65, lc.g);
    let heath = smoothstep(0.25, 0.65, lc.b);
    let vines = smoothstep(0.3, 0.7, lc.a);
    let region = max(max(dunes, marsh), max(heath, vines));
    if (region > 0.0) {
        // Dunes: sand heaped into ridges (lit crests, cooler hollows), marram in grey-green masses a few metres
        // across with blowouts of bare sand between, so the coast reads from the road and from above.
        let ridge = fbm(vec2<f32>(p.x * 0.018 + p.y * 0.006, p.y * 0.022) + 4.4);
        var dune = SAND * (0.74 + 0.06 * noise(p * 0.07)) * mix(0.8, 1.06, smoothstep(0.3, 0.75, ridge));
        let grass_mass = smoothstep(0.4, 0.52, fbm(p * 0.075 + 1.9) * 0.7 + ridge * 0.3 + (fine - 0.5) * 0.08 * fade(px, 0.9));
        dune = mix(dune, MARRAM * vec3<f32>(0.62, 0.74, 0.8) * (0.85 + 0.25 * noise(p * 0.3 + 2.0)), grass_mass * 0.9);
        let fen = mix(PEAT, REED, smoothstep(0.35, 0.7, fbm(p * 0.02))) * (0.94 + 0.1 * noise(p * 0.1));
        var moor = mix(HEATHER, LING_FLOWER, smoothstep(0.5, 0.8, fbm(p * 0.05 + 7.0)) * 0.6);
        moor = mix(moor, BRACKEN, smoothstep(0.45, 0.72, fbm(p * 0.03 + 2.0)));
        moor *= 0.9 + 0.14 * clumps;
        moor = mix(moor, WOODS, smoothstep(0.72, 0.8, noise(p * 0.2)) * 0.8);
        var vineyard = mix(VINE_SOIL, MEADOW, smoothstep(0.55, 0.8, noise(p * 0.35)) * 0.45);
        let fall = abs(wn.xz);
        let alley = abs(gmod(select(p.x, p.y, fall.y >= fall.x), 2.5) - 1.25);
        let rows = smoothstep(0.01, 0.04, max(fall.x, fall.y)) * vines * fade(px, 0.4);
        vineyard = mix(vineyard, vineyard * 0.8, smoothstep(0.55, 0.3, alley) * rows);
        vineyard = mix(vineyard, MEADOW * 0.95, smoothstep(0.65, 0.95, alley) * rows);
        color = mix(color, dune, dunes);
        color = mix(color, fen, marsh);
        color = mix(color, moor, heath);
        color = mix(color, vineyard, vines);
    }

    // Far off, broad swathes of light and shade, and dark masses of scrub on open grass where the ground cover stops.
    let forest = in.color.w;
    let far = smoothstep(60.0, 400.0, dist);
    if (far > 0.0) {
        let swathes = fbm(p * 0.011) * 0.6 + fbm(p * 0.047 + 3.1) * 0.4;
        color = mix(color, color * mix(0.74, 1.12, smoothstep(0.25, 0.75, swathes)), far * (1.0 - max(polder, region) * 0.5));
    }
    // The land deepens with distance, so far fields and slopes keep their colour under the haze instead of paling.
    let deep = smoothstep(100.0, 900.0, dist);
    color = mix(color, mix(vec3<f32>(luma(color)), color, 1.22) * 0.74, deep);
    let open_grass = (1.0 - polder) * (1.0 - region) * (1.0 - forest) * smoothstep(70.0, 200.0, dist);
    if (open_grass > 0.0) {
        let masses = smoothstep(0.6, 0.68, fbm(p * 0.04 + 8.3) * 0.8 + noise(p * 0.21) * 0.2);
        color = mix(color, color * vec3<f32>(0.6, 0.68, 0.58), masses * open_grass * 0.85);
    }
    color = mix(color, WOODS * (0.9 + 0.2 * noise(p * 0.06)), forest * 0.85);

    let alp = select(smoothstep(950.0, 1250.0, clim_y + (mid - 0.5) * 160.0), smoothstep(0.0, 1.0, island_alpine + (mid - 0.5) * 0.3), island);
    let alpine = clamp(alp + smoothstep(0.2, 0.34, slope) * 0.6, 0.0, 1.0);
    if (alpine > 0.0) {
        var turf = ALPINE * (0.9 + 0.16 * noise(p * 0.06)) * (0.94 + 0.1 * clumps);
        if (island_alpine > 0.6) {
            // Above the tree line the pasture thins to an olive, browner sward.
            turf = mix(turf, ALPINE_HIGH * (0.85 + 0.3 * noise(p * 0.05 + 4.0)), smoothstep(0.6, 0.98, island_alpine) * 0.7);
            // Tundra: a dun, olive-brown short turf, darker than the pastures, so the high slopes don't pale to beige.
            turf = mix(turf, vec3<f32>(0.115, 0.11, 0.06) * (0.8 + 0.4 * fbm(p * 0.04 + 1.3)), tundra * 0.85);
        }
        color = mix(color, turf, alpine);
    }
    // Scree fans below the crags above a climb island's tree line: grey stone run down the fall line.
    var alp_scree = 0.0;
    if (island_alpine > 0.75 && slope > 0.1 && forest < 1.0) {
        let fall = normalize(wn.xz + vec2<f32>(1e-4, 0.0));
        let downhill = vec2<f32>(dot(p, fall), dot(p, vec2<f32>(-fall.y, fall.x)));
        let fan = fbm(vec2<f32>(downhill.x * 0.006, downhill.y * 0.03) + 5.3);
        alp_scree = smoothstep(0.75, 0.97, island_alpine) * smoothstep(0.1, 0.22, slope)
            * smoothstep(0.5, 0.6, fan + (fine - 0.5) * 0.06) * (1.0 - forest);
    }
    let scree = select(smoothstep(800.0, 880.0, clim_y) * smoothstep(1300.0, 1220.0, clim_y)
        * smoothstep(0.5, 0.62, fbm(vec2<f32>(p.x * 0.012, in.world.y * 0.03)) + fine * 0.08) * (1.0 - forest), 0.0, island);
    // Rock: a flat grey in soft bands along its strata, broken stone up close so limestone never reads as snow.
    let patch_ = clamp((fbm(p * 0.07 + 3.7) - 0.5) * 2.8 + 0.5 + (fine - 0.5) * 0.12, 0.0, 1.0);
    let stony = select(smoothstep(0.97 - island_rock, 1.03 - island_rock, patch_), 1.0, island_rock > 0.97);
    var rockiness = clamp(smoothstep(0.36, 0.43, slope + (mid - 0.5) * 0.18 + (fine - 0.5) * 0.1)
        + alp * smoothstep(0.15, 0.3, slope) + stony * (0.8 + 0.2 * smoothstep(0.3, 0.6, mid + fine * 0.4)), 0.0, 1.0);
    let sea_cliff = select(shore_px.g, 0.0, island);
    rockiness = max(rockiness, sea_cliff * smoothstep(0.07, 0.15, slope + (mid - 0.5) * 0.08 + (fine - 0.5) * 0.06));
    // Above the tree line the slopes break into crags sooner.
    rockiness = max(rockiness, select(0.0, smoothstep(0.75, 0.97, island_alpine) * smoothstep(0.26, 0.34, slope + (mid - 0.5) * 0.2), island));
    if (rockiness > 0.0) {
        let strata = fbm(vec2<f32>(in.world.y * 0.25, (in.world.x + in.world.z) * 0.02));
        var rock = ROCK_GREY * (0.78 + 0.34 * strata);
        rock *= 0.86 + 0.24 * fbm(p * 0.0045 + 11.0);
        rock = mix(rock, LIMESTONE * (0.9 + 0.12 * fbm(p * 0.02)), smoothstep(0.88, 0.98, island_rock) * 0.85);
        // A climb island's crags: dark weathered granite in bands, lighter on the broken faces, so far peaks keep their
        // contrast rather than reading as one pale wall.
        if (island) {
            let crag = GRANITE * (0.7 + 0.7 * strata) * (0.8 + 0.5 * smoothstep(0.3, 0.7, fbm(p * 0.03 + 2.0)));
            // On the flatter ground it is scree and gravel with tufts of dun turf, not one bare slab.
            let pebbles = noise(p * 1.9 + 8.1) * 0.6 + noise(p * 5.7) * 0.4 * fade(px, 5.7);
            var gravel = SCREE * (0.8 + 0.4 * fbm(p * 0.04 + 6.0)) * mix(1.0, mix(0.72, 1.15, pebbles), fade(px, 1.9) * 0.8 + 0.2);
            gravel = mix(gravel, vec3<f32>(0.1, 0.097, 0.052), smoothstep(0.6, 0.72, fbm(p * 0.06 + 3.3) + (fine - 0.5) * 0.1) * 0.6);
            rock = mix(gravel, crag, smoothstep(0.18, 0.34, slope + (mid - 0.5) * 0.12));
        }
        rock = mix(rock, select(ROCK_GREY * 1.25, SCREE * (0.9 + 0.3 * strata), island), tundra * 0.7);
        // Broken stone from the plan on gentle ground; on steep faces projected three ways with its joints, so a
        // cutting's wall doesn't smear the plan's pattern down it. Only the steep share pays for the three samples.
        let steep = smoothstep(0.35, 0.5, slope);
        var broken = 1.0;
        if (steep < 1.0) {
            let stones = noise(p * 1.8 + 4.1) * 0.6 + noise(p * 5.3) * 0.4 * fade(px, 5.3);
            broken = mix(1.0, mix(0.72, 1.1, smoothstep(0.25, 0.7, stones)), fade(px, 1.8) * 0.8 + 0.2);
        }
        var faced = 1.0;
        if (steep > 0.0) {
            let grain = rock_grain(in.world, normalize(mix(wn, face_n, 0.5)), px_face);
            faced = mix(1.0, mix(0.72, 1.1, smoothstep(0.3, 0.7, grain.z)) * mix(0.86, 1.1, grain.x), fade(px_face, 1.8) * 0.8 + 0.2)
                * (1.0 - 0.5 * grain.y * smoothstep(0.45, 0.75, slope));
        }
        rock *= mix(broken, faced, steep);
        color = mix(color, rock, rockiness);
    }
    // A lowland lane's steep banks (a holle weg's walls): ivy, ferns and moss with roots gripping the face and only
    // small patches of bare loess, never the crags' rock.
    let holle = select(smoothstep(0.12, 0.26, slope) * smoothstep(15.0, 12.5, in.uv.x) * smoothstep(260.0, 180.0, in.world.y)
        * (1.0 - sea_cliff), 0.0, island);
    if (holle > 0.0) {
        // Projected three ways, so the face's pattern neither stretches down a steep wall nor shears where its normal
        // turns (a frame turned by the normal swings kilometres of world coordinates with it, in chevrons).
        let w = faces;
        var bank_c = vec3<f32>(0.0);
        if (w.y > 0.0) { bank_c += holle_face(p, p.y, px, fine, slope, in.uv.x) * w.y; }
        if (w.x > 0.0) { bank_c += holle_face(vec2<f32>(in.world.z, -in.world.y), -in.world.y, px_face, fine, slope, in.uv.x) * w.x; }
        if (w.z > 0.0) { bank_c += holle_face(vec2<f32>(in.world.x, -in.world.y), -in.world.y, px_face, fine, slope, in.uv.x) * w.z; }
        color = mix(color, bank_c, holle);
        rockiness *= 1.0 - holle;
    }
    color = mix(color, ROCK_GREY * 1.3, scree * (1.0 - rockiness));
    if (alp_scree > 0.0) {
        let stones = noise(p * 2.3 + 1.7) * 0.6 + noise(p * 6.1) * 0.4 * fade(px, 6.1);
        let grit = SCREE * (0.85 + 0.3 * fbm(p * 0.05 + 6.0)) * mix(1.0, mix(0.75, 1.12, stones), fade(px, 2.3) * 0.8 + 0.2);
        color = mix(color, grit, alp_scree * (1.0 - rockiness) * 0.9);
    }

    let snow = select(smoothstep(1280.0, 1380.0, clim_y + (broad - 0.5) * 220.0) * smoothstep(0.55, 0.3, slope),
        smoothstep(0.42, 0.5, island_snow + (mid - 0.5) * 0.4 + (fine - 0.5) * 0.12) * smoothstep(0.5, 0.38, slope), island);
    // Snow worked by the wind: drift ridges and lee hollows, sastrugi close by, crust scoured grey-blue, rock where thin.
    var snow_cover = 0.0;
    var scour = 0.0;
    if (snow > 0.002) {
        let wind_dir = vec2<f32>(0.83, 0.56);
        let wa = vec2<f32>(dot(p, wind_dir), dot(p, vec2<f32>(-wind_dir.y, wind_dir.x)));
        let wobble = fbm(p * 0.008) * 9.0;
        let wave = sin(wa.y * 0.07 + wobble) * 0.5 + 0.5;
        let snow_drift = wave * wave;
        let near_eye = 1.0 - smoothstep(40.0, 200.0, dist);
        var sastrugi = 0.5;
        if (near_eye > 0.0) {
            sastrugi = mix(0.5, noise(vec2<f32>(wa.x * 0.22, wa.y * 2.6)) * 0.6 + noise(vec2<f32>(wa.x * 0.5, wa.y * 6.5)) * 0.4, fade(px, 2.6));
        }
        scour = smoothstep(0.58, 0.78, fbm(p * 0.018 + 2.7) + snow_drift * 0.12);
        let thin = select(0.0, smoothstep(0.1, 0.26, slope + (mid - 0.5) * 0.2) * smoothstep(0.4, 0.58, noise(p * 0.07) * 0.6 + fine * 0.4), island);
        // A climb island's snow a clean cool white, a shade brighter than the knee leaves it, so it stands off the rock.
        var snow_col = art_white(SNOW_WHITE * select(vec3<f32>(1.0), vec3<f32>(0.97, 1.0, 1.05), island)) * select(1.0, 1.14, island);
        snow_col *= mix(0.84, 1.02, snow_drift) * mix(1.0, mix(0.9, 1.04, sastrugi), near_eye);
        snow_col = mix(snow_col, snow_col * vec3<f32>(0.84, 0.89, 0.97), scour * 0.55);
        snow_cover = snow * (1.0 - thin * 0.85);
        color = mix(color, snow_col, snow_cover);
        let tilt = wave * cos(wa.y * 0.07 + wobble) * 0.07 * 22.0;
        let slope_xz = vec2<f32>(-wind_dir.y, wind_dir.x) * (tilt + (sastrugi - 0.5) * 0.6 * near_eye);
        nmap = mix(nmap, vec3<f32>(0.5 - slope_xz.x * 0.5, 0.5 - slope_xz.y * 0.5, 1.0), snow_cover * mix(1.0, 0.3, smoothstep(0.15, 0.25, slope)));
    }

    let beach = smoothstep(4.0, 1.5, in.world.y + (mid - 0.5) * 2.0) * smoothstep(0.25, 0.1, slope) * (1.0 - marsh) * (1.0 - polder);
    color = mix(color, SAND * (0.96 + 0.06 * noise(p * 0.07)), beach);
    // Surf where the sea meets the shore, highest against rock.
    let time = g.sun_color.w;
    let sea_edge = (1.0 - marsh) * (1.0 - polder) * smoothstep(-0.3, 0.05, in.world.y);
    if (sea_edge > 0.0 && in.world.y < 2.2) {
        let reach = mix(0.35, 1.3, smoothstep(0.1, 0.5, slope));
        let swash = (sin(time * 0.7 + dot(p, vec2<f32>(0.031, 0.047)) + noise(p * 0.05) * 5.0) * 0.5 + 0.5) * reach * 0.6;
        let wet_band = smoothstep(reach * 1.6, 0.0, in.world.y) * sea_edge;
        color *= mix(1.0, 0.62, wet_band * (1.0 - beach * 0.4));
        let foam_noise = noise(p * 0.9 + vec2<f32>(time * 0.15, 0.0)) * 0.6 + noise(p * 3.1 - time * 0.2) * 0.4;
        let foam = smoothstep(reach * 0.45 + swash, swash * 0.6, in.world.y) * smoothstep(0.38, 0.62, foam_noise) * sea_edge;
        color = mix(color, vec3<f32>(0.9, 0.93, 0.93), foam * 0.9);
    }
    // A kept verge along the road, giving way to the land over a dozen metres in ragged clumps.
    let roadside = in.uv.x;
    let beyond = max(roadside - 8.0, 0.0);
    let ragged = noise(p * 0.17) * 0.65 + noise(p * 0.7 + 2.0) * 0.35;
    let kept = (1.0 - smoothstep(0.0, 1.0, beyond / 13.0 + (ragged - 0.5) * 1.3 * min(beyond / 3.0, 1.0)))
        * (1.0 - beach) * (1.0 - rockiness) * (1.0 - snow_cover) * (1.0 - dunes * 0.65) * (1.0 - holle);
    color = mix(color, VERGE_GREEN, kept);
    if (clim_share > 0.0) {
        color = mix(color, climate_ground(color, p, px, slope, lc_uv, rockiness, snow_cover, beach), clim_share);
    }
    // Painted turf wherever it's green, brushwork elsewhere; flowers by land.
    let green = smoothstep(0.02, 0.16, (color.g - max(color.r, color.b)) / max(color.g, 1e-4)) * (1.0 - holle * 0.85);
    let down = to_eye.y / max(dist, 1e-3);
    var bloom = mix(vec4<f32>(0.88, 0.8, 0.28, 0.2), vec4<f32>(0.86, 0.88, 0.8, 0.2), max(pasture, shore));
    bloom = mix(bloom, vec4<f32>(0.7, 0.58, 0.8, 0.26), clamp(alp, 0.0, 1.0) * (1.0 - tundra));
    bloom.a *= (1.0 - dunes * 0.7) * (1.0 - polder * (1.0 - pasture) * 0.8) * (1.0 - forest);
    // On a cutting's wall turf and brushwork are painted on the wall's own two side projections, in its own
    // footprint: the plan's strokes would streak down it, turning with each facet into chevrons.
    let qx = vec2<f32>(in.world.z, -in.world.y);
    let qz = vec2<f32>(in.world.x, -in.world.y);
    let fx = Footprint(px_face, vec2<f32>(dwx.z, -dwx.y), vec2<f32>(dwy.z, -dwy.y));
    let fz = Footprint(px_face, vec2<f32>(dwx.x, -dwx.y), vec2<f32>(dwy.x, -dwy.y));
    var painted = Turf(color, vec2<f32>(0.0));
    if (green > 0.0) {
        let grass = art_green(color);
        var c = vec3<f32>(0.0);
        var tilt = vec2<f32>(0.0);
        if (faces.y > 0.0) {
            let t = turf_paint(p, grass, dist, down, 0.0, bloom, tex, fp);
            c += t.color * faces.y;
            tilt += t.tilt * faces.y;
        }
        if (faces.x > 0.0) {
            let t = turf_paint(qx, grass, dist, down, 0.0, bloom, tex, fx);
            c += t.color * faces.x;
            tilt += t.tilt * faces.x;
        }
        if (faces.z > 0.0) {
            let t = turf_paint(qz, grass, dist, down, 0.0, bloom, tex, fz);
            c += t.color * faces.z;
            tilt += t.tilt * faces.z;
        }
        painted = Turf(c, tilt);
    }
    var brushed = color;
    if (green < 1.0) {
        brushed = vec3<f32>(0.0);
        if (faces.y > 0.0) { brushed += paint_strokes(color, p, px) * faces.y; }
        if (faces.x > 0.0) { brushed += paint_strokes(color, qx, px_face) * faces.x; }
        if (faces.z > 0.0) { brushed += paint_strokes(color, qz, px_face) * faces.z; }
    }
    color = mix(brushed, painted.color, green);
    nmap = mix(nmap, normalize(vec3<f32>(painted.tilt * 0.6, 1.0)) * 0.5 + 0.5, green * (1.0 - smoothstep(30.0, 90.0, dist)));

    // Polder ditches round each parcel: a bank bevelled down to still water over its last three metres, rank grass
    // at the top going to wet mud at the waterline, lit as a slope by tipping its normal toward the ditch.
    let wet = polder * step(0.5, polder) * smoothstep(9.0, 12.0, roadside);
    let ditch = max(edge.x, edge.y - 70.0) + (noise(p * 0.7) - 0.5) * 0.3;
    let slope_in = smoothstep(29.8, 32.9, ditch);
    let bank = slope_in * wet;
    let water = smoothstep(32.9, 33.1, ditch) * wet;
    // A roadside ditch's dug banks stand steeper than the 2 m ground can bevel: paint them as wet banks, not turf.
    let dug = polder * step(0.5, polder) * smoothstep(9.4, 10.2, roadside) * smoothstep(15.0, 13.5, roadside) * smoothstep(0.12, 0.3, slope);
    if (bank + dug > 0.0) {
        let rank = MEADOW * vec3<f32>(0.72, 0.8, 0.62) * (0.85 + 0.3 * noise(p * 0.9 + 3.0));
        let mud = mix(SOIL * 0.8, PEAT, 0.5 + 0.3 * noise(p * 1.3));
        color = mix(color, mix(rank, mud, smoothstep(0.55, 1.0, slope_in)), bank * 0.9);
        color = mix(color, mix(rank, mud, smoothstep(0.3, 0.6, slope)), dug * 0.85);
        let toward = select(vec2<f32>(0.0, sign(fract(parcel.y) - 0.5)), vec2<f32>(sign(fract(parcel.x) - 0.5), 0.0), edge.x > edge.y - 70.0);
        let bevel = sin(slope_in * PI) * 0.42 * bank * (1.0 - water);
        nmap = mix(nmap, vec3<f32>(0.5 - toward.x * bevel, 0.5 - toward.y * bevel, 1.0), step(0.001, bevel));
    }
    color = mix(color, DITCH_WATER, water);
    nmap = mix(nmap, flat_n, water);

    var rough = mix(mix(mix(0.95, mix(0.7, 0.45, scour), snow_cover), 0.6, marsh * 0.6), 0.05, water);
    wet_ground(p, 1.0 - water, &color, &rough, &nmap);
    // Tangents along world x and z on open ground, across the fall line on slopes (terrain.gdshader's vertex()).
    let level = smoothstep(0.5, 0.8, abs(wn.y));
    let t = normalize(mix(cross(vec3<f32>(0.0, 1.0, 0.0), wn), vec3<f32>(1.0, 0.0, 0.0) - wn * wn.x, level) + vec3<f32>(1e-4, 0.0, 0.0));
    let b = normalize(mix(cross(wn, t), vec3<f32>(0.0, 0.0, 1.0) - wn * wn.z, level) + vec3<f32>(0.0, 0.0, 1e-4));
    var out = shade(in, front, color, normal_mapped(wn, t, b, nmap), rough, mix(0.3, 0.5, water), 1u);
    if (g.shadow_far.y > 0.0) {
        // Heat shimmer: far level ground seen low down wavers into the sky behind it, as hot air bends the light.
        let grazing = 1.0 - smoothstep(0.004, 0.05, to_eye.y / max(dist, 1e-3));
        let band = smoothstep(180.0, 700.0, dist) * (1.0 - smoothstep(4000.0, 9000.0, dist)) * smoothstep(0.08, 0.0, slope);
        let time = g.sun_color.w;
        let waver = smoothstep(0.35, 0.8, noise(vec2<f32>(p.x * 0.02 + time * 0.9, p.y * 0.02) + vec2<f32>(0.0, sin(p.x * 0.013 + time * 2.3))));
        let dir = normalize(in.world - g.camera.xyz);
        let sky = sky_color(vec3<f32>(dir.x, 0.02, dir.z));
        out.color = vec4<f32>(mix(out.color.rgb, sky, g.shadow_far.y * grazing * band * mix(0.25, 0.7, waver)), 1.0);
    }
    return out;
}

// A holle weg's face in one projection: `q` the projected metres (y down the face on a side projection), `down`
// metres down it. Ivy in sheets over moss, ferns in clumps combed down, small loess scars, roots gripping the top.
fn holle_face(q: vec2<f32>, down: f32, px: f32, fine: f32, slope: f32, roadside: f32) -> vec3<f32> {
    let leaves = noise(q * 0.75 + 4.2) * 0.65 + noise(q * 2.2) * 0.35 * fade(px, 2.2);
    let sheet = smoothstep(0.38, 0.55, fbm(q * 0.09 + 1.3));
    var c = mix(MOSS * mix(0.8, 1.15, noise(q * 0.7)), IVY * mix(0.4, 2.8, smoothstep(0.3, 0.75, leaves)), sheet);
    let clump = smoothstep(0.52, 0.62, fbm(q * 0.15 + 5.1));
    let frond = mix(0.65, 1.3, smoothstep(0.35, 0.65, noise(vec2<f32>(q.x * 1.6, down * 0.5))));
    c = mix(c, FERN * frond, clump * 0.95);
    let loess = smoothstep(0.655, 0.7, fbm(q * 0.13 + 8.7) + (fine - 0.5) * 0.1) * smoothstep(0.2, 0.3, slope);
    c = mix(c, LOESS * (0.75 + 0.35 * noise(q * 2.3)), loess);
    let wander = q.x * 0.55 + (noise(vec2<f32>(q.x * 0.25, down * 0.5)) - 0.5) * 1.6;
    let strand = 1.0 - smoothstep(0.1, 0.17, abs(fract(wander) - 0.5) + (1.0 - fade(px, 1.0)) * 0.3);
    let roots = strand * smoothstep(0.42, 0.55, noise(vec2<f32>(q.x * 0.07, 3.0))) * smoothstep(9.8, 11.2, roadside) * smoothstep(14.2, 13.0, roadside);
    c = mix(c, ROOT * (0.6 + 0.5 * noise(q * 3.1)), roots);
    return c * mix(0.78, 1.0, smoothstep(0.35, 0.7, fbm(q * 0.13 + 2.2)));
}

// turf_texture projected three ways by the smooth normal: on a cutting's wall the plan's tiles would smear down the
// fall line in streaks, turning with each facet. Flat ground samples only the plan, as before.
fn turf_faces(w: vec3<f32>, k: vec3<f32>, dx: vec3<f32>, dy: vec3<f32>) -> vec3<f32> {
    var t = vec3<f32>(0.0);
    if (k.y > 0.0) { t += turf_grad(w.xz, dx.xz, dy.xz) * k.y; }
    if (k.x > 0.0) { t += turf_grad(vec2<f32>(w.z, -w.y), vec2<f32>(dx.z, -dx.y), vec2<f32>(dy.z, -dy.y)) * k.x; }
    if (k.z > 0.0) { t += turf_grad(vec2<f32>(w.x, -w.y), vec2<f32>(dx.x, -dx.y), vec2<f32>(dy.x, -dy.y)) * k.z; }
    return t;
}

// Triplanar weights by the smooth normal, summing to 1, sharp and eased to nothing under 6%, so only walls steeper
// than about 35 degrees pay for a side projection and ordinary hillsides for the plan alone.
fn face_weights(n: vec3<f32>) -> vec3<f32> {
    let a = abs(n) * abs(n);
    var k = a * a;
    k = k * k;
    k /= k.x + k.y + k.z;
    k = max(k - vec3<f32>(0.06), vec3<f32>(0.0));
    return k / max(k.x + k.y + k.z, 1e-4);
}

fn turf_grad(p: vec2<f32>, dx: vec2<f32>, dy: vec2<f32>) -> vec3<f32> {
    let t = vec3<f32>(textureSampleGrad(detail, linear_repeat, p / 2.2 + 0.71, dx / 2.2, dy / 2.2).r,
        textureSampleGrad(detail, linear_repeat, p / 6.0, dx / 6.0, dy / 6.0).r,
        textureSampleGrad(detail, linear_repeat, p / 23.0 + 0.37, dx / 23.0, dy / 23.0).r);
    return smoothstep(vec3<f32>(0.28), vec3<f32>(0.72), t);
}
