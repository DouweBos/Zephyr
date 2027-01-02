// The road (road.gdshader): surfaces, classes, lines and verges as clean colour with soft low-frequency wear; setts,
// bricks and planks drawn, joints fading before they could shimmer. UV.x metres across (signed) + 20 per surface (0
// asphalt, 1 rough, 2 cobbles, 3 gravel, 4 bricks, 5 boardwalk) + 160 per class (0 boulevard, 1 country, 2 lane, 3 pass,
// 4 coast, 5 dyke, 6 polder, 7 main: a boulevard out of town, 8 gate: a main road through a portal gate, its centre line
// solid so it runs on unbroken into the far side); UV.y metres along. Concrete slabs are asphalt's slot in classes 9 on
// (meshes `road_profile::CONCRETE_CLASS`), and a junction patch's paving 6. Gravel's grades and tracks are gravel's slot
// in classes 20 on (`road_profile::GRAVEL_CLASS`): 3 x grade (0 fine, 1 hardpack, 2 chunky, 3 sand, 4 forest) + track
// (0 none, 1 doubletrack, 2 narrow).

const ASPHALT = vec3<f32>(0.0540, 0.0590, 0.0720);
const ASPHALT_PATCH = vec3<f32>(0.0440, 0.0462, 0.0530);
// Grey stone chippings on the shoulder, so the road's edge reads clean rather than as a muddy strip.
const CHIPPINGS = vec3<f32>(0.1500, 0.1450, 0.1320);
const LINE_COLOR = vec3<f32>(0.7600, 0.7600, 0.7400);
const LANE_RED = vec3<f32>(0.1789, 0.0529, 0.0509);
const BRICK = vec3<f32>(0.2140, 0.1065, 0.0684);
const SETT = vec3<f32>(0.2633, 0.2530, 0.2330);
const GRAVEL = vec3<f32>(0.2140, 0.1706, 0.1128);
const PLANK = vec3<f32>(0.1873, 0.1193, 0.0732);
const CONCRETE = vec3<f32>(0.5705, 0.5542, 0.5071);
const PAVER = vec3<f32>(0.2330, 0.1193, 0.0783);
const MARSH_WATER = vec3<f32>(0.0100, 0.0331, 0.0272);

// Value noise on an integer hash: `hash`'s sin loses all precision kilometres along a road, flattening fine noise there
// to one value.
fn ihash(p: vec2<f32>) -> f32 {
    var h = (bitcast<u32>(i32(p.x)) * 0x27d4eb2du) ^ (bitcast<u32>(i32(p.y)) * 0x165667b1u);
    h = (h ^ (h >> 15u)) * 0x2c1b3c6du;
    h = (h ^ (h >> 12u)) * 0x297a2d39u;
    return f32(h ^ (h >> 15u)) / 4294967295.0;
}

fn fine_noise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    return mix(mix(ihash(i), ihash(i + vec2<f32>(1.0, 0.0)), u.x), mix(ihash(i + vec2<f32>(0.0, 1.0)), ihash(i + vec2<f32>(1.0, 1.0)), u.x), u.y);
}

// Laid units of `size` metres in running bond, `irregular` 1 for hand-laid courses: x the unit's shade, y how far into
// a joint (faded with distance), zw the bump's tilt across and along.
// Brick-red asphalt with the grey's grain (a little stronger), polished in the tyre track and grimy at its edges.
fn red_asphalt(grey: vec3<f32>, rp: vec2<f32>, tyre: f32, edge: f32) -> vec3<f32> {
    let hue = mix(vec3<f32>(1.0), vec3<f32>(0.93, 1.06, 1.1), noise(rp * vec2<f32>(0.12, 0.05) + 3.0));
    var c = max(1.0 + (grey / ASPHALT - 1.0) * 1.4, vec3<f32>(0.2)) * LANE_RED * hue * mix(0.94, 1.05, noise(rp * 0.3));
    c *= 1.0 - 0.18 * smoothstep(0.3, 0.06, tyre) * (0.6 + 0.4 * noise(vec2<f32>(rp.y * 0.2, rp.x * 3.0)));
    let grime = (1.0 - smoothstep(0.04, 0.4, edge)) * (0.55 + 0.45 * noise(vec2<f32>(rp.y * 0.3, rp.x * 2.0)));
    return mix(c, c * vec3<f32>(0.86, 0.84, 0.76), grime);
}

// A town street's gutter `off` metres from the kerb: two rows of grey concrete setts 15 cm wide and 20 cm long, their
// joints fading with distance; alpha is where the gutter lies.
fn gutter_setts(along: f32, off: f32, px: f32, dist: f32) -> vec4<f32> {
    let s = units(vec2<f32>(along, off), vec2<f32>(0.2, 0.15), 0.014, 0.0, px);
    let near = 1.0 - smoothstep(6.0, 20.0, dist);
    let c = CONCRETE * 0.62 * mix(1.0, mix(0.88, 1.08, s.x), fade(px, 5.0)) * mix(1.0, 0.7, s.y * near);
    return vec4<f32>(c, step(0.0, off) * step(off, 0.3));
}

fn units(p: vec2<f32>, size_in: vec2<f32>, joint_width: f32, irregular: f32, px: f32) -> vec4<f32> {
    var size = size_in;
    let row = floor(p.y / size.y);
    size.x *= mix(1.0, mix(0.8, 1.25, hash(vec2<f32>(row, 5.0))), irregular);
    let q = vec2<f32>(p.x / size.x + 0.5 * gmod(row, 2.0) + hash(vec2<f32>(row, 3.0)) * mix(0.2, 1.0, irregular), p.y / size.y);
    let cell = floor(q);
    let f = fract(q);
    let d = min(f, 1.0 - f) * size;
    let k = fade(px, 1.0 / min(size.x, size.y));
    let joint = (1.0 - smoothstep(joint_width * 0.5, joint_width, min(d.x, d.y))) * k;
    var tilt = (f - 0.5) * 2.0;
    tilt = tilt * tilt * tilt * k;
    return vec4<f32>(hash(cell), joint, tilt);
}

// Fatigue cracking: the edges of irregular cells under a metre across, and which cell is nearest.
fn crack_net(rp: vec2<f32>) -> vec3<f32> {
    let q = rp * vec2<f32>(1.4, 0.9);
    let qc = floor(q);
    let qf = fract(q);
    var f1 = 8.0;
    var f2 = 8.0;
    var near_cell = vec2<f32>(0.0);
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let o = vec2<f32>(f32(i), f32(j));
            let r = o + vec2<f32>(hash(qc + o), hash(qc + o + 4.1)) * 0.9 - qf;
            let dd = dot(r, r);
            if (dd < f1) {
                f2 = f1;
                f1 = dd;
                near_cell = qc + o;
            } else if (dd < f2) {
                f2 = dd;
            }
        }
    }
    return vec3<f32>((sqrt(f2) - sqrt(f1)) * 0.5 / 1.15, near_cell);
}

