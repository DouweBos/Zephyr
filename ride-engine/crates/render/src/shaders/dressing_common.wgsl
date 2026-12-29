// Shared by the dressing's surface and shadow shaders: a material's uniform and textures (group 1), a skinned body's
// joints (group 2), and the poplar column's shape from foliage.gdshader.

struct Mat {
    base: vec4<f32>,    // rgb colour, w mode (0 plain, 1 kit, 2 skin, 3 hair cards, 4 cut-out)
    accent: vec4<f32>,  // w the kit's design
    third: vec4<f32>,   // w roughness
    shorts: vec4<f32>,  // w alpha cut (leaves, brows)
    lod: vec4<f32>,     // trees: drawn from x to y metres in bands z deep; w sway height
    column: vec4<f32>,  // a poplar's column radius, from, to; w flags (1 crown, 2 shrub, 4 bibs)
    extra: vec4<f32>,   // x specular, y stubble, z metallic
    stubble: vec4<f32>, // stubble's colour
};

@group(1) @binding(0) var<uniform> mat: Mat;
@group(1) @binding(1) var tex0: texture_2d<f32>;
@group(1) @binding(2) var tex1: texture_2d<f32>;
@group(1) @binding(3) var mat_sampler: sampler;
@group(2) @binding(0) var<uniform> joints: array<mat4x4<f32>, 64>;

fn flag(bit: u32) -> bool {
    return (u32(mat.column.w) & bit) != 0u;
}

fn leaf_hash(p: vec2<f32>) -> f32 {
    return fract(sin(dot(p, vec2<f32>(127.1, 311.7))) * 43758.5453);
}

// The column's lobed radius at a height and angle: widest a quarter of the way up, to a point at the top.
fn column_radius(y: f32, a: f32) -> f32 {
    let c = mat.column;
    let t = clamp((y - c.y) / (c.z - c.y), 0.0, 1.0);
    let r = c.x * sqrt(smoothstep(0.0, 0.12, t)) * pow(max(1.0 - pow(t, 2.4), 0.0), 0.75);
    let lobe = sin(a * 3.0 + y * 0.62) * sin(a * -2.0 + y * 1.35 + 1.0);
    return r * (0.8 + 0.3 * lobe);
}

fn column_point(y: f32, a: f32) -> vec3<f32> {
    let r = column_radius(y, a);
    return vec3<f32>(cos(a) * r, y, sin(a) * r);
}

// A poplar's cards drawn in onto its lobed column, the deeper ones (colour r) a little inside it.
fn column_shape(p: vec3<f32>, depth: f32) -> vec3<f32> {
    if (mat.column.x <= 0.0) {
        return p;
    }
    let r = length(p.xz);
    let a = atan2(p.z, p.x);
    let base = column_radius(p.y, a);
    let xz = p.xz * mix(r, base * mix(0.62, 1.0, depth), 0.97) / max(r, 1e-3);
    return vec3<f32>(xz.x, p.y, xz.y);
}

fn skin_matrix(j: vec4<u32>, w: vec4<f32>) -> mat4x4<f32> {
    return joints[j.x] * w.x + joints[j.y] * w.y + joints[j.z] * w.z + joints[j.w] * w.w;
}

// Interleaved gradient noise, shifting each frame so TAA blends cut-outs and crossovers.
fn ign(pixel: vec2<f32>, time: f32) -> f32 {
    let p = pixel + 5.588238 * (floor(time * 60.0) % 64.0);
    return fract(52.9829189 * fract(dot(p, vec2<f32>(0.06711056, 0.00583715))));
}
