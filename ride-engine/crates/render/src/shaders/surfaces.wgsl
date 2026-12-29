// Surface materials, one fragment entry point each, appended to common.wgsl. Each material's own file replaces its
// entry here as Zephyr World's shaders are ported (terrain.gdshader, road.gdshader, sea.gdshader, …).

@fragment
fn fs_plain(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    return shade(in, front, in.color.rgb, in.normal, 0.8, 0.3, 0u);
}

@fragment
fn fs_rider(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    return shade(in, front, in.color.rgb, in.normal, 0.7, 0.5, 3u);
}

@fragment
fn fs_foliage(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let p = in.world.xz + in.world.y;
    let albedo = in.color.rgb * (0.85 + 0.3 * noise(p * 1.7));
    return shade(in, front, albedo, in.normal, 0.9, 0.15, 2u);
}

@fragment
fn fs_glass(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    var out = shade(in, front, in.color.rgb, in.normal, 0.1, 1.0, 0u);
    let view = normalize(in.world - g.camera.xyz);
    let fresnel = pow(1.0 - abs(dot(view, normalize(in.normal))), 3.0);
    out.color = vec4<f32>(mix(out.color.rgb, haze(sky_color(reflect(view, normalize(in.normal))), in.world), 0.2 + 0.5 * fresnel), 1.0);
    return out;
}

// The land cover's regions at a point: dunes, marsh, heath and vineyard weights.
fn land_at(p: vec2<f32>) -> vec4<f32> {
    let uv = (vec2<f32>(p.x, -p.y) - land.xy) / land.zw;
    return textureSampleLevel(land_cover, linear_clamp, uv, 0.0);
}

@fragment
fn fs_terrain(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let p = in.world.xz;
    let height = in.world.y - g.camera.w;
    let drift = fbm(p * 0.004) * 0.6 + fbm(p * 0.021 + 3.0) * 0.4;
    var c = mix(vec3<f32>(0.4, 0.55, 0.17), vec3<f32>(0.5, 0.62, 0.21), smoothstep(0.35, 0.7, drift));
    c = mix(c, vec3<f32>(0.66, 0.68, 0.3), smoothstep(0.6, 0.82, fbm(p * 0.012 + 9.0)) * 0.55);
    let lc = land_at(p);
    c = mix(c, vec3<f32>(0.89, 0.82, 0.63), smoothstep(0.25, 0.65, lc.r));
    c = mix(c, vec3<f32>(0.56, 0.6, 0.28), smoothstep(0.25, 0.65, lc.g));
    c = mix(c, vec3<f32>(0.42, 0.37, 0.3), smoothstep(0.25, 0.65, lc.b));
    c = mix(c, vec3<f32>(0.66, 0.51, 0.35), smoothstep(0.3, 0.7, lc.a));
    let forest = floor(in.uv.x / 100.0) / 9.0;
    c = mix(c, vec3<f32>(0.2, 0.32, 0.12), forest * 0.85);
    let slope = 1.0 - normalize(in.normal).y;
    c = mix(c, vec3<f32>(0.6, 0.59, 0.55), smoothstep(0.36, 0.43, slope));
    let beach = smoothstep(4.0, 1.5, height) * smoothstep(0.25, 0.1, slope);
    c = mix(c, vec3<f32>(0.89, 0.82, 0.63), beach);
    let verge = 1.0 - smoothstep(8.0, 20.0, in.uv.x - 100.0 * floor(in.uv.x / 100.0));
    c = mix(c, vec3<f32>(0.36, 0.48, 0.16), verge);
    let wet = wet_ground(srgb_to_linear(c), 0.95, 1.0, p);
    return shade(in, front, wet.rgb, in.normal, wet.a, 0.3, 1u);
}

@fragment
fn fs_road(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let surface = floor((in.uv.x + 10.0) / 20.0);
    let x = in.uv.x - 20.0 * surface;
    let rp = vec2<f32>(x, in.uv.y);
    let rollers = noise(vec2<f32>(x * 0.6, in.uv.y * 0.05)) - 0.5;
    let stretch = noise(vec2<f32>(x * 0.08, in.uv.y * 0.018) + 11.0) - 0.5;
    var c = vec3<f32>(0.33, 0.32, 0.3) * (0.93 + rollers * 0.3 + stretch * 0.26 + (noise(rp * 0.7) - 0.5) * 0.14);
    let cls = i32(floor((surface + 0.5) / 8.0));
    let hw = select(select(select(select(select(1.9, 3.3, cls == 4), 2.9, cls == 3), 2.1, cls == 2), 3.0, cls == 1), 4.6, cls == 0);
    // Edge lines a hand inside the edge, a dashed centre line on the wider roads.
    let edge = 1.0 - smoothstep(0.06, 0.08, abs(abs(x) - (hw - 0.25)));
    let dash = step(0.5, fract(in.uv.y / 9.0)) * (1.0 - smoothstep(0.05, 0.07, abs(x))) * f32(cls == 0 || cls == 1 || cls == 4);
    c = mix(c, vec3<f32>(0.9, 0.89, 0.85), max(edge * f32(cls != 2 && cls != 5), dash) * keep(rp, 4.0));
    c = mix(c, vec3<f32>(0.36, 0.48, 0.16), smoothstep(hw + 0.1, hw + 0.6, abs(x)));
    let wet = wet_ground(srgb_to_linear(c), 0.82, 0.0, in.world.xz);
    return shade(in, front, wet.rgb, in.normal, wet.a, 0.3 + g.haze.z * 0.7, 1u);
}

@fragment
fn fs_water(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let view = normalize(in.world - g.camera.xyz);
    let t = g.sun_color.w;
    let ripple = vec2<f32>(noise(in.world.xz * 0.15 + t * 0.2), noise(in.world.xz * 0.15 - t * 0.17 + 9.0)) - 0.5;
    let n = normalize(vec3<f32>(ripple.x * 0.12, 1.0, ripple.y * 0.12));
    var out = shade(in, front, vec3<f32>(0.03, 0.12, 0.14), n, 0.05, 0.6, 0u);
    let fresnel = 0.04 + 0.96 * pow(1.0 - max(dot(-view, n), 0.0), 5.0);
    let reflected = sky_color(reflect(view, n));
    out.color = vec4<f32>(haze(mix(out.color.rgb, reflected, fresnel), in.world), 1.0);
    return out;
}
