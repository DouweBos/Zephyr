// The island's life, ports of Zephyr World's life shaders: animal.gdshader (cows, sheep and horses grazing and
// looking round, tails swishing), people.gdshader (fans clapping, waving, cheering and turning to watch the rider) and
// cloth.gdshader (flags and bunting in the wind). Each instance's `extra.x` picks the path: 0-2 an animal by species,
// 10 people, 20 a flag, 22 bunting, 30 and up the sea's boats and birds (life_sea.wgsl). Appended to common.wgsl.

struct LifeUniform {
    rider: vec4<f32>,
};

@group(1) @binding(0) var<uniform> life: LifeUniform;

struct LifeIn {
    @location(0) position: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) color: vec4<f32>,
    @location(4) m0: vec4<f32>,
    @location(5) m1: vec4<f32>,
    @location(6) m2: vec4<f32>,
    @location(7) m3: vec4<f32>,
    @location(8) custom: vec4<f32>,
    @location(9) uv1: vec2<f32>,
    @location(10) uv2: vec2<f32>,
    @location(11) uv3: vec2<f32>,
    @location(12) extra: vec4<f32>,
};

struct LifeOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) world: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) color: vec4<f32>,
    @location(4) now: vec4<f32>,
    @location(5) before: vec4<f32>,
    @location(6) local: vec3<f32>,
    @location(7) @interpolate(flat) pick: vec4<f32>,
    // x the animal's colour code or the person's part, y the path.
    @location(8) @interpolate(flat) code: vec2<f32>,
};

struct Posed {
    p: vec3<f32>,
    n: vec3<f32>,
};

fn rot_x(a: f32) -> mat3x3<f32> { return mat3x3<f32>(vec3<f32>(1.0, 0.0, 0.0), vec3<f32>(0.0, cos(a), sin(a)), vec3<f32>(0.0, -sin(a), cos(a))); }
fn rot_y(a: f32) -> mat3x3<f32> { return mat3x3<f32>(vec3<f32>(cos(a), 0.0, -sin(a)), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(sin(a), 0.0, cos(a))); }
fn rot_z(a: f32) -> mat3x3<f32> { return mat3x3<f32>(vec3<f32>(cos(a), sin(a), 0.0), vec3<f32>(-sin(a), cos(a), 0.0), vec3<f32>(0.0, 0.0, 1.0)); }

// --- animal.gdshader: uv the move into the second pose (v flipped), uv1 the colour code plus tail swish, colour the
// second pose's normal. custom: breed, phase, shade, lying.
fn pose_animal(v: LifeIn, t: f32) -> Posed {
    let move_by = vec3<f32>(v.uv.x, 1.0 - v.uv.y, v.uv1.x);
    let packed = 1.0 - v.uv1.y;
    let code = floor(packed + 0.05);
    let tail = clamp((packed - code) / 0.9, 0.0, 1.0);
    let phase = v.custom.g * 6.2832;
    let cycle = sin(t * 0.19 + phase) * 0.5 + 0.5;
    // Standing: grazing most of the time, head up for a look round now and then; lying: now and then looking round.
    let amount = select(1.0 - smoothstep(0.75, 0.9, cycle) + sin(t * 2.4 + phase) * 0.04, smoothstep(0.6, 0.85, cycle), v.custom.a > 0.5);
    var p = v.position + move_by * amount;
    let n = normalize(mix(v.normal, v.color.rgb * 2.0 - 1.0, amount));
    p.x += sin(t * 1.9 + phase * 3.0) * 0.14 * tail * tail;
    p.x *= 1.0 + 0.01 * sin(t * 1.3 + phase);
    return Posed(p, n);
}

fn noise3(p: vec3<f32>) -> f32 {
    let i = floor(p);
    var f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    var n = 0.0;
    for (var k = 0; k < 8; k++) {
        let o = vec3<f32>(f32(k & 1), f32((k >> 1u) & 1), f32(k >> 2u));
        let w = mix(1.0 - f, f, o);
        n += fract(sin(dot(i + o, vec3<f32>(127.1, 311.7, 74.7))) * 43758.5453) * w.x * w.y * w.z;
    }
    return n;
}

