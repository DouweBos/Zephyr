// Shared by every surface material: the frame's globals, the vertex stage, noise, the stylized sun (a port of Zephyr
// World's stylized_light.gdshaderinc), the sun's cascaded shadows and aerial haze. Uniforms, vertex buffers and
// textures only, so every material runs on WebGL2 as well as WebGPU.

struct Globals {
    view_proj: mat4x4<f32>,        // jittered, for rasterising
    clip_from_world: mat4x4<f32>,  // unjittered, for motion
    prev_clip_from_world: mat4x4<f32>,
    world_from_clip: mat4x4<f32>,
    shadow_from_world: array<mat4x4<f32>, 3>,
    camera: vec4<f32>,             // xyz eye, w sea level
    sun: vec4<f32>,                // xyz toward the light, w its strength
    sun_color: vec4<f32>,          // rgb, w time in seconds
    ambient: vec4<f32>,            // rgb sky fill, w exposure
    sky_zenith: vec4<f32>,
    sky_horizon: vec4<f32>,        // rgb, w the sky's reflection energy (Godot's ambient energy)
    haze: vec4<f32>,               // x density per metre, y height falloff, z wetness, w rain
    shadow: vec4<f32>,             // x first split's reach, y second's, z texel size, w strength
    wind: vec4<f32>,               // xy downwind, z sway strength, w time in seconds
    view: vec4<f32>,               // xy render size, zw jitter in pixels
    sky_sunward: vec4<f32>,        // rgb the horizon toward the sun, w the sun's bearing (atan2 of its z, x)
    fog: vec4<f32>,                // rgb Godot's fog light colour, w aerial perspective
    fog_params: vec4<f32>,         // x sun scatter, y thin air's density, z its depth in metres, w its anisotropy
    air: vec4<f32>,                // rgb the thin air's albedo
    weather: vec4<f32>,            // x street lamps lit (0-1), y daylight, z cloud cover, w fog
    rider_light: vec4<f32>,        // x riders lit, y front light's energy, zw the rear lens' green and blue
    lights: array<vec4<f32>, 24>,  // per rider: front light's position, its direction, rear lens (w its red)
    sky_ring: array<vec4<f32>, 8>, // the horizon every 45° from the sun's bearing, turning from +x toward +z
    sky_blur: array<vec4<f32>, 8>, // the ring blurred round, as a rough surface reflects it
    shadow_far: vec4<f32>,         // x the last split's reach, y the climates' heat shimmer round the camera
    sight: vec4<f32>,              // xyz what the camera frames, w 1 (drone) or 2 (high) when occluders in its line dissolve
    portal: vec4<f32>,             // xyz the gate whose veil is a window (its middle on the road), w how open it is
    tunnel: vec4<f32>,             // x the tunnel segments below, y their lamps' energy
    tunnels: array<vec4<f32>, 96>, // per segment: road start (w depth in from its portal), end (w depth), [clear half
                                   // width, style, lamps along it, 1 or 2 where its start or end is a portal]
};

@group(0) @binding(0) var<uniform> g: Globals;
@group(0) @binding(1) var shadow_map: texture_depth_2d_array;
@group(0) @binding(2) var shadow_sampler: sampler_comparison;
@group(0) @binding(3) var land_cover: texture_2d<f32>;
@group(0) @binding(4) var lakeshore: texture_2d<f32>;
@group(0) @binding(5) var linear_clamp: sampler;
@group(0) @binding(6) var detail: texture_2d<f32>;
@group(0) @binding(7) var linear_repeat: sampler;
@group(0) @binding(8) var<uniform> land: vec4<f32>; // land cover's rect: x, z origin and size in metres
@group(0) @binding(9) var ao_tex: texture_2d<f32>;  // last frame's ambient occlusion
// The climates' planes on the land cover's grid (aeolia-climates.md): grass and the climates' share, dry grass and
// aridity, soil and the snowline in 4000ths of 4 km, rock, sand. Colours sRGB-decoded, alphas as stored.
@group(0) @binding(12) var climate: texture_2d_array<f32>;

