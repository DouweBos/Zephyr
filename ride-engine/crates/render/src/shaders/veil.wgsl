// Summit Isle's portal veils (spec/composites/climb-islands.md): the gate the camera looks into is a window onto where
// it leads (window.rs draws it, `g.portal` says which gate and how open); from afar, or until the far side is in, a
// painted glimpse of that place. Its rim brightens as you near, sparks of light rising along it. One-sided, so a rider
// coming out of a gate sees through its back. Alpha 255 is a pylon's glowing channel; otherwise alpha / 40 picks the
// place: 0 the Ventoux, 1 the Alpe, 2 the Stelvio, 3 the Koppenberg, 4 Summit Isle's Gate Plaza.

@group(0) @binding(10) var window_color: texture_2d<f32>;
@group(0) @binding(11) var window_motion: texture_2d<f32>;

// How far off a gate starts to stir, and where it's fully awake, metres.
const VEIL_FAR: f32 = 90.0;
const VEIL_NEAR: f32 = 12.0;
// The opening at the model's scale, metres (world/tools/scenery_portals.py).
const VEIL_SIZE = vec2<f32>(14.4, 8.0);

struct Place {
    sky_top: vec3<f32>,
    sky_low: vec3<f32>,
    far: vec3<f32>,
    near: vec3<f32>,
    cap: vec3<f32>,
    ground: vec3<f32>,
    // Where the near range turns to snow (or the Ventoux's bare limestone), and the plain's horizon, in the opening's
    // heights.
    capline: f32,
    horizon: f32,
};

fn veil_place(k: u32) -> Place {
    switch k {
        case 0u: {
            return Place(vec3<f32>(0.2, 0.36, 0.74), vec3<f32>(0.95, 0.7, 0.4), vec3<f32>(0.3, 0.36, 0.36), vec3<f32>(0.07, 0.15, 0.06),
                vec3<f32>(0.86, 0.84, 0.78), vec3<f32>(0.36, 0.34, 0.14), 0.52, 0.2);
        }
        case 1u: {
            return Place(vec3<f32>(0.06, 0.2, 0.66), vec3<f32>(0.42, 0.6, 0.88), vec3<f32>(0.36, 0.44, 0.58), vec3<f32>(0.12, 0.26, 0.08),
                vec3<f32>(0.95, 0.97, 1.0), vec3<f32>(0.2, 0.36, 0.1), 0.66, 0.22);
        }
        case 2u: {
            return Place(vec3<f32>(0.08, 0.18, 0.48), vec3<f32>(0.68, 0.8, 0.96), vec3<f32>(0.5, 0.56, 0.68), vec3<f32>(0.22, 0.21, 0.2),
                vec3<f32>(0.96, 0.98, 1.0), vec3<f32>(0.2, 0.28, 0.12), 0.56, 0.24);
        }
        case 3u: {
            return Place(vec3<f32>(0.22, 0.34, 0.56), vec3<f32>(0.58, 0.66, 0.72), vec3<f32>(0.24, 0.34, 0.18), vec3<f32>(0.12, 0.27, 0.06),
                vec3<f32>(0.38, 0.13, 0.07), vec3<f32>(0.22, 0.4, 0.08), 9.0, 0.15);
        }
        default: {
            return Place(vec3<f32>(0.1, 0.38, 0.8), vec3<f32>(0.5, 0.8, 0.9), vec3<f32>(0.03, 0.22, 0.38), vec3<f32>(0.16, 0.34, 0.1),
                vec3<f32>(0.86, 0.8, 0.62), vec3<f32>(0.6, 0.56, 0.44), 9.0, 0.2);
        }
    }
}

// Ridged noise along a skyline: sharp crests, rounded hollows.
fn veil_crests(x: f32, seed: f32) -> f32 {
    var h = 0.0;
    var a = 0.6;
    var f = 1.0;
    for (var i = 0; i < 3; i++) {
        h += a * (1.0 - abs(noise(vec2<f32>(x * f, seed + f)) * 2.0 - 1.0));
        a *= 0.45;
        f *= 2.3;
    }
    return h;
}

