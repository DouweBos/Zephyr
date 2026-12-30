// Far trees' shadows from their impostor pictures: the front picture on one upright card turned to face the sun, cast
// from a plane through the crown's middle as the near and mid models cast theirs (dressing_shadow.wgsl).

@group(0) @binding(0) var<uniform> light_from_world: mat4x4<f32>;
@group(1) @binding(0) var picture: texture_2d<f32>;
@group(1) @binding(1) var picture_sampler: sampler;

/// The mid models' casting plane, at 0.6 of a tree's sway height (12 model units).
const CROWN_MIDDLE: f32 = 7.2;

struct ShadowOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

@vertex
fn vs_impostor_shadow(
    @location(0) position: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(4) m0: vec4<f32>,
    @location(5) m1: vec4<f32>,
    @location(6) m2: vec4<f32>,
    @location(7) m3: vec4<f32>,
) -> ShadowOut {
    let model = mat4x4<f32>(m0, m1, m2, m3);
    // Depth grows away from the sun, so its gradient points from it; turned into the tree's own space.
    let from_sun = vec3<f32>(light_from_world[0].z, light_from_world[1].z, light_from_world[2].z);
    let local = transpose(mat3x3<f32>(m0.xyz, m1.xyz, m2.xyz)) * from_sun;
    let flat = vec2<f32>(-local.z, local.x);
    let across = select(vec2<f32>(1.0, 0.0), normalize(flat), dot(flat, flat) > 1e-8);
    // The front picture's card spans x through the trunk; swung about it to face the sun.
    let p = vec3<f32>(across.x * position.x, position.y, across.y * position.x);
    var out: ShadowOut;
    out.clip = light_from_world * model * vec4<f32>(p, 1.0);
    out.clip.z = (light_from_world * model * vec4<f32>(0.0, CROWN_MIDDLE, 0.0, 1.0)).z;
    out.uv = uv;
    return out;
}

@fragment
fn fs_impostor_shadow(in: ShadowOut) {
    if (textureSampleLevel(picture, picture_sampler, in.uv, 1.0).a < 0.5) {
        discard;
    }
}