const PI: f32 = 3.14159265;

struct VertexIn {
    @location(0) position: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) color: vec4<f32>,
    @location(4) m0: vec4<f32>,
    @location(5) m1: vec4<f32>,
    @location(6) m2: vec4<f32>,
    @location(7) m3: vec4<f32>,
};

struct VertexOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) world: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) color: vec4<f32>,
    @location(4) now: vec4<f32>,
    @location(5) before: vec4<f32>,
    @location(6) origin: vec3<f32>,  // the instance's position, for materials that vary house by house
};

struct FragmentOut {
    @location(0) color: vec4<f32>,
    @location(1) motion: vec4<f32>,
};

fn srgb_to_linear(c: vec3<f32>) -> vec3<f32> {
    return select(pow((c + 0.055) / 1.055, vec3<f32>(2.4)), c / 12.92, c <= vec3<f32>(0.04045));
}

@vertex
fn vs_main(v: VertexIn) -> VertexOut {
    return vertex_out(v);
}

// An instance's model matrix. A ground-cover prop carries in m0.w the distance it's gone by: it grows in from its
// foot over the last fifth before that, so a layer's edge never pops (0: always whole).
fn placed(v: VertexIn) -> mat4x4<f32> {
    var model = mat4x4<f32>(vec4<f32>(v.m0.xyz, 0.0), v.m1, v.m2, v.m3);
    if (v.m0.w > 0.0) {
        let k = clamp((v.m0.w - distance(v.m3.xyz, g.camera.xyz)) / (v.m0.w * 0.2), 0.0, 1.0);
        model[0] *= k;
        model[1] *= k;
        model[2] *= k;
    }
    return model;
}

fn vertex_out(v: VertexIn) -> VertexOut {
    let model = placed(v);
    let world = model * vec4<f32>(v.position, 1.0);
    var out: VertexOut;
    out.clip = g.view_proj * world;
    out.world = world.xyz;
    out.normal = normalize((model * vec4<f32>(v.normal, 0.0)).xyz);
    out.uv = v.uv;
    out.color = vec4<f32>(srgb_to_linear(v.color.rgb), v.color.a);
    out.now = g.clip_from_world * world;
    out.before = g.prev_clip_from_world * world;
    out.origin = v.m3.xyz;
    return out;
}

// A rider's mark in the motion's w (a surface's roughness elsewhere, never negative): post.wgsl clamps their history
// harder so spinning wheels and pedalling legs don't ghost.
const RIDER_MOTION: f32 = -1.0;

// The rider mark, so the resolve clamps riders' history harder.
fn rider_mark(world: vec3<f32>, w: f32) -> f32 {
    return RIDER_MOTION;
}

// Screen motion since last frame, in UV units, for the temporal resolve.
fn motion(in: VertexOut) -> vec4<f32> {
    let now = in.now.xy / in.now.w;
    let before = in.before.xy / in.before.w;
    return vec4<f32>((now - before) * vec2<f32>(0.5, -0.5), 0.0, 1.0);
}

fn hash(p: vec2<f32>) -> f32 {
    return fract(sin(dot(p, vec2<f32>(127.1, 311.7))) * 43758.5453);
}

fn noise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2<f32>(1.0, 0.0)), u.x),
               mix(hash(i + vec2<f32>(0.0, 1.0)), hash(i + vec2<f32>(1.0, 1.0)), u.x), u.y);
}

fn fbm(p: vec2<f32>) -> f32 {
    return noise(p) * 0.5 + noise(p * 2.03 + 7.1) * 0.3 + noise(p * 4.1 + 3.3) * 0.2;
}

fn luma(c: vec3<f32>) -> f32 {
    return dot(c, vec3<f32>(0.3, 0.59, 0.11));
}

