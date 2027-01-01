// Zephyr World's own models, appended to common.wgsl and dressing_common.wgsl: generated trees (foliage.gdshader,
// bark.gdshader, tree_lod.gdshaderinc) and the riders' skinned bodies (kit.gdshader, skin.gdshader, hair.gdshader).

// `shade` with an ambient occlusion of the material's own on the sky's fill (Godot's AO).
fn shade_ao(in: VertexOut, front: bool, albedo: vec3<f32>, normal: vec3<f32>, roughness: f32, specular: f32, kind: u32, ao: f32) -> FragmentOut {
    var n = normalize(normal);
    if (!front) {
        n = -n;
    }
    let view = normalize(g.camera.xyz - in.world);
    let light = sunlight(albedo, n, view, in.world, roughness, specular, kind);
    let fill = g.ambient.rgb * mix(0.55, 1.0, n.y * 0.5 + 0.5) * screen_occlusion(in.before, kind) * ao * tunnel_sky;
    var out: FragmentOut;
    let mirror = sky_reflection(n, view, roughness, specular).rgb * tunnel_sky;
    out.color = vec4<f32>(haze(albedo * (light.diffuse + fill) + light.specular + mirror, in.world), 1.0);
    out.motion = motion(in);
    return out;
}

fn art_green(c: vec3<f32>) -> vec3<f32> {
    let l = luma(c);
    let muted = mix(vec3<f32>(l), c, 0.86);
    let lead = (c.g - max(c.r, c.b)) / max(c.g, 1e-4);
    let shifted = muted * mix(vec3<f32>(1.0), vec3<f32>(1.13, 0.96, 0.76), smoothstep(0.05, 0.4, lead));
    return shifted * (l / max(luma(shifted), 1e-5));
}

// ---- Trees ----

struct TreeOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) world: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) color: vec4<f32>,
    @location(4) now: vec4<f32>,
    @location(5) before: vec4<f32>,
    @location(6) lod: vec2<f32>,
    @location(7) variety: vec3<f32>,
};

fn as_vertex_out(t: TreeOut) -> VertexOut {
    var v: VertexOut;
    v.clip = t.clip;
    v.world = t.world;
    v.normal = t.normal;
    v.uv = t.uv;
    v.color = t.color;
    v.now = t.now;
    v.before = t.before;
    return v;
}

fn lod_edge(at: f32, d: f32) -> f32 {
    return clamp((at + mat.lod.z - d) / mat.lod.z, 0.0, 1.0);
}

// The dither range a tree at `origin` is drawn over: x the lowest dither value shown, y the highest.
fn lod_range(origin: vec3<f32>) -> vec2<f32> {
    let d = distance(origin, g.camera.xyz);
    return vec2<f32>(select(0.0, lod_edge(mat.lod.x, d), mat.lod.x > 0.0), select(1.0, lod_edge(mat.lod.y, d), mat.lod.y > 0.0));
}

fn tree_variety(origin: vec3<f32>) -> vec3<f32> {
    let h = fract(sin(vec2<f32>(dot(origin.xz, vec2<f32>(12.9898, 78.233)), dot(origin.xz, vec2<f32>(39.3468, 11.135)))) * 43758.5453);
    return mix(vec3<f32>(0.86, 1.0, 0.86), vec3<f32>(1.14, 1.04, 0.78), h.x) * (0.82 + 0.3 * h.y);
}

