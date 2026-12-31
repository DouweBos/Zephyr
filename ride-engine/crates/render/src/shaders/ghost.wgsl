// Your best's ghost through a segment, appended to common.wgsl and dressing_common.wgsl. Drawn after the temporal
// resolve straight onto the graded frame through the unjittered camera, so it never shimmers: your kit washed out and
// paled, see-through, fading to nothing at its outline (soft edges with no TAA to smooth them), hidden where the
// scene stands in front of it.

struct Ghost {
    sizes: vec4<f32>, // xy the scene's render size, zw the output's
    tint: vec4<f32>,  // rgb the pale sheen, w the opacity facing the camera
};

@group(3) @binding(0) var<uniform> ghost: Ghost;
@group(3) @binding(1) var scene_depth: texture_depth_2d;

struct GhostOut {
    @builtin(position) @invariant clip: vec4<f32>,
    @location(0) world: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) color: vec3<f32>,
};

struct GhostSkinnedIn {
    @location(0) position: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) color: vec4<f32>,
    @location(8) joints: vec4<u32>,
    @location(9) weights: vec4<f32>,
};

@vertex
fn vs_ghost_skinned(v: GhostSkinnedIn) -> GhostOut {
    let skin = skin_matrix(v.joints, v.weights);
    let world = skin * vec4<f32>(v.position, 1.0);
    var out: GhostOut;
    out.clip = g.clip_from_world * world;
    out.world = world.xyz;
    out.normal = normalize((skin * vec4<f32>(v.normal, 0.0)).xyz);
    out.uv = v.uv;
    out.color = mat.base.rgb;
    return out;
}

@vertex
fn vs_ghost_flat(v: VertexIn) -> GhostOut {
    let model = mat4x4<f32>(v.m0, v.m1, v.m2, v.m3);
    let world = model * vec4<f32>(v.position, 1.0);
    var out: GhostOut;
    out.clip = g.clip_from_world * world;
    out.world = world.xyz;
    out.normal = normalize((model * vec4<f32>(v.normal, 0.0)).xyz);
    out.uv = v.uv;
    out.color = srgb_to_linear(v.color.rgb);
    return out;
}

// Hair cards and cut-outs keep their shape: a fixed cut, since a hashed one would crawl without TAA.
fn ghost_cut(a: f32) {
    let mode = u32(mat.base.w);
    if ((mode == 3u && a < 0.5) || (mode == 4u && a < mat.shorts.w)) {
        discard;
    }
}

// The share of a 3×3 patch of the scene's depth that lies behind the ghost: a soft edge where something passes in
// front, steady as the scene's depth jitters under it.
fn ghost_seen(clip: vec4<f32>) -> f32 {
    let p = clip.xy * ghost.sizes.xy / ghost.sizes.zw;
    let top = vec2<i32>(ghost.sizes.xy) - vec2<i32>(1);
    var seen = 0.0;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let q = clamp(vec2<i32>(p) + vec2<i32>(x, y), vec2<i32>(0), top);
            // Reversed depth: the scene is in front where it's larger, allowing 2% of the distance.
            seen += select(0.0, 1.0, textureLoad(scene_depth, q, 0) <= clip.z * 1.02);
        }
    }
    return seen / 9.0;
}

fn ghost_shade(in: GhostOut, front: bool, albedo: vec3<f32>) -> vec4<f32> {
    var n = normalize(in.normal);
    if (!front) {
        n = -n;
    }
    let view = normalize(g.camera.xyz - in.world);
    let facing = abs(dot(n, view));
    let washed = mix(vec3<f32>(luma(albedo)), albedo, 0.3);
    let lit = washed * (0.6 + 0.4 * max(dot(n, normalize(g.sun.xyz)), 0.0));
    let rim = pow(1.0 - facing, 2.0);
    let colour = mix(lit, ghost.tint.rgb, 0.45 + 0.35 * rim);
    let far = 1.0 - smoothstep(60.0, 140.0, distance(g.camera.xyz, in.world));
    let alpha = ghost.tint.w * smoothstep(0.0, 0.35, facing) * far * ghost_seen(in.clip);
    return vec4<f32>(colour * alpha, alpha);
}

@fragment
fn fs_ghost_cut(in: GhostOut) {
    ghost_cut(textureSample(tex0, mat_sampler, in.uv).a);
}

@fragment
fn fs_ghost_skinned(in: GhostOut, @builtin(front_facing) front: bool) -> @location(0) vec4<f32> {
    let t0 = textureSample(tex0, mat_sampler, in.uv);
    ghost_cut(t0.a);
    var albedo = in.color;
    if (u32(mat.base.w) == 2u) {
        albedo = t0.rgb * mat.base.rgb;
    }
    return ghost_shade(in, front, albedo);
}

@fragment
fn fs_ghost_flat(in: GhostOut, @builtin(front_facing) front: bool) -> @location(0) vec4<f32> {
    return ghost_shade(in, front, in.color);
}