fn coat(species: i32, breed: i32, c: i32) -> vec3<f32> {
    if (species == 1) {
        let wool = select(vec3<f32>(0.84, 0.8, 0.7), vec3<f32>(0.1, 0.09, 0.085), breed == 3);
        return select(vec3<f32>(0.05, 0.045, 0.045), wool, c == 0);
    }
    if (species == 2) {
        // Bay, chestnut, grey, black; the mane, tail and hooves.
        var body = array<vec3<f32>, 4>(vec3<f32>(0.25, 0.15, 0.09), vec3<f32>(0.34, 0.21, 0.13), vec3<f32>(0.6, 0.59, 0.56), vec3<f32>(0.06, 0.05, 0.045));
        var mane = array<vec3<f32>, 4>(vec3<f32>(0.03), vec3<f32>(0.34, 0.22, 0.13), vec3<f32>(0.22, 0.21, 0.2), vec3<f32>(0.03));
        return select(mane[breed], body[breed], c == 0);
    }
    // Holstein twice, brown, red and white.
    var a = vec3<f32>(0.88, 0.87, 0.84);
    var b = vec3<f32>(0.035, 0.033, 0.033);
    var d = vec3<f32>(0.74, 0.44, 0.44);
    if (breed == 2) {
        a = vec3<f32>(0.4, 0.28, 0.18);
        b = vec3<f32>(0.27, 0.17, 0.1);
        d = vec3<f32>(0.12, 0.1, 0.09);
    } else if (breed == 3) {
        a = vec3<f32>(0.86, 0.84, 0.8);
        b = vec3<f32>(0.42, 0.14, 0.05);
        d = vec3<f32>(0.72, 0.46, 0.44);
    }
    return select(select(d, b, c == 1), a, c == 0);
}

// --- people.gdshader: uv the pivot height and part plus the pivot's distance out (v flipped), uv1 the forearm or
// calf share and limb weight (arms right positive, legs ±(2 + weight)), uv2 and uv3 an arm's elbow and shoulder depth.
// custom: gesture (pose / 16), phase (a runner's pace), then picks for skin, hair, clothes, hat and pack.
const SKIN: i32 = 0; const TOP: i32 = 1; const BOTTOM: i32 = 2; const HAIR: i32 = 3; const SHOES: i32 = 4; const CAP: i32 = 5;
const SUNHAT: i32 = 6; const BEANIE: i32 = 7; const EYE: i32 = 8; const IRIS: i32 = 9; const PACK: i32 = 11;
const JACKET: i32 = 13; const KIT: i32 = 14; const BIB: i32 = 15; const JEANS: i32 = 16; const GREY: i32 = 17;
const CLAP: i32 = 0; const FLAG_POSE: i32 = 3; const CROSSED: i32 = 4; const FILM: i32 = 5; const SHOUT: i32 = 6;
const SHOULDERS: i32 = 7; const RUN: i32 = 8;