@vertex
fn vs_tree(v: VertexIn) -> TreeOut {
    let model = mat4x4<f32>(v.m0, v.m1, v.m2, v.m3);
    let origin = v.m3.xyz;
    let leaf = mat.shorts.w > 0.0;
    let crown = flag(1u);
    var p = v.position;
    var n = v.normal;
    if (leaf) {
        // Swaying with the wind, each tree at its own phase and pace.
        let world0 = (model * vec4<f32>(p, 1.0)).xyz;
        let time = g.sun_color.w;
        let h = clamp(p.y / mat.lod.w, 0.0, 1.0);
        let gust = 0.6 + 0.4 * sin(time * 0.7 + world0.x * 0.05 + world0.z * 0.03);
        let reach = select(h * h, h * (0.2 + 0.8 * v.color.b * v.color.b), crown);
        let seed = leaf_hash(origin.xz);
        let pace = 0.8 + 0.4 * seed;
        let phase = seed * 6.2832;
        let bend = (vec2<f32>(sin(time * 1.9 * pace + phase + world0.x * 0.4 + world0.z * 0.3), cos(time * 1.6 * pace + phase * 1.7 + world0.z * 0.35))
            + g.wind.xy * 0.6) * gust * 0.06 * reach * g.wind.z;
        var offset = vec3<f32>(bend.x, 0.0, bend.y);
        if (crown) {
            offset += vec3<f32>(0.6, 0.35, 0.6) * sin(time * 7.0 * pace + v.color.g * 40.0 + phase * 13.0) * 0.025 * v.color.b * g.wind.z;
        }
        let basis = mat3x3<f32>(v.m0.xyz, v.m1.xyz, v.m2.xyz);
        p += transpose(basis) * offset / max(dot(v.m0.xyz, v.m0.xyz), 1e-6);
        // The crown's axis (a point for a round crown, a poplar's spindle) rounds it off; the cards' own normals, out
        // from their clump, keep its clumps reading as lit masses with shade between.
        let axis = vec3<f32>(0.0, clamp(p.y, mat.column.x, mat.column.y), 0.0);
        let out_n = select(vec3<f32>(0.0, 1.0, 0.0), normalize((p - axis) * vec3<f32>(1.0, 0.8, 1.0)), crown);
        n = normalize(mix(n, out_n, select(0.6, 0.4, crown)));
    }
    let world = model * vec4<f32>(p, 1.0);
    var out: TreeOut;
    out.clip = g.view_proj * world;
    out.world = world.xyz;
    out.normal = normalize((model * vec4<f32>(n, 0.0)).xyz);
    out.uv = v.uv;
    out.color = v.color;
    out.now = g.clip_from_world * world;
    out.before = g.prev_clip_from_world * world;
    out.lod = lod_range(origin);
    out.variety = select(vec3<f32>(1.0), tree_variety(origin), crown);
    // A tree past this level's distances collapses rather than running its fragments.
    if (out.lod.x >= out.lod.y) {
        out.clip = vec4<f32>(2.0, 2.0, 2.0, 1.0);
    }
    return out;
}

// Dithered out of the drone's line to you, on a pattern of its own so it doesn't pair with the LOD crossfade's.
fn sighted_out(in: TreeOut) -> bool {
    return sighted(in.clip.xy, in.world);
}

@fragment
fn fs_leaves(in: TreeOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let eye_to = in.world - g.camera.xyz;
    let dist = length(eye_to);
    let crown = flag(1u);
    let shrub = flag(2u);
    let near_leaf = select(0.0, 1.0 - smoothstep(4.0, 16.0, dist), crown);
    // Sampled a mip or two soft: the leaves merge into clusters with clean edges, sharpening up close.
    let c = textureSampleBias(tex0, mat_sampler, in.uv, select(0.75, mix(2.0, 0.6, near_leaf), crown));
    var a = textureSampleBias(tex0, mat_sampler, in.uv, 0.75).a;
    let fn_ = cross(dpdx(in.world), dpdy(in.world)); let facing = abs(dot(fn_ * inverseSqrt(max(dot(fn_, fn_), 1e-20)), eye_to / max(dist, 1e-3)));
    let t = ign(in.clip.xy, g.sun_color.w);
    if (t < in.lod.x || t >= in.lod.y || t > smoothstep(0.8, 2.4, dist) || sighted_out(in)) {
        discard;
    }
    // Cards seen edge-on smear into streaks: they thin away.
    let edge_on = select(1.0, smoothstep(0.1, 0.4, facing), crown);
    // A fragment that can't reach the cut-off even where the leaf pattern thickens it most is dropped before it.
    if (a * edge_on * (1.0 + 0.45 * near_leaf) < mat.shorts.w) {
        discard;
    }
    var leafy = 0.5;
    if (near_leaf > 0.0) {
        // Each cell's leaf sits in its middle half, so the nearest is always among the four cells round the point
        // and four lookups do what nine would.
        let q = in.uv * vec2<f32>(55.0, 27.5) - 0.5;
        let cell = floor(q);
        let f = fract(q);
        var d = 1.0;
        for (var j = 0; j <= 1; j++) {
            for (var i = 0; i <= 1; i++) {
                let o = vec2<f32>(f32(i), f32(j));
                let r = o + 0.25 + 0.5 * vec2<f32>(leaf_hash(cell + o), leaf_hash(cell + o + 7.3)) - f;
                d = min(d, dot(r, r));
            }
        }
        leafy = 1.0 - smoothstep(0.12, 0.42, d);
        a = mix(a, a * (0.55 + 0.9 * leafy), near_leaf);
    }
    let depth = select(1.0, in.color.r, crown);
    var shade = select(vec3<f32>(1.0), in.variety * (0.86 + 0.28 * in.color.g) * mix(select(0.62, 0.8, shrub), 1.0, depth), crown);
    shade *= mix(1.0, 0.86 + 0.24 * leafy, near_leaf);
    let l = clamp(luma(c.rgb) * 3.0, 0.0, 1.5);
    let tint = mat.base.rgb;
    var base = mix(art_green(tint * mat.accent.rgb), c.rgb * tint * 1.6, step(c.g + 0.05, max(c.r, c.b)) * select(0.8, 0.0, shrub));
    base *= select(vec3<f32>(1.0), vec3<f32>(0.98, 0.92, 0.7), shrub);
    let albedo = base * mix(1.0, l, 0.5) * shade;
    let ao = mix(select(0.35, 0.75, shrub), 1.0, depth);
    a *= edge_on;
    if (a < mat.shorts.w) {
        discard;
    }
    return shade_ao(as_vertex_out(in), front, albedo, in.normal, 0.75, select(0.12, 0.04, shrub), 2u, ao);
}

