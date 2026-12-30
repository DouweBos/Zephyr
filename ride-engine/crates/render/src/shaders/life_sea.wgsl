// The sea's life, appended with life.wgsl: boats (path 30) rocking at their moorings, under way along their lanes
// (placed each frame, their velocity in extra.yzw) or sailing their circles offshore, birds in flight (32) and ducks
// and swans on the water (34). A bird's whole flight is a function of time here, so its motion vectors come free.

// Boats, as boat.gdshader: each corner's colour code in uv.x, its flutter in 1 - uv.y. custom: hull pick, phase,
// mode (0 moored, 1 under way, 2 sailing a circle), and a sailboat's circle's starting angle.
const SAIL_RADIUS: f32 = 160.0;
const SAIL_SPEED: f32 = 2.6;

fn pose_boat(v: LifeIn, model: mat4x4<f32>, t: f32) -> Posed {
    let phase = v.custom.g * 6.2832;
    let mode = i32(v.custom.b + 0.5);
    let strength = clamp(g.wind.z, 0.3, 2.5);
    var p = v.position;
    // A sail's free edge flutters, more in a wind.
    let flutter = 1.0 - v.uv.y;
    p.x += sin(t * (4.0 + strength * 2.0) + p.y * 1.3 + p.z * 0.9) * 0.05 * strength * flutter * select(0.0, 1.0, v.uv.x > 7.0);
    // Rocking on the swell, each boat in its own time, more under way and in a wind.
    let swell = select(1.0, 1.6, mode != 0) * (0.7 + 0.3 * strength);
    let pitch = sin(t * 0.9 + phase) * 0.03 * swell;
    let roll = sin(t * 0.7 + phase * 2.0) * 0.05 * swell + select(0.0, 0.2 + sin(t * 0.5 + phase) * 0.04, mode == 2);
    var r = rot_x(pitch) * rot_z(roll);
    var o = vec3<f32>(0.0, sin(t * 1.1 + phase) * 0.12 * swell, 0.0);
    if (mode == 2) {
        // Round a circle on its left at SAIL_SPEED, bow along it (-z forward), heeled to leeward.
        let start = v.custom.a * 6.2832;
        let a = -t * SAIL_SPEED / SAIL_RADIUS + start;
        let local = transpose(mat3x3<f32>(normalize(model[0].xyz), normalize(model[1].xyz), normalize(model[2].xyz)));
        let around = (vec3<f32>(cos(a), 0.0, sin(a)) - vec3<f32>(cos(start), 0.0, sin(start))) * SAIL_RADIUS;
        let ahead = vec3<f32>(sin(a), 0.0, -cos(a));
        let yaw = atan2(-ahead.x, -ahead.z);
        let base = atan2(model[2].x, model[2].z);
        r = rot_y(yaw - base) * r;
        o += local * around;
    }
    return Posed(r * p + o, r * v.normal);
}

const HULLS = array<vec3<f32>, 6>(vec3<f32>(0.08, 0.16, 0.32), vec3<f32>(0.55, 0.1, 0.08), vec3<f32>(0.1, 0.3, 0.2),
    vec3<f32>(0.9, 0.9, 0.88), vec3<f32>(0.35, 0.55, 0.7), vec3<f32>(0.06, 0.06, 0.07));
const BOAT_PAINT = array<vec3<f32>, 8>(vec3<f32>(0.0), vec3<f32>(0.9, 0.9, 0.88), vec3<f32>(0.42, 0.1, 0.08),
    vec3<f32>(0.55, 0.4, 0.25), vec3<f32>(0.7, 0.7, 0.72), vec3<f32>(0.04, 0.05, 0.06), vec3<f32>(0.16, 0.15, 0.14), vec3<f32>(0.94, 0.93, 0.89));