// A ridge's height across the glimpse, in the opening's heights: (the far range's, the near one's).
fn veil_ridges(k: u32, x: f32) -> vec2<f32> {
    let n = noise(vec2<f32>(x * 23.0, 1.0)) - 0.5;
    switch k {
        case 0u: {
            // The Giant of Provence: one broad bald cone, the observatory's mast on its top, low hills behind.
            let cone = 0.8 - abs(x - 0.56) * 1.25 - pow(abs(x - 0.56), 2.0) * 0.6 + n * 0.02;
            let mast = step(abs(x - 0.56), 0.005) * 0.07 + step(abs(x - 0.56), 0.016) * 0.025;
            return vec2<f32>(0.27 + 0.08 * veil_crests(x * 3.0, 2.0), cone + mast);
        }
        case 1u: {
            // Green ridges under the Oisans' snowy peaks.
            return vec2<f32>(0.5 + 0.34 * veil_crests(x * 3.2, 3.0), 0.32 + 0.2 * veil_crests(x * 2.2, 8.0) + n * 0.02);
        }
        case 2u: {
            // The Ortler's glaciers over the pass's dark rock.
            return vec2<f32>(0.56 + 0.36 * veil_crests(x * 2.4, 5.0), 0.38 + 0.3 * veil_crests(x * 1.8, 11.0) + n * 0.03);
        }
        case 3u: {
            // The Flemish Ardennes: low green swells, a church tower on the hill.
            let tower = (0.13 + max(0.0, 0.07 - abs(x - 0.34) * 4.5)) * step(abs(x - 0.34), 0.016);
            return vec2<f32>(0.26 + 0.04 * sin(x * 9.0), 0.22 + 0.07 * sin(x * 4.0 + 1.3) + n * 0.01 + tower);
        }
        default: {
            // Summit Isle over the sea.
            let hump = 0.2 + 0.16 * pow(max(1.0 - abs(x - 0.6) * 3.0, 0.0), 1.4);
            return vec2<f32>(0.2, hump + n * 0.01);
        }
    }
}

// How far the road leading in is from a point of the glimpse, in the opening's widths: on across the plain from
// the gate itself, then up the near range (the Alpe's and Stelvio's hairpins, the Ventoux's long sweep, the
// Koppenberg's straight lane); negative on it.
fn veil_road(k: u32, p: vec2<f32>, place: Place) -> f32 {
    if (p.y < place.horizon) {
        let t = max(p.y, 0.0) / place.horizon;
        let centre = 0.5 + sin(t * 2.4) * 0.05 * t;
        return abs(p.x - centre) - mix(0.3, 0.006, pow(t, 0.45));
    }
    let up = p.y - place.horizon;
    switch k {
        case 0u: {
            return select(1.0, abs(p.x - (0.52 + 0.07 * sin(up * 11.0))) - 0.004, up < 0.5);
        }
        case 1u, 2u: {
            let turns = select(18.0, 28.0, k == 2u);
            let zig = abs(fract(up * turns) - 0.5) * 2.0;
            return select(1.0, abs(p.x - (0.5 + 0.1 * zig)) - 0.004, up < select(0.2, 0.26, k == 2u));
        }
        case 3u: {
            return select(1.0, abs(p.x - (0.5 - up * 1.1)) - 0.005, up < 0.13);
        }
        default: {
            return 1.0;
        }
    }
}

// How bright the veil glows: about the sky's own light, so it reads as a window by day and a lamp at dusk.
fn veil_light() -> f32 {
    return max(luma(g.sky_zenith.rgb + g.sky_horizon.rgb) * 0.55, 0.06);
}

