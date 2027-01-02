// Grass tufts as opaque blades (a port of grass_blades.gdshader), appended to common.wgsl: each blade takes the
// ground's own colour at its root, darker at the root and lighter toward the tip; blades never get thinner than about
// a pixel, further out fewer, wider tufts stand, and past 56 m they sink into the ground's paint.

const FULL_TO: f32 = 12.0;
const FADE_FROM: f32 = 56.0;
const FADE_TO: f32 = 72.0;
const THIN_PIXELS: f32 = 0.9;
const SWAY: f32 = 0.085;
const HEAD_PIXELS: f32 = 3.5;

struct BladeIn {
    @location(0) position: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) uv2: vec2<f32>,
    @location(4) custom: vec4<f32>,
    @location(5) origin: vec4<f32>,  // xyz root, w yaw
    @location(6) scale: vec2<f32>,   // across, tall
    @location(7) tone: vec3<f32>,
    @location(8) pick: vec4<f32>,    // region / 3, dryness, phase, crop
};

struct BladeOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) world: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) tone: vec3<f32>,
    @location(3) tip_near_part: vec3<f32>,
    @location(4) now: vec4<f32>,
    @location(5) before: vec4<f32>,
};

// Radians a render pixel spans: 2 tan(fov / 2) / height, from the projection's vertical scale.
fn pixel_radians() -> f32 {
    let m = g.clip_from_world;
    let f = length(vec3<f32>(m[0].y, m[1].y, m[2].y));
    return 2.0 / (f * g.view.y);
}

fn tuft_basis(v: BladeIn) -> mat3x3<f32> {
    let c = cos(v.origin.w);
    let s = sin(v.origin.w);
    // Godot's Basis(UP, yaw).scaled(size, tall, size).
    return mat3x3<f32>(vec3<f32>(c, 0.0, -s) * v.scale.x, vec3<f32>(0.0, v.scale.y, 0.0), vec3<f32>(s, 0.0, c) * v.scale.x);
}

// How far the tuft stands (0 sunk, 1 full) and its spread, by distance: fewer, wider tufts the further out.
fn standing(v: BladeIn, dist: f32) -> vec2<f32> {
    let kept = min(1.0, FULL_TO / max(dist, 0.01));
    let keep_k = kept * (1.0 - smoothstep(FADE_FROM, FADE_TO, dist));
    var stand = clamp((keep_k - v.pick.z) / 0.06, 0.0, 1.0);
    // Flower heads and seed stalks only near; beyond, the ground's painted bloom carries them.
    if (v.custom.x > 1.5) {
        stand *= 1.0 - smoothstep(30.0, 44.0, dist);
    }
    return vec2<f32>(stand, kept);
}

// A blade vertex in the world at time `t`, bent by the wind.
fn blade_at(v: BladeIn, t: f32, stand: f32, kept: f32, dist: f32, radians: f32) -> vec3<f32> {
    let origin = v.origin.xyz;
    let basis = tuft_basis(v);
    let normal = normalize(basis * v.normal);
    let across = normalize(cross(vec3<f32>(0.0, 1.0, 0.0), normal) + vec3<f32>(1e-4, 0.0, 0.0));
    var local = basis * v.position;
    let spread = min(inverseSqrt(kept), 2.0);
    local.x *= spread;
    local.z *= spread;
    local.y *= stand;
    if (v.custom.x > 1.5) {
        let off = basis * vec3<f32>(v.uv2.x, v.custom.w, v.uv2.y);
        let px = v.custom.z * v.scale.x / max(dist * radians, 1e-5);
        local += off * (max(1.0, HEAD_PIXELS / px) - 1.0);
    }
    // At least THIN_PIXELS wide, so a blade never breaks into sub-pixel flicker.
    let least = 0.5 * THIN_PIXELS * distance(origin + local, g.camera.xyz) * radians;
    local += across * v.uv.x * max(0.0, least - v.custom.z * v.scale.x);
    // Wind: a gust rolling along the wind about fourteen metres long, a cross ripple and each blade's own flutter,
    // bending the tips along an arc: they swing out at most two thirds of their height and drop to keep length.
    let w = normalize(g.wind.xy + vec2<f32>(1e-4, 0.0));
    let c = vec2<f32>(-w.y, w.x);
    let along = dot(origin.xz, w);
    let side = dot(origin.xz, c);
    let gust = sin(along * 0.45 - t * 1.6);
    let ripple = sin(along * 0.9 + side * 0.55 - t * 2.4 + gust * 0.4);
    let flutter = sin(t * 3.3 + (v.pick.z + v.custom.y) * 6.283);
    let push = w * (0.45 + 0.6 * gust + 0.3 * ripple + 0.18 * flutter) + c * (0.25 * ripple + 0.12 * flutter);
    let height = max(local.y, 0.0);
    let tip = v.uv.y;
    var bend = push * SWAY * g.wind.z * tip * tip * min(height * 2.5, 1.0);
    bend *= min(1.0, 0.66 * height / max(length(bend), 1e-4));
    local.x += bend.x;
    local.z += bend.y;
    local.y -= height - sqrt(max(height * height - dot(bend, bend), 0.0));
    return origin + local;
}