// A dry climate's summer leaves (vines, hedges, scrub): darker and more olive by its share and aridity; none on
// temperate ground, where the share is 0.
fn climate_dried(c: vec3<f32>, world: vec3<f32>) -> vec3<f32> {
    let uv = (vec2<f32>(world.x, -world.z) - land.xy) / max(land.zw, vec2<f32>(1e-3));
    let dryness = textureSampleLevel(climate, linear_clamp, uv, 0, 0.0).a * textureSampleLevel(climate, linear_clamp, uv, 1, 0.0).a;
    let olive = luma(c) * vec3<f32>(0.9, 1.0, 0.42) * 0.42;
    return mix(c, olive, clamp(dryness * 2.7, 0.0, 1.0));
}

// How much of a pattern `freq` cycles per metre to keep: none once a pixel covers more than half a cycle.
fn keep(p: vec2<f32>, freq: f32) -> f32 {
    return 1.0 - smoothstep(0.2, 0.5, length(fwidth(p)) * freq);
}

fn pixel_metres(p: vec2<f32>) -> f32 {
    return length(fwidth(p));
}

// Zephyr World's soft banded ramp over half-Lambert.
fn stylized_ramp(ndl: f32) -> f32 {
    let f = clamp((ndl * 0.5 + 0.5) * 8.0 - 0.5, 0.0, 7.0);
    let i = min(u32(f), 6u);
    var k = array<f32, 8>(44.0, 80.0, 112.0, 144.0, 176.0, 206.0, 232.0, 255.0);
    return mix(k[i], k[i + 1u], f - f32(i)) / 255.0;
}

// One cascade's light at `world`, `reach` its split, over 3x3 taps or, not `wide`, the sampler's own 2x2; 1 outside it.
fn cascade_lit(world: vec3<f32>, normal: vec3<f32>, cascade: i32, reach: f32, wide: bool) -> f32 {
    // Pushed off the surface by a texel's footprint, more at grazing angles, so faces don't shadow themselves.
    let lift = reach / 1024.0 * (1.5 + 2.0 * (1.0 - abs(dot(normal, g.sun.xyz))));
    let p = g.shadow_from_world[cascade] * vec4<f32>(world + normal * lift, 1.0);
    let uv = p.xy * vec2<f32>(0.5, -0.5) + 0.5;
    let depth = p.z;
    if (any(uv < vec2<f32>(0.0)) || any(uv > vec2<f32>(1.0))) {
        return 1.0;
    }
    if (!wide) {
        return textureSampleCompareLevel(shadow_map, shadow_sampler, uv, cascade, depth);
    }
    let texel = g.shadow.z;
    var lit = 0.0;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            lit += textureSampleCompareLevel(shadow_map, shadow_sampler, uv + vec2<f32>(f32(x), f32(y)) * texel, cascade, depth);
        }
    }
    return lit / 9.0;
}

// The sun's visibility at `world` from the scene's two cascades.
fn sun_shadow(world: vec3<f32>, normal: vec3<f32>) -> f32 {
    let distance = length(world - g.camera.xyz);
    let last = g.shadow_far.x;
    if (distance > last) {
        return 1.0;
    }
    let near = distance < g.shadow.y;
    let lit = cascade_lit(world, normal, select(2, 1, near), select(last, g.shadow.y, near), true);
    let fade = smoothstep(last * 0.85, last, distance);
    // Cloud fades shadows (Godot's shadow opacity) rather than softening them.
    return mix(1.0, mix(lit, 1.0, fade), g.shadow.w);
}

// The riders' own tight cascade round the nearest rider, laid over the scene's on the road and the riders only (their
// entry points set this): elsewhere the extra tap cost the terrain about a millisecond. Outside its box it's lit.
var<private> riders_cast: bool = false;

fn rider_shadow(world: vec3<f32>, normal: vec3<f32>) -> f32 {
    if (!riders_cast) {
        return 1.0;
    }
    return mix(1.0, cascade_lit(world, normal, 0, g.shadow.x, false), g.shadow.w);
}

struct Light {
    diffuse: vec3<f32>,
    specular: vec3<f32>,
};

// A tunnel's light at a point (tunnel_light.rs): how much of the sun and the sky's fill reach it, and its lamps' light.
struct Bore {
    sun: f32,
    sky: f32,
    lamp: vec3<f32>,
    glint: vec3<f32>,
};

