// Zephyr World's painted surfaces (stylized_paint.gdshaderinc, weather.gdshaderinc): brushwork at the metre scale in
// place of photographed grain, each band fading by how many metres a pixel covers, so nothing shimmers. Derivatives
// can't run in branches here (WGSL's uniformity rules), so every helper takes the pixel's footprint from its caller.

// Godot's GLSL mod: always the divisor's sign, unlike WGSL's %.
fn gmod(x: f32, y: f32) -> f32 {
    return x - y * floor(x / y);
}

// keep() for a footprint already measured: how much of a pattern `freq` cycles per metre to keep.
fn fade(px: f32, freq: f32) -> f32 {
    return 1.0 - smoothstep(0.2, 0.5, px * freq);
}

// Daubs a metre across, a slight warm-cool hue drift, then strokes, bristles and grain as the eye comes close.
fn paint_strokes(albedo: vec3<f32>, p: vec2<f32>, px: f32) -> vec3<f32> {
    var value = 1.0 + 0.42 * (noise(p * vec2<f32>(0.8, 1.9) + 3.7) - 0.5);
    let hue = (noise(p * vec2<f32>(0.5, 1.2) + 19.0) - 0.5) * 0.12;
    value += 0.34 * (noise(p * vec2<f32>(1.3, 11.0) + 11.0) - 0.5) * (1.0 - smoothstep(0.03, 0.12, px));
    value += 0.2 * (noise(p * vec2<f32>(3.1, 43.0) + 5.0) - 0.5) * (1.0 - smoothstep(0.008, 0.03, px));
    return albedo * value * vec3<f32>(1.0 + hue, 1.0, 1.0 - hue);
}

// A white base held down with a soft knee past 0.25 linear, so snow and limewash don't clip in a high sun.
fn art_white(c: vec3<f32>) -> vec3<f32> {
    let l = luma(c);
    return c * select(1.0, (0.25 + (l - 0.25) * 0.3) / l, l > 0.25);
}

// Greens leaned a little toward yellow at their own brightness (a fresh grass green, not a straw one), the rest a touch muted.
fn art_green(c: vec3<f32>) -> vec3<f32> {
    let l = luma(c);
    let muted = mix(vec3<f32>(l), c, 0.86);
    let lead = (c.g - max(c.r, c.b)) / max(c.g, 1e-4);
    let shifted = muted * mix(vec3<f32>(1.0), vec3<f32>(1.0, 1.0, 0.9), smoothstep(0.05, 0.4, lead));
    return shifted * (l / max(luma(shifted), 1e-5));
}

// terrain.gdshader's turf_detail at 2.2, 6 and 23 m tiles: clumps that hold out across the fields.
fn turf_texture(p: vec2<f32>) -> vec3<f32> {
    let t = vec3<f32>(textureSample(detail, linear_repeat, p / 2.2 + 0.71).r, textureSample(detail, linear_repeat, p / 6.0).r,
        textureSample(detail, linear_repeat, p / 23.0 + 0.37).r);
    return smoothstep(vec3<f32>(0.28), vec3<f32>(0.72), t);
}

// The pixel's footprint over a ground point: its size and steps across the screen, measured where derivatives work.
struct Footprint {
    px: f32,
    dx: vec2<f32>,
    dy: vec2<f32>,
};

fn footprint(p: vec2<f32>) -> Footprint {
    return Footprint(length(fwidth(p)), dpdx(p), dpdy(p));
}

struct Turf {
    color: vec3<f32>,
    tilt: vec2<f32>,  // its bump for the normal map
};

fn turf_clump(p: vec2<f32>, k_hand: f32) -> f32 {
    let stride = noise(p * vec2<f32>(0.9, 1.3) + 1.3);
    let hand = noise(p * vec2<f32>(3.1, 4.3) + 7.7);
    return mix(stride, stride * 0.55 + hand * 0.45, k_hand);
}