@fragment
fn fs_road(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    riders_cast = true;
    let surface = floor((in.uv.x + 10.0) / 20.0);
    let raw_kind = i32(gmod(surface, 8.0) + 0.5);
    // A junction piece's patch (6) carries its paving in the class slot and is laid out in island metres, no lines or
    // kerbs; paint on it (7) is line colour over the asphalt, laid out in island metres too (its uvs are constant).
    let junction_patch = raw_kind == 6;
    let painted = raw_kind == 7;
    var x = in.uv.x - 20.0 * surface;
    // Paint keeps its own metres across in its u, as the town gutters use.
    let paint_x = x;
    var cls = i32(floor((surface + 0.5) / 8.0));
    var kind = raw_kind;
    var along = in.uv.y;
    if (junction_patch) {
        kind = cls;
        cls = 1;
    }
    var grade = 0;
    var track = 0;
    if (!junction_patch && !painted && kind == 3 && cls >= 20) {
        grade = (cls - 20) / 3;
        track = (cls - 20) % 3;
        cls = 2;
    }
    var concrete = false;
    if (junction_patch && kind == 6) {
        kind = 0;
        concrete = true;
    }
    if (!junction_patch && !painted && cls >= 9) {
        cls -= 9;
        concrete = true;
    }
    if (junction_patch || painted) {
        x = in.world.x;
        along = -in.world.z;
    }
    let lane_road = cls != 0;
    let gate_road = cls == 8;
    let main_road = cls == 7 || gate_road;
    let hw = select(select(select(select(select(select(3.0, 2.9, cls == 5), 3.3, cls == 4), 2.9, cls == 3), 2.1, cls == 2), 3.0, cls == 1), 4.6, cls == 0 || main_road);
    let kerbed = !junction_patch && !painted && select((cls == 1 || cls == 6 || main_road) && (kind == 2 || kind == 4), kind != 3 && kind != 5, cls == 0);
    let across = select(abs(x), 0.0, junction_patch || painted);
    let rp = vec2<f32>(x, along);
    let dist = length(in.world - g.camera.xyz);
    let close = 1.0 - smoothstep(8.0, 30.0, dist);
    let flat_n = vec3<f32>(0.5, 0.5, 1.0);
    // Derivatives up front: the surfaces below branch on what the uvs say.
    let px = length(fwidth(rp));
    let ground = footprint(in.world.xz);
    let tex = turf_texture(in.world.xz);
    let n0 = normalize(in.normal);
    let dp1 = dpdx(in.world);
    let dp2 = dpdy(in.world);
    let duv1 = dpdx(rp);
    let duv2 = dpdy(rp);

    // Asphalt: roller streaks, older and newer stretches, flecked with aggregate as the eye comes close.
    let rollers = noise(vec2<f32>(x * 0.6, along * 0.05)) - 0.5;
    let age = noise(vec2<f32>(x * 0.3, along * 0.03) + 5.0) - 0.5;
    let fp = rp;
    let fleck = 0.36 * (fine_noise(fp * 45.0) - 0.5) * (1.0 - smoothstep(0.004, 0.016, px))
        + 0.22 * (fine_noise(fp * 13.0 + 3.0) - 0.5) * (1.0 - smoothstep(0.012, 0.05, px));
    let stretch = noise(vec2<f32>(x * 0.08, along * 0.018) + 11.0) - 0.5;
    let mottle = noise(rp * vec2<f32>(0.7, 0.35) + 2.0) - 0.5;
    // Fine aggregate still reads as grain at chase distance (5-15 m), fading out before it could shimmer.
    let grain_k = 1.0 - smoothstep(0.03, 0.09, px);
    let grain = (fine_noise(fp * 7.0 + 13.0) - 0.5) * grain_k;
    var albedo = ASPHALT * (0.93 + rollers * 0.3 + age * 0.2 + stretch * 0.26 + mottle * 0.14 + fleck + grain * 0.14);
    // Tyres polish two paths down each lane; oil darkens a band down its middle.
    let narrow = cls == 2 || cls == 5;
    let lane_w = select(select(hw, hw * 2.0, narrow), 2.84, cls == 0 || main_road);
    let lane_x = select(abs(across - lane_w * 0.5), across, narrow);
    let tracks = smoothstep(0.55, 0.15, abs(lane_x - 0.8)) * (0.55 + 0.45 * noise(vec2<f32>(along * 0.1, x)));
    let drips = smoothstep(0.45, 0.05, lane_x) * (0.45 + 0.55 * smoothstep(0.3, 0.7, noise(vec2<f32>(along * 0.4, x * 3.0))));
    albedo *= (1.0 + 0.16 * tracks) * (1.0 - 0.17 * drips);
    let bump = vec2<f32>(fine_noise(fp * 9.0 + 21.0), fine_noise(fp * 9.0 + 37.0)) - 0.5;
    var nmap = select(flat_n, normalize(vec3<f32>(bump * 0.18 * grain_k, 1.0)) * 0.5 + 0.5, kind <= 1);
    var rough = 0.82 - 0.12 * tracks;
    let wear = noise(rp * 0.6);
    let paved = (kind == 0 || kind == 1 || kind == 4) && !junction_patch;
    if (kind <= 1 && across < hw && !concrete) {
        // Repairs: patches of newer, darker tar with wandering, feathered edges.
        let half_lane = lane_w * 0.5;
        let pcell = floor(vec2<f32>(along / 7.0, (x + 10.0) / half_lane));
        let pf = vec2<f32>(fract(along / 7.0) * 7.0, fract((x + 10.0) / half_lane) * half_lane);
        let pick = hash(pcell + 17.0);
        let lo = vec2<f32>(0.6 + 2.0 * hash(pcell + 3.0), 0.2);
        let hi = vec2<f32>(4.0 + 2.6 * hash(pcell + 5.0), half_lane - 0.2);
        let fray = (noise(rp * 1.1) - 0.5) * 0.5 + (noise(rp * 4.0) - 0.5) * 0.12;
        let inside = min(pf - lo, hi - pf) + fray;
        let in_patch = step(0.86, pick) * smoothstep(-0.25 - px, 0.45 + px, min(inside.x, inside.y));
        albedo = mix(albedo, albedo * mix(0.93, 0.97, hash(pcell + 8.0)) * (0.97 + 0.06 * noise(rp * 0.8)), in_patch);
        // Crack seals along the centre joint, across the lane here and there, and in a loose network.
        let seal_k = 1.0 - smoothstep(0.02, 0.06, px);
        if (seal_k > 0.0) {
            let joint = abs(x + (noise(vec2<f32>(along * 0.2, 1.0)) - 0.5) * 0.12);
            let cross_at = abs(fract(along / 13.0 + noise(vec2<f32>(x * 0.3, floor(along / 13.0))) * 0.08) - 0.5) * 13.0;
            let cross_on = step(0.55, hash(vec2<f32>(floor(along / 13.0 + 0.5), 9.0)));
            let net = crack_net(rp);
            let net_on = smoothstep(0.82, 0.9, noise(rp * 0.06 + 7.0)) * step(0.35, hash(net.yz + 9.0)) * (0.3 + 0.7 * tracks)
                * select(1.0, 1.25, kind == 1) * 0.7;
            let w = 0.014;
            var seal = max(max(smoothstep(w + px, w - px * 0.5, joint) * step(0.6, noise(vec2<f32>(along * 0.05, 3.0))),
                smoothstep(w + px, w - px * 0.5, cross_at) * cross_on),
                smoothstep(w + px, w - px * 0.5, net.x) * min(net_on, 1.0));
            seal *= seal_k * clamp(2.0 * w / max(px, 1e-4), 0.0, 1.0);
            albedo = mix(albedo, ASPHALT * 0.6, seal * 0.2);
            rough = mix(rough, 0.6, seal * 0.4);
        }
        // Road grime toward the edge: dust and leaf litter over the last half metre.
        let grime = (1.0 - smoothstep(0.15, 0.7, hw - across)) * (0.6 + 0.4 * noise(vec2<f32>(along * 0.25, x * 2.0)));
        albedo = mix(albedo, albedo * vec3<f32>(1.08, 1.0, 0.86) * 0.92, grime * 0.6);
    }

    if (kind == 1) {
        // Rough asphalt: darker, patched in squares, tar in its cracks.
        albedo = mix(albedo, ASPHALT_PATCH, 0.45);
        let cell = floor(vec2<f32>(along / 6.0, (x + 8.0) / 2.2));
        let cf = vec2<f32>(fract(along / 6.0) * 6.0, fract((x + 8.0) / 2.2) * 2.2);
        let wander = (noise(rp * 1.2 + 3.0) - 0.5) * 0.45;
        let e = min(min(cf.x - 0.9, 6.0 - cf.x), min(cf.y, 1.87 - cf.y)) + wander;
        let patched = step(0.6, hash(cell)) * smoothstep(-0.2 - px, 0.4 + px, e);
        albedo = mix(albedo, albedo * mix(0.9, 0.96, hash(cell + 2.0)), patched);
        // Tar in the cracks: broken into short runs, as an unbroken iso-line read as contour lines drawn on the road.
        let runs = smoothstep(0.62, 0.7, noise(rp * 0.45 + 11.0)) * smoothstep(0.3, 0.45, noise(vec2<f32>(along * 0.7, x * 0.7) + 5.0));
        let crack = smoothstep(0.02, 0.0, abs(noise(rp * 1.3) - 0.5)) * runs * step(across, 4.4) * fade(px, 6.0);
        albedo *= 1.0 - 0.3 * crack;
        rough = 0.9;
    }

    if (concrete && across < hw + 0.05) {
        // Concrete slabs (betonplaten): pale weathered slabs 4.5 m long, split down the middle, tar in the joints,
        // each slab its own shade with lichen and tyre grime, chipped at the edges and grass in the outer joints.
        let cell = vec2<f32>(floor(along / 4.5), select(sign(x), floor(x / 3.0), junction_patch));
        let fa = fract(along / 4.5) * 4.5;
        let joint_d = min(min(fa, 4.5 - fa), select(abs(x), abs(fract(x / 3.0) - 0.5) * 3.0 + 9.0, junction_patch));
        let k = fade(px, 0.5);
        let joint = (1.0 - smoothstep(0.012, 0.03 + px, joint_d)) * k;
        let shade = mix(0.86, 1.08, hash(cell + 41.0));
        var slab = CONCRETE * 0.72 * shade * mix(0.92, 1.05, noise(rp * 0.35));
        let lichen = smoothstep(0.62, 0.8, noise(rp * 0.9 + hash(cell) * 9.0)) * 0.35;
        slab = mix(slab, slab * vec3<f32>(0.86, 0.9, 0.74), lichen);
        slab *= 1.0 - 0.12 * tracks;
        let chip = smoothstep(0.25, 0.0, hw - across) * smoothstep(0.55, 0.75, noise(vec2<f32>(along * 1.3, x * 2.0)));
        slab = mix(slab, VERGE_GREEN * 1.2, chip * 0.7);
        let grassy = smoothstep(0.55, 0.8, noise(vec2<f32>(along * 0.2, x * 0.5))) * smoothstep(1.2, 2.2, across);
        albedo = mix(slab, mix(ASPHALT * 0.7, VERGE_GREEN, grassy), joint);
        albedo = paint_strokes(albedo, rp, px * 4.0);
        nmap = mix(flat_n, normalize(vec3<f32>(0.0, (fa - 2.25) * 0.01, 1.0)) * 0.5 + 0.5, close);
        rough = mix(0.88, 0.95, joint) - 0.06 * tracks;
    } else if (kind == 4 && across < hw - 0.06) {
        // Bricks: klinkers in one warm colour, each a shade off its neighbours, the joints only a hint.
        let b = units(vec2<f32>(along, x), vec2<f32>(0.21, 0.1), 0.012, 0.0, px);
        let near_bricks = 1.0 - smoothstep(6.0, 18.0, dist);
        albedo = BRICK * mix(1.0, mix(0.84, 1.1, b.x), fade(px, 5.0) * mix(0.4, 1.0, near_bricks)) * mix(1.0, 0.62, b.y * near_bricks);
        albedo = paint_strokes(albedo, rp, px * 4.0) * mix(0.94, 1.04, noise(rp * 0.25));
        nmap = mix(flat_n, normalize(vec3<f32>(b.w, b.z, 6.0)) * 0.5 + 0.5, close);
        rough = 0.85 - 0.08 * tracks;
        if (kerbed) {
            // The gutter: two rows of grey concrete setts along the kerb, edging the street as a line would.
            let g = gutter_setts(along, hw - 0.06 - across, px, dist);
            albedo = mix(albedo, g.rgb, g.a);
            rough = mix(rough, 0.8, g.a);
        }
    } else if (paved && lane_road) {
        let lined = select(0.0, 1.0, cls == 3 || cls == 4 || main_road);
        let centre = smoothstep(0.07, 0.055, across) * max(step(fract(along / select(9.0, 6.0, cls == 1)), select(select(0.45, 0.4, main_road), 0.3, cls == 1)), select(0.0, 1.0, gate_road))
            * select(lined * (0.85 + 0.15 * wear), 0.5 + 0.3 * wear, cls == 1);
        // A crisp edge line on every lined lane, 11 cm wide, a hand's width in from the edge; a polder road's dashed
        // (3 m on, 3 m off) as Dutch 60 km/h roads are marked; none beside a dyke's red strips.
        var edge_line = smoothstep(hw - 0.29, hw - 0.27, across) * smoothstep(hw - 0.16, hw - 0.18, across) * (0.9 + 0.1 * wear);
        edge_line *= select(select(1.0, step(fract(along / 6.0), 0.5), cls == 6), 0.0, cls == 5);
        if (main_road) {
            // Out of town a boulevard's lanes end at a crisp edge line where its cycle lanes were, a grey paved
            // shoulder beyond it out to the edge.
            edge_line = smoothstep(2.84, 2.86, across) * smoothstep(3.0, 2.98, across) * (0.9 + 0.1 * wear);
        }
        if (cls == 5) {
            // A dyke's red cycle strips (fietsstroken) from 1.45 m out to the edge, split from the grey middle by a
            // short dashed line, 1 m on and 1 m off.
            let strip = smoothstep(1.44, 1.48, across);
            albedo = mix(albedo, red_asphalt(albedo, rp, abs(across - 2.2), min(across - 1.46, hw - across)), strip);
            rough = mix(rough, rough + 0.04, strip);
            let dash = smoothstep(1.34, 1.36, across) * smoothstep(1.46, 1.44, across) * step(fract(along / 2.0), 0.5);
            edge_line = max(edge_line, dash * (0.85 + 0.15 * wear));
        }
        albedo = mix(albedo, LINE_COLOR, max(centre, edge_line));
        rough = mix(rough, 0.6, max(centre, edge_line));
        // The tarmac's last few centimetres darker, loose grit just inside it.
        let in_edge = hw - across;
        albedo *= 1.0 - 0.45 * (1.0 - smoothstep(0.0, 0.08 + 0.1 * noise(vec2<f32>(along * 0.4, x)), in_edge));
        let grit = (1.0 - smoothstep(0.03, 0.25 * noise(vec2<f32>(along * 0.43, sign(x) * 4.0)) + 0.05, in_edge)) * step(0.0, in_edge);
        albedo = mix(albedo, CHIPPINGS * 0.55, grit * 0.5);
        // Grass reaching over the edge in runs and tufts.
        let run = noise(vec2<f32>(along / 4.5, sign(x) * 3.0 + 3.0));
        let tuft = noise(vec2<f32>(along / 0.7, sign(x) * 3.0 + 9.0));
        let blade = (noise(vec2<f32>(along / 0.05, across / 0.09)) - 0.5) * (1.0 - smoothstep(0.005, 0.03, px));
        let reach = 0.22 * smoothstep(0.55, 0.9, run) * (0.35 + 0.65 * tuft) + 0.06 * blade - 0.02;
        let aa = max(px, 0.01);
        let grass = smoothstep(-reach - aa, -reach + aa, -in_edge);
        // A climate's grass and dry grass at the verge's own lightness; temperate keeps the verge green exactly.
        let c_uv = (vec2<f32>(in.world.x, -in.world.z) - land.xy) / max(land.zw, vec2<f32>(1e-3));
        let c_grass = textureSampleLevel(climate, linear_clamp, c_uv, 0, 0.0);
        let c_dry = textureSampleLevel(climate, linear_clamp, c_uv, 1, 0.0);
        let c_own = mix(c_grass.rgb, c_dry.rgb, 0.5 * c_dry.a);
        let verge_green = mix(VERGE_GREEN, c_own * clamp(luma(VERGE_GREEN) / max(luma(c_own), 0.02), 0.5, 1.6), c_grass.a);
        var turf = Turf(verge_green, vec2<f32>(0.0));
        if (grass > 0.0) {
            turf = turf_paint(in.world.xz, art_green(verge_green), dist, 1.0, 0.0, vec4<f32>(0.86, 0.8, 0.3, 0.16), tex, ground);
        }
        var verge = turf.color;
        if ((cls >= 1 && cls <= 4) || main_road) {
            // Out of the polder and the towns the edge line has a gravel shoulder before the grass, narrower on a lane.
            let width = select(0.55, 0.25, cls == 2);
            let shoulder = smoothstep(hw + width, hw + width + 0.3, across + (noise(vec2<f32>(along * 0.5, x * 1.3)) - 0.5) * 0.3);
            verge = mix(paint_strokes(CHIPPINGS * (0.9 + 0.15 * noise(rp * 0.8)), rp * 1.5, px), turf.color, shoulder);
        }
        albedo = mix(albedo, verge, grass);
        nmap = mix(nmap, normalize(vec3<f32>(turf.tilt * 0.6, 1.0)) * 0.5 + 0.5, grass);
        rough = mix(rough, 0.95, grass);
        if (cls == 6 && x > 5.2) {
            // A polder road's two-way fietspad on its right, 5.5 to 8 m out: red asphalt, a darker worn edge and the
            // verge's grass creeping over it in runs.
            let into = min(x - 5.5, 8.0 - x);
            let prun = noise(vec2<f32>(along / 3.5, select(5.0, 7.0, x > 6.75)));
            let creep = 0.18 * smoothstep(0.5, 0.9, prun) + 0.05 * blade - 0.02;
            let on_path = smoothstep(-creep - aa, -creep + aa, into);
            let grey = ASPHALT * (0.93 + rollers * 0.3 + age * 0.2 + stretch * 0.26 + mottle * 0.14 + fleck);
            let red = red_asphalt(grey, rp, min(abs(x - 6.15), abs(x - 7.35)), into) * (1.0 - 0.25 * (1.0 - smoothstep(0.0, 0.1, into)));
            albedo = mix(albedo, red, on_path);
            nmap = mix(nmap, flat_n, on_path);
            rough = mix(rough, 0.86, on_path);
        }
    } else if (paved) {
        // Red cycle lanes, brick-red asphalt flat through; crisp edge lines and a dashed centre.
        let lane = smoothstep(3.02, 3.06, across) * smoothstep(4.53, 4.5, across);
        albedo = mix(albedo, red_asphalt(albedo, rp, abs(across - 3.77), min(across - 3.04, 4.5 - across)), lane);
        let e = smoothstep(2.84, 2.86, across) * smoothstep(3.0, 2.98, across);
        let centre = smoothstep(0.075, 0.06, across) * step(fract(along / 9.0), 0.4);
        let paint = max(e, centre) * (0.88 + 0.12 * wear) * select(1.0, 0.7, kind == 1);
        albedo = mix(albedo, LINE_COLOR, paint);
        rough = mix(rough, 0.6, paint);
    }

    if (kind == 2 && across < hw - 0.06) {
        // Cobbles: grey setts, each its own shade, pillowed, darker toward the gutters.
        let s = units(vec2<f32>(x, along), vec2<f32>(0.2, 0.14), 0.025, 1.0, px);
        let k = fade(px, 6.0);
        let tone = mix(vec3<f32>(0.97, 0.99, 1.03), vec3<f32>(1.05, 1.0, 0.93), fract(s.x * 7.0));
        albedo = SETT * mix(vec3<f32>(1.0), tone * mix(0.66, 1.2, s.x), k) * mix(1.0, 0.5, s.y);
        albedo *= mix(0.88, 1.06, noise(rp * 0.25));
        nmap = mix(flat_n, normalize(vec3<f32>(s.z, s.w, 2.5)) * 0.5 + 0.5, min(close + 0.3, 1.0) * k);
        rough = mix(0.72, 0.95, s.y) - 0.1 * tracks;
        let gutter = smoothstep(hw - 0.7, hw - 0.25, across);
        albedo = mix(albedo, albedo * vec3<f32>(0.72, 0.76, 0.6), gutter * 0.6);
    }

    if (kind == 3) {
        // The verge's painted grass only where it shows: a doubletrack's crown and the creep and shoulder at the edges.
        let grass_from = select(select(1.75, 0.6, track == 1), 0.35, track == 2);
        var gv = vec3<f32>(0.0);
        if (across > grass_from || (track == 1 && across < 0.45)) {
            gv = turf_paint(in.world.xz, verge_tone(in.world), dist, 1.0, 0.0, vec4<f32>(0.86, 0.8, 0.3, 0.16), tex, ground).color;
        }
        // A pixel's true footprint, not fwidth's sum of both axes: gravel's grit keeps its finest octaves that much
        // closer in, where the eye reads the surface.
        let px_sharp = max(length(duv1), length(duv2));
        gravel_track(grade, track, x, across, along, rp, px_sharp, junction_patch, gv, &albedo, &rough, &nmap);
    }

    if (kind == 5) {
        // The boardwalk: planks across the deck, a dark edge beam, still marsh water below.
        let b = units(vec2<f32>(x, along), vec2<f32>(2.4, 0.2), 0.01, 0.0, px);
        let k = fade(px, 5.0);
        albedo = PLANK * mix(0.86, 1.1, b.x * k + 0.5 * (1.0 - k)) * mix(1.0, 0.6, b.y);
        nmap = flat_n;
        rough = 0.85;
        albedo = mix(albedo, PLANK * 0.45, smoothstep(2.12, 2.16, across));
        let water = smoothstep(2.31, 2.36, across);
        var pond = mix(MARSH_WATER, VERGE_GREEN * 0.6, smoothstep(0.55, 0.75, noise(rp * 0.9)) * 0.7);
        let mud = smoothstep(4.8, 5.9, across + (noise(vec2<f32>(along * 0.4, 7.0)) - 0.5) * 1.2);
        pond = mix(pond, mix(DIRT * 0.6, VERGE_GREEN * 0.8, smoothstep(5.8, 6.5, across)), mud);
        albedo = mix(albedo, pond, water);
        rough = mix(rough, mix(0.1, 0.9, mud), water);
    }

    if (lane_road && !kerbed && !junction_patch && (kind == 2 || kind == 4)) {
        let fray = smoothstep(hw - 0.1, hw + 0.2, across + (noise(vec2<f32>(along * 0.7, x * 2.0)) - 0.5) * 0.3);
        albedo = mix(albedo, VERGE_GREEN * (0.85 + 0.2 * wear), fray);
        nmap = mix(nmap, flat_n, fray);
        rough = mix(rough, 0.95, fray);
    }

    if (kerbed) {
        // Kerb: pale concrete blocks, a lit arris on the road side, grime at its foot; then clay pavers, then earth.
        let kerb = step(hw - 0.06, across) * step(across, hw + 0.24);
        let joint = smoothstep(0.48, 0.495, abs(fract(along) - 0.5)) * fade(px, 1.0);
        let k_in = across - (hw - 0.06);
        var kerb_col = paint_strokes(CONCRETE * mix(0.92, 1.05, hash(vec2<f32>(floor(along), sign(x)))), rp * 2.0, px);
        kerb_col *= 1.0 + 0.1 * smoothstep(0.03, 0.0, abs(k_in - 0.05)) * fade(px, 8.0);
        kerb_col = mix(kerb_col, kerb_col * vec3<f32>(0.74, 0.73, 0.7), (1.0 - smoothstep(0.0, 0.05, k_in)) * 0.7);
        albedo = mix(albedo, kerb_col * (1.0 - 0.35 * joint), kerb);
        nmap = mix(nmap, flat_n, kerb);
        rough = mix(rough, 0.8, kerb);
        let path_end = select(6.9, 4.4, lane_road);
        let path = step(hw + 0.24, across) * step(across, path_end);
        let pv = units(vec2<f32>(along, across), vec2<f32>(0.3, 0.3), 0.012, 0.0, px);
        albedo = mix(albedo, paint_strokes(PAVER, rp, px * 4.0) * mix(1.0, 0.78, pv.y), path);
        nmap = mix(nmap, flat_n, path);
        rough = mix(rough, 0.85, path);
        let verge = step(path_end, across);
        albedo = mix(albedo, DIRT * (0.85 + 0.2 * wear), verge);
        rough = mix(rough, 0.95, verge);
    }

    if (painted) {
        // Worn through in flecks where the aggregate shows, so the asphalt's grain reads under it.
        let worn = 0.86 + 0.12 * wear - 0.3 * max(fleck, 0.0) - 0.08 * max(grain, 0.0);
        // A v from 10 is a dyke's red strip carried through a junction, worn as the ribbon's by its metres out; from
        // 20 a town street's gutter carried round a corner, metres along it in v and from the kerb in u.
        let red = in.uv.y > 5.0 && in.uv.y < 20.0;
        let out = in.uv.y - 10.0;
        let strip = red_asphalt(albedo, rp, abs(out - 2.2), min(out - 1.46, 2.9 - out));
        albedo = select(mix(albedo, LINE_COLOR, clamp(worn, 0.0, 1.0)), strip, red);
        nmap = flat_n;
        rough = select(0.6, 0.86, red);
        if (in.uv.y >= 20.0) {
            albedo = gutter_setts(in.uv.y - 20.0, paint_x, px, dist).rgb;
            rough = 0.8;
        }
    }

    wet_ground(rp, select(0.0, 0.55, kind == 3), &albedo, &rough, &nmap);
    // The tangent frame from the uvs (generate_tangents in Godot): x across the road, y along it.
    let p2 = cross(dp2, n0);
    let p1 = cross(n0, dp1);
    let t = p2 * duv1.x + p1 * duv2.x;
    let b = p2 * duv1.y + p1 * duv2.y;
    let n = normal_mapped(n0, normalize(t + vec3<f32>(1e-6, 0.0, 0.0)), normalize(b + vec3<f32>(0.0, 0.0, 1e-6)), nmap);
    return shade_mirror(in, front, albedo, n, rough, 0.4);
}