// The sky's share at the last point `sunlight` lit, for its caller's fill and reflection.
var<private> tunnel_sky: f32 = 1.0;

// Inside a bore near the camera the daylight falls off from its portals (the sky over 30 m, the sun over 8 m) and
// the lamps along its crown light it: down-throwing, so each leaves a pool under it and a glint on glossy walls, a
// little bounced light everywhere in it.
fn tunnel_light(world: vec3<f32>, n: vec3<f32>, view: vec3<f32>, roughness: f32) -> Bore {
    var out: Bore;
    out.sun = 1.0;
    out.sky = 1.0;
    out.lamp = vec3<f32>(0.0);
    out.glint = vec3<f32>(0.0);
    let count = u32(g.tunnel.x);
    for (var i = 0u; i < count; i++) {
        let a = g.tunnels[i * 3u];
        let b = g.tunnels[i * 3u + 1u];
        let m = g.tunnels[i * 3u + 2u];
        let d = b.xyz - a.xyz;
        let flat = vec2<f32>(d.x, d.z);
        let t = dot(vec2<f32>(world.x - a.x, world.z - a.z), flat) / max(dot(flat, flat), 1e-4);
        if (t < -0.02 || t > 1.02) {
            continue;
        }
        let tc = clamp(t, 0.0, 1.0);
        let on = a.xyz + d * tc;
        let up = world.y - on.y;
        if (length(vec2<f32>(world.x - on.x, world.z - on.z)) > m.x + 1.2 || up < -1.5 || up > 8.5) {
            continue;
        }
        let depth = mix(a.w, b.w, tc);
        let day = clamp(1.0 - depth / 30.0, 0.0, 1.0);
        out.sky = day * day;
        out.sun = 1.0 - smoothstep(0.0, 8.0, depth);
        let colour = select(vec3<f32>(0.95, 0.97, 1.0), vec3<f32>(1.0, 0.7, 0.4), m.y > 0.5);
        let side = normalize(vec3<f32>(-flat.y, 0.0, flat.x));
        let across = 0.6 * m.x;
        let lamps = max(m.z, 1.0);
        let k0 = round(tc * lamps);
        var sum = 0.0;
        var glint = 0.0;
        let power = exp2(10.0 * (1.0 - roughness) + 1.0);
        for (var k = k0 - 1.0; k <= k0 + 1.0; k += 1.0) {
            if (k < 0.0 || k > lamps || (k == 0.0 && m.w == 1.0) || (k == lamps && m.w == 2.0)) {
                continue;
            }
            let base = a.xyz + d * (k / lamps) + vec3<f32>(0.0, 5.55, 0.0);
            for (var s = -1.0; s <= 1.0; s += 2.0) {
                let to = base + side * (s * across) - world;
                let dist = max(length(to), 1e-3);
                let l = to / dist;
                // A tight pool straight under the lamp, a dimmer throw beyond it, a little spill up over the vault.
                let cone = smoothstep(0.55, 0.98, l.y);
                let reach = select(0.25 + 0.75 * cone * cone, 0.5, l.y < 0.0) / (1.0 + dist * dist / 4.0);
                sum += max(dot(n, l), 0.0) * reach;
                let h = normalize(l + view);
                glint += pow(max(dot(n, h), 0.0), power) * (power + 2.0) * 0.125 * reach * step(0.0, dot(n, l));
            }
        }
        out.lamp = colour * g.tunnel.y * (sum * 3.0 + 0.16);
        out.glint = colour * g.tunnel.y * glint * 0.12;
        return out;
    }
    return out;
}