// The painted glimpse: the road on across a plain to the place's skyline, each layer sliding with parallax.
fn veil_painted(in: VertexOut, k: u32, uv: vec2<f32>, t: f32) -> vec3<f32> {
    let place = veil_place(k);
    let n = normalize(in.normal);
    let right = normalize(cross(vec3<f32>(0.0, 1.0, 0.0), n));
    let d = normalize(in.world - g.camera.xyz);
    let tilt = clamp(vec2<f32>(dot(d, right), d.y) / max(dot(d, -n), 0.25), vec2<f32>(-3.0), vec2<f32>(3.0));
    // Each layer lies further behind the opening, so it slides further as you move: sky, far range, near range.
    let deep = tilt * VEIL_SIZE.x / VEIL_SIZE;
    let sky_at = uv + deep * 0.5;
    let far_at = uv + deep * 0.34;
    let near_at = uv + deep * 0.2;
    var c = mix(place.sky_low, place.sky_top, smoothstep(0.15, 1.1, sky_at.y));
    let far = veil_ridges(k, far_at.x).x;
    if (far_at.y < far) {
        var f = place.far;
        if (k == 1u || k == 2u) {
            f = mix(f, place.cap, smoothstep(far - 0.1, far - 0.06, far_at.y + noise(vec2<f32>(far_at.x * 30.0, 4.0)) * 0.05));
        }
        if (k == 4u) {
            // The sea's glitter.
            f *= 0.9 + 0.35 * step(0.93, noise(vec2<f32>(far_at.x * 80.0 + t * 0.6, far_at.y * 300.0)));
        }
        c = mix(f, c, 0.28);
    }
    let near = veil_ridges(k, near_at.x).y;
    if (near_at.y < near) {
        var m = place.near * mix(0.7, 1.05, smoothstep(place.horizon, near, near_at.y));
        m *= 0.85 + 0.3 * noise(near_at * vec2<f32>(40.0, 70.0));
        let cap = place.capline + (noise(vec2<f32>(near_at.x * 40.0, 6.0)) - 0.5) * 0.06;
        m = mix(m, place.cap, smoothstep(cap, cap + 0.02, near_at.y));
        if (k == 3u && abs(near_at.x - 0.34) < 0.016 && near_at.y > near - 0.2) {
            m = place.cap;
        }
        c = m;
    }
    // The plain runs from the gate to its horizon, sliding less the nearer it lies; the road on it leads in.
    let ground_at = uv + deep * 0.2 * smoothstep(0.0, place.horizon, in.uv.y);
    if (ground_at.y < place.horizon) {
        let t = max(ground_at.y, 0.0) / place.horizon;
        c = mix(place.ground * (0.8 + 0.3 * noise(ground_at * vec2<f32>(30.0, 120.0))), mix(place.far, place.sky_low, 0.3), t * t * 0.4);
        if (k == 4u && t > 0.55) {
            // The causeway's sea either side.
            c = mix(c, place.far, smoothstep(0.55, 0.62, t));
        }
    }
    let road_at = select(near_at, ground_at, ground_at.y < place.horizon);
    let road = veil_road(k, road_at, place);
    if (road < 0.0) {
        let t = clamp(road_at.y / place.horizon, 0.0, 1.0);
        var r = mix(vec3<f32>(0.1, 0.1, 0.11), select(vec3<f32>(0.5, 0.48, 0.44), vec3<f32>(0.3, 0.26, 0.22), k == 3u), smoothstep(0.6, 1.2, t));
        if (road_at.y < place.horizon) {
            // Its centre line's dashes, shortening into the distance.
            let centre = 0.5 + sin(t * 2.4) * 0.05 * t;
            let half = mix(0.3, 0.006, pow(t, 0.45));
            let dash = step(0.5, fract(-log2(max(1.0 - t, 1e-3)) * 3.0));
            r = mix(r, vec3<f32>(0.8), dash * step(abs(road_at.x - centre), half * 0.03) * (1.0 - t));
        }
        c = r;
    }
    // Bands of light drifting up through it.
    return c * (1.0 + 0.1 * sin(uv.y * 38.0 - t * 2.2 + sin(uv.x * 5.0 + t * 0.6) * 2.0));
}

