// The sky at any hour and in any weather, a port of Zephyr World's sky.gdshader, appended to common.wgsl: sunlight
// scattered by air, haze and ozone along each view, cumulus marched through as a lit volume, a fair-weather bank of
// heads round the horizon, an overcast deck, fog, and stars and a full moon at night. A fullscreen triangle drawn where
// nothing covers the far plane; its motion is the camera's turn alone, so the temporal resolve keeps it steady.

struct SkyUniform {
    sun: vec4<f32>,        // xyz toward the sun, w night
    moon: vec4<f32>,       // xyz toward the moon, w cloud cover
    zenith: vec4<f32>,     // rgb the sky overhead (CPU), w the eye's adaptation
    sun_light: vec4<f32>,  // rgb sunlight at the clouds, w fog
    moon_light: vec4<f32>, // rgb moonlight at the clouds, w frame index 0-63
    drift: vec4<f32>,      // xy cloud drift, z radians per pixel, w the fog's sky affect
    fog: vec4<f32>,        // rgb the fog's light colour
};

@group(1) @binding(0) var<uniform> sky: SkyUniform;
@group(1) @binding(1) var cloud_noise: texture_2d<f32>;
@group(1) @binding(2) var cloud_detail: texture_3d<f32>;
@group(1) @binding(3) var sky_sampler: sampler;
// The sky and clouds marched at a quarter of the render size (fs_sky_low), read back by fs_sky.
@group(2) @binding(0) var sky_low: texture_2d<f32>;
@group(2) @binding(1) var low_sampler: sampler;

const EARTH: f32 = 6360e3;
const AIR_TOP: f32 = 6460e3;
const EYE_HEIGHT: f32 = 200.0;
const SUN_E: f32 = 20.0;
const RAYLEIGH: vec3<f32> = vec3<f32>(5.802e-6, 13.558e-6, 33.1e-6);
const MIE_SCATTER: f32 = 3.996e-6;
const MIE_EXTINCT: f32 = 4.44e-6;
const MULTI: vec3<f32> = vec3<f32>(0.45, 0.75, 1.12);
const OZONE: vec3<f32> = vec3<f32>(0.650e-6, 1.881e-6, 0.085e-6);
const CLOUD_BASE: f32 = 1800.0;
const CLOUD_TOP: f32 = 3800.0;
const MOON: f32 = 0.0025;
const SKY_SATURATION: f32 = 0.45;
const BANK_SECTOR: f32 = 25.7142857;

fn sphere_far(o: vec3<f32>, d: vec3<f32>, r: f32) -> f32 {
    let b = dot(o, d);
    let c = dot(o, o) - r * r;
    return -b + sqrt(max(b * b - c, 0.0));
}

fn air_density(h: f32) -> vec3<f32> {
    return vec3<f32>(exp(-h / 8000.0), exp(-h / 1200.0), max(0.0, 1.0 - abs(h - 25000.0) / 15000.0));
}

fn extinction(d: vec3<f32>) -> vec3<f32> {
    return RAYLEIGH * d.x + MIE_EXTINCT * d.y + OZONE * d.z;
}

fn depth_to_sun(p: vec3<f32>, s: vec3<f32>) -> vec3<f32> {
    let r = length(p);
    let horizon = -sqrt(max(1.0 - (EARTH * EARTH) / (r * r), 0.0));
    let lit = smoothstep(horizon - 0.006, horizon + 0.006, dot(p / r, s));
    if (lit <= 0.0) {
        return vec3<f32>(1e3);
    }
    let dt = sphere_far(p, s, AIR_TOP) / 6.0;
    var sum = vec3<f32>(0.0);
    for (var i = 0; i < 6; i++) {
        sum += air_density(length(p + s * dt * (f32(i) + 0.5)) - EARTH);
    }
    return extinction(sum * dt) - log(lit);
}

