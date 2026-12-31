// Shared by the dressing's surface and shadow shaders: a material's uniform and textures (group 1), a skinned body's
// joints (group 2).

struct Mat {
    base: vec4<f32>,    // rgb colour, w mode (0 plain, 1 kit, 2 skin, 3 hair cards, 4 cut-out)
    accent: vec4<f32>,  // w the kit's design
    third: vec4<f32>,   // w roughness
    shorts: vec4<f32>,  // w alpha cut (leaves, brows)
    lod: vec4<f32>,     // trees: drawn from x to y metres in bands z deep; w sway height
    column: vec4<f32>,  // trees: x, y the crown's axis from and to (model metres); w flags (1 crown, 2 shrub, 4 bibs)
    extra: vec4<f32>,   // x specular, y stubble, z metallic
    stubble: vec4<f32>, // stubble's colour
};

@group(1) @binding(0) var<uniform> mat: Mat;
@group(1) @binding(1) var tex0: texture_2d<f32>;
@group(1) @binding(2) var tex1: texture_2d<f32>;
@group(1) @binding(3) var mat_sampler: sampler;
// This frame's joints, then last frame's (64 on).
@group(2) @binding(0) var<uniform> joints: array<mat4x4<f32>, 128>;

fn flag(bit: u32) -> bool {
    return (u32(mat.column.w) & bit) != 0u;
}

fn leaf_hash(p: vec2<f32>) -> f32 {
    return fract(sin(dot(p, vec2<f32>(127.1, 311.7))) * 43758.5453);
}

fn skin_matrix(j: vec4<u32>, w: vec4<f32>) -> mat4x4<f32> {
    return joints[j.x] * w.x + joints[j.y] * w.y + joints[j.z] * w.z + joints[j.w] * w.w;
}

fn skin_matrix_before(j: vec4<u32>, w: vec4<f32>) -> mat4x4<f32> {
    let b = j + vec4<u32>(64u);
    return joints[b.x] * w.x + joints[b.y] * w.y + joints[b.z] * w.z + joints[b.w] * w.w;
}

// Interleaved gradient noise, shifting each frame so TAA blends cut-outs and crossovers.
fn ign(pixel: vec2<f32>, time: f32) -> f32 {
    let p = pixel + 5.588238 * (floor(time * 60.0) % 64.0);
    return fract(52.9829189 * fract(dot(p, vec2<f32>(0.06711056, 0.00583715))));
}
