// After the scene: the temporal resolve that also upscales from the render size (TAAU), bloom from the brightest
// highlights, then exposure, ACES, Zephyr World's grade (stylized.gd) and a broadcast vignette onto the screen.

struct Post {
    // xy render size, zw output size
    sizes: vec4<f32>,
    // x history weight (0 on a cut), y exposure, z bloom strength, w bloom threshold
    params: vec4<f32>,
    // xy this frame's jitter in render pixels, z cloud cover
    jitter: vec4<f32>,
    // x rain, y daylight, z time in seconds, w the wind across the view
    weather: vec4<f32>,
    // the climates' grade round the camera: x warmth, y saturation, z contrast (0, 1, 1 changes nothing)
    climate: vec4<f32>,
};

@group(0) @binding(0) var<uniform> post: Post;
@group(0) @binding(1) var scene: texture_2d<f32>;
@group(0) @binding(2) var motion_tex: texture_2d<f32>;
@group(0) @binding(3) var history: texture_2d<f32>;
@group(0) @binding(4) var clamp_sampler: sampler;
@group(0) @binding(6) var reflection: texture_2d<f32>; // the wet road's, at half size (reflections.wgsl)

struct Screen {
    @builtin(position) clip: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

@vertex
fn vs_screen(@builtin(vertex_index) i: u32) -> Screen {
    let uv = vec2<f32>(f32((i << 1u) & 2u), f32(i & 2u));
    var out: Screen;
    out.clip = vec4<f32>(uv * 2.0 - 1.0, 0.0, 1.0);
    out.uv = vec2<f32>(uv.x, 1.0 - uv.y);
    return out;
}

fn to_ycocg(c: vec3<f32>) -> vec3<f32> {
    return vec3<f32>(dot(c, vec3<f32>(0.25, 0.5, 0.25)), dot(c, vec3<f32>(0.5, 0.0, -0.5)), dot(c, vec3<f32>(-0.25, 0.5, -0.25)));
}

fn from_ycocg(c: vec3<f32>) -> vec3<f32> {
    return vec3<f32>(c.x + c.y - c.z, c.x + c.z, c.x - c.y - c.z);
}

// Tonemapped weights keep a bright highlight from dominating the resolve and flickering.
fn soft(c: vec3<f32>) -> vec3<f32> {
    return c / (1.0 + max(c.r, max(c.g, c.b)));
}

fn unsoft(c: vec3<f32>) -> vec3<f32> {
    return c / max(1.0 - max(c.r, max(c.g, c.b)), 1e-4);
}

// History sampled with a 5-tap Catmull-Rom, sharper than bilinear so repeated resolves don't blur.
fn history_sample(uv: vec2<f32>) -> vec3<f32> {
    let size = post.sizes.zw;
    let p = uv * size;
    let t1 = floor(p - 0.5) + 0.5;
    let f = p - t1;
    let w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    let w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    let w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    let w3 = f * f * (-0.5 + 0.5 * f);
    let w12 = w1 + w2;
    let t0 = (t1 - 1.0) / size;
    let t3 = (t1 + 2.0) / size;
    let t12 = (t1 + w2 / w12) / size;
    var c = textureSampleLevel(history, clamp_sampler, vec2<f32>(t12.x, t0.y), 0.0).rgb * (w12.x * w0.y);
    c += textureSampleLevel(history, clamp_sampler, vec2<f32>(t0.x, t12.y), 0.0).rgb * (w0.x * w12.y);
    c += textureSampleLevel(history, clamp_sampler, t12, 0.0).rgb * (w12.x * w12.y);
    c += textureSampleLevel(history, clamp_sampler, vec2<f32>(t3.x, t12.y), 0.0).rgb * (w3.x * w12.y);
    c += textureSampleLevel(history, clamp_sampler, vec2<f32>(t12.x, t3.y), 0.0).rgb * (w12.x * w3.y);
    let weight = w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y;
    return max(c / weight, vec3<f32>(0.0));
}

// Zero for non-finite values: one NaN fragment otherwise spreads through history and bloom into a black block.
// Tested on the bits, since Metal's fast math folds `x != x` away.
fn finite(c: vec3<f32>) -> vec3<f32> {
    let bad = (bitcast<vec3<u32>>(c) & vec3<u32>(0x7f800000u)) == vec3<u32>(0x7f800000u);
    return select(c, vec3<f32>(0.0), bad);
}

@fragment
fn fs_resolve(in: Screen) -> @location(0) vec4<f32> {
    let render = post.sizes.xy;
    // The render pixel under this output pixel, unjittered.
    let src = in.uv * render - 0.5 + post.jitter.xy;
    let base = vec2<i32>(floor(src + 0.5));
    var m1 = vec3<f32>(0.0);
    var m2 = vec3<f32>(0.0);
    var center = vec3<f32>(0.0);
    var best = 1e9;
    var nearest = vec2<i32>(0);
    var rider = false;
    let limit = vec2<i32>(render) - 1;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let at = clamp(base + vec2<i32>(x, y), vec2<i32>(0), limit);
            let mirrored = textureSampleLevel(reflection, clamp_sampler, (vec2<f32>(at) + 0.5) / render, 0.0).rgb;
            let c = to_ycocg(soft(finite(textureLoad(scene, at, 0).rgb + mirrored)));
            rider = rider || textureLoad(motion_tex, at, 0).w < -0.5;
            m1 += c;
            m2 += c * c;
            let d = length(vec2<f32>(at) - src);
            if (d < best) {
                best = d;
                center = c;
                nearest = at;
            }
        }
    }
    let mean = m1 / 9.0;
    let sigma = sqrt(max(m2 / 9.0 - mean * mean, vec3<f32>(0.0)));
    let motion = finite(vec3<f32>(textureLoad(motion_tex, nearest, 0).xy, 0.0)).xy;
    let previous = in.uv - motion;
    var weight = post.params.x;
    if (any(previous < vec2<f32>(0.0)) || any(previous > vec2<f32>(1.0))) {
        weight = 0.0;
    }
    let past = to_ycocg(soft(finite(history_sample(previous))));
    // On and round a rider (marked in the motion's w) history is clamped tighter and never leaned on for coverage:
    // their wheels and legs move without motion vectors of their own, and would smear.
    let box = select(1.25, 0.75, rider);
    let clipped = clamp(past, mean - sigma * box, mean + sigma * box);
    // Upscaling: an output pixel far from any render sample leans on history more.
    let coverage = select(clamp(1.0 - best, 0.25, 1.0), 1.0, rider);
    let resolved = mix(center, clipped, mix(weight, min(weight + 0.05, 0.97), 1.0 - coverage));
    return vec4<f32>(unsoft(from_ycocg(resolved)), 1.0);
}