// Each gesture's arms, right then left (CLAP to SHOUT, then IDLE), as people.gdshader's ARMS: shoulder flex calm and
// excited, inward, out and up, the upper arm's twist, elbow flex calm and excited, the beat's speed and its swings.
const ARM_ROW: i32 = 14;
const ARMS = array<f32, 210>(
    0.45, 0.7, 0.36, 0.44, 0.0, 0.0, 0.0, 1.3, 1.6, 13.0, 0.0, 0.06, 0.0, 0.0,
    0.45, 0.7, 0.36, 0.44, 0.0, 0.0, 0.0, 1.3, 1.6, 13.0, 0.0, 0.06, 0.0, 0.0,
    0.0, 0.0, 0.0, 0.0, 1.6, 1.9, 1.4, 1.0, 1.2, 6.0, 0.0, 0.0, 0.05, 0.3,
    0.05, 0.05, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.7, 0.04, 0.0, 0.0, 0.0,
    0.1, 0.2, 0.0, 0.0, 2.0, 2.6, 1.4, 0.9, 0.2, 9.0, 0.0, 0.0, 0.2, 0.1,
    0.1, 0.2, 0.0, 0.0, 2.0, 2.6, 1.4, 0.9, 0.2, 9.0, 0.0, 0.0, 0.2, 0.1,
    0.0, 0.0, 0.0, 0.0, 2.7, 2.7, 0.0, 0.0, 0.0, 2.5, 0.0, 0.0, 0.15, 0.0,
    0.05, 0.05, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.7, 0.04, 0.0, 0.0, 0.0,
    0.65, 0.65, 0.1, 0.1, 0.0, 0.0, -1.2, 1.8, 1.8, 0.0, 0.0, 0.0, 0.0, 0.0,
    0.45, 0.45, 0.1, 0.1, 0.0, 0.0, -1.2, 1.75, 1.75, 0.0, 0.0, 0.0, 0.0, 0.0,
    1.0, 1.0, 0.35, 0.35, 0.0, 0.0, 0.0, 1.4, 1.4, 0.0, 0.0, 0.0, 0.0, 0.0,
    1.0, 1.0, 0.35, 0.35, 0.0, 0.0, 0.0, 1.4, 1.4, 0.0, 0.0, 0.0, 0.0, 0.0,
    0.65, 0.65, 0.35, 0.35, 0.0, 0.0, 0.0, 2.3, 2.3, 0.0, 0.0, 0.0, 0.0, 0.0,
    0.65, 0.65, 0.35, 0.35, 0.0, 0.0, 0.0, 2.3, 2.3, 0.0, 0.0, 0.0, 0.0, 0.0,
    0.05, 0.05, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.7, 0.04, 0.0, 0.0, 0.0
);

// Rodrigues: a turn of `a` about the unit `axis`.
fn turn(axis: vec3<f32>, a: f32) -> mat3x3<f32> {
    let k = mat3x3<f32>(vec3<f32>(0.0, axis.z, -axis.y), vec3<f32>(-axis.z, 0.0, axis.x), vec3<f32>(axis.y, -axis.x, 0.0));
    let i = mat3x3<f32>(vec3<f32>(1.0, 0.0, 0.0), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, 0.0, 1.0));
    return i + k * sin(a) + (k * k) * (1.0 - cos(a));
}

// An arm vertex posed as a two-joint chain: the forearm bent about the elbow's hinge, the arm twisted about the upper
// arm and turned at the shoulder, partial shares turning by part of the angle so skin round the joints stays round.
fn pose_arm(v: vec3<f32>, n: vec3<f32>, shoulder: vec3<f32>, elbow: vec3<f32>, pose: i32, side: f32, t: f32, phase: f32,
        excite: f32, arm: f32, fore: f32) -> Posed {
    let row = select(14, pose * 2 + select(1, 0, side > 0.0), pose <= SHOUT) * ARM_ROW;
    var arms = ARMS;
    let beat = sin(t * arms[row + 9] + phase) * mix(0.3, 1.0, excite);
    let flex = mix(arms[row], arms[row + 1], excite) + beat * arms[row + 10];
    let inward = mix(arms[row + 2], arms[row + 3], excite) + beat * arms[row + 11];
    let out_up = mix(arms[row + 4], arms[row + 5], excite) + beat * arms[row + 12];
    let bend = clamp(mix(arms[row + 7], arms[row + 8], excite) + beat * arms[row + 13], 0.0, 2.4);
    let upper = normalize(elbow - shoulder);
    let hinge = normalize(vec3<f32>(-upper.y, upper.x, 0.0));
    let e = turn(hinge, bend * fore);
    let s = rot_z(side * out_up * arm) * rot_y(side * inward * arm) * rot_x(flex * arm) * turn(upper, side * arms[row + 6] * arm);
    let p = elbow + e * (v - elbow);
    return Posed(shoulder + s * (p - shoulder), s * (e * n));
}