// Turf over a grass `base`: clumps a hand to a stride across, patches a shade lighter or darker, drifts of `bloom` (rgb,
// a its share), a touch more saturated near the eye, warmer into the sun. `tex` is turf_texture at p.
fn turf_paint(p: vec2<f32>, base: vec3<f32>, dist: f32, down: f32, toward_sun: f32, bloom: vec4<f32>, tex: vec3<f32>, f: Footprint) -> Turf {
    let px = f.px;
    let near = 1.0 - smoothstep(50.0, 380.0, dist);
    var value = 1.0 + 0.22 * (noise(p / 15.0 + 4.0) - 0.5) + 0.12 * (noise(p / 15.0 * vec2<f32>(1.0, 3.0) + 9.0) - 0.5);
    value += 0.3 * (tex.y - 0.5) + 0.3 * (tex.z - 0.5) + 0.16 * (tex.x - 0.5);
    let drift = noise(p / 8.5) * 0.55 + noise(p / 29.0 + 3.0) * 0.45;
    var c = base;
    c *= mix(vec3<f32>(1.0), vec3<f32>(1.16, 1.05, 0.8), 0.5 * smoothstep(0.5, 0.8, drift));
    // Lit tussocks go straw, the hollows between them cooler.
    c *= mix(vec3<f32>(1.0), vec3<f32>(1.14, 1.06, 0.78), 0.6 * smoothstep(0.6, 0.95, tex.y));
    c *= mix(vec3<f32>(1.0), vec3<f32>(0.88, 0.96, 0.94), 0.5 * smoothstep(0.4, 0.05, tex.y));
    c *= mix(vec3<f32>(1.0), vec3<f32>(0.86, 0.95, 0.88), 0.5 * smoothstep(0.5, 0.2, drift));
    let patches = noise(p / 4.0 + 13.0) * 0.65 + noise(p / 1.7 + 5.0) * 0.35;
    value += 0.26 * (patches - 0.5) * (1.0 - smoothstep(0.3, 1.2, px));
    c = mix(c, c * vec3<f32>(1.08, 1.04, 0.86), smoothstep(0.62, 0.8, patches) * 0.5 * (1.0 - smoothstep(0.3, 1.2, px)));
    let blooming = smoothstep(0.55, 0.82, noise(p / 9.0 + 21.0) * 0.7 + noise(p / 2.6 + 8.0) * 0.3);
    c = mix(c, bloom.rgb, blooming * bloom.a);
    var tilt = vec2<f32>(0.0);
    let fine_k = 1.0 - smoothstep(0.04, 0.3, px);
    if (fine_k > 0.0) {
        let k_hand = 1.0 - smoothstep(0.015, 0.08, px);
        let clump = turf_clump(p, k_hand);
        value += fine_k * 0.36 * (clump - 0.5);
        c = mix(c, c * vec3<f32>(0.8, 0.88, 0.96), smoothstep(0.42, 0.2, clump) * 0.7 * fine_k);
        c = mix(c, c * vec3<f32>(1.1, 1.06, 0.86), smoothstep(0.6, 0.82, clump) * 0.6 * fine_k);
        let straw = noise(p * vec2<f32>(1.9, 4.6) + 3.1);
        c *= mix(vec3<f32>(1.0), vec3<f32>(1.2, 1.1, 0.78), smoothstep(0.62, 0.85, straw) * 0.45 * fine_k);
        // The clumps' slope across the screen by finite differences, as dFdx would give it.
        let slope = vec2<f32>(turf_clump(p + f.dx, k_hand), turf_clump(p + f.dy, k_hand)) - clump;
        tilt = slope / max(px, 1e-3) * 0.35 * fine_k;
        let k3 = 1.0 - smoothstep(0.006, 0.03, px);
        if (k3 > 0.0) {
            value *= 1.0 + 0.22 * (noise(vec2<f32>(p.x * 3.0 + noise(p * 0.5) * 2.0, p.y * 14.0)) - 0.5) * k3;
            let cell = floor(p * 5.0);
            let h = fract(sin(dot(cell, vec2<f32>(41.3, 289.1))) * 43758.5453);
            let bloom_drift = smoothstep(0.45, 0.75, noise(p * 0.15 + 2.7));
            let petal = smoothstep(0.09, 0.05, length(fract(p * 5.0) - 0.5)) * step(1.0 - 0.12 * bloom_drift, h)
                * (1.0 - smoothstep(0.012, 0.03, px));
            let flower = select(select(vec3<f32>(0.95, 0.78, 0.2), vec3<f32>(0.95, 0.93, 0.84), fract(h * 37.0) > 0.45),
                vec3<f32>(0.86, 0.42, 0.6), h > 0.99);
            c = mix(c, flower / max(value, 0.5), petal * 0.9);
        }
    }
    let l = luma(c);
    c = max(vec3<f32>(0.0), vec3<f32>(l) + (c - vec3<f32>(l)) * mix(1.0, 1.12, near));
    value *= mix(1.0, 0.72, near * mix(0.45, 1.0, smoothstep(0.0, 0.45, down)) * 0.6);
    c *= mix(vec3<f32>(1.0), vec3<f32>(1.1, 1.06, 0.72) * 1.25, near * toward_sun * toward_sun * 0.5);
    return Turf(c * value, tilt);
}