// Bloom: a downsample with a soft threshold, then upsamples added back up the chain.
@fragment
fn fs_bloom_down(in: Screen) -> @location(0) vec4<f32> {
    let texel = 1.0 / vec2<f32>(textureDimensions(scene));
    var c = textureSampleLevel(scene, clamp_sampler, in.uv, 0.0).rgb * 0.5;
    c += textureSampleLevel(scene, clamp_sampler, in.uv + texel * vec2<f32>(-1.0, -1.0), 0.0).rgb * 0.125;
    c += textureSampleLevel(scene, clamp_sampler, in.uv + texel * vec2<f32>(1.0, -1.0), 0.0).rgb * 0.125;
    c += textureSampleLevel(scene, clamp_sampler, in.uv + texel * vec2<f32>(-1.0, 1.0), 0.0).rgb * 0.125;
    c += textureSampleLevel(scene, clamp_sampler, in.uv + texel * vec2<f32>(1.0, 1.0), 0.0).rgb * 0.125;
    if (post.params.w > 0.0) {
        let bright = max(c.r, max(c.g, c.b));
        c *= smoothstep(post.params.w, post.params.w * 1.5, bright * post.params.y);
    }
    return vec4<f32>(c, 1.0);
}

@fragment
fn fs_bloom_up(in: Screen) -> @location(0) vec4<f32> {
    let texel = 1.0 / vec2<f32>(textureDimensions(scene));
    var c = vec3<f32>(0.0);
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let w = select(select(0.0625, 0.125, x == 0 || y == 0), 0.25, x == 0 && y == 0);
            c += textureSampleLevel(scene, clamp_sampler, in.uv + texel * vec2<f32>(f32(x), f32(y)), 0.0).rgb * w;
        }
    }
    return vec4<f32>(c, 1.0);
}