// The stylized sun: the banded ramp, cast shadows cool and deep, a sheen toward the sun. `kind` 0 plain, 1 ground,
// 2 crown, 3 rider (stylized_light.gdshaderinc's STYLIZED_GROUND, _CROWN and _RIDER).
fn sunlight(albedo: vec3<f32>, n: vec3<f32>, view: vec3<f32>, world: vec3<f32>, roughness: f32, specular: f32, kind: u32) -> Light {
    let l = g.sun.xyz;
    let ndl = dot(n, l);
    var shadow = sun_shadow(world, n);
    if (riders_cast) {
        shadow = min(shadow, rider_shadow(world, n));
    }
    // Foliage, grass and birds (crowns) never stand in a bore: their shaders, given the kind as a constant, drop it.
    var bore = Bore(1.0, 1.0, vec3<f32>(0.0), vec3<f32>(0.0));
    if (kind != 2u) {
        bore = tunnel_light(world, n, view, roughness);
    }
    tunnel_sky = bore.sky;
    shadow *= bore.sun;
    let attenuation = shadow;
    var sun = g.sun_color.rgb * g.sun.w;
    // A low warm sun on brick and tile compounds into oxblood: reds take it whiter, and no dimmer.
    let red = smoothstep(0.15, 0.45, (albedo.r - max(albedo.g, albedo.b)) / max(albedo.r, 1e-3));
    let warm = smoothstep(0.75, 0.35, g.sun_color.b / max(g.sun_color.r, 1e-4));
    sun = mix(sun, vec3<f32>(sun.r) * vec3<f32>(1.0, 0.86, 0.74), red * warm * 0.85);
    var ramp = stylized_ramp(ndl);
    var out: Light;
    out.diffuse = vec3<f32>(0.0);
    out.specular = vec3<f32>(0.0);
    if (kind == 1u) {
        let flat_nl = l.y;
        let slope = clamp(max(ndl + 0.2, 0.0) / max(flat_nl + 0.2, 0.05), 0.3, 1.35);
        ramp = stylized_ramp(flat_nl) * slope;
    } else if (kind == 2u) {
        let wrap = 0.35;
        ramp = stylized_ramp(clamp((ndl + wrap) / (1.0 + wrap), 0.0, 1.0) * 2.0 - 1.0);
        shadow = mix(0.28, 1.0, attenuation);
        let forward = max(0.0, dot(-view, l));
        let thin = 1.0 - smoothstep(0.06, 0.86, abs(dot(n, view)));
        out.diffuse += sun * shadow * vec3<f32>(0.19, 0.16, 0.068) * 3.0 * forward * forward * (0.32 + 0.68 * forward)
            * thin * (1.0 - smoothstep(0.1, 0.8, ndl)) / PI;
    } else if (kind == 3u) {
        ramp = mix(88.0 / 255.0, 1.0, (ramp - 44.0 / 255.0) / (211.0 / 255.0));
    }
    out.diffuse += sun * shadow * ramp / PI + headlights(world, n) + bore.lamp;
    out.diffuse -= sun * (1.0 - attenuation) * smoothstep(0.0, 0.3, ndl) * vec3<f32>(0.02, 0.026, 0.034) / PI;
    if (kind == 3u) {
        let graze = pow(1.0 - clamp(dot(n, view), 0.0, 1.0), 4.0);
        out.specular = sun * attenuation * graze * specular * 0.5 * smoothstep(0.0, 0.2, ndl) / PI;
    } else {
        let h = normalize(l + view);
        let power = exp2(10.0 * (1.0 - roughness) + 1.0);
        let fresnel = 0.04 + 0.96 * pow(1.0 - clamp(dot(h, view), 0.0, 1.0), 5.0);
        let lobe = pow(max(dot(n, h), 0.0), power) * (power + 2.0) * 0.125;
        out.specular = sun * attenuation * lobe * fresnel * specular * 2.0 * smoothstep(0.0, 0.1, ndl) / PI;
    }
    out.specular += bore.glint * specular;
    return out;
}

