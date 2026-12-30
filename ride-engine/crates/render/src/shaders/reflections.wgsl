// Screen-space reflections on the wet road, appended to common.wgsl: Zephyr World turns Godot's SSR on once the road
// is wet. At half size, each texel one of its four scene pixels in turn, a glossy pixel marches its reflected ray
// against the depth and takes the scene's colour where it passes behind a surface, the sky's otherwise; the resolve
// adds it. Plain textures only, so it runs on WebGL2.

@group(1) @binding(0) var ssr_scene: texture_2d<f32>;
@group(1) @binding(1) var ssr_depth: texture_2d<f32>; // depth, read as a float so WebGL2 can fetch it
@group(1) @binding(2) var ssr_motion: texture_2d<f32>; // z the road's reflection weight, w its roughness
// WebGL2 fetches a depth texture through its unit's sampler: a plain nearest one, not the shadows' comparing one.
@group(1) @binding(3) var ssr_nearest: sampler;

const SSR_NEAR: f32 = 0.15;
const SSR_STEPS: i32 = 12;

struct SsrScreen {
    @builtin(position) clip: vec4<f32>,
};

@vertex
fn vs_ssr(@builtin(vertex_index) i: u32) -> SsrScreen {
    let uv = vec2<f32>(f32((i << 1u) & 2u), f32(i & 2u));
    var out: SsrScreen;
    out.clip = vec4<f32>(uv * 2.0 - 1.0, 0.0, 1.0);
    return out;
}

fn ssr_depth_at(t: vec2<i32>) -> f32 {
    let texel = clamp(t, vec2<i32>(0), vec2<i32>(g.view.xy) - 1);
    return textureSampleLevel(ssr_depth, ssr_nearest, (vec2<f32>(texel) + 0.5) / g.view.xy, 0.0).r;
}

// A depth texel's point in the world, its jitter taken off before the unjittered inverse.
fn ssr_point(t: vec2<i32>) -> vec3<f32> {
    let uv = (vec2<f32>(t) + 0.5) / g.view.xy;
    let clip = vec2<f32>(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0) - g.view.zw * vec2<f32>(2.0, -2.0) / g.view.xy;
    let w = g.world_from_clip * vec4<f32>(clip, ssr_depth_at(t), 1.0);
    return w.xyz / w.w;
}

// Where a world point lands on screen (texel space) and its depth.
fn ssr_project(p: vec3<f32>) -> vec3<f32> {
    let c = g.view_proj * vec4<f32>(p, 1.0);
    let s = c.xyz / max(c.w, 1e-5);
    return vec3<f32>((s.x * 0.5 + 0.5) * g.view.x, (0.5 - s.y * 0.5) * g.view.y, s.z);
}

@fragment
fn fs_ssr(in: SsrScreen) -> @location(0) vec4<f32> {
    let frame = g.sun_color.w * 60.0 % 64.0;
    let turn = u32(frame) % 4u;
    let t = vec2<i32>(in.clip.xy) * 2 + vec2<i32>(i32(turn & 1u), i32(turn >> 1u));
    let surface = textureLoad(ssr_motion, t, 0);
    let weight = surface.z;
    if (weight <= 0.0) {
        return vec4<f32>(0.0);
    }
    let p = ssr_point(t);
    // The surface's own normal from its depth, each axis from the nearer neighbour so edges don't bend it.
    let px = ssr_point(t + vec2<i32>(1, 0));
    let nx = ssr_point(t - vec2<i32>(1, 0));
    let py = ssr_point(t + vec2<i32>(0, 1));
    let ny = ssr_point(t - vec2<i32>(0, 1));
    let dx = select(p - nx, px - p, length(px - p) < length(p - nx));
    let dy = select(p - ny, py - p, length(py - p) < length(p - ny));
    var n = normalize(cross(dy, dx));
    let view = normalize(g.camera.xyz - p);
    if (dot(n, view) < 0.0) {
        n = -n;
    }
    // A rough surface's reflection spread as its normal map would, a different ray each pixel and frame to blur:
    // wet asphalt smears what it mirrors into streaks, a puddle mirrors it sharp.
    let spread = (vec2<f32>(hash(in.clip.xy + frame * 7.13), hash(in.clip.yx + frame * 3.71)) - 0.5) * 2.0;
    let across = normalize(cross(n, vec3<f32>(0.0, 0.0, 1.0)) + vec3<f32>(1e-4, 0.0, 0.0));
    let tilt = surface.w * 0.5;
    let bent = normalize(n + (across * spread.x + cross(n, across) * spread.y) * tilt);
    let r = reflect(-view, bent);
    let horizon = min(1.0 + dot(r, n), 1.0);
    let sky = sky_reflected(vec3<f32>(r.x, abs(r.y), r.z), surface.w) * g.sky_horizon.w * horizon * horizon * min(luma(g.ambient.rgb) * 8.0, 1.0);

    // Steps growing from 15 cm, started at a different depth each pixel and frame so the resolve smooths the bands.
    let jitter = fract(52.9829189 * fract(dot(in.clip.xy + frame * 5.588238, vec2<f32>(0.06711056, 0.00583715))));
    var step = 0.15 * (0.75 + 0.5 * jitter);
    var behind = p + n * 0.03;
    var hit = vec3<f32>(-1.0);
    for (var i = 0; i < SSR_STEPS; i++) {
        let ahead = behind + r * step;
        let s = ssr_project(ahead);
        if (s.z <= 0.0 || any(s.xy < vec2<f32>(0.0)) || any(s.xy >= g.view.xy)) {
            break;
        }
        let scene = ssr_depth_at(vec2<i32>(s.xy));
        // Reversed depth: the ray is behind what's drawn there when its depth is smaller, by less than a step's length.
        if (s.z < scene && SSR_NEAR / s.z - SSR_NEAR / max(scene, 1e-7) < step * 1.5 + 0.2) {
            var lo = behind;
            var hi = ahead;
            for (var k = 0; k < 3; k++) {
                let mid = (lo + hi) * 0.5;
                let m = ssr_project(mid);
                if (m.z < ssr_depth_at(vec2<i32>(m.xy))) {
                    hi = mid;
                } else {
                    lo = mid;
                }
            }
            hit = ssr_project(hi);
            break;
        }
        behind = ahead;
        step *= 1.6;
    }
    var mirrored = sky;
    if (hit.x >= 0.0) {
        let uv = hit.xy / g.view.xy;
        let edge = 1.0 - smoothstep(0.8, 1.0, max(abs(uv.x * 2.0 - 1.0), abs(uv.y * 2.0 - 1.0)));
        mirrored = mix(sky, textureLoad(ssr_scene, vec2<i32>(hit.xy), 0).rgb, edge);
    }
    return vec4<f32>(mirrored * weight, 1.0);
}
