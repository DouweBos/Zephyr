// Road tunnels' surfaces (world/tools/scenery_tunnels.py, mesh.rs's TUNNEL_*): alpha / 16 picks the surface. The
// lining's panels and courses come from its uvs (u 0 to 1 along a segment, v metres round from the road), so they
// follow a curving bore; rock, shotcrete and concrete are painted in world space three ways, so nothing stretches.

const T_PANEL: u32 = 0u;
const T_SHOTCRETE: u32 = 1u;
const T_CONCRETE: u32 = 2u;
const T_COURSES: u32 = 3u;
const T_ROCK: u32 = 4u;
const T_CUT_ROCK: u32 = 5u;
const T_ASHLAR: u32 = 6u;
const T_VOUSSOIR: u32 = 7u;
const T_SIGN: u32 = 8u;
// place/tunnels.rs's OVERLAP: each lining segment reaches this much past its share, into the next.
const LINING_OVERLAP: f32 = 1.03;
// Where a segment's overlap begins, in its own u: there both segments draw a joint, so they agree.
const SEAM_U: f32 = 0.006;

fn tri_weights(n: vec3<f32>) -> vec3<f32> {
    let w = pow(abs(n), vec3<f32>(4.0));
    return w / (w.x + w.y + w.z);
}

// One projection of blasted rock, `p` across the face and up it: x its tone (blotches and the beds it was laid in), y
// how far into a bedding plane or joint, z its grain.
fn rock_plane(p: vec2<f32>, px: f32) -> vec3<f32> {
    let bed_v = p.y / 0.85 + (noise(p * vec2<f32>(0.12, 0.3)) - 0.5) * 0.9;
    let bed = hash(vec2<f32>(floor(bed_v), 5.0));
    let tone = fbm(p * 0.4) * 0.6 + bed * 0.4;
    let bedding = (1.0 - smoothstep(0.0, 0.05, min(fract(bed_v), 1.0 - fract(bed_v)))) * fade(px, 1.2)
        * smoothstep(0.35, 0.6, noise(p * vec2<f32>(0.6, 0.2) + 2.0));
    let joint_u = p.x / 2.1 + (noise(vec2<f32>(p.y * 0.35, p.x * 0.2)) - 0.5) * 0.5;
    let joints = (1.0 - smoothstep(0.0, 0.025, min(fract(joint_u), 1.0 - fract(joint_u)))) * fade(px, 1.0)
        * smoothstep(0.45, 0.7, noise(vec2<f32>(floor(joint_u) * 3.1, p.y * 0.45)));
    let grain = mix(0.5, noise(p * 4.3) * 0.6 + noise(p * 12.0) * 0.4 * fade(px, 12.0), fade(px, 4.3));
    return vec3<f32>(tone, max(bedding * 0.7, joints), grain);
}

// Blasted rock projected along each axis it faces, blended by the normal: the same on a cutting's wall as on its floor.
fn rock_grain(world: vec3<f32>, n: vec3<f32>, px: f32) -> vec3<f32> {
    let w = tri_weights(n);
    var out = vec3<f32>(0.0);
    if (w.x > 0.02) {
        out += rock_plane(world.zy, px) * w.x;
    }
    if (w.y > 0.02) {
        out += rock_plane(world.xz + 17.0, px) * w.y;
    }
    if (w.z > 0.02) {
        out += rock_plane(world.xy + 31.0, px) * w.z;
    }
    return out / max(w.x * step(0.02, w.x) + w.y * step(0.02, w.y) + w.z * step(0.02, w.z), 1e-3);
}

// The terrain's rock colour (terrain.wgsl's strata) with blasted grain: the portal's face matches its cutting.
fn rock_colour(world: vec3<f32>, n: vec3<f32>, px: f32) -> vec3<f32> {
    let strata = fbm(vec2<f32>(world.y * 0.25, (world.x + world.z) * 0.02));
    let g = rock_grain(world, n, px);
    var rock = ROCK_GREY * (0.78 + 0.34 * strata) * mix(0.82, 1.14, g.x) * mix(0.84, 1.1, g.z);
    return rock * (1.0 - 0.4 * g.y);
}

// A lining segment's u with its overlap taken off: 0 and 1 where its share meets the next's.
fn lining_u(u: f32) -> f32 {
    return (u - 0.5) * LINING_OVERLAP + 0.5;
}

// How far into a joint between cells of `size` metres, `p` in cells; 0 on a face, 1 in the joint.
fn joint(d_metres: f32, width: f32, px: f32) -> f32 {
    return 1.0 - smoothstep(width * 0.5, width * 0.5 + max(px * 0.7, 0.004), d_metres);
}

