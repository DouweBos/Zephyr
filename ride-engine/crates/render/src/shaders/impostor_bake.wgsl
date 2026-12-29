// A tree photographed for its impostor (impostor.gd, impostor_bake.gdshaderinc), appended to common.wgsl,
// dressing_common.wgsl and dressing.wgsl: its colour and its surfaces' normals in the model's space, straight from the
// full model's leaves and bark under vs_tree, both premultiplied by coverage so the mips filter cleanly. The camera
// slot holds the tree's origin (no crossover) and the sun slot the direction it's seen from.

struct BakeOut {
    @location(0) colour: vec4<f32>,
    @location(1) normal: vec4<f32>,
};

fn baked(albedo: vec3<f32>, normal: vec3<f32>) -> BakeOut {
    var out: BakeOut;
    out.colour = vec4<f32>(albedo, 1.0);
    out.normal = vec4<f32>(normalize(normal) * 0.5 + 0.5, 1.0);
    return out;
}

@fragment
fn fs_bake_leaves(in: TreeOut) -> BakeOut {
    let crown = flag(1u);
    let shrub = flag(2u);
    let poplar = mat.column.x > 0.0;
    // Seen from far off, as the picture stands in for the tree there: no near leaf detail.
    let c = textureSampleBias(tex0, mat_sampler, in.uv, select(0.75, 2.0, crown));
    var a = textureSampleBias(tex0, mat_sampler, in.uv, 0.75).a;
    let facing = abs(dot(normalize(cross(dpdx(in.world), dpdy(in.world))), g.sun.xyz));
    let depth = select(1.0, in.color.r, crown);
    let shade = select(vec3<f32>(1.0), in.variety * (0.86 + 0.28 * in.color.g) * mix(select(0.62, 0.8, shrub), 1.0, depth), crown);
    let l = clamp(luma(c.rgb) * 3.0, 0.0, 1.5);
    let tint = mat.base.rgb;
    var base = mix(art_green(tint * mat.accent.rgb), c.rgb * tint * 1.6, step(c.g + 0.05, max(c.r, c.b)) * select(0.8, 0.0, shrub));
    base *= select(vec3<f32>(1.0), vec3<f32>(0.98, 0.92, 0.7), shrub);
    let albedo = base * mix(1.0, l, select(0.5, 0.15, poplar)) * shade * mix(0.72, 1.0, in.crease);
    if (crown) {
        a *= select(smoothstep(0.1, 0.4, facing), smoothstep(0.3, 0.6, facing), poplar);
    }
    if (a < mat.shorts.w) {
        discard;
    }
    return baked(albedo, in.normal);
}

@fragment
fn fs_bake_bark(in: TreeOut) -> BakeOut {
    let soft = mix(0.86, 1.1, fbm(vec2<f32>(in.uv.x * 6.0, in.uv.y * 2.0)));
    return baked(mat.base.rgb * soft * in.color.r, in.normal);
}
