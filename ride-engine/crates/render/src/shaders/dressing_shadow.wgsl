// The dressing's shadow casters: trees with their leaf cards cut out, and skinned bodies with their hair cards.

@group(0) @binding(0) var<uniform> light_from_world: mat4x4<f32>;

struct ShadowOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

@vertex
fn vs_tree_shadow(
    @location(0) position: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) color: vec4<f32>,
    @location(4) m0: vec4<f32>,
    @location(5) m1: vec4<f32>,
    @location(6) m2: vec4<f32>,
    @location(7) m3: vec4<f32>,
) -> ShadowOut {
    var out: ShadowOut;
    let p = column_shape(position, color.r);
    let model = mat4x4<f32>(m0, m1, m2, m3);
    out.clip = light_from_world * model * vec4<f32>(p, 1.0);
    // Cast from one plane through the crown's middle facing the sun, as Zephyr World's impostor cards cast a tree's
    // shadow: the ground's shadow keeps its shape, and the crown's sunward half stays lit rather than shading itself.
    out.clip.z = (light_from_world * model * vec4<f32>(0.0, mat.lod.w * 0.6, 0.0, 1.0)).z;
    out.uv = uv;
    return out;
}

@fragment
fn fs_tree_shadow(in: ShadowOut) {
    if (textureSampleLevel(tex0, mat_sampler, in.uv, 1.0).a < mat.shorts.w) {
        discard;
    }
}

@vertex
fn vs_body_shadow(
    @location(0) position: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(8) j: vec4<u32>,
    @location(9) w: vec4<f32>,
) -> ShadowOut {
    var out: ShadowOut;
    out.clip = light_from_world * skin_matrix(j, w) * vec4<f32>(position, 1.0);
    out.uv = uv;
    return out;
}

@fragment
fn fs_body_shadow(in: ShadowOut) {
    let mode = u32(mat.base.w);
    let a = textureSampleLevel(tex0, mat_sampler, in.uv, 0.0).a;
    if ((mode == 3u && a < 0.5) || (mode == 4u && a < mat.shorts.w)) {
        discard;
    }
}