// Sparks of light rising along the rim once you're close: few and fine, in the gate's colour, gone a metre in.
fn veil_sparks(uv: vec2<f32>, edge: f32, t: f32) -> f32 {
    let m = uv * VEIL_SIZE * 2.4 + vec2<f32>(0.0, -t * 0.8);
    let cell = floor(m);
    let jitter = vec2<f32>(hash(cell), hash(cell + 7.3)) - 0.5;
    let spark = smoothstep(0.07, 0.0, length(fract(m) - 0.5 - jitter * 0.7)) * step(0.82, hash(cell + 3.1));
    let flicker = 0.5 + 0.5 * sin(t * 3.0 + hash(cell) * 20.0);
    return spark * flicker * (1.0 - smoothstep(0.2, 1.1, edge));
}

@fragment
fn fs_veil(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let t = g.wind.w;
    let light = veil_light();
    let near = distance(g.camera.xyz, in.origin);
    let awake = 1.0 - smoothstep(VEIL_NEAR, VEIL_FAR, near);
    if (in.color.a > 0.99) {
        // A pylon's channel: light running up it, quickening as you come.
        let run = 0.5 + 0.5 * sin(in.world.y * 1.4 - t * (1.5 + 2.0 * awake));
        return finish(in, in.color.rgb * light * (1.1 + awake * (0.8 + 0.8 * run)));
    }
    if (!front) {
        discard;
    }
    let k = u32(round(in.color.a * 255.0 / 40.0));
    // This gate's window, how open: only the gate the camera looks into has one.
    let open = select(0.0, g.portal.w, distance(in.origin, g.portal.xyz) < 1.0);
    let edge = min(min(in.uv.x, 1.0 - in.uv.x) * VEIL_SIZE.x, (1.0 - in.uv.y) * VEIL_SIZE.y);
    // Far off, a broad band of the gate's colour, so each reads across the plaza; near, a fine bright edge, fainter
    // over a window and gone the last few metres in, so riding through is riding into the place.
    let quiet = mix(1.0, 0.4 * smoothstep(2.5, 9.0, near), open);
    let rim = exp(-edge * mix(0.45, 2.2, awake)) * (0.35 + 1.1 * awake) * quiet;
    let glow = in.color.rgb * (rim + veil_sparks(in.uv, edge, t) * awake * 1.4 * quiet) * light * 1.3;
    var out: FragmentOut;
    if (open < 0.999) {
        // A heat shimmer over the painting.
        let uv = in.uv + vec2<f32>(sin(in.uv.y * 23.0 + t * 1.3), sin(in.uv.x * 17.0 - t * 1.1)) * 0.004 * (0.5 + awake);
        var c = veil_painted(in, k, uv, t);
        // The last few metres in, the painting washes out into the gate's own light, so you ride into light.
        let inside = 1.0 - smoothstep(4.0, 11.0, near);
        c = mix(c, in.color.rgb * (1.3 + 0.3 * sin(uv.y * 20.0 - t * 4.0)), inside * 0.75);
        out = finish(in, c * (0.9 + 0.2 * awake) * light * 1.3);
    } else {
        out.motion = motion(in);
    }
    if (open > 0.0) {
        // The place itself, drawn already hazed from the camera carried through the gate.
        let pixel = vec2<i32>(in.clip.xy);
        let seen = textureLoad(window_color, pixel, 0).rgb;
        out.color = vec4<f32>(mix(out.color.rgb, seen, open), 1.0);
        if (open > 0.5) {
            // Its movement on screen, with none of the far side's wet-road mirror weight for this frame's reflections.
            out.motion = vec4<f32>(textureLoad(window_motion, pixel, 0).xy, 0.0, 1.0);
        }
    }
    out.color = vec4<f32>(out.color.rgb + glow, 1.0);
    return out;
}