// Whether an instance wears an optional part: one hat in two (caps most), a pack in two of those built with one.
fn wears(part: i32, p: vec4<f32>) -> bool {
    let h = fract(p.b * 7.7 + p.a * 3.3);
    if (part == CAP) { return h < 0.26; }
    if (part == SUNHAT) { return h >= 0.26 && h < 0.4; }
    if (part == BEANIE) { return h >= 0.4 && h < 0.48; }
    if (part == PACK) { return fract(p.a * 5.1) < 0.5; }
    return true;
}

fn people_pick(v: LifeIn) -> vec4<f32> {
    let code = floor(1.0 - v.uv.y + 0.001);
    // A child on a parent's shoulders dresses differently from them.
    return select(v.custom, fract(v.custom * vec4<f32>(1.0, 1.0, 3.71, 5.13) + vec4<f32>(0.0, 0.0, 0.37, 0.61)), code >= 19.5);
}

fn pose_people(v: LifeIn, model: mat4x4<f32>, t: f32) -> Posed {
    let coded = 1.0 - v.uv.y;
    let code = floor(coded + 0.001);
    let out_x = coded - code;
    let fore = v.uv1.x;
    let limb = 1.0 - v.uv1.y;
    let part = i32(code) % 20;
    let pick = people_pick(v);
    let pose = i32(v.custom.r * 16.0);
    let phase = v.custom.g * 6.2832;
    let origin = model[3].xyz;
    let dist = distance(origin, life.rider.xyz);
    let excite = smoothstep(60.0, 8.0, dist);
    var p = v.position;
    var n = v.normal;
    if (!wears(part, pick)) {
        // Folded away inside the body.
        p = vec3<f32>(0.0, v.uv.x, 0.0);
    } else if (pose == RUN) {
        // A runner's stride: legs swinging about the hips with the knee bending on the back swing, arms against them.
        let run = v.custom.g;
        let cycle = t * 9.0;
        let w = abs(limb);
        let side = sign(limb);
        let offset = select(3.1416, 0.0, side > 0.0);
        if (w > 1.5) {
            let k = clamp(w - 2.0, 0.0, 1.0);
            let swing = sin(cycle + offset);
            let hip = vec3<f32>(side * out_x, v.uv.x, 0.0);
            let thigh = rot_x(swing * 0.55 * run);
            let knee = hip + thigh * vec3<f32>(0.0, -v.uv.x * 0.47, 0.0);
            let calf = rot_x(-(0.25 + 0.75 * max(0.0, -cos(cycle + offset))) * run * 1.3);
            var moved = hip + thigh * (p - hip);
            moved = mix(moved, knee + calf * (moved - knee), smoothstep(0.3, 0.7, fore));
            p = mix(p, moved, k);
            n = normalize(mix(n, thigh * n, k));
        } else if (w > 0.001) {
            let shoulder = vec3<f32>(side * out_x, v.uv.x, 0.0);
            let m = rot_x(sin(cycle + select(0.0, 3.1416, side > 0.0)) * 0.6 * run);
            let arm = smoothstep(0.2, 0.7, w);
            p = mix(p, shoulder + m * (p - shoulder), arm);
        }
        p = rot_x(-0.12 * run) * p;
        p.y += abs(sin(cycle)) * 0.05 * run;
    } else {
        let w = abs(limb);
        // Sharpened, so the flanks stay put as the arm swings away from them.
        let arm = select(smoothstep(0.2, 0.7, w), 0.0, w > 1.5);
        if (arm > 0.001) {
            let side = sign(limb);
            let shoulder = vec3<f32>(side * out_x, v.uv.x, 1.0 - v.uv3.y);
            let elbow = vec3<f32>(v.uv2.x, 1.0 - v.uv2.y, v.uv3.x);
            // A clap's hands meet in time; other arms beat out of step.
            let beat_phase = phase + select(side, 0.0, pose == CLAP);
            let posed = pose_arm(p, n, shoulder, elbow, pose, side, t, beat_phase, excite, arm, smoothstep(0.0, 1.0, fore));
            p = posed.p;
            n = normalize(posed.n);
        }
    }
    // Turning to follow the rider by; flag bearers too busy waving, runners looking ahead.
    let rel = transpose(mat3x3<f32>(model[0].xyz, model[1].xyz, model[2].xyz)) * (life.rider.xyz - origin);
    let look = smoothstep(90.0, 15.0, dist) * select(select(1.0, 0.0, pose == RUN), 0.3, pose == FLAG_POSE);
    let yaw = rot_y(clamp(atan2(-rel.x, -rel.z), -1.3, 1.3) * look);
    p = yaw * p;
    n = yaw * n;
    // The nearest jump as the rider goes by; those filming or with a child up hold still.
    let still = pose == FLAG_POSE || pose == FILM || pose == SHOULDERS || pose == CROSSED || pose == RUN;
    let hops = select(select(1.0, 0.0, still), 0.3, pose == CLAP);
    p.y += max(0.0, sin(t * 8.0 + phase)) * 0.22 * smoothstep(25.0, 5.0, dist) * hops;
    return Posed(p, n);
}