// Stephen Hill's fit of ACES, scaled to Godot's white point.
fn aces(x: vec3<f32>) -> vec3<f32> {
    let a = mat3x3<f32>(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
    let b = mat3x3<f32>(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
    let v = a * x;
    let rrt = (v * (v + 0.0245786) - 0.000090537) / (v * (0.983729 * v + 0.4329510) + 0.238081);
    return b * rrt;
}

fn linear_to_srgb(c: vec3<f32>) -> vec3<f32> {
    return select(1.055 * pow(c, vec3<f32>(1.0 / 2.4)) - 0.055, c * 12.92, c <= vec3<f32>(0.0031308));
}

fn srgb_to_linear(c: vec3<f32>) -> vec3<f32> {
    return select(pow((c + 0.055) / 1.055, vec3<f32>(2.4)), c / 12.92, c <= vec3<f32>(0.04045));
}

// Ported from Godot Engine (MIT): servers/rendering/renderer_rd/shaders/effects/tonemap.glsl
// Godot's ACES: its exposure bias of 1.8 on the colour and on the white point, the white through the curve alone.
fn tonemap(c: vec3<f32>) -> vec3<f32> {
    let w = 6.0 * 1.8;
    let white = (w * (w + 0.0245786) - 0.000090537) / (w * (0.983729 * w + 0.4329510) + 0.238081);
    return clamp(aces(c * 1.8) / white, vec3<f32>(0.0), vec3<f32>(1.0));
}

// Zephyr World's grade, in display space after the tonemap: slightly cool shadows, a gentle S-curve and restrained
// saturation, so roads stay grey and grass green; cloud cover (0-1) mutes and cools it.
fn grade(c: vec3<f32>, cloud: f32) -> vec3<f32> {
    let l0 = dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
    let gain = mix(vec3<f32>(0.985, 1.0, 1.03), vec3<f32>(1.0), smoothstep(0.55, 0.95, l0));
    var v = clamp(c * gain, vec3<f32>(0.0), vec3<f32>(1.0));
    v = mix(v, v * v * (3.0 - 2.0 * v), 0.32);
    v += vec3<f32>(0.0, 0.004, 0.016) * (1.0 - v);
    let l = dot(v, vec3<f32>(0.2126, 0.7152, 0.0722));
    let chroma = max(v.x, max(v.y, v.z)) - min(v.x, min(v.y, v.z));
    let muted = smoothstep(0.03, 0.14, chroma) * (1.0 - smoothstep(0.14, 0.6, chroma));
    let sat = (1.04 + 0.1 * muted * smoothstep(0.04, 0.3, l) * (1.0 - smoothstep(0.7, 0.95, l))) * (1.0 - 0.2 * cloud);
    v = clamp(mix(vec3<f32>(l), v, sat), vec3<f32>(0.0), vec3<f32>(1.0));
    // Deep foliage leans a little toward a cool green rather than going black-green.
    let green = smoothstep(0.45, 0.8, (v.y - v.z) / max(v.y, 1e-3)) * smoothstep(0.9, 1.05, v.y / max(v.x, 1e-3));
    let deep = green * (1.0 - smoothstep(0.16, 0.46, l)) * 0.3;
    v = mix(v, l * vec3<f32>(0.94, 1.15, 0.92), deep);
    // Yellow-greens turn toward a deeper leaf green, as Zwift's verges read: red pulled toward blue where green leads.
    let span = v.y - v.z;
    let lead = smoothstep(0.02, 0.1, span) * step(v.x, v.y) * step(v.z, v.x);
    let yellow = (v.x - v.z) / max(span, 1e-4);
    v.x = mix(v.x, v.z + span * yellow * 0.8, lead * smoothstep(0.35, 0.7, yellow));
    return clamp(v * mix(vec3<f32>(1.0), vec3<f32>(0.97, 0.99, 1.03), cloud), vec3<f32>(0.0), vec3<f32>(1.0));
}

// A climate's grade over the art direction's, in display space: warmth toward amber or blue, saturation about the
// luma, contrast about mid-grey.
fn climate_grade(c: vec3<f32>, k: vec3<f32>) -> vec3<f32> {
    var v = c * (vec3<f32>(1.0) + vec3<f32>(0.06, 0.012, -0.07) * k.x);
    let l = dot(v, vec3<f32>(0.2126, 0.7152, 0.0722));
    v = mix(vec3<f32>(l), v, k.y);
    v = (v - 0.46) * k.z + 0.46;
    return clamp(v, vec3<f32>(0.0), vec3<f32>(1.0));
}

@group(0) @binding(5) var bloom: texture_2d<f32>;

fn rain_hash(p: vec2<f32>) -> f32 {
    return fract(sin(dot(p, vec2<f32>(127.1, 311.7))) * 43758.5453);
}

// Falling rain (atmosphere.gd's streaks): sparse faint streaks in three depths, leaning with the wind, drawn after the
// temporal resolve so they don't smear. How much of the pixel a streak covers.
fn rain_streaks(uv: vec2<f32>) -> f32 {
    let aspect = post.sizes.z / post.sizes.w;
    var cover = 0.0;
    for (var i = 0; i < 3; i++) {
        let depth = f32(i);
        let cells = vec2<f32>(90.0, 7.0) * (1.0 + depth * 0.8);
        var p = vec2<f32>(uv.x * aspect, uv.y);
        p.x += p.y * clamp(post.weather.w * 0.03, -0.3, 0.3);
        p.y -= post.weather.z * (1.6 - depth * 0.35);
        let q = p * cells;
        let cell = floor(q);
        let f = fract(q);
        let h = rain_hash(cell + depth * 17.0);
        let x = 0.15 + 0.7 * fract(h * 13.7);
        let width = (0.9 + depth * 0.2) * cells.x / post.sizes.w;
        let along = smoothstep(0.0, 0.2, f.y) * smoothstep(0.75, 0.45, f.y + fract(h * 7.3) * 0.25);
        cover += step(0.88, h) * (1.0 - smoothstep(0.0, width, abs(f.x - x))) * along * (0.9 - depth * 0.25);
    }
    return clamp(cover, 0.0, 1.0);
}

@fragment
fn fs_output(in: Screen) -> @location(0) vec4<f32> {
    var c = textureSampleLevel(scene, clamp_sampler, in.uv, 0.0).rgb;
    // Sharpen what the resolve softened, more the further it upsampled, clamped to the neighbours so edges don't ring.
    let texel = 1.0 / post.sizes.zw;
    let n = textureSampleLevel(scene, clamp_sampler, in.uv + vec2<f32>(0.0, -texel.y), 0.0).rgb;
    let s = textureSampleLevel(scene, clamp_sampler, in.uv + vec2<f32>(0.0, texel.y), 0.0).rgb;
    let e = textureSampleLevel(scene, clamp_sampler, in.uv + vec2<f32>(texel.x, 0.0), 0.0).rgb;
    let w = textureSampleLevel(scene, clamp_sampler, in.uv + vec2<f32>(-texel.x, 0.0), 0.0).rgb;
    let lo = min(c, min(min(n, s), min(e, w)));
    let hi = max(c, max(max(n, s), max(e, w)));
    let k = 0.25 + 1.2 * (1.0 - post.sizes.x / post.sizes.z);
    c = clamp(c + (c - (n + s + e + w) * 0.25) * k, lo, hi);
    c += textureSampleLevel(bloom, clamp_sampler, in.uv, 0.0).rgb * post.params.z;
    if (post.weather.x > 0.03) {
        // Unshaded pale streaks, darkened toward night; Godot's are a centimetre wide, so most cover a pixel thinly.
        let streak = vec3<f32>(0.78, 0.82, 0.88) * mix(0.15, 1.0, post.weather.y);
        c = mix(c, streak, rain_streaks(in.uv) * 0.035 * clamp(post.weather.x, 0.0, 1.0));
    }
    var shown = grade(linear_to_srgb(tonemap(c * post.params.y)), post.jitter.z);
    if (any(post.climate.xyz != vec3<f32>(0.0, 1.0, 1.0))) {
        shown = climate_grade(shown, post.climate.xyz);
    }
    c = srgb_to_linear(shown);
    // A soft vignette, darkest in the corners, as a broadcast lens has.
    let r = length((in.uv - 0.5) * 2.0) / 1.41421;
    c *= mix(1.0, 0.79, smoothstep(0.55, 1.0, r));
    return vec4<f32>(c, 1.0);
}