// The sky's radiance along `v` from the eye, for a sun of unit illuminance at `s`.
fn sky_radiance(v: vec3<f32>, s: vec3<f32>) -> vec3<f32> {
    let o = vec3<f32>(0.0, EARTH + EYE_HEIGHT, 0.0);
    let len = min(sphere_far(o, v, AIR_TOP), 400e3);
    let c = dot(v, s);
    let phase_r = 0.0596831 * (1.0 + c * c);
    let gm = 0.8;
    let phase_m = 0.1193662 * (1.0 - gm * gm) * (1.0 + c * c) / ((2.0 + gm * gm) * pow(1.0 + gm * gm - 2.0 * gm * c, 1.5));
    var optical = vec3<f32>(0.0);
    var single = vec3<f32>(0.0);
    var multi = vec3<f32>(0.0);
    for (var i = 0; i < 16; i++) {
        let f = (f32(i) + 0.5) / 16.0;
        let dt = len * (2.0 * f) / 16.0;
        let p = o + v * len * f * f;
        let d = air_density(length(p) - EARTH);
        let ext = extinction(d) * dt;
        let light = exp(-depth_to_sun(p, s));
        let seen = exp(-(optical + ext * 0.5)) * dt;
        optical += ext;
        let scatter_r = RAYLEIGH * d.x;
        let scatter_m = MIE_SCATTER * d.y;
        single += seen * light * (scatter_r * phase_r + scatter_m * phase_m);
        multi += seen * light * (scatter_r + scatter_m) * 0.0796;
    }
    return single + multi * MULTI;
}