// --- cloth.gdshader: a flag's cloth (uv.x out from the pole) turns downwind about its pole and ripples; bunting's
// pennants swing about their line. custom: the pattern (r × 8), the phase.
fn pose_cloth(v: LifeIn, model: mat4x4<f32>, t: f32, bunting: bool) -> Posed {
    if (v.uv.x < -0.5) {
        return Posed(v.position, v.normal);
    }
    let phase = v.custom.g * 6.2832;
    let strength = clamp(g.wind.z, 0.3, 2.5);
    let down = transpose(mat3x3<f32>(model[0].xyz, model[1].xyz, model[2].xyz)) * vec3<f32>(g.wind.x, 0.0, g.wind.y);
    var p = v.position;
    if (bunting) {
        let swing = (0.25 + 0.2 * sin(t * 3.0 * strength + p.z * 9.0 + phase)) * strength * v.uv.y;
        p.x += sign(down.x + 0.001) * swing * 0.35;
        p.y += abs(swing) * 0.08;
        return Posed(p, v.normal);
    }
    let yaw = atan2(-down.z, down.x) + sin(t * 0.6 + phase) * 0.15;
    let u = v.uv.x;
    let wave = sin(u * 9.0 - t * (4.0 + 3.0 * strength) + phase) * u * (0.06 + 0.06 * strength);
    let droop = (1.0 - min(strength, 1.0)) * u * u * 0.35;
    p = vec3<f32>(p.x, p.y - droop, p.z + wave);
    let c = cos(yaw);
    let s = sin(yaw);
    return Posed(vec3<f32>(p.x * c + p.z * s, p.y, -p.x * s + p.z * c), vec3<f32>(s, 0.0, c) * sign(v.normal.z + 0.0001));
}

fn pose_life(v: LifeIn, model: mat4x4<f32>, t: f32) -> Posed {
    let path = v.extra.x;
    if (path > 28.0) {
        return pose_sea(v, model, t);
    }
    if (path < 5.0) {
        return pose_animal(v, t);
    }
    if (path < 15.0) {
        return pose_people(v, model, t);
    }
    return pose_cloth(v, model, t, path > 21.0);
}

@vertex
fn vs_life(v: LifeIn) -> LifeOut {
    let model = mat4x4<f32>(v.m0, v.m1, v.m2, v.m3);
    let t = g.sun_color.w;
    let now = pose_life(v, model, t);
    // Where this corner was a frame ago, so the temporal resolve follows the animation.
    let then = pose_life(v, model, t - 1.0 / 60.0);
    let world = model * vec4<f32>(now.p, 1.0);
    var out: LifeOut;
    out.clip = g.view_proj * world;
    out.world = world.xyz;
    out.normal = normalize((model * vec4<f32>(now.n, 0.0)).xyz);
    out.uv = v.uv;
    out.color = v.color;
    out.now = g.clip_from_world * world;
    // A boat placed each frame carries its velocity; everything else moves only in here.
    let moved = select(vec3<f32>(0.0), v.extra.yzw / 60.0, v.extra.x > 29.0 && v.extra.x < 31.0);
    out.before = g.prev_clip_from_world * (model * vec4<f32>(then.p, 1.0) - vec4<f32>(moved, 0.0));
    out.local = now.p;
    var code = 0.0;
    out.pick = v.custom;
    if (v.extra.x > 28.0) {
        code = sea_code(v);
    } else if (v.extra.x < 5.0) {
        code = floor(1.0 - v.uv1.y + 0.05);
    } else if (v.extra.x < 15.0) {
        code = f32(i32(floor(1.0 - v.uv.y + 0.001)) % 20);
        out.pick = people_pick(v);
    }
    out.code = vec2<f32>(code, v.extra.x);
    return out;
}

