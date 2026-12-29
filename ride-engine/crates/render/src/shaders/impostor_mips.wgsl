// An impostor picture's mips: a box filter over the premultiplied texels, colour and normals together.

@group(0) @binding(0) var src_colour: texture_2d<f32>;
@group(0) @binding(1) var src_normal: texture_2d<f32>;

struct Halved {
    @location(0) colour: vec4<f32>,
    @location(1) normal: vec4<f32>,
};

@vertex
fn vs_full(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> {
    let p = vec2<f32>(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4<f32>(p * 2.0 - 1.0, 0.0, 1.0);
}

@fragment
fn fs_halve(@builtin(position) p: vec4<f32>) -> Halved {
    let at = vec2<i32>(floor(p.xy)) * 2;
    var out: Halved;
    out.colour = vec4<f32>(0.0);
    out.normal = vec4<f32>(0.0);
    for (var k = 0; k < 4; k++) {
        let q = at + vec2<i32>(k & 1, k >> 1u);
        out.colour += textureLoad(src_colour, q, 0) * 0.25;
        out.normal += textureLoad(src_normal, q, 0) * 0.25;
    }
    return out;
}