fn hash13(q: vec3<f32>) -> f32 {
    var p = fract(q * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

fn fmod(a: f32, b: f32) -> f32 {
    return a - b * floor(a / b);
}

fn fog_amount(v: vec3<f32>) -> f32 {
    return sky.sun_light.w * (1.0 - smoothstep(0.0, 0.6, v.y) * 0.6);
}

// Mip level for a texture read at `texels_per_radian` across the screen.
fn pixel_lod(texels_per_radian: f32) -> f32 {
    return log2(max(texels_per_radian * sky.drift.z, 1.0));
}

// Cloud density at `p` (metres, y up from the ground): a broad drifting weather map places a few large cumulus, each
// heaped into a dome, and billow noise erodes it: cauliflower lobes on top, wisps at the base and edges.
fn density(p: vec3<f32>, c: f32, detail: bool) -> f32 {
    let foot = log2(max(length(p) * 0.0023, 1.0));
    let h = (p.y - CLOUD_BASE) / (CLOUD_TOP - CLOUD_BASE);
    if (h < 0.0 || h > 1.0) {
        return 0.0;
    }
    let drift = sky.drift.xy;
    let uv = p.xz / 19000.0 + drift * 0.84;
    let weather = textureSampleLevel(cloud_noise, sky_sampler, uv, 2.6).r * 0.8
        + textureSampleLevel(cloud_noise, sky_sampler, uv * 2.3 + 0.37, 2.2).r * 0.2;
    // Fair weather keeps to a few cumulus with clear sky between; cover closes the gaps.
    let edge = 0.71 - c * 0.42;
    let cover = smoothstep(edge, edge + 0.17 - c * 0.04, weather);
    if (cover <= 0.0) {
        return 0.0;
    }
    let top = mix(0.5, 0.75, c) * (0.45 + 0.55 * cover);
    let profile = smoothstep(0.0, 0.04, h) * smoothstep(top, top * 0.3, h);
    let m = p + vec3<f32>(drift.x, 0.0, drift.y) * 16000.0;
    let r = vec3<f32>(0.8 * m.x + 0.6 * m.z, m.y, -0.6 * m.x + 0.8 * m.z);
    let shape = textureSampleLevel(cloud_detail, sky_sampler, m / vec3<f32>(2600.0, 1500.0, 2600.0), max(foot - 5.2, 0.0)).r * 0.6
        + textureSampleLevel(cloud_detail, sky_sampler, r / vec3<f32>(1200.0, 800.0, 1200.0) + 0.41, max(foot - 4.1, 0.0)).r * 0.4;
    var d = clamp((cover * profile - (1.0 - shape) * 0.55) / 0.35, 0.0, 1.0);
    if (detail && d > 0.0) {
        // Broad, light billows: fine ones read as felt.
        let q = r.zyx / 900.0;
        let billow = textureSampleLevel(cloud_detail, sky_sampler, q, max(foot - 3.0, 0.0)).r * 0.8
            + textureSampleLevel(cloud_detail, sky_sampler, q.zxy * 2.7 + 0.37, max(foot - 1.6, 0.0)).r * 0.2;
        let up = clamp(h / max(top, 0.05), 0.0, 1.0);
        d = clamp((d - (1.0 - billow) * mix(0.3, 0.2, up)) / 0.5, 0.0, 1.0);
    }
    return d;
}

fn hg(c: f32, g: f32) -> f32 {
    return 0.0795775 * (1.0 - g * g) / pow(1.0 + g * g - 2.0 * g * c, 1.5);
}

// Marches the cloud layer along `v`: the light the clouds send toward the eye (rgb) and how much sky shows through (a).
fn march_clouds(v: vec3<f32>, key: vec3<f32>, key_light: vec3<f32>, ambient: vec3<f32>, steps: i32, jitter: f32) -> vec4<f32> {
    if (v.y <= 0.004 || steps == 0) {
        return vec4<f32>(0.0, 0.0, 0.0, 1.0);
    }
    let o = vec3<f32>(0.0, EARTH + EYE_HEIGHT, 0.0);
    let t0 = sphere_far(o, v, EARTH + CLOUD_BASE);
    let t1 = min(sphere_far(o, v, EARTH + CLOUD_TOP), t0 + 6000.0);
    let c = clamp(sky.moon.w, 0.0, 1.0);
    let dt = (t1 - t0) / f32(steps);
    let cosang = dot(v, key);
    // Bright toward the sun, a silver edge round it, and a little back-scatter away from it.
    let phase = mix(hg(cosang, -0.2), hg(cosang, 0.8), 0.5) * 4.0 + 0.3;
    let sigma = 0.04;
    let sigma_light = 0.009;
    var trans = 1.0;
    var light = vec3<f32>(0.0);
    let light_steps = select(4, 2, t0 > 8000.0);
    var t = t0 + dt * jitter;
    for (var i = 0; i < steps; i++) {
        let p = vec3<f32>(v.x * t, length(o + v * t) - EARTH, v.z * t);
        let d = density(p, c, true);
        if (d > 0.003) {
            var od = 0.0;
            var reach = 80.0 * (0.6 + 0.8 * jitter);
            var q = p;
            for (var j = 0; j < light_steps; j++) {
                q += key * reach;
                od += density(q, c, false) * reach;
                reach *= select(6.0, 2.0, light_steps == 4);
            }
            let beer = max(exp(-od * sigma_light), 0.35 * exp(-od * sigma_light * 0.25));
            let powder = 1.0 - exp(-d * 2.0);
            let hgt = clamp((p.y - CLOUD_BASE) / (CLOUD_TOP - CLOUD_BASE) / 0.45, 0.0, 1.0);
            let lum = key_light * beer * phase * mix(0.5, 1.0, powder) + ambient * mix(0.6, 1.0, hgt);
            let step_t = exp(-d * sigma * dt);
            light += trans * lum * (1.0 - step_t);
            trans *= step_t;
            if (trans < 0.06) {
                break;
            }
        }
        t += dt;
    }
    // Far clouds sink into the air in front of them.
    let far_haze = exp(-t0 / 70000.0);
    return vec4<f32>(light * far_haze, mix(1.0, trans, far_haze));
}

// One of fourteen fair-weather cumulus heads round the horizon, painted in angle: `q` is (bearing, elevation) in
// degrees; the signed distance in degrees into its nearest mass (positive inside).
fn bank_head(q: vec2<f32>, cell: f32) -> f32 {
    let id = fmod(cell, 14.0);
    if (hash13(vec3<f32>(id, 3.0, 11.0)) < 0.22) {
        return -20.0;
    }
    let lift = hash13(vec3<f32>(id, 23.0, 5.0));
    let spread = hash13(vec3<f32>(id, 53.0, 9.0));
    let shear = hash13(vec3<f32>(id, 7.0, 2.0)) - 0.5;
    let w = mix(10.0, 26.0, spread);
    let h = mix(4.0, 13.0, lift * lift) * mix(0.7, 1.0, spread);
    let x = q.x - (cell + 0.5 + shear * 0.4) * BANK_SECTOR;
    let y = q.y - (0.6 + 0.8 * hash13(vec3<f32>(id, 31.0, 1.0)));
    let seed = hash13(vec3<f32>(id, 61.0, 3.0));
    let jx = fract(seed * vec4<f32>(11.3, 23.7, 37.1, 53.9)) - 0.5;
    let jy = fract(seed * vec4<f32>(71.3, 89.9, 107.3, 131.7)) - 0.5;
    let flip = select(1.0, -1.0, fract(seed * 157.1) < 0.5);
    let cx = (vec4<f32>(-0.3, -0.04 + shear * 0.2, 0.26, 0.06) + jx * vec4<f32>(0.16, 0.12, 0.16, 0.2)) * w * flip;
    let cy = (vec4<f32>(0.32, 0.62, 0.36, 0.95) + jy * vec4<f32>(0.14, 0.2, 0.14, 0.3)) * h;
    let r = (vec4<f32>(0.24, 0.3, 0.22, 0.17) + jy.wzyx * vec4<f32>(0.08, 0.08, 0.08, 0.06)) * w * mix(0.8, 1.15, lift);
    let dx = x - cx;
    let dy = (y - cy) * 1.15;
    let mass = r - sqrt(dx * dx + dy * dy);
    return min(max(max(mass.x, mass.y), max(mass.z, mass.w)), y * 1.6);
}

fn bank_mass(q: vec2<f32>) -> f32 {
    let uv = q / 360.0;
    let per_radian = 512.0 / (2.0 * PI);
    let lobe = textureSampleLevel(cloud_noise, sky_sampler, uv * 6.0 + vec2<f32>(0.31, 0.17), pixel_lod(per_radian * 6.0)).r - 0.5;
    let fine = textureSampleLevel(cloud_noise, sky_sampler, uv * 23.0 + vec2<f32>(0.7, 0.4), pixel_lod(per_radian * 23.0)).r - 0.5;
    let w = q + vec2<f32>(lobe * 3.0, 0.0);
    let i = floor(w.x / BANK_SECTOR);
    let body = max(max(bank_head(w, i), bank_head(w, i + 1.0)), bank_head(w, i - 1.0));
    return body + lobe * 2.6 + fine * 1.6;
}

// The bank's light and how much sky it hides along `v`: lit tops toward the sun, cool flat bases, silver rims.
fn cloud_bank(v: vec3<f32>, key: vec3<f32>, lit: vec3<f32>, shade: vec3<f32>, col: vec3<f32>, fair: f32) -> vec4<f32> {
    if (fair <= 0.0 || v.y > 0.32) {
        return vec4<f32>(0.0);
    }
    let bearing = degrees(atan2(v.z, v.x)) + 360.0 * sky.drift.x * 0.35;
    let q = vec2<f32>(fmod(bearing, 360.0), degrees(asin(clamp(v.y, 0.0, 1.0))));
    let mass = bank_mass(q);
    let alpha = smoothstep(-0.15, 0.5, mass) * fair;
    if (alpha <= 0.0) {
        return vec4<f32>(0.0);
    }
    let sun_q = vec2<f32>(degrees(atan2(key.z, key.x)), degrees(asin(clamp(key.y, -1.0, 1.0))));
    let across = sin(radians(sun_q.x - q.x));
    let toward = normalize(vec2<f32>(-across * 1.5, 0.5 + max(key.y, 0.0)));
    let behind = bank_mass(q + toward * 2.5);
    let direct = exp(-0.22 * max(behind, 0.0));
    let cap = smoothstep(0.0, 9.0, q.y);
    let rim = 1.0 - smoothstep(0.0, 2.0, mass);
    let light = clamp(0.18 + 0.62 * direct + 0.25 * cap + 0.15 * rim, 0.0, 1.0);
    var c = mix(shade, lit, light);
    c = mix(c, col, 0.4 * (1.0 - smoothstep(0.5, 6.0, q.y)));
    return vec4<f32>(c * alpha, alpha);
}

// The sky and its clouds along `v` (y >= 0), without the sun's disc, the moon or stars; a is the open sky.
fn sky_and_clouds(v: vec3<f32>, s: vec3<f32>, m: vec3<f32>, steps: i32, jitter: f32) -> vec4<f32> {
    let night = sky.sun.w;
    let adapt = sky.zenith.w;
    let clouds = sky.moon.w;
    let fog = sky.sun_light.w;
    let moon_up = smoothstep(-0.05, 0.1, m.y);
    var col = sky_radiance(v, s) * SUN_E * adapt;
    if (moon_up > 0.0) {
        col += sky_radiance(v, m) * SUN_E * MOON * moon_up;
    }
    // The blue hour: the sky overhead deepens to blue, the pinks and golds staying low by the horizon.
    let twilight = smoothstep(0.1, -0.02, s.y) * smoothstep(-0.2, -0.06, s.y);
    col *= mix(vec3<f32>(1.0), vec3<f32>(0.45, 0.72, 1.15), twilight * smoothstep(0.02, 0.45, v.y));
    col += vec3<f32>(0.002, 0.004, 0.011) * night;
    // Painted daylight: the air's blue richer than physics gives, richest overhead, a milky band along the horizon.
    let day_sky = smoothstep(0.02, 0.2, s.y);
    let sky_luma = dot(col, vec3<f32>(0.2126, 0.7152, 0.0722));
    let overhead = smoothstep(0.0, 0.35, v.y);
    col *= mix(vec3<f32>(1.0), vec3<f32>(0.9, 0.96, 1.1), day_sky * overhead);
    col = max(mix(vec3<f32>(sky_luma), col, 1.0 + SKY_SATURATION * day_sky * mix(0.2, 1.0, overhead)), vec3<f32>(0.0));
    let sun_l = sky.sun_light.rgb * adapt;
    // Moonlight reads silver whatever the air does to it.
    let moon_l = vec3<f32>(0.7, 0.8, 1.0) * dot(sky.moon_light.rgb, vec3<f32>(0.3, 0.5, 0.2)) * MOON * moon_up;
    let by_moon = dot(moon_l, vec3<f32>(1.0)) > dot(sun_l, vec3<f32>(1.0));
    let key = select(s, m, by_moon);
    var key_light = select(sun_l, moon_l, by_moon) * 0.22;
    // Sunlight reaches a cloud's lit side through more air than the straight path: late-day tops go peach.
    if (!by_moon) {
        key_light *= pow(key_light / max(key_light.r, 1e-6), vec3<f32>(0.6));
    }
    let sky_top = sky.zenith.rgb * adapt + vec3<f32>(0.003, 0.0035, 0.005) * night;
    let ambient = sky_top * 0.85 + sun_l * (max(s.y, 0.0) * 0.012 + 0.006 * smoothstep(0.0, 0.05, s.y));
    // Fair weather keeps its far cumulus as the horizon bank: the marched layer thins out low down.
    let fair = 1.0 - smoothstep(0.2, 0.42, clouds);
    let keep = 1.0 - fair * (1.0 - smoothstep(0.08, 0.3, v.y));
    var cl = march_clouds(v, key, key_light, ambient, select(steps, 0, keep < 0.03), jitter);
    cl = vec4<f32>(cl.rgb * keep, mix(1.0, cl.a, keep));
    let bank_lit = key_light * 1.25 + ambient;
    let bank_shade = mix(col, ambient, 0.5) * vec3<f32>(0.78, 0.82, 0.9);
    let bank = cloud_bank(v, key, bank_lit, bank_shade, col, fair * select(1.0, 0.0, by_moon));
    cl = vec4<f32>(cl.rgb + bank.rgb * cl.a, cl.a * (1.0 - bank.a));
    // By night the cloud's underside glows faintly with the towns' light.
    cl = vec4<f32>(cl.rgb + vec3<f32>(0.0022, 0.0021, 0.0022) * night * (1.0 - cl.a), cl.a);
    var c = col * cl.a + cl.rgb;
    // Overcast closes the gaps into one grey deck, lit from above.
    let deck = smoothstep(0.8, 1.0, clouds);
    let lum = dot(sun_l, vec3<f32>(0.3, 0.5, 0.2)) * max(s.y, 0.0) * 0.05 + dot(sky_top, vec3<f32>(0.3, 0.5, 0.2)) * 0.9;
    let duv = v.xz / (v.y + 0.08) * 0.35 + sky.drift.xy * 3.0;
    let rough = 0.85 + 0.3 * textureSampleLevel(cloud_noise, sky_sampler, duv, pixel_lod(512.0 * 0.35 / ((v.y + 0.08) * (v.y + 0.08)))).r;
    let grey = mix(vec3<f32>(0.92, 0.95, 1.0), vec3<f32>(0.85, 0.87, 0.9), fog) * lum * rough + vec3<f32>(0.016, 0.013, 0.01) * night;
    c = mix(c, grey, deck);
    // Fog hides the sky toward the horizon in its own grey.
    let fog_col = mix(vec3<f32>(0.55, 0.58, 0.62) * (sky_top.b * 2.5 + 0.004), c, 0.25);
    c = mix(c, fog_col, fog_amount(v));
    return vec4<f32>(c, mix(cl.a, 0.0, deck));
}

// The view direction through `ndc`: the far plane's point at infinity (w 0), so the camera's kilometres of position
// never enter it. A near point minus the camera loses f32 precision there and sets the sky bouncing as the eye moves.
fn view_ray(ndc: vec2<f32>) -> vec3<f32> {
    return normalize((g.world_from_clip * vec4<f32>(ndc, 0.0, 1.0)).xyz);
}

struct SkyOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) ndc: vec2<f32>,
};