const SKINS = array<vec3<f32>, 8>(vec3<f32>(0.89, 0.7, 0.58), vec3<f32>(0.85, 0.64, 0.5), vec3<f32>(0.8, 0.58, 0.45),
    vec3<f32>(0.74, 0.53, 0.4), vec3<f32>(0.65, 0.45, 0.32), vec3<f32>(0.54, 0.36, 0.25), vec3<f32>(0.42, 0.27, 0.18), vec3<f32>(0.3, 0.19, 0.13));
const HAIRS = array<vec3<f32>, 6>(vec3<f32>(0.07, 0.06, 0.05), vec3<f32>(0.18, 0.12, 0.08), vec3<f32>(0.33, 0.22, 0.13),
    vec3<f32>(0.47, 0.22, 0.1), vec3<f32>(0.72, 0.58, 0.37), vec3<f32>(0.52, 0.4, 0.26));
const GREYS = array<vec3<f32>, 3>(vec3<f32>(0.62, 0.61, 0.59), vec3<f32>(0.82, 0.81, 0.79), vec3<f32>(0.45, 0.44, 0.43));
const TOPS = array<vec3<f32>, 12>(vec3<f32>(0.78, 0.1, 0.1), vec3<f32>(0.97, 0.8, 0.1), vec3<f32>(0.12, 0.3, 0.68),
    vec3<f32>(0.94, 0.94, 0.92), vec3<f32>(0.16, 0.52, 0.27), vec3<f32>(0.96, 0.45, 0.1), vec3<f32>(0.12, 0.12, 0.14),
    vec3<f32>(0.9, 0.42, 0.62), vec3<f32>(0.45, 0.7, 0.9), vec3<f32>(0.45, 0.2, 0.5), vec3<f32>(0.6, 0.6, 0.6), vec3<f32>(0.12, 0.16, 0.32));
const JACKETS = array<vec3<f32>, 6>(vec3<f32>(0.12, 0.17, 0.32), vec3<f32>(0.18, 0.33, 0.22), vec3<f32>(0.72, 0.14, 0.12),
    vec3<f32>(0.1, 0.1, 0.11), vec3<f32>(0.72, 0.64, 0.5), vec3<f32>(0.36, 0.45, 0.55));
const KITS = array<vec3<f32>, 6>(vec3<f32>(0.95, 0.82, 0.1), vec3<f32>(0.1, 0.35, 0.75), vec3<f32>(0.85, 0.1, 0.12),
    vec3<f32>(0.1, 0.62, 0.4), vec3<f32>(0.95, 0.95, 0.95), vec3<f32>(0.08, 0.08, 0.1));
const BOTTOMS = array<vec3<f32>, 6>(vec3<f32>(0.6, 0.55, 0.42), vec3<f32>(0.14, 0.18, 0.3), vec3<f32>(0.08, 0.08, 0.09),
    vec3<f32>(0.36, 0.36, 0.38), vec3<f32>(0.82, 0.78, 0.68), vec3<f32>(0.3, 0.34, 0.22));