fn art_green(c: vec3<f32>) -> vec3<f32> {
    let l = luma(c);
    let muted = mix(vec3<f32>(l), c, 0.86);
    let lead = (c.g - max(c.r, c.b)) / max(c.g, 1e-4);
    let shifted = muted * mix(vec3<f32>(1.0), vec3<f32>(1.0, 1.0, 0.9), smoothstep(0.05, 0.4, lead));
    return shifted * (l / max(luma(shifted), 1e-5));
}

// Each drift of flowers takes one bold colour by where it grows, a quarter of its heads another, so a verge reads as
// clumps of colour rather than confetti: poppy, buttercup, campion and daisy in the lowlands; ragwort, thrift and sea
// campion on the dunes; heather, gorse and knapweed on the heath; gentian, arnica, alpenrose and edelweiss up high.
// Colours are deep enough that full sun leaves them saturated rather than washed out to cream.
fn flower_colour(region: f32, h: f32, at: vec2<f32>) -> vec3<f32> {
    let drift = hash(floor(at / 7.0) + 31.0);
    let own = select(drift, fract(drift + 0.37), h < 0.25);
    let white = vec3<f32>(0.92, 0.91, 0.84);
    var a = vec3<f32>(0.72, 0.12, 0.015);
    var b = vec3<f32>(0.8, 0.45, 0.015);
    var c = vec3<f32>(0.55, 0.16, 0.38);
    if (region > 2.5) {
        a = vec3<f32>(0.12, 0.2, 0.7);
        b = vec3<f32>(0.85, 0.5, 0.03);
        c = vec3<f32>(0.62, 0.12, 0.3);
    } else if (region > 1.5) {
        a = vec3<f32>(0.42, 0.16, 0.5);
        b = vec3<f32>(0.85, 0.62, 0.02);
        c = vec3<f32>(0.5, 0.22, 0.6);
    } else if (region > 0.5) {
        a = vec3<f32>(0.85, 0.62, 0.02);
        b = vec3<f32>(0.7, 0.3, 0.45);
        c = vec3<f32>(0.85, 0.62, 0.02);
    }
    return 0.42 * select(select(select(white, c, own < 0.82), b, own < 0.64), a, own < 0.36);
}

@vertex
fn vs_tuft(v: BladeIn) -> BladeOut {
    var out: BladeOut;
    let origin = v.origin.xyz;
    let dist = distance(origin, g.camera.xyz);
    let s = standing(v, dist);
    if (s.x <= 0.0) {
        out.clip = vec4<f32>(0.0);
        return out;
    }
    let radians = pixel_radians();
    let t = g.sun_color.w;
    let world = blade_at(v, t, s.x, s.y, dist, radians);
    let before = blade_at(v, t - 1.0 / 60.0, s.x, s.y, dist, radians);
    out.clip = g.view_proj * vec4<f32>(world, 1.0);
    out.world = world;
    out.now = g.clip_from_world * vec4<f32>(world, 1.0);
    out.before = g.prev_clip_from_world * vec4<f32>(before, 1.0);
    // Lit mostly as the ground is, a little by its own face.
    out.normal = normalize(mix(normalize(tuft_basis(v) * v.normal), vec3<f32>(0.0, 1.0, 0.0), 0.35));

    let part = v.custom.x;
    let phase = v.pick.z;
    let own = fract(v.custom.y * 13.7 + phase * 7.31);
    let straw = srgb_to_linear(vec3<f32>(0.7, 0.68, 0.4));
    var base = art_green(v.tone);
    // More saturated than the ground under it; each blade a touch cooler or warmer, some gone to straw.
    let l = luma(base);
    base = max(vec3<f32>(0.0), vec3<f32>(l) + (base - vec3<f32>(l)) * 1.3);
    base *= mix(vec3<f32>(0.84, 1.0, 0.94), vec3<f32>(1.08, 1.02, 0.84), own);
    let strawy = step(own, mix(0.02, 0.22, v.pick.y)) * (1.0 - v.pick.w);
    base = mix(base, straw * mix(0.85, 1.1, own), strawy * 0.8);
    if (part > 0.5 && part < 1.5) {
        base = mix(base * 0.8, straw * vec3<f32>(1.0, 1.0, 0.9), smoothstep(0.3, 0.9, v.uv.y) * 0.4);
    }
    if (part > 1.5) {
        // Held to HEAD_PIXELS, a head melts into the grass as it falls below them.
        let px = v.custom.z * v.scale.x / max(dist * radians, 1e-5);
        base = mix(base, flower_colour(v.pick.x * 3.0, v.custom.y, origin.xz), smoothstep(0.15, 0.6, px / HEAD_PIXELS));
    }
    out.tone = base;
    out.tip_near_part = vec3<f32>(v.uv.y, 1.0 - smoothstep(18.0, 55.0, dist), part);
    return out;
}