// Ported from Godot Engine (MIT): servers/rendering/renderer_rd/shaders/scene_forward_lights_inc.glsl (light_process_spot)
// Riders' front lights (atmosphere.gd's SpotLight3D: 32 m, 24°, decay 0.8), Lambert as Godot lights all but the sun.
fn headlights(world: vec3<f32>, n: vec3<f32>) -> vec3<f32> {
    let count = u32(g.rider_light.x);
    let cone = 0.913545; // cos 24°
    var sum = 0.0;
    for (var i = 0u; i < count; i++) {
        let rel = g.lights[i * 3u].xyz - world;
        let d = max(length(rel), 1e-4);
        let l = rel / d;
        var nd = d / 32.0;
        nd *= nd;
        nd *= nd;
        nd = max(1.0 - nd, 0.0);
        let scos = max(dot(-l, g.lights[i * 3u + 1u].xyz), cone);
        let rim = max(1e-4, (1.0 - scos) / (1.0 - cone));
        sum += nd * nd * pow(d, -0.8) * (1.0 - rim) * max(dot(n, l), 0.0);
    }
    return vec3<f32>(0.89, 0.93, 1.0) * g.rider_light.y * sum;
}

// The sky as Godot's light cubemap holds it (paled, its clouds as cover), from the CPU's samples: overhead, and a ring
// round the horizon from the sun's bearing, so a dusk glow stays as narrow as it is.
fn sky_color(dir: vec3<f32>) -> vec3<f32> {
    return sky_reflected(dir, 0.0);
}

// The sky a rough surface reflects along `dir`, as Godot reads a blurrier level of its radiance map: toward the
// blurred ring, so a narrow dusk glow spreads thin.
fn sky_reflected(dir: vec3<f32>, roughness: f32) -> vec3<f32> {
    let turn = (atan2(dir.z, dir.x + 1e-6) - g.sky_sunward.w) / (PI * 0.25);
    let k = turn - floor(turn / 8.0) * 8.0;
    let i = u32(k) % 8u;
    let j = (i + 1u) % 8u;
    let blur = sqrt(roughness);
    let horizon = mix(mix(g.sky_ring[i].rgb, g.sky_blur[i].rgb, blur), mix(g.sky_ring[j].rgb, g.sky_blur[j].rgb, blur), fract(k));
    return mix(horizon, g.sky_zenith.rgb, pow(clamp(dir.y, 0.0, 1.0), 0.5));
}

// Brian Karis's analytic fit of the split-sum BRDF, in place of Godot's DFG table, with Godot's f90.
fn env_brdf(roughness: f32, ndv: f32, f0: f32) -> f32 {
    let r = roughness * vec4<f32>(-1.0, -0.0275, -0.572, 0.022) + vec4<f32>(1.0, 0.0425, 1.04, -0.04);
    let a004 = min(r.x * r.x, exp2(-9.28 * ndv)) * r.x + r.y;
    let env = vec2<f32>(-1.04, 1.04) * a004 + r.zw;
    return env.x * f0 + env.y * clamp(50.0 * f0, 0.0, 1.0);
}

// Ported from Godot Engine (MIT): servers/rendering/renderer_rd/shaders/forward_clustered/scene_forward_clustered.glsl
// The sky every surface reflects (Godot's indirect specular from its radiance map, the sky mirrored below the horizon),
// dimmed where the fill is dark as Godot's specular occlusion does. Returns the reflection's weight in w.
fn sky_reflection(n: vec3<f32>, view: vec3<f32>, roughness: f32, specular: f32) -> vec4<f32> {
    let r = normalize(mix(reflect(-view, n), n, roughness * roughness));
    let horizon = min(1.0 + dot(r, n), 1.0);
    let f0 = 0.16 * specular * specular;
    let occluded = min(luma(g.ambient.rgb) * 8.0, 1.0);
    // Godot's SDFGI traces its reflections through the world, so rays low or down meet land and trees, not the sky.
    let open = smoothstep(-0.05, 0.3, r.y);
    let seen = mix(g.ambient.rgb * 0.5, sky_reflected(vec3<f32>(r.x, abs(r.y), r.z), roughness), open);
    let weight = env_brdf(roughness, clamp(dot(n, view), 1e-4, 1.0), f0) * horizon * horizon * occluded * g.sky_horizon.w;
    return vec4<f32>(seen * weight, weight);
}