// A gravel track by its grade and class (aeolia-world-design.md, Gravel grades): hardpack compact, pale and smooth
// with polished wheel lines and tyre prints; fine light grey-tan grit, kicked up in windrows beside the wheel lines;
// chunky stones in scoured ruts and washboard; sand pale and soft, rippled, drifting in from the edges; forest dirt
// dark loam under leaf litter, roots across. A doubletrack's two ruts round a patchy grass strip, a narrow track's one
// worn line. Every grade carries grit and small stones that hold crisp in the first metres.
fn gravel_track(grade: i32, track: i32, x: f32, across: f32, along: f32, rp: vec2<f32>, px: f32, on_patch: bool,
                verge_col: vec3<f32>, albedo: ptr<function, vec3<f32>>, rough: ptr<function, f32>, nmap: ptr<function, vec3<f32>>) {
    let flat_n = vec3<f32>(0.5, 0.5, 1.0);
    var base = vec3<f32>(0.27, 0.258, 0.232);
    if (grade == 1) { base = vec3<f32>(0.31, 0.27, 0.205); }
    if (grade == 2) { base = vec3<f32>(0.17, 0.155, 0.13); }
    if (grade == 3) { base = vec3<f32>(0.56, 0.485, 0.345); }
    if (grade == 4) { base = vec3<f32>(0.068, 0.058, 0.046); }
    let hw = select(select(2.1, 1.8, track == 1), 1.0, track == 2);
    let wobble = (noise(vec2<f32>(along * 0.15, 2.0)) - 0.5) * 0.25;
    let e = across + (noise(vec2<f32>(along * 0.3, x)) - 0.5) * select(0.6, 0.35, track == 2);
    // Where the wheels run: two ruts, or one line down a narrow track; loose stuff thrown up either side of them.
    var line_d = abs(abs(x + wobble) - 0.8);
    if (track == 2) { line_d = abs(x + wobble * 1.4); }
    var ridden = smoothstep(0.32, 0.08, line_d);
    if (track == 1) { ridden = smoothstep(0.26, 0.1, line_d); }
    if (track == 2) { ridden = smoothstep(0.5, 0.2, line_d); }
    ridden *= select(1.0, 0.0, on_patch);
    let berm = smoothstep(0.2, 0.34, line_d) * smoothstep(0.62, 0.42, line_d) * (0.6 + 0.4 * noise(vec2<f32>(along * 0.7, x * 3.0)));
    let tone = noise(rp * 0.35) * 0.6 + noise(rp * 1.3 + 4.0) * 0.4;
    let g = grit(rp, px);
    let gk = fade(px, 29.0);
    var gn = vec2<f32>(0.0);
    if (gk > 0.0) { gn = (vec2<f32>(fine_noise(rp * 29.0 + 17.0), fine_noise(rp * 29.0 + 41.0)) - 0.5) * gk; }
    var a = base * mix(0.88, 1.06, tone);
    var r = 0.92;
    var n = normalize(vec3<f32>(gn * 0.4, 1.0)) * 0.5 + 0.5;
    let drifted = smoothstep(0.35, 0.7, noise(vec2<f32>(x * 1.5, along * 0.35)));
    if (grade == 0) {
        // Fine: every grain its own shade, pea gravel through it; dry and pale where the tyres threw it up beside
        // the lines and drifted to the edges, pressed darker and smoother in the lines.
        let loose = max(max(berm, smoothstep(0.45, 0.1, across) * select(0.8, 0.0, track != 0)), smoothstep(hw * 0.65, hw * 0.92, e))
            * (1.0 - ridden) * mix(0.6, 1.0, drifted);
        a *= 1.0 + g * mix(0.8, 1.2, loose);
        a = mix(a, a * 1.16 + vec3<f32>(0.012), loose * 0.7);
        a = stones(a, rp * 17.0 + 5.0, px, 17.0, mix(0.32, 0.55, loose), vec3<f32>(0.33, 0.32, 0.295), &n);
        a = stones(a, rp * 8.0 + 1.0, px, 8.0, 0.14 * loose, vec3<f32>(0.36, 0.34, 0.3), &n);
        a = mix(a, base * 0.8 * (1.0 + g * 0.35), ridden * 0.75);
        n = mix(n, normalize(vec3<f32>(gn * 0.15, 1.0)) * 0.5 + 0.5, ridden);
        r = 0.94 - 0.1 * ridden;
    } else if (grade == 1) {
        // Hardpack: pressed smooth, fine pores and the odd embedded stone, the wheel lines polished paler with thin
        // tyre prints along them.
        a *= 1.0 + g * 0.6;
        a = stones(a, rp * 12.0 + 3.0, px, 12.0, 0.12, base * 0.78, &n);
        a = mix(a, a * 1.07, ridden * 0.7);
        let lane = x * 7.0 + (noise(vec2<f32>(along * 0.04, floor(x * 7.0))) - 0.5) * 2.0;
        let prints = smoothstep(0.08, 0.0, abs(fract(lane) - 0.5) - 0.38) * smoothstep(0.5, 0.75, noise(vec2<f32>(floor(lane), along * 0.08)));
        let tread = 0.5 + 0.5 * sin(along * 6.2831 / 0.045);
        a *= 1.0 - (0.1 + 0.06 * tread * fade(px, 22.0)) * prints * fade(px, 7.0) * (0.35 + 0.65 * ridden);
        n = mix(n, flat_n, 0.5 + 0.3 * ridden);
        r = 0.84 - 0.12 * ridden;
    } else if (grade == 2) {
        // Chunky: stones of a hand's size and smaller through the dirt, each in a dark ring of scoured dirt,
        // washboard across the ruts, the ruts scoured deeper.
        a *= 1.0 + g * 0.5;
        let big = pebbles(rp * 3.2 + 11.0, 0.32);
        let small = pebbles(rp * 7.5 + 3.0, 0.45);
        let fb = fade(px, 3.2);
        let fs = fade(px, 7.5);
        let ring = max(big.y * fb, small.y * fs);
        a *= 1.0 - 0.35 * ring;
        let sb = big.x * fb;
        let ss = small.x * fs * (1.0 - sb);
        let rock = vec3<f32>(0.22, 0.21, 0.195);
        a = mix(a, rock * big.w * (1.0 + g * 0.5), sb);
        a = mix(a, rock * small.w * (1.0 + g * 0.5), ss);
        let tilt = big.z * sb + small.z * ss;
        let board = 0.5 + 0.5 * sin(along * 6.2831 / 0.7 + noise(vec2<f32>(along * 0.05, x)) * 2.0);
        a *= 1.0 - 0.12 * board * ridden * fade(px, 1.4);
        a = mix(a, a * 0.68, ridden * 0.7);
        let dome = vec2<f32>(fine_noise(rp * 3.2 + 1.3), fine_noise(rp * 7.5 + 9.1)) - 0.5;
        n = normalize(vec3<f32>(dome * 0.9 * tilt + gn * 0.3, 1.0)) * 0.5 + 0.5;
        r = 0.95;
    } else if (grade == 3) {
        // Sand: pale and soft, drifting in from both edges in lobes with a shaded lee, wind ripples a hand apart on
        // the undisturbed sand, the wheel lines churned and a shade darker.
        a *= 1.0 + g * 0.22;
        let side = select(-1.0, 1.0, x > 0.0);
        let reach = 0.35 + 0.55 * noise(vec2<f32>(along * 0.12, side * 5.0)) + (noise(vec2<f32>(along * 0.6, side * 9.0)) - 0.5) * 0.3;
        let face = across - (hw - reach);
        let drift = smoothstep(-0.05, 0.2, face);
        a = mix(a, base * vec3<f32>(1.2, 1.18, 1.12) * (1.0 + g * 0.1), drift);
        a *= 1.0 - 0.22 * smoothstep(0.1, 0.0, abs(face + 0.03)) * fade(px, 4.0);
        let across_drift = noise(vec2<f32>(x * 0.6 + along * 0.22, along * 0.09));
        a = mix(a, base * 1.1, smoothstep(0.6, 0.82, across_drift) * 0.6);
        let phase = (along * 0.92 + x * 0.38 + (noise(rp * 0.5) - 0.5) * 1.6) / 0.11;
        let f = fract(phase);
        let crest = smoothstep(0.0, 0.7, f) * smoothstep(1.0, 0.72, f);
        let rk = fade(px, 9.0) * (1.0 - ridden) * (0.55 + 0.45 * noise(rp * 0.7 + 3.0));
        a *= 1.0 + (crest - 0.5) * 0.14 * rk;
        let slope = select(-2.2, 0.8, f < 0.7) * rk;
        n = normalize(vec3<f32>(vec2<f32>(0.38, 0.92) * slope * 0.25 + vec2<f32>(-side * 0.35 * drift * smoothstep(0.25, 0.0, face), 0.0) + gn * 0.15, 1.0)) * 0.5 + 0.5;
        let churn = 1.0 + (fine_noise(rp * 9.0) - 0.5) * 0.3 * fade(px, 9.0);
        a = mix(a, base * 0.88 * churn, ridden * 0.75);
        r = 0.97;
    } else {
        // Forest dirt: dark loam packed and a little damp in the lines, leaf litter and needles between, moss at
        // the edges, roots crossing.
        a *= 1.0 + g * 0.55;
        a = mix(a, a * 0.78, ridden * 0.7);
        let litter = smoothstep(0.38, 0.68, noise(rp * 1.1)) * (1.0 - ridden * 0.85);
        let leaves = pebbles(rp * 5.5 + 2.0, 0.55);
        let lk = fade(px, 5.5);
        let leaf_col = mix(vec3<f32>(0.15, 0.1, 0.05), vec3<f32>(0.2, 0.16, 0.075), fract(leaves.w * 7.0)) * mix(0.75, 1.1, leaves.w);
        a = mix(a, vec3<f32>(0.12, 0.09, 0.055), litter * 0.55 * (1.0 - lk * 0.6));
        a = mix(a, leaf_col * (1.0 + g * 0.3), leaves.x * litter * lk * 0.9);
        let needles = smoothstep(0.62, 0.7, fine_noise(vec2<f32>(rp.x * 48.0 + rp.y * 20.0, rp.y * 7.0))) * fade(px, 48.0);
        a = mix(a, vec3<f32>(0.13, 0.095, 0.05), needles * 0.5 * (1.0 - ridden));
        let moss = smoothstep(hw * 0.7, hw * 0.98, e) * smoothstep(0.4, 0.65, noise(rp * 0.9 + 6.0));
        a = mix(a, vec3<f32>(0.045, 0.062, 0.022) * (1.0 + g * 0.5), moss * 0.7);
        let cell = floor(along / 4.0);
        let root_at = (fract(sin(cell * 91.7) * 4375.5) * 0.6 + 0.2) * 4.0;
        let root_line = along - cell * 4.0 - root_at - sin(x * 2.3 + cell) * 0.35;
        let root = smoothstep(0.07, 0.03, abs(root_line)) * step(0.35, fract(sin(cell * 17.3) * 9123.1)) * fade(px, 8.0);
        a = mix(a, vec3<f32>(0.15, 0.12, 0.085) * (1.0 + g * 0.3), root * 0.9);
        n = normalize(vec3<f32>(gn * 0.35 + vec2<f32>(0.0, -sign(root_line) * root * 0.6), 1.0)) * 0.5 + 0.5;
        r = 0.9 + 0.06 * litter - 0.14 * ridden;
    }
    let earth = mix(base * 0.55, vec3<f32>(0.07, 0.055, 0.04), 0.5) * (1.0 + g * 0.5);
    if (track == 1 && !on_patch) {
        // The grass strip: from nothing to 60 cm wide and back, ragged, rooted in a margin of dark earth, bare in
        // patches, the verge's grass gone a little dry; tufts stand on it (ground `cards::crown_tufts`).
        let half = crown_half(along);
        let rag = (fine_noise(vec2<f32>(x * 8.0, along * 6.0)) - 0.5) * 0.08
            + (fine_noise(vec2<f32>(x * 40.0, along * 25.0)) - 0.5) * 0.035 * fade(px, 40.0);
        let margin = 0.03 + 0.12 * fine_noise(vec2<f32>(x * 5.0, along * 3.0) + 9.0);
        let soil = smoothstep(half + margin, half, across + rag) * smoothstep(0.02, 0.08, half) * 0.6;
        let cover = smoothstep(half + 0.01, half - 0.07, across + rag) * smoothstep(0.06, 0.13, half);
        let bare = smoothstep(0.58, 0.74, fine_noise(rp * vec2<f32>(2.5, 1.0) + 5.0)) * 0.85;
        let clump = smoothstep(0.25, 0.7, fine_noise(rp * vec2<f32>(7.0, 4.0) + 2.0));
        let grass = cover * (1.0 - bare) * mix(0.5, 1.0, clump);
        a = mix(a, earth, max(soil, cover * 0.85));
        let dry = mix(vec3<f32>(1.0), vec3<f32>(1.18, 1.05, 0.72), 0.25 + 0.35 * noise(vec2<f32>(along * 0.3, 11.0)));
        let blades = (fine_noise(vec2<f32>(x * 60.0, along * 20.0)) - 0.5) * 0.5 * fade(px, 60.0) + (fine_noise(rp * 14.0) - 0.5) * 0.3 * fade(px, 14.0);
        a = mix(a, mix(earth * 1.3, verge_col * dry * 0.88, 0.8) * (1.0 + blades), grass);
        r = mix(r, 0.97, max(soil, cover));
        n = mix(n, normalize(vec3<f32>(gn * 0.6, 1.0)) * 0.5 + 0.5, grass);
    }
    let tufts = smoothstep(0.45, 0.75, noise(rp * 0.8));
    if (track != 0) {
        // Grass creeping in at the outside edges, in runs.
        let creep = smoothstep(hw * 0.55, hw * 0.95, e) * tufts * (1.0 - ridden);
        a = mix(a, mix(earth, verge_col, 0.7), creep * 0.6 * select(1.0, 0.0, on_patch));
    }
    let verge = mix(earth, verge_col, 0.55 + tufts * 0.45);
    // A ragged but sharp edge into the verge, not a smear.
    let edge_rag = (fine_noise(vec2<f32>(along * 3.0, x * 2.0)) - 0.5) * 0.25 + (fine_noise(rp * 12.0) - 0.5) * 0.08 * fade(px, 12.0);
    let shoulder = smoothstep(hw + 0.16, hw + 0.28, e + edge_rag) * select(1.0, 0.0, on_patch);
    *albedo = mix(a, verge, shoulder);
    *rough = mix(r, 0.97, shoulder);
    *nmap = mix(n, flat_n, shoulder);
}