fn boat_surface(base: VertexOut, front: bool, code: i32, pick: f32) -> FragmentOut {
    var hulls = HULLS;
    var paint = BOAT_PAINT;
    let colour = select(paint[min(code, 7)], hulls[i32(pick * 6.0) % 6], code == 0);
    let rough = select(select(select(0.8, 0.35, code == 4), 0.12, code == 5), 0.3, code == 0);
    return shade(base, front, pow(colour, vec3<f32>(2.2)), base.normal, rough, select(0.5, 0.9, code == 5), select(0u, 2u, code == 7));
}

// --- Birds. custom: kind (0 gull, 1 gannet, 2 small bird, 3 goose, 4 buzzard; r × 8), phase, range, the presence it
// leaves below; extra: path, its place in the flock, the flock's seed, the cliff or ground below (metres down).
struct Flight {
    at: vec3<f32>,
    ahead: vec3<f32>,
    bank: f32,
    // 0 gliding, 1 beating; folded for a dive or settled on the ground.
    beat: f32,
    fold: f32,
    shown: f32,
};

fn h1(x: f32) -> f32 { return fract(sin(x * 12.9898 + 4.1414) * 43758.5453); }

fn circling(r: f32, speed: f32, phase: f32, t: f32, height: f32) -> Flight {
    let dir = select(-1.0, 1.0, fract(phase * 3.7) > 0.33);
    let a = t * speed / max(r, 1.0) * dir + phase * 6.2832;
    let at = vec3<f32>(cos(a) * r, height + sin(t * 0.3 + phase * 9.0) * 3.0, sin(a) * r);
    let ahead = normalize(vec3<f32>(-sin(a), 0.0, cos(a)) * dir);
    return Flight(at, ahead, 0.45 * dir, 0.0, 0.0, 1.0);
}

fn fly(v: LifeIn, t: f32) -> Flight {
    let kind = i32(v.custom.r * 8.0 + 0.01);
    let phase = v.custom.g;
    let range = v.custom.b;
    let index = v.extra.y;
    let seed = v.extra.z;
    let below = v.extra.w;
    if (kind == 0 || kind == 4) {
        // Gulls wheel low over the harbour or shore, a buzzard pair high over the slope; each its own circle.
        let r = range * (0.3 + 0.7 * h1(phase + 1.0));
        var f = circling(r, select(7.0, 9.0, kind == 0), phase, t, select(8.0 * h1(phase + 2.0) - 2.0, 25.0 * index, kind == 4));
        f.at += vec3<f32>(h1(phase + 3.0) - 0.5, 0.0, h1(phase + 4.0) - 0.5) * range * 0.4;
        return f;
    }
    if (kind == 1) {
        // Gannets along the cliff, now and then one folding to dive into the sea and climbing back.
        var f = circling(range * (0.4 + 0.6 * h1(phase + 1.0)), 10.0, phase, t, (h1(phase + 2.0) - 0.4) * below * 0.6);
        let period = 30.0 + 20.0 * h1(phase + 5.0);
        let u = fract(t / period + phase);
        if (u > 0.8) {
            let d = (u - 0.8) / 0.2;
            let drop = select(1.0 - smoothstep(0.35, 1.0, d), smoothstep(0.0, 0.3, d), d < 0.3);
            f.at.y = mix(f.at.y, -below + 0.5, drop);
            f.fold = select(0.0, 1.0, d < 0.3) * smoothstep(0.0, 0.08, d);
            f.ahead = normalize(f.ahead + vec3<f32>(0.0, select(0.0, -2.5, d < 0.3), 0.0));
            f.bank = 0.0;
            f.beat = select(0.0, 1.0, d > 0.35);
        }
        return f;
    }
    if (kind == 3) {
        // A skein in a V crossing the haunt in a straight line every five minutes, wings beating slowly.
        let period = 300.0;
        let n = floor((t + seed * period) / period);
        let since = t + seed * period - n * period;
        let heading = h1(n + seed * 17.0) * 6.2832;
        let dir = vec3<f32>(cos(heading), 0.0, sin(heading));
        let side = vec3<f32>(-dir.z, 0.0, dir.x);
        let rank = floor((index + 1.0) / 2.0);
        let wing = select(-1.0, 1.0, fract(index / 2.0) > 0.25);
        let lead = -range + 14.0 * since;
        let at = dir * (lead - rank * 3.5) + side * wing * rank * 3.2 + vec3<f32>(0.0, sin(t * 0.4 + index) * 0.5, 0.0);
        let shown = select(0.0, 1.0, lead < range && since < 2.0 * range / 14.0);
        return Flight(at, dir, 0.0, 1.0, 0.0, shown);
    }
    // Small birds rising together from the ground, wheeling about and settling somewhere new, over and over.
    let period = 45.0;
    let k = floor(t / period + seed);
    let u = t / period + seed - k;
    let a0 = h1(k + seed * 31.0) * 6.2832;
    let a1 = h1(k + 1.0 + seed * 31.0) * 6.2832;
    let here = vec3<f32>(cos(a0), 0.0, sin(a0)) * range * h1(k + 7.0);
    let there = vec3<f32>(cos(a1), 0.0, sin(a1)) * range * h1(k + 8.0);
    let scatter = vec3<f32>(h1(phase + 1.0) - 0.5, 0.0, h1(phase + 2.0) - 0.5) * 7.0;
    let air = smoothstep(0.0, 0.08, u) * (1.0 - smoothstep(0.62, 0.7, u));
    let across = smoothstep(0.05, 0.65, u);
    let wheel = vec3<f32>(sin(t * 0.9 + phase * 6.0) * 5.0, sin(t * 1.3 + phase * 4.0) * 1.5, cos(t * 0.8 + phase * 6.0) * 5.0);
    let at = mix(here, there, across) + scatter + wheel * air + vec3<f32>(0.0, -below + 0.08 + air * (below + 7.0), 0.0);
    let ahead = normalize(there - here + vec3<f32>(cos(t * 0.9 + phase * 6.0), 0.0, -sin(t * 0.8 + phase * 6.0)) * 4.0 + vec3<f32>(0.001));
    return Flight(at, ahead, sin(t * 0.7 + phase * 6.0) * 0.5 * air, 1.0, 1.0 - air, 1.0);
}