// Rain on the ground: wet surfaces darken and gloss, puddles gather in the dips of sealed ground, rain rings them.
// `porous` 0 for asphalt and stone, 1 for grass and earth.
fn wet_ground(p: vec2<f32>, porous: f32, albedo: ptr<function, vec3<f32>>, rough: ptr<function, f32>, nmap: ptr<function, vec3<f32>>) {
    let wetness = g.haze.z;
    if (wetness < 0.002) {
        return;
    }
    *albedo *= mix(1.0, mix(0.58, 0.8, porous), wetness);
    *rough = mix(*rough, mix(0.16, 0.6, porous), wetness);
    *nmap = mix(*nmap, vec3<f32>(0.5, 0.5, 1.0), wetness * (1.0 - porous) * 0.5);
    let dips = noise(p * 0.22) * 0.65 + noise(p * 0.9 + 3.7) * 0.35;
    let puddle = smoothstep(0.6, 0.66, dips + wetness * 0.08 - porous * 0.3) * smoothstep(0.4, 1.0, wetness);
    if (puddle <= 0.0) {
        return;
    }
    *albedo = mix(*albedo, *albedo * 0.55, puddle);
    *rough = mix(*rough, 0.02, puddle);
    let cell = floor(p * 2.0);
    let f = fract(p * 2.0) - 0.5;
    let phase = fract(g.sun_color.w * 1.2 + noise(cell * 7.3) * 9.0);
    let ring = sin((length(f) - phase * 0.5) * 40.0) * (1.0 - phase) * step(length(f), phase * 0.5) * g.haze.w;
    let slope = normalize(f + 1e-4) * ring * 0.25;
    *nmap = mix(*nmap, vec3<f32>(0.5 + slope * 0.5, 1.0), puddle);
}

// A Godot NORMAL_MAP (0-1, flat at 0.5, 0.5, 1) laid on `n` along tangent `t` and binormal `b`.
fn normal_mapped(n: vec3<f32>, t: vec3<f32>, b: vec3<f32>, nmap: vec3<f32>) -> vec3<f32> {
    let xy = nmap.xy * 2.0 - 1.0;
    let z = sqrt(max(1.0 - dot(xy, xy), 0.0));
    return normalize(t * xy.x + b * xy.y + n * z);
}

// ---- The app's model parts (look.gd's part_material, climbs.gd's material), each Zephyr World's own shader. ----

const PLASTER = vec3<f32>(0.8481, 0.7678, 0.6209);
const TRIM = vec3<f32>(0.8900, 0.8689, 0.7874);
const TILE = vec3<f32>(0.5071, 0.0732, 0.0245);
const TILE_DARK = vec3<f32>(0.2140, 0.0331, 0.0174);
const SLATE = vec3<f32>(0.0470, 0.0470, 0.0550);
const CLAY_BRICK = vec3<f32>(0.2429, 0.1065, 0.0684);
const SKY_TINT = vec3<f32>(0.2633, 0.4200, 0.6038);
const ROOM = vec3<f32>(0.0331, 0.0245, 0.0174);