// Grit and grains down to a few millimetres, each octave kept only while a pixel is well under its grain, so the
// near metres hold crisp detail and nothing shimmers further out. Centred on 0.
fn grit(p: vec2<f32>, px: f32) -> f32 {
    // Past the coarsest layer's fade there's nothing left to paint: far track skips it all.
    if (px * 11.0 >= 0.5) {
        return 0.0;
    }
    var g = (fine_noise(p * 11.0) - 0.5) * 0.5 * fade(px, 11.0);
    if (px * 24.0 < 0.7) {
        g += (fine_noise(p * 29.0 + 7.0) - 0.5) * 0.4 * fade(px, 29.0) + grains(p * 24.0 + 2.0, px * 24.0) * 0.8;
    }
    if (px * 45.0 < 0.7) {
        g += (fine_noise(p * 71.0 + 3.0) - 0.5) * 0.35 * fade(px, 71.0) + grains(p * 45.0 + 5.0, px * 45.0) * 0.6;
    }
    if (px * 110.0 < 0.7) {
        g += (fine_noise(p * 160.0 + 9.0) - 0.5) * 0.3 * fade(px, 160.0) + grains(p * 110.0 + 9.0, px * 110.0) * 0.4;
    }
    return g;
}

// Single grains, a round speck in half the cells of `p`, light or dark, edged to a pixel (`pxc`, a pixel in cells)
// so they read crisp up close; gone before they'd shimmer.
fn grains(p: vec2<f32>, pxc: f32) -> f32 {
    let keep = 1.0 - smoothstep(0.35, 0.7, pxc);
    let cell = floor(p);
    let h = ihash(cell + 31.0);
    if (keep <= 0.0 || h > 0.5) {
        return 0.0;
    }
    let c = 0.3 + 0.4 * vec2<f32>(ihash(cell + 7.0), ihash(cell + 13.0));
    let r = 0.12 + 0.16 * ihash(cell + 3.0);
    let aa = max(pxc, 0.02);
    return smoothstep(r + aa, r - aa, length(fract(p) - c)) * (h * 4.0 - 1.0) * keep;
}