fn henyey_greenstein(c: f32, k: f32) -> f32 {
    return 0.0795775 * (1.0 - k * k) / pow(1.0 + k * k - 2.0 * k * c, 1.5);
}

// Ported from Godot Engine (MIT): servers/rendering/renderer_rd/shaders/forward_clustered/scene_forward_clustered.glsl
// Godot's fog: depth fog toward the horizon's colour, part the sky behind (aerial perspective) and lit toward the
// sun, then the thin volumetric air over its first stretch, scattering the sun forward.
fn haze(color: vec3<f32>, world: vec3<f32>) -> vec3<f32> {
    let to_point = world - g.camera.xyz;
    let distance = length(to_point);
    let dir = to_point / max(distance, 0.001);
    let sun = g.sun_color.rgb * g.sun.w / PI;
    let toward = dot(dir, g.sun.xyz);
    var fog = mix(g.fog.rgb, sky_color(vec3<f32>(dir.x, max(dir.y, 0.02), dir.z)), g.fog.w);
    fog += sun * pow(max(toward, 0.0), 8.0) * g.fog_params.x;
    let mid = max(0.5 * (world.y + g.camera.y) - g.camera.w, 0.0);
    let amount = 1.0 - exp(-distance * g.haze.x * exp(-mid * g.haze.y));
    var c = mix(color, fog, amount);
    let through = exp(-g.fog_params.y * min(distance, g.fog_params.z));
    // Sun by its phase, and SDFGI's light injected (its default 1) approximated by a share of the fill.
    let scatter = g.air.rgb * (sun * henyey_greenstein(toward, g.fog_params.w) * PI + g.ambient.rgb * 0.25);
    return c * through + scatter * (1.0 - through);
}

// How much of a surface's own colour the haze leaves at `world`: what a reflection added after it is scaled by.
fn haze_keep(world: vec3<f32>) -> f32 {
    let distance = length(world - g.camera.xyz);
    let mid = max(0.5 * (world.y + g.camera.y) - g.camera.w, 0.0);
    return exp(-distance * g.haze.x * exp(-mid * g.haze.y)) * exp(-g.fog_params.y * min(distance, g.fog_params.z));
}

// Last frame's ambient occlusion where this point was then on screen.
fn occlusion(before: vec4<f32>) -> f32 {
    let uv = before.xy / before.w * vec2<f32>(0.5, -0.5) + 0.5;
    return textureSampleLevel(ao_tex, linear_clamp, uv, 0.0).r;
}

// The screen's AO for a surface of `kind`, none on riders: on a limb's curve at riding distance its few samples
// mottle into dark blotches wherever the sun doesn't reach, and the body's own grooves shade it instead.
fn screen_occlusion(before: vec4<f32>, kind: u32) -> f32 {
    return select(occlusion(before), 1.0, kind == 3u);
}

// Albedo lit by the stylized sun and the sky's fill, before haze, for surfaces that add their own reflection or glow.
fn lit(in: VertexOut, front: bool, albedo: vec3<f32>, normal: vec3<f32>, roughness: f32, specular: f32, kind: u32) -> vec3<f32> {
    var n = normalize(normal);
    if (!front) {
        n = -n;
    }
    let view = normalize(g.camera.xyz - in.world);
    let light = sunlight(albedo, n, view, in.world, roughness, specular, kind);
    let fill = g.ambient.rgb * mix(0.55, 1.0, n.y * 0.5 + 0.5) * screen_occlusion(in.before, kind) * tunnel_sky;
    return albedo * (light.diffuse + fill) + light.specular + sky_reflection(n, view, roughness, specular).rgb * tunnel_sky;
}

// A lit colour hazed once, with its motion.
fn finish(in: VertexOut, color: vec3<f32>) -> FragmentOut {
    var out: FragmentOut;
    out.color = vec4<f32>(haze(color, in.world), 1.0);
    out.motion = motion(in);
    return out;
}