@fragment
fn fs_tuft(in: BladeOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let tip = in.tip_near_part.x;
    let near = in.tip_near_part.y;
    let part = in.tip_near_part.z;
    // Darker down in the sward, warmer and lighter at the tips (the max keeps pow off a root's slightly negative tip).
    let lift = select(mix(0.46, 1.0, pow(max(tip, 0.0), 0.7)), 1.0, part > 1.5);
    let albedo = in.tone * lift * mix(vec3<f32>(1.0), vec3<f32>(1.03, 1.05, 0.95), smoothstep(0.6, 1.0, tip));
    // A back face's normal mirrored up, so a shaded blade takes the sky's fill as the turf under it does.
    let up = vec3<f32>(0.0, 1.0, 0.0);
    var n = normalize(in.normal);
    if (!front) {
        n = -n;
    }
    n = normalize(mix(n - 2.0 * min(dot(n, up), 0.0) * up, up, 0.5));
    let l = g.sun.xyz;
    let view = normalize(g.camera.xyz - in.world);
    let sun = g.sun_color.rgb * g.sun.w;
    let attenuation = sun_shadow(in.world, up);
    // The ground's own light (the sun's height on the ramp), shaded a little by the blade's face up close.
    let flat_nl = l.y;
    let anchor = stylized_ramp(flat_nl);
    let nl = dot(n, l);
    let face = mix(1.0, 0.55 + 0.6 * clamp((nl + 0.3) / 1.3, 0.0, 1.0), near);
    var diffuse = sun * attenuation * anchor * face / PI;
    diffuse -= sun * (1.0 - attenuation) * smoothstep(0.0, 0.3, flat_nl) * vec3<f32>(0.046, 0.042, 0.035) / PI;
    // Light through the thin blades when looking toward the sun, yellower.
    let toward = max(dot(-view, l), 0.0);
    let through = mix(0.35 * toward * toward, 0.9 * clamp(-nl, 0.0, 1.0) * toward, near) * mix(0.3, 1.0, tip) * select(1.0, 0.2, part > 1.5);
    diffuse += sun * attenuation * anchor * through * vec3<f32>(0.95, 1.15, 0.6) / PI + headlights(in.world, up);
    let h = normalize(l + view);
    // No sheen or glow-through on flower heads: either washed their colour out to cream.
    let head = select(1.0, 0.0, part > 1.5);
    let specular = sun * attenuation * 0.35 * pow(max(dot(n, h), 0.0), 14.0) * near * tip * anchor * head / PI;
    // Flower heads take only part of the sky's fill, so in shade they sit in the grass instead of glowing.
    let ao = select(1.0, 0.55, part > 1.5) * occlusion(in.before);
    let fill = g.ambient.rgb * mix(0.55, 1.0, n.y * 0.5 + 0.5) * ao;
    var out: FragmentOut;
    out.color = vec4<f32>(haze(albedo * (diffuse + fill) + specular, in.world), 1.0);
    let now = in.now.xy / in.now.w;
    let before = in.before.xy / in.before.w;
    out.motion = vec4<f32>((now - before) * vec2<f32>(0.5, -0.5), 0.0, 1.0);
    return out;
}

// Shrub, hedge and willow leaf cards (foliage.gdshader's crown cards): cut out by the broadleaf picture's sprays,
// sampled a mip softer so leaves merge into clean masses, and lit as one rounded crown.
@group(1) @binding(0) var leaf_alpha: texture_2d<f32>;

@fragment
fn fs_leaves(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let a = textureSampleBias(leaf_alpha, linear_repeat, in.uv, 0.75).r;
    if (a < 0.45) {
        discard;
    }
    return shade(in, front, climate_dried(in.color.rgb, in.world), in.normal, 0.9, 0.15, 2u);
}