// Small stones of `share` of the cells of `p` (`freq` per metre) over `a`, each its own shade of `col` and domed in
// the normal; skipped once a pixel is bigger than a stone.
fn stones(a: vec3<f32>, p: vec2<f32>, px: f32, freq: f32, share: f32, col: vec3<f32>, n: ptr<function, vec3<f32>>) -> vec3<f32> {
    let k = fade(px, freq);
    if (k <= 0.0 || share <= 0.0) {
        return a;
    }
    let s = pebbles(p, share);
    let on = s.x * k;
    let dome = (vec2<f32>(fine_noise(p * 1.7 + 3.1), fine_noise(p * 1.7 + 8.3)) - 0.5) * s.z;
    *n = mix(*n, normalize(vec3<f32>(dome * 1.2, 1.0)) * 0.5 + 0.5, on);
    return mix(a * (1.0 - 0.25 * s.y * k), col * s.w, on);
}

// Half the width of a doubletrack's grass strip at metres along it, 0 to 0.3 (ground `terrain::crown_half`, which
// stands its tufts on the same strip): value noise on `ihash` along the line.
fn crown_half(along: f32) -> f32 {
    let wide = strip_noise(along / 6.0, 41.0) * 0.75 + strip_noise(along / 2.0, 43.0) * 0.25;
    return 0.3 * smoothstep(0.25, 0.6, wide);
}