const DENIM = array<vec3<f32>, 3>(vec3<f32>(0.22, 0.32, 0.5), vec3<f32>(0.12, 0.16, 0.27), vec3<f32>(0.45, 0.55, 0.68));
const HATS = array<vec3<f32>, 8>(vec3<f32>(0.85, 0.12, 0.1), vec3<f32>(0.95, 0.95, 0.93), vec3<f32>(0.12, 0.2, 0.45),
    vec3<f32>(0.95, 0.8, 0.1), vec3<f32>(0.1, 0.1, 0.1), vec3<f32>(0.18, 0.5, 0.28), vec3<f32>(0.9, 0.85, 0.65), vec3<f32>(0.95, 0.5, 0.12));
const STRAW = array<vec3<f32>, 3>(vec3<f32>(0.86, 0.76, 0.52), vec3<f32>(0.95, 0.93, 0.88), vec3<f32>(0.66, 0.6, 0.44));
const SHOE = array<vec3<f32>, 4>(vec3<f32>(0.93, 0.93, 0.92), vec3<f32>(0.1, 0.1, 0.11), vec3<f32>(0.45, 0.45, 0.47), vec3<f32>(0.42, 0.28, 0.16));
const PACKS = array<vec3<f32>, 4>(vec3<f32>(0.15, 0.17, 0.2), vec3<f32>(0.75, 0.2, 0.12), vec3<f32>(0.2, 0.35, 0.55), vec3<f32>(0.35, 0.4, 0.25));

struct Surface {
    colour: vec3<f32>,
    rough: f32,
    spec: f32,
};

fn people_surface(part: i32, p: vec4<f32>, local: vec3<f32>) -> Surface {
    var s = Surface(vec3<f32>(0.06), 0.85, 0.3);
    var skins = SKINS; var hairs = HAIRS; var greys = GREYS; var tops = TOPS; var jackets = JACKETS; var kits = KITS;
    var bottoms = BOTTOMS; var denim = DENIM; var hats = HATS; var straw = STRAW; var shoe = SHOE; var packs = PACKS;
    if (part == SKIN) {
        // Most of a European roadside fair to olive, some brown to deep.
        let k = fract(p.b * 7.31);
        s.colour = skins[select(5 + i32((k - 0.75) / 0.25 * 3.0), i32(k / 0.75 * 5.0), k < 0.75)];
        s.rough = 0.6;
        s.spec = 0.35;
    } else if (part == HAIR) {
        s.colour = hairs[i32(fract(p.b * 3.17) * 6.0)];
        s.rough = 0.55;
    } else if (part == GREY) {
        s.colour = greys[i32(fract(p.b * 3.17) * 3.0)];
        s.rough = 0.55;
    } else if (part == TOP) {
        s.colour = tops[i32(p.a * 12.0) % 12];
    } else if (part == JACKET) {
        s.colour = jackets[i32(p.a * 6.0) % 6];
        s.rough = 0.6;
    } else if (part == KIT) {
        // A team jersey: its colour, a band across the chest and side panels in the second.
        let team = i32(fract(p.a * 2.9) * 6.0);
        let band = step(abs(local.y - 1.25), 0.05) + step(0.13, abs(local.x)) * step(local.y, 1.4);
        s.colour = mix(kits[team], kits[(team + 2) % 6], clamp(band, 0.0, 1.0));
        s.rough = 0.45;
    } else if (part == BIB) {
        s.colour = vec3<f32>(0.05);
        s.rough = 0.5;
    } else if (part == BOTTOM) {
        s.colour = bottoms[i32(fract(p.a * 13.7) * 6.0)];
    } else if (part == JEANS) {
        s.colour = denim[i32(fract(p.a * 13.7) * 3.0)];
    } else if (part == SHOES) {
        s.colour = shoe[i32(fract(p.b * 5.3) * 4.0)];
    } else if (part == CAP || part == BEANIE) {
        s.colour = hats[i32(fract(p.a * 9.1 + p.b) * 8.0)];
    } else if (part == SUNHAT) {
        s.colour = straw[i32(fract(p.a * 4.3) * 3.0)];
    } else if (part == EYE) {
        s.colour = vec3<f32>(0.86, 0.84, 0.8);
        s.rough = 0.2;
    } else if (part == IRIS) {
        s.colour = mix(vec3<f32>(0.16, 0.1, 0.06), vec3<f32>(0.2, 0.32, 0.42), step(0.7, fract(p.b * 11.3)));
        s.rough = 0.2;
    } else if (part == PACK) {
        s.colour = packs[i32(fract(p.a * 6.7) * 4.0)];
    } else {
        s.rough = 0.3;
    }
    s.colour = pow(s.colour, vec3<f32>(2.2));
    return s;
}