// The lining's coursed stone: courses 0.34 m high round the bore, five stones of uneven length a segment, each its own
// shade; the seam between segments is always a joint.
fn courses(u: f32, v: f32, seed: f32, px: f32) -> vec3<f32> {
    let h = 0.34;
    let row = floor(v / h);
    let pu = u * 5.0;
    var c = clamp(floor(pu), 0.0, 4.0);
    var lo = c + select((hash(vec2<f32>(row, c + seed)) - 0.5) * 0.6, 0.0, c == 0.0);
    if (pu < lo) {
        c -= 1.0;
        lo = c + select((hash(vec2<f32>(row, c + seed)) - 0.5) * 0.6, 0.0, c == 0.0);
    }
    let hi = c + 1.0 + select((hash(vec2<f32>(row, c + 1.0 + seed)) - 0.5) * 0.6, 0.0, c >= 4.0);
    let du = min(pu - lo, hi - pu) * 0.5;
    let dv = min(fract(v / h), 1.0 - fract(v / h)) * h;
    let d = min(du, dv);
    // z: the joint itself, and a little past it the stone's worn arris, as a share of the way to its face.
    let j = joint(d, 0.02, px) + (1.0 - smoothstep(0.01, 0.045, d)) * 0.35 * fade(px, 8.0);
    return vec3<f32>(hash(vec2<f32>(row * 7.3 + seed, c)), hash(vec2<f32>(c + seed * 3.1, row)), min(j, 1.0));
}

// A wall's coordinate along the bore, continuous from segment to segment: across its normal, horizontally.
fn along_wall(world: vec3<f32>, n: vec3<f32>) -> f32 {
    let axis = normalize(vec2<f32>(-n.z, n.x) + vec2<f32>(1e-4, 0.0));
    return dot(world.xz, axis);
}

// Water seeping down a wall: dark streaks hanging from random points, longest low on the wall.
fn seep(along: f32, height: f32) -> f32 {
    let s = noise(vec2<f32>(along * 1.9, height * 0.16 + 4.0));
    let start = noise(vec2<f32>(along * 0.55, 2.0));
    return smoothstep(0.62, 0.8, s) * smoothstep(0.35, 0.7, start);
}

// The lit emergency sign: a blue plate in a white rim, a white handset on it.
fn sos_sign(uv: vec2<f32>) -> vec3<f32> {
    let p = vec2<f32>(uv.x / 0.18, (uv.y - 2.62) / 0.21);
    let rim = step(0.86, max(abs(p.x), abs(p.y)));
    let q = abs(p - vec2<f32>(0.0, 0.05));
    let handle = step(q.x, 0.42) * step(q.y, 0.1);
    let ends = step(abs(abs(p.x) - 0.36), 0.12) * step(abs(p.y + 0.12), 0.16);
    let mark = max(max(handle, ends), rim);
    return mix(vec3<f32>(0.01, 0.07, 0.36), vec3<f32>(0.92, 0.94, 0.95), mark);
}