// A glossy surface once the road is wet (Godot's SSR on past 15% wetness): lit without the sky's reflection, its weight
// left in the motion's z (its roughness in w) for reflections.wgsl to fill with what the screen shows along the ray, or the sky.
fn shade_mirror(in: VertexOut, front: bool, albedo: vec3<f32>, normal: vec3<f32>, roughness: f32, specular: f32) -> FragmentOut {
    if (g.haze.z <= 0.15 || roughness > 0.5) {
        return shade(in, front, albedo, normal, roughness, specular, 0u);
    }
    var n = normalize(normal);
    if (!front) {
        n = -n;
    }
    let view = normalize(g.camera.xyz - in.world);
    let light = sunlight(albedo, n, view, in.world, roughness, specular, 0u);
    let fill = g.ambient.rgb * mix(0.55, 1.0, n.y * 0.5 + 0.5) * occlusion(in.before) * tunnel_sky;
    var out = finish(in, albedo * (light.diffuse + fill) + light.specular);
    let f0 = 0.16 * specular * specular;
    out.motion.z = env_brdf(roughness, clamp(dot(n, view), 1e-4, 1.0), f0) * haze_keep(in.world) * tunnel_sky;
    out.motion.w = roughness;
    return out;
}

// The whole surface: albedo lit by the stylized sun and the sky's fill, then hazed.
fn shade(in: VertexOut, front: bool, albedo: vec3<f32>, normal: vec3<f32>, roughness: f32, specular: f32, kind: u32) -> FragmentOut {
    return finish(in, lit(in, front, albedo, normal, roughness, specular, kind));
}

// How much of a rider beside the camera shows: hidden inside 1.4 m, whole past 2.8 m (your own rider rides about
// 4.9 m from the chase camera).
// Interleaved gradient noise, shifting each frame so TAA blends cut-outs and crossovers.
fn ign(pixel: vec2<f32>, time: f32) -> f32 {
    let p = pixel + 5.588238 * (floor(time * 60.0) % 64.0);
    return fract(52.9829189 * fract(dot(p, vec2<f32>(0.06711056, 0.00583715))));
}

// The high camera's cone round its line to you: 2.2 m across where you ride, whole again at half as wide once more.
const HIGH_SIGHT_CONE: f32 = 0.12;
// Metres short of you the high camera's cone ends, so the kerbs, walls and verges beside you stay.
const HIGH_SIGHT_SHORT: f32 = 3.0;

// How much of an occluder shows at `world`. From the drone (sight.w 1), trees only: gone within 4 m of its line to
// you, widening to 9 m round you so the bunch shows too, whole 3 m further out. From the high camera (sight.w 2),
// trees and buildings: gone inside a cone from the camera round its line to you, ending a few metres short of you.
fn sight_keep(world: vec3<f32>) -> f32 {
    if (g.sight.w <= 0.0) {
        return 1.0;
    }
    let line = g.sight.xyz - g.camera.xyz;
    if (g.sight.w > 1.5) {
        let reach = length(line);
        let along = dot(world - g.camera.xyz, line) / max(reach, 1e-3);
        let off = distance(world, g.camera.xyz + line * (along / max(reach, 1e-3)));
        let r = max(along, 0.0) * HIGH_SIGHT_CONE;
        let short = smoothstep(reach - HIGH_SIGHT_SHORT - 1.0, reach - HIGH_SIGHT_SHORT, along);
        return max(smoothstep(r, r * 1.5 + 0.3, off), short);
    }
    let t = clamp(dot(world - g.camera.xyz, line) / max(dot(line, line), 1e-3), 0.0, 1.0);
    let radius = mix(4.0, 9.0, t);
    return smoothstep(radius, radius + 3.0, distance(world, g.camera.xyz + line * t));
}

// Whether a pixel at `world` dissolves out of the camera's sight line, dithered so TAA resolves it to a fade.
fn sighted(pixel: vec2<f32>, world: vec3<f32>) -> bool {
    return ign(pixel + vec2<f32>(17.0, 41.0), g.sun_color.w) >= sight_keep(world);
}