fn pose_bird(v: LifeIn, t: f32) -> Posed {
    let kind = i32(v.custom.r * 8.0 + 0.01);
    let f = fly(v, t);
    let presence = life.rider.w;
    var sizes = array<f32, 5>(1.3, 1.8, 0.7, 1.6, 1.3);
    let size = sizes[min(kind, 4)];
    let shown = f.shown * select(0.0, 1.0, v.custom.a < presence);
    var p = v.position;
    // Wings beat about the body, the big birds gliding between beats; folded back for a dive or on the ground.
    let rate = select(select(4.5, 22.0, kind == 2), 2.6, kind == 3);
    let glide = select(smoothstep(0.2, 0.6, sin(t * 0.4 + v.custom.g * 19.0)), 1.0, kind == 2 || f.beat > 0.5);
    let beat = sin(t * rate + v.custom.g * 6.2832);
    let lift = mix(0.3, beat * 0.6, glide);
    let span = abs(p.x);
    p.y += span * lift * (1.0 - f.fold);
    p.x *= 1.0 - 0.75 * f.fold;
    p.z += span * 0.6 * f.fold;
    let yaw = atan2(-f.ahead.x, -f.ahead.z);
    let pitch = asin(clamp(f.ahead.y / max(length(f.ahead), 1e-4), -1.0, 1.0));
    let r = rot_y(yaw) * rot_x(pitch) * rot_z(f.bank);
    return Posed(r * (p * size * shown) + f.at, r * v.normal);
}