@fragment
fn fs_bark(in: TreeOut, @builtin(front_facing) front: bool) -> FragmentOut {
    let t = ign(in.clip.xy, g.sun_color.w);
    if (t < in.lod.x || t >= in.lod.y || sighted_out(in)) {
        discard;
    }
    // The bark photo's mean colour as soft noise (Stylized.soft), darker in the crown's shade.
    let soft = mix(0.86, 1.1, fbm(vec2<f32>(in.uv.x * 6.0, in.uv.y * 2.0)));
    var bark = mat.base.rgb;
    if (mat.accent.w > 0.5) {
        // Plated bark: grey-brown plates a hand across, the under-bark's colour only in the cracks between them.
        let q = in.uv * vec2<f32>(7.0, 4.0);
        let crack = min(abs(noise(q) - 0.5), abs(noise(q * 1.7 + 5.3) - 0.5));
        bark = mix(mat.accent.rgb, bark, smoothstep(0.02, 0.07, crack));
    }
    let albedo = bark * soft * in.color.r;
    return shade_ao(as_vertex_out(in), front, albedo, in.normal, 0.8, 0.5 * in.color.r, 0u, in.color.r);
}

// ---- Skinned bodies ----

struct SkinnedIn {
    @location(0) position: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) color: vec4<f32>,
    @location(8) joints: vec4<u32>,
    @location(9) weights: vec4<f32>,
};

@vertex
fn vs_skinned(v: SkinnedIn) -> VertexOut {
    let skin = skin_matrix(v.joints, v.weights);
    let world = skin * vec4<f32>(v.position, 1.0);
    var out: VertexOut;
    out.clip = g.view_proj * world;
    out.world = world.xyz;
    out.normal = normalize((skin * vec4<f32>(v.normal, 0.0)).xyz);
    out.uv = v.uv;
    // make_rider.py's data, raw: the kit's rest position, the skin's muscle grooves.
    out.color = v.color;
    out.now = g.clip_from_world * world;
    // Where this point of the body was last frame, so the resolve and last frame's AO follow pedalling legs.
    out.before = g.prev_clip_from_world * (skin_matrix_before(v.joints, v.weights) * vec4<f32>(v.position, 1.0));
    return out;
}

// 1 within `w` of a line at signed distance `d`, softened over a few millimetres.
fn band(d: f32, w: f32) -> f32 {
    let aa = max(fwidth(d), 0.002);
    return 1.0 - smoothstep(w - aa, w + aa, abs(d));
}

fn over(d: f32) -> f32 {
    let aa = max(fwidth(d), 0.002);
    return smoothstep(-aa, aa, d);
}

