// Far trees as two crossed cards carrying pictures of the tree (impostor.gdshader with tree_lod.gdshaderinc), appended
// to common.wgsl: the tree's colour and its normals, so the cards are lit by the hour as the full model is, cut out by
// their coverage, crossing over from the near models in a dithered band and thinning away edge-on.

@group(1) @binding(0) var picture: texture_2d<f32>;
@group(1) @binding(1) var normals: texture_2d<f32>;

const IMPOSTOR_FROM: f32 = 60.0;
const IMPOSTOR_BAND: f32 = 12.0;

struct ImpostorOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) world: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) color: vec4<f32>,
    @location(4) now: vec4<f32>,
    @location(5) before: vec4<f32>,
    @location(6) @interpolate(flat) lod: f32,
    @location(7) @interpolate(flat) variety: vec3<f32>,
    @location(8) @interpolate(flat) m0: vec3<f32>,
    @location(9) @interpolate(flat) m1: vec3<f32>,
    @location(10) @interpolate(flat) m2: vec3<f32>,
};

// dressing.wgsl's tree_variety, so a tree keeps its colour as it crosses over.
fn impostor_variety(origin: vec3<f32>) -> vec3<f32> {
    let h = fract(sin(vec2<f32>(dot(origin.xz, vec2<f32>(12.9898, 78.233)), dot(origin.xz, vec2<f32>(39.3468, 11.135)))) * 43758.5453);
    return mix(vec3<f32>(0.86, 1.0, 0.86), vec3<f32>(1.14, 1.04, 0.78), h.x) * (0.82 + 0.3 * h.y);
}

// tree_lod.gdshaderinc's dither: the same for every form so the bands never overlap, shifting each frame for TAA.
fn impostor_dither(pixel: vec2<f32>, time: f32) -> f32 {
    let p = pixel + 5.588238 * (floor(time * 60.0) % 64.0);
    return fract(52.9829189 * fract(dot(p, vec2<f32>(0.06711056, 0.00583715))));
}

fn impostor_vertex(v: VertexIn, begin: f32) -> ImpostorOut {
    let model = mat4x4<f32>(v.m0, v.m1, v.m2, v.m3);
    let origin = v.m3.xyz;
    let world = model * vec4<f32>(v.position, 1.0);
    var out: ImpostorOut;
    out.clip = g.view_proj * world;
    out.world = world.xyz;
    out.normal = normalize((model * vec4<f32>(v.normal, 0.0)).xyz);
    out.uv = v.uv;
    out.color = v.color;
    out.now = g.clip_from_world * world;
    out.before = g.prev_clip_from_world * world;
    let d = distance(origin, g.camera.xyz);
    out.lod = clamp((IMPOSTOR_FROM + IMPOSTOR_BAND - d) / IMPOSTOR_BAND, 0.0, 1.0);
    out.variety = impostor_variety(origin);
    out.m0 = v.m0.xyz;
    out.m1 = v.m1.xyz;
    out.m2 = v.m2.xyz;
    // Within the near models' reach, or the horizon's woods inside the ground cover's: collapsed.
    if (out.lod >= 1.0 || d < begin) {
        out.clip = vec4<f32>(2.0, 2.0, 2.0, 1.0);
    }
    return out;
}

@vertex
fn vs_impostor(v: VertexIn) -> ImpostorOut {
    return impostor_vertex(v, 0.0);
}

// horizon.gd's level 1 woods, hidden within the ground cover's tree radius so the two never double up.
@vertex
fn vs_horizon(v: VertexIn) -> ImpostorOut {
    return impostor_vertex(v, 760.0);
}

@fragment
fn fs_impostor(in: ImpostorOut, @builtin(front_facing) front: bool) -> FragmentOut {
    if (impostor_dither(in.clip.xy, g.sun_color.w) < in.lod) {
        discard;
    }
    // Both pictures are premultiplied by coverage, so their mips carry no dark fringe.
    let c = textureSample(picture, linear_clamp, in.uv);
    let to_eye = g.camera.xyz - in.world;
    // Each card thins away edge-on, so the crossed one doesn't show as a seam down the crown.
    let facing = abs(dot(normalize(cross(dpdx(in.world), dpdy(in.world))), normalize(to_eye)));
    let a = c.a * smoothstep(0.12, 0.4, facing);
    let n_tex = textureSample(normals, linear_clamp, in.uv);
    if (a < 0.5) {
        discard;
    }
    let albedo = c.rgb / max(c.a, 1e-3) * in.variety;
    // Normals were pictured in the tree's own space; the instance turns and scales it.
    let local_n = n_tex.xyz / max(n_tex.a, 1e-3) * 2.0 - 1.0;
    var n = normalize(mat3x3<f32>(in.m0, in.m1, in.m2) * local_n);
    // From behind, the picture shows the tree's far side mirrored: its normals mirrored through the card likewise.
    if (!front) {
        let card = normalize(in.normal);
        n = n - 2.0 * dot(n, card) * card;
    }
    // The crown shades its own inside and underside, which a flat card can't: darker toward the foot.
    let ao = mix(0.3, 0.85, smoothstep(1.0, 0.2, in.color.r));
    var base: VertexOut;
    base.clip = in.clip;
    base.world = in.world;
    base.normal = n;
    base.uv = in.uv;
    base.color = in.color;
    base.now = in.now;
    base.before = in.before;
    let view = normalize(to_eye);
    let light = sunlight(albedo, n, view, in.world, 0.75, 0.12, 2u);
    let fill = g.ambient.rgb * mix(0.55, 1.0, n.y * 0.5 + 0.5) * occlusion(in.before) * ao * tunnel_sky;
    var out: FragmentOut;
    out.color = vec4<f32>(haze(albedo * (light.diffuse + fill) + light.specular, in.world), 1.0);
    out.motion = motion(base);
    return out;
}