// A wall's own coordinates: along whichever horizontal axis it faces across, and up.
fn wall_side(world: vec3<f32>, n: vec3<f32>) -> vec2<f32> {
    return vec2<f32>(select(world.x, world.z, abs(n.x) > abs(n.z)), world.y);
}

// look.gd's FACADES: limewash colours for house fronts, picked by where each house stands (multiplied, not sRGB).
fn facade(origin: vec3<f32>) -> vec3<f32> {
    var washes = array<vec3<f32>, 8>(vec3<f32>(1.12, 1.12, 1.1), vec3<f32>(1.08, 1.0, 0.82), vec3<f32>(1.1, 0.86, 0.56),
        vec3<f32>(1.08, 0.83, 0.78), vec3<f32>(0.8, 0.9, 1.0), vec3<f32>(0.86, 0.96, 0.76), vec3<f32>(1.02, 0.72, 0.56),
        vec3<f32>(0.76, 0.74, 0.71));
    let pick = abs(i32(origin.x * 0.37) * 31 + i32(origin.z * 0.29) * 17) % 8;
    return washes[pick];
}

// Limewashed walls (plaster.gdshader): each house its own wash over one plaster, brushed on; trim (alpha 0) stays white.
@fragment
fn fs_plaster(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    if (SIGHTED && sighted(in.clip.xy, in.world)) {
        discard;
    }
    let side = wall_side(in.world, normalize(in.normal));
    let px = pixel_metres(side);
    let washed = in.color.a > 0.25 && in.color.a < 0.75;
    let house_wash = min(select(vec3<f32>(1.0), facade(in.origin), washed), vec3<f32>(1.15)) * in.color.rgb;
    let wall = paint_strokes(art_white(PLASTER * house_wash), side, px);
    let albedo = mix(art_white(TRIM), wall, step(0.25, in.color.a));
    return shade(in, front, albedo, in.normal, 0.9, 0.5, 0u);
}

// Fired clay (clay.gdshader): tiled roofs, each house its own tile, and brick on the walls; alpha / 64 picks the
// island's tiles (0 the default, 1 the Ventoux, 2 the Alps, 3 Flanders).
@fragment
fn fs_clay(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    if (SIGHTED && sighted(in.clip.xy, in.world)) {
        discard;
    }
    let wn = normalize(in.normal);
    let side = wall_side(in.world, wn);
    let roof_px = pixel_metres(in.world.xz);
    let side_px = pixel_metres(side);
    let uv_px = pixel_metres(in.uv);
    let a8 = u32(round(in.color.a * 255.0));
    let palette = a8 / 64u;
    // Alpha's 16 marks a modelled building, one instance each: its shade goes by its origin, not a 9 m grid.
    let cell = select(floor(in.world.xz / 9.0), floor(in.origin.xz), (a8 & 16u) != 0u);
    // climbs.gd's TILES: new, old and the odd slate or dark roof, island by island.
    var tiles = array<vec3<f32>, 12>(TILE, TILE_DARK, SLATE,
        vec3<f32>(0.4770, 0.1329, 0.0470), vec3<f32>(0.2738, 0.0732, 0.0331), vec3<f32>(0.2140, 0.1065, 0.0637),
        vec3<f32>(0.0732, 0.0732, 0.0835), vec3<f32>(0.0397, 0.0397, 0.0470), vec3<f32>(0.1065, 0.0550, 0.0331),
        vec3<f32>(0.3185, 0.0550, 0.0245), vec3<f32>(0.1626, 0.0331, 0.0196), vec3<f32>(0.0397, 0.0397, 0.0470));
    let i = min(palette, 3u) * 3u;
    let wall = smoothstep(0.5, 0.3, abs(wn.y));
    let house = hash(cell);
    var roof = select(select(tiles[i + 2u] * mix(0.9, 1.1, house), tiles[i + 1u], house < 0.8),
        mix(tiles[i], tiles[i + 1u], house / 0.55 * 0.5), house < 0.55);
    // Alpha's 32 marks Limburg: slate grey-blue where palette 2 asks for slate, else pantiles, orange or red by village.
    if ((a8 & 32u) != 0u) {
        let village = hash(floor(in.origin.xz / 420.0) + 7.0);
        let pantile = select(vec3<f32>(0.5500, 0.1500, 0.0420), vec3<f32>(0.4000, 0.0780, 0.0300), village < 0.5);
        let slate = vec3<f32>(0.0700, 0.0800, 0.1000);
        roof = select(pantile, slate, palette == 2u) * mix(0.9, 1.08, house);
    }
    roof = paint_strokes(roof, in.world.xz * vec2<f32>(1.0, 0.5), roof_px);
    let t = in.uv * vec2<f32>(4.0, 3.2);
    let row = floor(t.y);
    let f = fract(vec2<f32>(t.x + 0.5 * gmod(row, 2.0), t.y));
    let k = fade(uv_px, 4.0);
    roof *= mix(1.0, mix(0.95, 1.05, hash(floor(vec2<f32>(t.x + 0.5 * gmod(row, 2.0), row)))) * mix(0.82, 1.0, smoothstep(0.0, 0.25, f.y)), k);
    let course = smoothstep(0.0, 0.12, abs(fract(side.y / 0.065) - 0.5) - 0.38) * fade(side_px, 15.0);
    let walls = paint_strokes(CLAY_BRICK * mix(0.88, 1.08, hash(cell + 3.0)), side, side_px) * (1.0 - 0.22 * course);
    let albedo = mix(roof, walls, wall);
    // Each course of tiles lifts at its lower lip.
    let nmap = mix(vec3<f32>(0.5, 0.5 + (1.0 - smoothstep(0.0, 0.25, f.y)) * 0.25 * k, 1.0), vec3<f32>(0.5, 0.5, 1.0), wall);
    let p2 = cross(dpdy(in.world), wn);
    let p1 = cross(wn, dpdx(in.world));
    let tb = p2 * dpdx(in.uv).y + p1 * dpdy(in.uv).y;
    let n = normal_mapped(wn, normalize(cross(tb, wn) + 1e-6), normalize(tb + 1e-6), nmap);
    return shade(in, front, albedo, n, mix(0.7, 0.9, wall), 0.5, 0u);
}