fn strip_noise(t: f32, seed: f32) -> f32 {
    let i = floor(t);
    let f = t - i;
    let u = f * f * (3.0 - 2.0 * f);
    return mix(ihash(vec2<f32>(i, seed)), ihash(vec2<f32>(i + 1.0, seed)), u);
}

// The verge's grass colour at a point, as the paved roads' verges take it: the climate's grass at the verge's own
// lightness, temperate keeping it exactly.
fn verge_tone(world: vec3<f32>) -> vec3<f32> {
    let c_uv = (vec2<f32>(world.x, -world.z) - land.xy) / max(land.zw, vec2<f32>(1e-3));
    let c_grass = textureSampleLevel(climate, linear_clamp, c_uv, 0, 0.0);
    let c_dry = textureSampleLevel(climate, linear_clamp, c_uv, 1, 0.0);
    let c_own = mix(c_grass.rgb, c_dry.rgb, 0.5 * c_dry.a);
    return art_green(mix(VERGE_GREEN, c_own * clamp(luma(VERGE_GREEN) / max(luma(c_own), 0.02), 0.5, 1.6), c_grass.a));
}

/// Scattered rounded stones in cells of `p`: x inside the stone (soft edged), y the dark ring round it, z how far from
/// its centre (for its dome), w its shade. About `share` of the cells hold one.
fn pebbles(p: vec2<f32>, share: f32) -> vec4<f32> {
    let cell = floor(p);
    var best = vec4<f32>(0.0, 0.0, 0.0, 0.5);
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let c = cell + vec2<f32>(f32(i), f32(j));
            if (ihash(c + 17.0) > share) { continue; }
            let centre = c + 0.25 + 0.5 * vec2<f32>(ihash(c), ihash(c + 5.3));
            let radius = 0.22 + 0.2 * ihash(c + 9.1);
            let aspect = vec2<f32>(1.0, 0.6 + 0.5 * ihash(c + 2.7));
            let q = (p - centre) / aspect;
            // Lumpy, faceted outlines rather than discs.
            let angle = atan2(q.y, q.x);
            let lumps = 1.0 + 0.16 * sin(angle * 3.0 + ihash(c + 4.1) * 6.28) + 0.09 * sin(angle * 5.0 + ihash(c + 6.2) * 6.28);
            let d = length(q) / (radius * lumps);
            let inside = smoothstep(1.0, 0.86, d);
            let ring = smoothstep(1.3, 1.0, d) * (1.0 - inside);
            // Lit from up-road and left, shadowed on the far side; the tone varies stone to stone.
            let lit = 0.78 + 0.32 * dot(normalize(q + 1e-4), vec2<f32>(-0.6, 0.8)) * smoothstep(0.2, 0.95, d);
            if (inside > best.x) { best = vec4<f32>(inside, best.y, min(d, 1.0), (0.55 + 0.6 * ihash(c + 3.3)) * lit); }
            best.y = max(best.y, ring);
        }
    }
    return best;
}