@vertex
fn vs_sky(@builtin(vertex_index) i: u32) -> SkyOut {
    let uv = vec2<f32>(f32((i << 1u) & 2u), f32(i & 2u));
    let ndc = uv * 2.0 - 1.0;
    var out: SkyOut;
    // At the far plane of the reversed depth.
    out.clip = vec4<f32>(ndc, 0.0, 1.0);
    out.ndc = ndc;
    return out;
}

// The air and clouds alone, at a quarter of the render size: soft enough not to need more, and a sixteenth of the
// march. A different march start in each pixel and frame, which the temporal resolve averages away.
@fragment
fn fs_sky_low(in: SkyOut) -> @location(0) vec4<f32> {
    let v = view_ray(in.ndc);
    // Below the horizon (past the sea's edge) the sky is seen mirrored, darkening downward.
    let up = vec3<f32>(v.x, abs(v.y), v.z);
    let jp = in.clip.xy + 5.588238 * sky.moon_light.w;
    let jitter = fract(52.9829189 * fract(dot(jp, vec2<f32>(0.06711056, 0.00583715))));
    return sky_and_clouds(up, normalize(sky.sun.xyz), normalize(sky.moon.xyz), select(48, 0, v.y < -0.12), jitter);
}

@fragment
fn fs_sky(in: SkyOut) -> FragmentOut {
    // Jittered like the scene, so the resolve's unjittering lands the sky where it belongs rather than shaking it.
    let ndc = in.ndc - g.view.zw * vec2<f32>(2.0, -2.0) / g.view.xy;
    let v = view_ray(ndc);
    let s = normalize(sky.sun.xyz);
    let m = normalize(sky.moon.xyz);
    let night = sky.sun.w;
    // Four bilinear taps a texel apart: a soft tent over the quarter-size march, so cloud edges stay soft.
    let uv = ndc * vec2<f32>(0.5, -0.5) + 0.5;
    let texel = 1.0 / vec2<f32>(textureDimensions(sky_low));
    let sc = (textureSampleLevel(sky_low, low_sampler, uv + texel * vec2<f32>(-0.5, -0.5), 0.0)
        + textureSampleLevel(sky_low, low_sampler, uv + texel * vec2<f32>(0.5, -0.5), 0.0)
        + textureSampleLevel(sky_low, low_sampler, uv + texel * vec2<f32>(-0.5, 0.5), 0.0)
        + textureSampleLevel(sky_low, low_sampler, uv + texel * vec2<f32>(0.5, 0.5), 0.0)) * 0.25;
    var col = sc.rgb;
    let open = select(0.0, sc.a * sc.a * sc.a * (1.0 - fog_amount(v) * 0.8), v.y > 0.0);
    // Stars where the sky is clear and dark, and the moon.
    if (night > 0.01 && open > 0.0) {
        let p = v * 420.0;
        let h = hash13(floor(p));
        let star = step(0.9965, h) * smoothstep(0.42, 0.0, length(fract(p) - 0.5));
        col += vec3<f32>(0.8, 0.85, 1.0) * star * (h - 0.9965) * 900.0 * night * open * smoothstep(0.0, 0.25, v.y);
    }
    let mc = dot(v, m);
    let disc = smoothstep(0.99994, 0.99996, mc);
    let maria = 0.75 + 0.25 * textureSampleLevel(cloud_noise, sky_sampler, (v.xz - m.xz) * 30.0, pixel_lod(512.0 * 30.0)).r;
    col += vec3<f32>(0.95, 0.96, 1.0) * disc * maria * 1.6 * open * smoothstep(-0.02, 0.02, m.y);
    col += vec3<f32>(0.5, 0.55, 0.7) * pow(max(mc, 0.0), 600.0) * 0.08 * night * open;
    // The sun's disc, reddened by the air and hidden by cloud.
    let sun_disc = smoothstep(0.99996, 0.99998, dot(v, s));
    col += sky.sun_light.rgb * 4.0 * sun_disc * open * smoothstep(-0.01, 0.01, s.y);
    if (v.y < 0.0) {
        col *= mix(0.6, 0.25, smoothstep(0.0, -0.4, v.y));
    }
    // Godot's depth fog over the sky, in fog and rain.
    col = mix(col, sky.fog.rgb, sky.drift.w);
    let now = g.clip_from_world * vec4<f32>(v, 0.0);
    let before = g.prev_clip_from_world * vec4<f32>(v, 0.0);
    var out: FragmentOut;
    out.color = vec4<f32>(col, 1.0);
    out.motion = vec4<f32>((now.xy / now.w - before.xy / before.w) * vec2<f32>(0.5, -0.5), 0.0, 1.0);
    return out;
}
