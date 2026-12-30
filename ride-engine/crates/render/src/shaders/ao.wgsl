// Ambient occlusion from the scene's depth alone, at half the render size: a few hemisphere samples rotated each
// frame, so the temporal resolve averages them out. The next frame's surfaces read it back through their motion.

struct Ao {
    clip_from_view: mat4x4<f32>,
    view_from_clip: mat4x4<f32>,
    // x radius in metres, y intensity, z power, w frame
    params: vec4<f32>,
    // xy depth size, zw ao size
    sizes: vec4<f32>,
};

@group(0) @binding(0) var<uniform> ao: Ao;
@group(0) @binding(1) var depth_tex: texture_2d<f32>; // depth, read as a float so WebGL2 can fetch it

struct Screen {
    @builtin(position) clip: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

@vertex
fn vs_screen(@builtin(vertex_index) i: u32) -> Screen {
    let uv = vec2<f32>(f32((i << 1u) & 2u), f32(i & 2u));
    var out: Screen;
    out.clip = vec4<f32>(uv * 2.0 - 1.0, 0.0, 1.0);
    out.uv = vec2<f32>(uv.x, 1.0 - uv.y);
    return out;
}

// A depth texel's view-space point, rebuilt at the texel's centre where its depth was drawn.
fn point(texel: vec2<i32>) -> vec3<f32> {
    let size = vec2<i32>(ao.sizes.xy);
    let t = clamp(texel, vec2<i32>(0), size - 1);
    let depth = textureLoad(depth_tex, t, 0).r;
    let uv = (vec2<f32>(t) + 0.5) / ao.sizes.xy;
    let clip = vec4<f32>(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, depth, 1.0);
    let v = ao.view_from_clip * clip;
    return v.xyz / v.w;
}

fn hash3(p: vec3<f32>) -> f32 {
    return fract(sin(dot(p, vec3<f32>(12.9898, 78.233, 37.719))) * 43758.5453);
}

@fragment
fn fs_ao(in: Screen) -> @location(0) vec4<f32> {
    // Each half-size pixel stands for the full-size texel at its top left.
    let texel = vec2<i32>(in.clip.xy) * 2;
    if (textureLoad(depth_tex, clamp(texel, vec2<i32>(0), vec2<i32>(ao.sizes.xy) - 1), 0).r <= 0.0) {
        return vec4<f32>(1.0);
    }
    let p = point(texel);
    let px = point(texel + vec2<i32>(1, 0));
    let nx = point(texel - vec2<i32>(1, 0));
    let py = point(texel + vec2<i32>(0, 1));
    let ny = point(texel - vec2<i32>(0, 1));
    // The smaller step on each axis, so silhouettes don't bend the normal.
    let dx = select(p - nx, px - p, abs(px.z - p.z) < abs(p.z - nx.z));
    let dy = select(p - ny, py - p, abs(py.z - p.z) < abs(p.z - ny.z));
    let n = normalize(cross(dy, dx));
    let radius = ao.params.x;
    let frame = ao.params.w;
    let spin = hash3(vec3<f32>(in.clip.xy, frame)) * 6.2831853;
    var occluded = 0.0;
    let count = 10;
    for (var i = 0; i < count; i++) {
        let fi = f32(i);
        // A spiral over the hemisphere, scaled toward the centre so near occluders weigh more.
        let a = spin + fi * 2.399963;
        let z = (fi + 0.5) / f32(count);
        let r = sqrt(1.0 - z * z);
        var dir = vec3<f32>(cos(a) * r, sin(a) * r, z);
        let t = select(vec3<f32>(1.0, 0.0, 0.0), vec3<f32>(0.0, 1.0, 0.0), abs(n.x) > 0.9);
        let b1 = normalize(cross(n, t));
        let b2 = cross(n, b1);
        dir = b1 * dir.x + b2 * dir.y + n * dir.z;
        let scale = mix(0.15, 1.0, (fi + 1.0) / f32(count));
        let s = p + dir * radius * scale;
        let c = ao.clip_from_view * vec4<f32>(s, 1.0);
        let suv = vec2<f32>(c.x / c.w * 0.5 + 0.5, 0.5 - c.y / c.w * 0.5);
        if (any(suv < vec2<f32>(0.0)) || any(suv > vec2<f32>(1.0))) {
            continue;
        }
        let v = point(vec2<i32>(suv * ao.sizes.xy)) - p;
        let d2 = dot(v, v);
        // Alchemy AO: only what rises above the surface's plane occludes, so flat ground never shades itself.
        let falloff = 1.0 - smoothstep(radius * radius * 0.5, radius * radius, d2);
        occluded += max(0.0, dot(v, n) + p.z * 0.002) / (d2 + 0.01) * falloff;
    }
    let visible = clamp(1.0 - occluded / f32(count) * ao.params.y * 0.4, 0.0, 1.0);
    return vec4<f32>(pow(visible, ao.params.z));
}