fn bird_colour(kind: i32, code: i32) -> vec3<f32> {
    // Codes: 0 body, 1 wing, 2 wing tip, 3 head, 4 bill.
    if (code == 4) {
        return select(vec3<f32>(0.85, 0.65, 0.1), vec3<f32>(0.1), kind == 2 || kind == 3);
    }
    if (kind == 0) {
        return select(select(vec3<f32>(0.92, 0.92, 0.9), vec3<f32>(0.62, 0.64, 0.66), code == 1), vec3<f32>(0.08), code == 2);
    }
    if (kind == 1) {
        return select(select(vec3<f32>(0.95, 0.95, 0.93), vec3<f32>(0.9, 0.82, 0.55), code == 3), vec3<f32>(0.06), code == 2);
    }
    if (kind == 3) {
        return select(select(vec3<f32>(0.42, 0.38, 0.33), vec3<f32>(0.32, 0.29, 0.25), code >= 1), vec3<f32>(0.06), code == 3);
    }
    if (kind == 4) {
        return select(vec3<f32>(0.35, 0.24, 0.14), vec3<f32>(0.22, 0.15, 0.09), code == 2);
    }
    return select(vec3<f32>(0.2, 0.15, 0.11), vec3<f32>(0.1, 0.08, 0.07), code >= 1);
}

// --- Ducks and swans paddling slow circles on the water. custom: kind (0 duck, 1 swan), phase, range.
fn pose_waterfowl(v: LifeIn, t: f32) -> Posed {
    let phase = v.custom.g;
    let r = 2.0 + v.custom.b * h1(phase + 1.0);
    let dir = select(-1.0, 1.0, h1(phase + 2.0) > 0.5);
    let a = t * 0.25 / r * dir + phase * 6.2832;
    let at = vec3<f32>(cos(a) * r, sin(t * 1.3 + phase * 7.0) * 0.015, sin(a) * r);
    let ahead = vec3<f32>(-sin(a), 0.0, cos(a)) * dir;
    let yaw = atan2(-ahead.x, -ahead.z);
    let rot = rot_y(yaw);
    return Posed(rot * v.position + at, rot * v.normal);
}

fn waterfowl_colour(swan: bool, drake: bool, code: i32) -> vec3<f32> {
    // Codes: 0 body, 3 head, 4 bill, 5 breast.
    if (swan) {
        return select(vec3<f32>(0.95, 0.95, 0.93), vec3<f32>(0.9, 0.42, 0.08), code == 4);
    }
    if (code == 4) {
        return select(vec3<f32>(0.75, 0.5, 0.2), vec3<f32>(0.85, 0.75, 0.15), drake);
    }
    if (!drake) {
        return select(vec3<f32>(0.45, 0.33, 0.2), vec3<f32>(0.38, 0.27, 0.16), code == 3);
    }
    return select(select(vec3<f32>(0.6, 0.6, 0.58), vec3<f32>(0.05, 0.28, 0.12), code == 3), vec3<f32>(0.4, 0.22, 0.14), code == 5);
}

fn pose_sea(v: LifeIn, model: mat4x4<f32>, t: f32) -> Posed {
    if (v.extra.x < 31.0) {
        return pose_boat(v, model, t);
    }
    if (v.extra.x < 33.0) {
        return pose_bird(v, t);
    }
    return pose_waterfowl(v, t);
}

// Bird and waterfowl models carry their colour code in uv.y (glTF's flipped v: 0.5 - code).
fn sea_code(v: LifeIn) -> f32 {
    if (v.extra.x < 31.0) {
        return floor(v.uv.x);
    }
    return floor(0.5 - v.uv.y + 0.5);
}

fn sea_surface(base: VertexOut, front: bool, path: f32, c: i32, pick: vec4<f32>) -> FragmentOut {
    if (path < 31.0) {
        return boat_surface(base, front, c, pick.r);
    }
    if (path < 33.0) {
        let kind = i32(pick.r * 8.0 + 0.01);
        return shade(base, front, pow(bird_colour(kind, c), vec3<f32>(2.2)), base.normal, 0.9, 0.2, 2u);
    }
    let colour = waterfowl_colour(pick.r > 0.06, fract(pick.g * 7.3) > 0.45, c);
    return shade(base, front, pow(colour, vec3<f32>(2.2)), base.normal, 0.7, 0.3, 0u);
}
