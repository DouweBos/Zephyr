// The world's surfaces in the stylized look: soft wrapped sunlight, a sky and ground fill, and aerial haze toward
// the horizon. Uniforms and vertex buffers only, so it runs on WebGL2 as well as WebGPU.

struct Globals {
    view_proj: mat4x4<f32>,
    inverse_view_proj: mat4x4<f32>,
    camera: vec4<f32>,       // xyz position, w sea level
    sun: vec4<f32>,          // xyz toward the sun, w its strength
    sky_zenith: vec4<f32>,
    sky_horizon: vec4<f32>,
    haze: vec4<f32>,         // x density per metre, y height falloff, z time
};

@group(0) @binding(0) var<uniform> g: Globals;

struct VertexIn {
    @location(0) position: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) color: vec4<f32>,
    @location(3) m0: vec4<f32>,
    @location(4) m1: vec4<f32>,
    @location(5) m2: vec4<f32>,
    @location(6) m3: vec4<f32>,
};

struct VertexOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) world: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) color: vec3<f32>,
    @location(3) @interpolate(flat) material: u32,
};

fn to_linear(c: vec3<f32>) -> vec3<f32> {
    return pow(c, vec3<f32>(2.2));
}

@vertex
fn vs_main(v: VertexIn) -> VertexOut {
    let model = mat4x4<f32>(v.m0, v.m1, v.m2, v.m3);
    let world = model * vec4<f32>(v.position, 1.0);
    var out: VertexOut;
    out.clip = g.view_proj * world;
    out.world = world.xyz;
    out.normal = normalize((model * vec4<f32>(v.normal, 0.0)).xyz);
    out.color = to_linear(v.color.rgb);
    out.material = u32(round(v.color.a * 255.0));
    return out;
}

fn hash2(p: vec2<f32>) -> f32 {
    return fract(sin(dot(p, vec2<f32>(127.1, 311.7))) * 43758.5453);
}

fn value_noise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash2(i), hash2(i + vec2<f32>(1.0, 0.0)), u.x),
               mix(hash2(i + vec2<f32>(0.0, 1.0)), hash2(i + vec2<f32>(1.0, 1.0)), u.x), u.y);
}

// Grass in broad patches, sand by the sea, rock on steep faces, snow high up.
fn terrain_paint(world: vec3<f32>, normal: vec3<f32>) -> vec3<f32> {
    let height = world.y - g.camera.w;
    let patches = value_noise(world.xz * 0.004) * 0.6 + value_noise(world.xz * 0.03) * 0.4;
    var c = mix(vec3<f32>(0.20, 0.36, 0.10), vec3<f32>(0.33, 0.45, 0.14), patches);
    let sand = 1.0 - smoothstep(1.0, 4.0, height);
    c = mix(c, vec3<f32>(0.72, 0.64, 0.46), sand);
    let steep = smoothstep(0.72, 0.55, normal.y);
    c = mix(c, vec3<f32>(0.42, 0.40, 0.37), steep);
    let snow = smoothstep(1900.0, 2200.0, height) * smoothstep(0.5, 0.8, normal.y);
    return mix(c, vec3<f32>(0.92, 0.94, 0.97), snow);
}

fn sky_color(dir: vec3<f32>) -> vec3<f32> {
    let up = clamp(dir.y, 0.0, 1.0);
    var c = mix(g.sky_horizon.rgb, g.sky_zenith.rgb, pow(up, 0.5));
    let toward_sun = max(dot(dir, g.sun.xyz), 0.0);
    c += vec3<f32>(1.0, 0.85, 0.6) * pow(toward_sun, 8.0) * 0.25;
    return c;
}

fn haze(color: vec3<f32>, world: vec3<f32>) -> vec3<f32> {
    let to_point = world - g.camera.xyz;
    let distance = length(to_point);
    let dir = to_point / max(distance, 0.001);
    // Thinner air higher up: haze falls off with the height along the ray.
    let mid = max(0.5 * (world.y + g.camera.y) - g.camera.w, 0.0);
    let amount = 1.0 - exp(-distance * g.haze.x * exp(-mid * g.haze.y));
    return mix(color, sky_color(vec3<f32>(dir.x, max(dir.y, 0.02), dir.z)), amount);
}

@fragment
fn fs_main(in: VertexOut, @builtin(front_facing) front: bool) -> @location(0) vec4<f32> {
    var n = normalize(in.normal);
    if (!front) {
        n = -n;
    }
    var albedo = in.color;
    var wrap = 0.3;
    switch in.material {
        case 1u: { albedo = terrain_paint(in.world, n); }
        case 2u: { albedo = vec3<f32>(0.10, 0.30, 0.36); }
        case 3u: {
            let grain = value_noise(in.world.xz * 2.0) * 0.06;
            albedo = in.color * (0.94 + grain);
        }
        case 4u: { wrap = 0.6; }
        default: {}
    }
    let sun = g.sun.xyz;
    let lambert = max((dot(n, sun) + wrap) / (1.0 + wrap), 0.0);
    // Stylized: the lit side in two soft bands rather than a smooth falloff.
    let banded = mix(lambert, smoothstep(0.25, 0.55, lambert) * 0.85 + lambert * 0.15, 0.6);
    let sky_fill = mix(vec3<f32>(0.30, 0.26, 0.22), g.sky_zenith.rgb * 1.2, n.y * 0.5 + 0.5);
    var lit = albedo * (vec3<f32>(1.0, 0.96, 0.88) * banded * g.sun.w + sky_fill * 0.55);
    if (in.material == 2u) {
        let view = normalize(in.world - g.camera.xyz);
        let fresnel = pow(1.0 - max(dot(-view, vec3<f32>(0.0, 1.0, 0.0)), 0.0), 4.0);
        lit = mix(lit, sky_color(reflect(view, vec3<f32>(0.0, 1.0, 0.0))), 0.25 + 0.6 * fresnel);
    }
    return vec4<f32>(haze(lit, in.world), 1.0);
}

// The sky behind everything: a fullscreen triangle, each pixel's view ray from the inverse projection.
struct SkyOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) ndc: vec2<f32>,
};

@vertex
fn vs_sky(@builtin(vertex_index) i: u32) -> SkyOut {
    let uv = vec2<f32>(f32((i << 1u) & 2u), f32(i & 2u));
    let ndc = uv * 2.0 - 1.0;
    var out: SkyOut;
    out.clip = vec4<f32>(ndc, 0.0, 1.0);
    out.ndc = ndc;
    return out;
}

@fragment
fn fs_sky(in: SkyOut) -> @location(0) vec4<f32> {
    let far = g.inverse_view_proj * vec4<f32>(in.ndc, 0.5, 1.0);
    let dir = normalize(far.xyz / far.w - g.camera.xyz);
    var c = sky_color(dir);
    let sun_disc = smoothstep(0.9995, 0.9998, dot(dir, g.sun.xyz));
    c += vec3<f32>(1.0, 0.95, 0.85) * sun_disc * 4.0;
    // Below the horizon the sea's haze, so the sky never shows under the land's edge.
    c = mix(c, g.sky_horizon.rgb * 0.9, smoothstep(0.0, -0.05, dir.y));
    return vec4<f32>(c, 1.0);
}