// For coursed stone: x the block's shade, y how far into a joint (1 in the mortar).
fn ashlar(p: vec2<f32>, size: vec2<f32>, px: f32) -> vec2<f32> {
    let row = floor(p.y / size.y);
    let len = size.x * mix(0.8, 1.25, hash(vec2<f32>(row, 7.0)));
    let u = p.x / len + 0.5 * row + hash(vec2<f32>(row, 3.0));
    let cell = vec2<f32>(floor(u), row);
    let du = min(fract(u), 1.0 - fract(u)) * len;
    let dv = min(fract(p.y / size.y), 1.0 - fract(p.y / size.y)) * size.y;
    let joint = (1.0 - smoothstep(0.01, 0.025, min(du, dv))) * fade(px, 1.0 / size.y);
    return vec2<f32>(hash(cell), joint);
}

// For rubble: x the stone's shade, y its warmth, z how far into a joint. Stretched cells, so stones lie on their beds.
fn rubble_stone(p: vec2<f32>, px: f32) -> vec3<f32> {
    let q = p * vec2<f32>(3.0, 4.8);
    let cell = floor(q);
    var f1 = 8.0;
    var f2 = 8.0;
    var best = vec2<f32>(0.0);
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let c = cell + vec2<f32>(f32(i), f32(j));
            let site = c + vec2<f32>(hash(c), hash(c + 17.3)) * 0.8 + 0.1;
            let d = length((q - site) * vec2<f32>(1.0, 1.25));
            if (d < f1) {
                f2 = f1;
                f1 = d;
                best = c;
            } else if (d < f2) {
                f2 = d;
            }
        }
    }
    let joint = (1.0 - smoothstep(0.06, 0.18, f2 - f1)) * fade(px, 4.8);
    return vec3<f32>(hash(best + 3.1), hash(best + 9.7), joint);
}