@fragment
fn fs_tunnel(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    if (SIGHTED && sighted(in.clip.xy, in.world)) {
        discard;
    }
    let code = u32(round(in.color.a * 255.0 / 16.0));
    let wn = normalize(in.normal);
    var face = normalize(cross(dpdx(in.world), dpdy(in.world)));
    face *= sign(dot(face, wn));
    let px = length(fwidth(in.world));
    let height = in.world.y - in.origin.y;
    let seed = hash(in.origin.xz * 0.37);
    let u = lining_u(in.uv.x);
    let v = in.uv.y;
    let along = along_wall(in.world, wn);
    var albedo = vec3<f32>(0.5);
    var n = wn;
    var rough = 0.9;
    var spec = 0.5;
    var glow = vec3<f32>(0.0);
    if (code == T_PANEL) {
        // Enamelled panels 1.25 m wide from the plinth to the vault, dark joints; a dark plinth the spray hides on.
        let pu = u * 2.0;
        let du = min(fract(pu), 1.0 - fract(pu)) * 1.25;
        let dv = abs(v - 0.55);
        let seam = f32(u < SEAM_U || u > 1.0 - SEAM_U);
        let j = max(joint(min(du, dv), 0.014, px), seam);
        let panel = hash(vec2<f32>(floor(pu) + seed * 13.0, 1.0));
        albedo = srgb_to_linear(vec3<f32>(0.84, 0.84, 0.8)) * mix(0.96, 1.03, panel);
        albedo = select(albedo, srgb_to_linear(vec3<f32>(0.2, 0.21, 0.22)), v < 0.55);
        let grime = smoothstep(1.6, 0.5, v + (noise(vec2<f32>(along * 0.8, v * 2.0)) - 0.5) * 0.6);
        albedo *= mix(1.0, 0.7, grime) * mix(0.97, 1.02, noise(vec2<f32>(along * 6.0, v * 6.0)));
        albedo = mix(albedo, albedo * 0.35, j);
        rough = mix(0.28, 0.7, max(j, max(grime * 0.6, f32(v < 0.55))));
        spec = 0.8;
    } else if (code == T_SHOTCRETE || code == T_CONCRETE) {
        // Sprayed concrete: rough, blotchy grey; poured concrete smoother and paler. Damp runs down both.
        let g = rock_grain(in.world * select(1.6, 0.9, code == T_CONCRETE), wn, px);
        let base = select(vec3<f32>(0.58, 0.57, 0.54), vec3<f32>(0.62, 0.61, 0.58), code == T_CONCRETE);
        albedo = srgb_to_linear(base) * mix(0.82, 1.1, g.x) * mix(0.86, 1.1, g.z);
        let wall = 1.0 - abs(wn.y);
        albedo *= 1.0 - 0.3 * seep(along, height) * wall;
        albedo *= mix(0.72, 1.0, smoothstep(0.0, 0.9, height));
        // Exhaust soot gathers towards the crown.
        albedo *= mix(1.0, 0.8, smoothstep(4.5, 6.8, height) * (0.6 + 0.4 * g.x));
        n = normalize(mix(wn, face, 0.35));
        rough = select(0.95, 0.85, code == T_CONCRETE);
    } else if (code == T_COURSES || code == T_ASHLAR || code == T_VOUSSOIR) {
        // Dressed stone, 30 to 60 cm, each its own shade of grey, buff or rust; lime mortar; soot over the lamps, damp
        // streaks and lime bloom low down, green at the foot.
        var s = vec3<f32>(0.0);
        if (code == T_COURSES) {
            s = courses(u, v, seed * 17.0, px);
            s.z = max(s.z, f32(u < SEAM_U || u > 1.0 - SEAM_U));
        } else if (code == T_ASHLAR) {
            let c = ashlar(in.uv, vec2<f32>(0.62, 0.38), px);
            s = vec3<f32>(c.x, hash(vec2<f32>(c.x * 9.1, 3.0)), min(c.y * 1.4, 1.0));
        } else {
            let k = floor(in.uv.x);
            let du = min(fract(in.uv.x), 1.0 - fract(in.uv.x)) * 0.5;
            s = vec3<f32>(hash(vec2<f32>(k, seed)), hash(vec2<f32>(seed, k)), joint(du, 0.016, px));
        }
        let buff = srgb_to_linear(vec3<f32>(0.56, 0.53, 0.47));
        let grey = srgb_to_linear(vec3<f32>(0.5, 0.5, 0.49));
        var stone = mix(grey, buff, s.y) * mix(0.84, 1.1, s.x);
        stone = mix(stone, srgb_to_linear(vec3<f32>(0.46, 0.4, 0.34)), step(0.93, fract(s.x * 7.13)) * 0.5);
        let g = rock_grain(in.world * 2.0, wn, px);
        stone *= mix(0.86, 1.1, g.z) * mix(0.92, 1.06, g.x);
        // The mortar sits back from the faces, in their shadow.
        let mortar = srgb_to_linear(vec3<f32>(0.42, 0.41, 0.38)) * mix(0.8, 1.0, g.x);
        albedo = mix(stone, mortar * 0.6, s.z);
        let up = select(height, v, code == T_COURSES);
        let soot = smoothstep(3.2, 6.6, up) * (0.65 + 0.35 * noise(vec2<f32>(along * 0.4, up * 0.5)));
        albedo *= mix(1.0, 0.3, soot * select(0.6, 1.0, code == T_COURSES));
        let wet = seep(along, up) * smoothstep(5.0, 1.5, up);
        albedo *= 1.0 - 0.35 * wet;
        let bloom = smoothstep(0.7, 0.85, noise(vec2<f32>(along * 2.6, up * 1.3))) * smoothstep(1.6, 0.4, up);
        albedo = mix(albedo, srgb_to_linear(vec3<f32>(0.78, 0.77, 0.72)), bloom * (0.3 + 0.5 * s.z));
        albedo = mix(albedo, srgb_to_linear(vec3<f32>(0.16, 0.19, 0.12)), smoothstep(0.5, 0.05, up) * 0.6);
        // Each stone's face a little off the wall's plane, gone where the joints fade.
        let tilt = vec3<f32>(hash(vec2<f32>(s.x, 1.0)) - 0.5, hash(vec2<f32>(s.y, 2.0)) - 0.5, hash(vec2<f32>(s.x, s.y)) - 0.5);
        n = normalize(wn + (tilt - wn * dot(tilt, wn)) * 0.35 * (1.0 - s.z) * fade(px, 3.0));
        rough = mix(0.88, 0.5, wet);
    } else if (code == T_ROCK || code == T_CUT_ROCK) {
        // Blasted rock, faceted as it broke; a bare vault's still shows its drill holes' half-casts along the bore.
        albedo = rock_colour(in.world, face, px);
        if (code == T_CUT_ROCK) {
            let half_cast = 1.0 - smoothstep(0.015, 0.05, abs(fract(v / 0.7) - 0.5) * 0.7);
            albedo *= 1.0 - 0.45 * half_cast * smoothstep(0.35, 0.6, noise(vec2<f32>(along * 0.7, floor(v / 0.7)))) * fade(px, 1.4);
            albedo *= mix(1.0, 0.55, smoothstep(4.0, 6.8, v));
            albedo *= 1.0 - 0.3 * seep(along, v);
        }
        n = normalize(mix(wn, face, select(0.8, 0.4, code == T_CUT_ROCK)));
        rough = 0.92;
    } else if (code == T_SIGN) {
        let sign = sos_sign(in.uv);
        albedo = sign * 0.3;
        glow = srgb_to_linear(sign) * 2.2;
        rough = 0.4;
    }
    return finish(in, lit(in, front, albedo, n, rough, spec, 0u) + glow);
}