fn cloth_colour(k: i32, uv: vec2<f32>) -> vec3<f32> {
    if (k == 0) {
        return select(vec3<f32>(0.05, 0.55, 0.2), vec3<f32>(0.95), abs(uv.y - 0.5) > 0.36);
    }
    if (k == 1) {
        let cell = fract(uv * vec2<f32>(5.0, 3.5)) - 0.5;
        return select(vec3<f32>(0.95), vec3<f32>(0.8, 0.05, 0.05), length(cell) < 0.28);
    }
    var schemes = array<vec3<f32>, 12>(vec3<f32>(0.8, 0.1, 0.1), vec3<f32>(0.95), vec3<f32>(0.1, 0.25, 0.6),
        vec3<f32>(0.95, 0.45, 0.05), vec3<f32>(0.95), vec3<f32>(0.1, 0.5, 0.2),
        vec3<f32>(0.05, 0.05, 0.05), vec3<f32>(0.95, 0.8, 0.1), vec3<f32>(0.8, 0.1, 0.1),
        vec3<f32>(0.1, 0.3, 0.7), vec3<f32>(0.95, 0.85, 0.2), vec3<f32>(0.1, 0.3, 0.7));
    let band = i32(clamp(uv.x * 3.0, 0.0, 2.99));
    return schemes[((k - 2) % 4) * 3 + band];
}

@fragment
fn fs_life(in: LifeOut, @builtin(front_facing) front: bool) -> FragmentOut {
    var base: VertexOut;
    base.clip = in.clip;
    base.world = in.world;
    base.normal = in.normal;
    base.uv = in.uv;
    base.color = in.color;
    base.now = in.now;
    base.before = in.before;
    let path = in.code.y;
    let c = i32(in.code.x + 0.5);
    if (path > 28.0) {
        return sea_surface(base, front, path, c, in.pick);
    }
    if (path < 5.0) {
        let species = i32(path + 0.5);
        var colour = coat(species, i32(in.pick.r * 4.0 + 0.01) % 4, c) * (0.92 + 0.16 * in.pick.b);
        let wool = species == 1 && c == 0;
        if (wool) {
            colour *= 0.82 + 0.3 * (noise3(in.local * 14.0) * 0.6 + noise3(in.local * 31.0) * 0.4);
        } else {
            // A hide: hair lying in soft drifts, a little lighter along the back and darker under the belly.
            let hair = noise3(in.local * vec3<f32>(5.0, 9.0, 5.0)) * 0.6 + noise3(in.local * 37.0) * 0.4;
            colour *= (0.9 + 0.16 * hair) * mix(0.86, 1.04, smoothstep(0.3, 1.2, in.local.y));
        }
        let rough = select(select(0.75, 0.5, species == 2 && c == 0), 0.97, wool);
        return shade(base, front, pow(colour, vec3<f32>(2.2)), in.normal, rough, 0.3, 0u);
    }
    if (path < 15.0) {
        let s = people_surface(c, in.pick, in.local);
        return shade(base, front, s.colour, in.normal, s.rough, s.spec, 0u);
    }
    if (in.uv.x < -0.5) {
        // The pole: painted metal for a flag, a wooden stick for one in hand.
        return shade(base, front, srgb_to_linear(in.color.rgb), in.normal, 0.4, 0.5, 0u);
    }
    var colour = in.color.rgb;
    if (path < 21.0) {
        colour = cloth_colour(i32(in.pick.r * 8.0 + 0.5), in.uv);
    }
    return shade(base, front, colour, in.normal, 0.8, 0.3, 2u);
}