// Laid stone (stone.gdshader). Alpha / 32 picks it: 0 weathered faceted stone, 1-3 hand-laid rubble (the Ventoux's
// limestone, the Alps' granite, Flanders'), 4 the harbour's ashlar, 5-6 timber boards (the Alps', elsewhere).
@fragment
fn fs_stone(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    if (SIGHTED && sighted(in.clip.xy, in.world)) {
        discard;
    }
    let code = u32(round(in.color.a * 255.0 / 32.0));
    let wn = normalize(in.normal);
    var face = normalize(cross(dpdx(in.world), dpdy(in.world)));
    face *= sign(dot(face, wn));
    var stone = vec3<f32>(0.6, 0.59, 0.55);
    var tint = vec3<f32>(1.0);
    var scale = 2.0;
    var facet = 0.0;
    var block = vec2<f32>(1.15, 0.46);
    if (code == 0u) {
        facet = 0.8;
    } else if (code <= 3u) {
        tint = select(select(vec3<f32>(0.98, 0.92, 0.84), vec3<f32>(0.78, 0.82, 0.88), code == 2u), vec3<f32>(1.1, 1.08, 1.08), code == 1u);
    } else if (code == 4u) {
        tint = vec3<f32>(0.92, 0.95, 1.0);
        scale = 1.6;
    } else {
        stone = select(vec3<f32>(0.52, 0.4, 0.29), vec3<f32>(0.44, 0.34, 0.25), code == 5u);
        block = vec2<f32>(5.0, 0.2);
    }
    let coursed = code >= 4u;
    let rubble = code >= 1u && code <= 3u;
    let n = normalize(mix(wn, face, facet));
    var w = pow(abs(n), vec3<f32>(4.0));
    w /= w.x + w.y + w.z;
    let side = wall_side(in.world, n);
    let paint_uv = select(side, in.world.xz, w.y > 0.5);
    let px = pixel_metres(in.world.xz);
    let base = srgb_to_linear(stone) * srgb_to_linear(tint);
    // Each split face its own shade by its facing, a warm or cool cast, broad weathering down the wall.
    let q = floor(face * 3.0 + 0.5);
    let facet_shade = mix(1.0, mix(0.84, 1.14, hash(q.xy + q.z * 7.0 + floor(in.world.xz / scale))), facet);
    var albedo = base * facet_shade * mix(0.88, 1.06, noise(paint_uv / (scale * 3.0)));
    albedo = paint_strokes(albedo, paint_uv / scale * 2.0, px);
    var rough = 0.9;
    var bumped = n;
    if (coursed) {
        let cut = select(ashlar(side, block, px), ashlar(in.world.xz, vec2<f32>(1.0, 0.75), px), w.y > 0.5);
        albedo = base * mix(0.82, 1.12, cut.x) * mix(0.9, 1.04, noise(paint_uv * 0.4));
        albedo = paint_strokes(albedo, paint_uv * 1.5, px);
        albedo = mix(albedo, base * 0.62, cut.y);
    }
    if (rubble) {
        let s = select(rubble_stone(side, px), ashlar(in.world.xz, vec2<f32>(0.45, 0.6), px).xyy * vec3<f32>(1.0, 0.0, 1.0), w.y > 0.5);
        let rock = base * mix(vec3<f32>(0.96, 0.98, 1.03), vec3<f32>(1.05, 1.0, 0.94), s.y);
        albedo = paint_strokes(rock * mix(0.84, 1.1, s.x), paint_uv * 1.5, px) * mix(1.0, 0.6, s.z);
        rough = mix(0.88, 1.0, s.z);
        // Each stone's face bulges a little off the wall's plane, gone where its joints fade.
        let tilt = vec3<f32>(hash(vec2<f32>(s.x, 1.0)) - 0.5, hash(vec2<f32>(s.y, 2.0)) - 0.5, hash(vec2<f32>(s.x, s.y)) - 0.5);
        bumped = normalize(n + (tilt - n * dot(tilt, n)) * 0.5 * (1.0 - w.y) * (1.0 - s.z) * fade(px, 4.8));
    }
    // Rain darkens the stone and glosses it a little; walls don't pool it.
    albedo *= mix(1.0, 0.68, g.haze.z);
    rough = mix(rough, 0.45, g.haze.z);
    return shade(in, front, albedo, bumped, rough, 0.5, 0u);
}