// kit.gdshader's designs, from where each point stands on the body at rest (sponsor prints left out).
fn kit(rest_color: vec3<f32>) -> vec3<f32> {
    let p = vec3<f32>((rest_color.r - 0.5) * 1.2, (rest_color.b - 0.5) * 0.8, rest_color.g * 2.0);
    let ax = abs(p.x);
    let front = select(-1.0, 1.0, p.y < 0.0);
    let base = mat.base.rgb;
    let accent = mat.accent.rgb;
    let third = mat.third.rgb;
    let design = i32(mat.accent.w);
    let sleeve = over(ax - 0.205);
    let side = over(ax - 0.135) * (1.0 - sleeve);
    let d1 = p.x * 0.85 * front + (p.z - 1.24);
    let d4 = p.z - 1.36 + ax * 0.9;
    let yoke_d = p.z - 1.39 + ax * 0.18;
    let hem = over(p.z - 0.995);
    let cuff = over(ax - 0.262) * sleeve;
    let b = array<f32, 9>(band(ax - 0.135, 0.004), band(d1, 0.055), band(d1 - 0.062, 0.006) + band(d1 + 0.062, 0.006),
        band(p.z - 1.26, 0.05), band(p.z - 1.325, 0.008), band(d4, 0.045), band(d4 + 0.07, 0.01), over(yoke_d), band(yoke_d, 0.006));
    if (flag(4u)) {
        return base;
    }
    var c = base;
    if (design == 0) {
        c = mix(c, accent, max(side, sleeve));
        c = mix(c, third, b[0]);
    } else if (design == 1) {
        c = mix(c, accent, b[1] * (1.0 - sleeve));
        c = mix(c, third, b[2] * (1.0 - sleeve));
    } else if (design == 2) {
        c = mix(c, accent, b[3] * (1.0 - sleeve));
        c = mix(c, third, b[4] * (1.0 - sleeve));
        c = mix(c, third, sleeve);
    } else if (design == 3) {
        let gz = smoothstep(1.02, 1.46, p.z);
        let q = vec2<f32>(p.x, p.z) * 70.0;
        let cell = fract(q) - 0.5;
        let r = gz * 0.62;
        // Edges a pixel wide, and dots a few pixels across fade to their mean cover, or they alias and crawl.
        let aa = max(length(fwidth(q)), 0.02);
        let sharp = 1.0 - smoothstep(r - aa, r + aa, length(cell));
        let dots = mix(sharp, min(3.14159 * r * r, 1.0), smoothstep(0.2, 0.5, aa));
        c = mix(c, accent, max(dots, step(0.97, gz)));
    } else if (design == 4) {
        c = mix(c, accent, b[5] * (1.0 - sleeve));
        c = mix(c, third, b[6] * (1.0 - sleeve));
    } else if (design == 5) {
        c = mix(c, accent, max(b[7], sleeve));
        c = mix(c, third, b[8] * (1.0 - sleeve));
    } else if (design == 6) {
        // Hoops: three accent bands round chest and back, each between third-colour pinstripes.
        let torso = 1.0 - sleeve;
        for (var k = 0; k < 3; k++) {
            let z = p.z - (1.12 + 0.12 * f32(k));
            c = mix(c, accent, band(z, 0.032) * torso);
            c = mix(c, third, (band(z - 0.047, 0.005) + band(z + 0.047, 0.005)) * torso);
        }
    } else {
        // Split: one side base, the other accent, the sleeves following their side, a thin seam down the middle.
        c = mix(c, accent, over(p.x));
        c = mix(c, third, band(p.x, 0.006) * (1.0 - sleeve));
    }
    c = mix(c, mat.shorts.rgb, 1.0 - hem);
    c = mix(c, select(third, accent, design == 2), cuff);
    return c;
}

@fragment
fn fs_body(in: VertexOut, @builtin(front_facing) front: bool) -> FragmentOut {
    riders_cast = true;
    let mode = u32(mat.base.w);
    let t0 = textureSample(tex0, mat_sampler, in.uv);
    let t1 = textureSample(tex1, mat_sampler, in.uv);
    let kit_colour = kit(in.color.rgb);
    var albedo = mat.base.rgb;
    var roughness = mat.third.w;
    var specular = mat.extra.x;
    var ao = 1.0;
    if (mode == 1u) {
        albedo = kit_colour;
    } else if (mode == 2u) {
        // The photographed skin tinted to the rider's tone, paler where sleeves ride up, redder lips, stubble.
        var c = t0.rgb * mat.base.rgb;
        c = mix(c, min(c * vec3<f32>(1.45, 1.35, 1.3) + vec3<f32>(0.04, 0.025, 0.02), vec3<f32>(1.0)), t1.a * 0.6);
        c = mix(c, c * vec3<f32>(1.05, 0.62, 0.6), t1.r * 0.6);
        // Stubble's dots average to their mean once a pixel spans one, or they sparkle as the head moves.
        let stubble_uv = in.uv * 2600.0;
        let dots = mix(step(0.55, hash(floor(stubble_uv))), 0.45, smoothstep(0.4, 1.0, length(fwidth(stubble_uv))));
        c = mix(c, mat.stubble.rgb, t1.b * mat.extra.y * (0.35 + 0.4 * dots));
        let hollow = in.color.a;
        albedo = c * mix(0.8, 1.06, hollow);
        ao = mix(0.6, 1.0, smoothstep(0.1, 0.5, hollow));
        roughness = mix(mix(0.55, 0.36, t1.r), 0.62, t1.b * mat.extra.y);
    } else if (mode == 3u) {
        albedo = mat.base.rgb * mix(0.55, 1.6, t0.r);
        // Alpha hashed, as Godot draws the hair cards: TAA resolves the dither into soft strands.
        if (t0.a <= ign(in.clip.xy, g.sun_color.w)) {
            discard;
        }
    } else if (mode == 4u) {
        albedo = mat.base.rgb * t0.rgb;
        if (t0.a < mat.shorts.w) {
            discard;
        }
    }
    // Metal (the mirrored lenses) as a darker body under a strong sheen.
    let metal = mat.extra.z;
    albedo *= 1.0 - 0.7 * metal;
    specular = mix(specular, 1.0, metal);
    var out = shade_ao(in, front, albedo, in.normal, roughness, specular, 3u, ao);
    // Hair's dither needs the resolve's full history; the rest of the rider is marked for its tighter clamp.
    out.motion.w = select(rider_mark(in.world, out.motion.w), out.motion.w, mode == 3u);
    return out;
}
