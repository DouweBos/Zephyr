//! rider_body.gd: a rider's body is one of the MakeHuman racers, skinned and posed each frame. It wears a kit in the
//! app's colours over the photographed skin nearest its tone, with its own helmet and glasses, and the app's sculpted
//! parts it replaces are left out (world_view.gd's `_add_rider`).

use std::collections::HashMap;

use bytemuck::{Pod, Zeroable};
use glam::Mat4;
use wgpu::util::DeviceExt;

use super::material::{self, Layouts, MaterialGpu, Mode, Params, BIBS, MAX_JOINTS};
use super::pose::RiderPose;
use super::skeleton::Skeleton;
use super::Textures;

const COVERS: [&str; 13] =
    ["jersey", "accent", "gripper", "bibs", "skin", "hair", "glove", "sock", "shoe", "sole", "helmet", "vent", "strap"];
const JERSEY: u8 = 0;
const ACCENT: u8 = 1;
const BIBS_COVER: u8 = 3;
const SKIN: u8 = 4;
const HAIR: u8 = 5;
const GRIPPER: u8 = 2;
const GLOVE_COVER: u8 = 6;
const SOCK: u8 = 7;
/// The app's RiderAvatar.Finish raw values the dressing reads.
const PLAIN: u8 = 0;
const PAINT: u8 = 5;
const LENS: u8 = 7;
const HAIR_COLOURS: [[f32; 3]; 7] = [
    [0.13, 0.08, 0.05], [0.42, 0.3, 0.17], [0.3, 0.12, 0.06], [0.035, 0.03, 0.028], [0.22, 0.15, 0.09], [0.5, 0.42, 0.3],
    [0.07, 0.05, 0.04],
];
const MIRRORS: [[f32; 3]; 5] = [[0.15, 0.45, 0.95], [1.0, 0.45, 0.1], [0.95, 0.8, 0.2], [0.55, 0.35, 0.9], [0.9, 0.2, 0.25]];
const DESIGNS: usize = 6;
/// The hair cards every body carries, in `RiderLook.HairStyle`'s order (make_rider.py's HAIR_STYLES): crew cut, swept
/// crop, tousled crop, bob, ponytail.
const HAIR_STYLES: [&str; 5] = ["short02", "short04", "short01", "bob01", "ponytail01"];

/// The one hair style a rider wears of the five on their body: their look's, else a crop for a man and a ponytail or
/// bob for a woman, by their place.
fn hair_style(look: Option<&Look>, female: bool, index: usize) -> &'static str {
    let style = match look.and_then(|l| l.hair_style) {
        Some(s) => s as usize,
        None if female => [4, 3][index % 2],
        None => [0, 1, 2][index % 3],
    };
    HAIR_STYLES[style % HAIR_STYLES.len()]
}
/// The app's skin tones (Theme.World.skins), for riders sent without a kit.
const SKIN_TONES: [[f32; 3]; 3] = [[0.839, 0.635, 0.494], [0.725, 0.51, 0.373], [0.478, 0.314, 0.22]];
const GLOVE: [f32; 3] = [0.11, 0.118, 0.133];
const WHITE: [f32; 3] = [0.957, 0.957, 0.945];

/// The kit's colours by cover, the app's defaults (`RiderAvatar.surfaces`) filling what a rider sent without its
/// parts (the web's bunch) leaves out: a skin tone by index, white socks and grippers, dark gloves.
fn kit_with_defaults(kit: &HashMap<u8, zwl::Surface>, index: usize) -> HashMap<u8, zwl::Surface> {
    let mut kit = kit.clone();
    let plain = |color: [f32; 3], roughness: f32| zwl::Surface {
        color,
        roughness,
        metallic: 0.0,
        clearcoat: 0.0,
        sheen: false,
        finish: PLAIN,
        cover: None,
        mesh: zwl::Mesh { positions: Vec::new(), normals: Vec::new(), uvs: Vec::new(), indices: Vec::new() },
    };
    kit.entry(SKIN).or_insert_with(|| plain(SKIN_TONES[index % SKIN_TONES.len()], 0.55));
    kit.entry(GRIPPER).or_insert_with(|| plain(WHITE, 0.45));
    kit.entry(GLOVE_COVER).or_insert_with(|| plain(GLOVE, 0.6));
    kit.entry(SOCK).or_insert_with(|| plain(WHITE, 0.85));
    kit
}

/// The rider's Garage look (the app's WorldLink.look), sent before their rider.
#[derive(Clone, Debug)]
pub struct Look {
    pub design: u8,
    pub sponsor: u8,
    pub helmet: [f32; 3],
    pub lens: [f32; 3],
    pub hair: [f32; 3],
    pub fade: [f32; 3],
    pub rims: u32,
    pub tan_walls: bool,
    /// `RiderLook.HairStyle`'s raw value (crew cut, swept, tousled, bob, ponytail); None from older recordings.
    pub hair_style: Option<u8>,
    /// The frame ridden (0 Allround, 1 Ascent, 2 Gale); 0 from older recordings.
    pub frame_model: u8,
}

impl Look {
    /// Decodes a look message's payload, with its rider's index.
    pub fn decode(p: &[u8]) -> Option<(u8, Look)> {
        let mut c = zwl::Cursor::new(p);
        let index = c.u8().ok()?;
        let (design, sponsor) = (c.u8().ok()?, c.u8().ok()?);
        let (helmet, lens, hair, fade) = (c.vec3().ok()?, c.vec3().ok()?, c.vec3().ok()?, c.vec3().ok()?);
        let rims = c.u8().ok()? as u32;
        let tan_walls = c.u8().ok()? == 1;
        let hair_style = c.u8().ok();
        let frame_model = c.u8().unwrap_or(0);
        Some((index, Look { design, sponsor, helmet, lens, hair, fade, rims, tan_walls, hair_style, frame_model }))
    }
}

/// What the dressing takes from the app's parts it leaves out: the kit's colours by cover, the bike's paint, bottle and shoes.
pub struct Paints {
    pub kit: HashMap<u8, zwl::Surface>,
    pub paint: [f32; 3],
    pub bottle: [f32; 3],
    pub shoe: [f32; 3],
}

/// Whether the app's part `s` on piece `k` stays, given a dressed body and (`bike`) the generated bike; what it
/// leaves out lands in `paints`.
pub fn keeps(k: usize, s: &zwl::Surface, bike: bool, paints: &mut Paints) -> bool {
    match s.cover {
        Some(c) if c <= 7 => {
            paints.kit.insert(c, s.clone());
            false
        }
        Some(c) if bike && [8, 9, 12].contains(&c) => {
            if c == 8 {
                paints.shoe = s.color;
            }
            false
        }
        Some(c) if k == 0 && (10..=12).contains(&c) => false,
        _ if k == 0 && s.finish == LENS => false,
        None if bike && k == 0 => {
            if s.finish == PAINT {
                paints.paint = s.color;
            } else if s.finish == PLAIN {
                paints.bottle = s.color;
            }
            false
        }
        _ => !(bike && (1..=3).contains(&k)) && !s.mesh.is_empty(),
    }
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
pub struct SkinnedVertex {
    pub position: [f32; 3],
    pub normal: [f32; 3],
    pub uv: [f32; 2],
    pub color: [u16; 4],
    pub joints: [u16; 4],
    pub weights: [f32; 4],
}

impl SkinnedVertex {
    pub const ATTRIBUTES: [wgpu::VertexAttribute; 6] = wgpu::vertex_attr_array![
        0 => Float32x3, 1 => Float32x3, 2 => Float32x2, 3 => Unorm16x4, 8 => Uint16x4, 9 => Float32x4
    ];

    pub fn layout() -> wgpu::VertexBufferLayout<'static> {
        wgpu::VertexBufferLayout {
            array_stride: size_of::<SkinnedVertex>() as u64,
            step_mode: wgpu::VertexStepMode::Vertex,
            attributes: &Self::ATTRIBUTES,
        }
    }
}

/// A stretch of a build's index buffer: a part whole, or one of its coarser levels, drawn from `from` metres.
#[derive(Clone, Copy)]
pub struct Stretch {
    pub first: u32,
    pub count: u32,
    pub from: f32,
    pub error: f32,
}

/// A build's parts' indices, whole then each coarser level, end to end in one buffer (numbered into a rider's one
/// vertex buffer), so a body binds its buffers once rather than per part.
pub struct BodyIndices {
    pub buffer: wgpu::Buffer,
    /// Each part's whole stretch and its levels.
    pub parts: Vec<(Stretch, Vec<Stretch>)>,
}

pub struct BodyPart {
    pub whole: Stretch,
    pub lods: Vec<Stretch>,
    pub material: MaterialGpu,
    /// Hair and brows, cut out by their texture, cast alone; the rest cast in the rider's `ShadowBody`.
    pub cutout: bool,
}

impl BodyPart {
    /// The indices to draw at `distance` metres (as `lod::pick`): a crowd of riders far down the road costs little.
    pub fn level(&self, distance: f32, texel: f32) -> std::ops::Range<u32> {
        let s = self.lods.iter().rev().find(|l| distance >= l.from || l.error <= texel * 0.5).unwrap_or(&self.whole);
        s.first..s.first + s.count
    }
}

/// Metres a body part's shadow caster may stray from it: a fifth of the finest texel the bodies cast into.
const SHADOW_ERROR: f32 = 0.005;

/// A build's opaque parts at their shadow levels in one mesh, so a rider casts in one draw rather than a dozen.
pub struct ShadowBody {
    pub vertices: wgpu::Buffer,
    pub indices: wgpu::Buffer,
    pub count: u32,
}

impl ShadowBody {
    /// `parts`' vertices and shadow indices, only the vertices those use, renumbered.
    fn new(device: &wgpu::Device, parts: &[(&[SkinnedVertex], &[u32])]) -> Option<ShadowBody> {
        let (mut vertices, mut indices) = (Vec::new(), Vec::new());
        for (v, i) in parts {
            let mut remap = vec![u32::MAX; v.len()];
            for &k in i.iter() {
                if remap[k as usize] == u32::MAX {
                    remap[k as usize] = vertices.len() as u32;
                    vertices.push(v[k as usize]);
                }
                indices.push(remap[k as usize]);
            }
        }
        if indices.is_empty() {
            return None;
        }
        let buffer = |contents: &[u8], usage| device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("body shadow"), contents, usage });
        Some(ShadowBody {
            vertices: buffer(bytemuck::cast_slice(&vertices), wgpu::BufferUsages::VERTEX),
            indices: buffer(bytemuck::cast_slice(&indices), wgpu::BufferUsages::INDEX),
            count: indices.len() as u32,
        })
    }
}

pub struct DressedRider {
    skeleton: Skeleton,
    pose: RiderPose,
    pub parts: Vec<BodyPart>,
    /// Every part's vertices, and its build's `BodyIndices` buffer.
    pub vertices: wgpu::Buffer,
    pub indices: wgpu::Buffer,
    /// The opaque parts' one shadow caster, drawn with the first opaque part's material (which cuts nothing out).
    pub shadow: Option<(std::sync::Arc<ShadowBody>, usize)>,
    joints: wgpu::Buffer,
    /// Last frame's joints, drawn beside this frame's so the body's motion vectors carry its own movement.
    before: Option<[[[f32; 4]; 4]; MAX_JOINTS]>,
    pub joints_group: wgpu::BindGroup,
    /// Roughly where the body is this frame, for culling.
    pub centre: glam::Vec3,
}

fn lum(c: [f32; 3]) -> f32 {
    0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
}

fn near(a: [f32; 3], b: [f32; 3]) -> bool {
    glam::Vec3::from(a).distance(glam::Vec3::from(b)) < 0.35
}

fn scaled(c: [f32; 3], k: f32) -> [f32; 3] {
    c.map(|v| v * k)
}

fn lin4(c: [f32; 3], w: f32) -> [f32; 4] {
    let l = material::linear(c);
    [l[0], l[1], l[2], w]
}

const PHOTO_SIDE: u32 = 1024;
const BROWS_SIDE: u32 = 512;

fn skin_photo(name: &str) -> String {
    format!("generated/rider/skin_{name}.jpg")
}

fn face(build: usize) -> String {
    format!("generated/rider/face_{build}.png")
}

/// The pictures `dress` decodes for any rider (skins, faces, hair, brows), with the size it decodes each at.
pub fn textures(library: &assets::Library) -> Vec<(String, u32)> {
    let Some(bodies) = Bodies::load(library) else { return vec![] };
    let skins = bodies.skins.iter().map(|(name, _, _)| (skin_photo(name), PHOTO_SIDE));
    let faces = (0..bodies.builds.len()).map(|b| (face(b), PHOTO_SIDE));
    let strands = assets::FILES.iter().filter_map(|f| {
        let name = f.strip_prefix("generated/rider/")?;
        let side = if name.starts_with("brows_") { BROWS_SIDE } else { name.starts_with("hair_").then_some(PHOTO_SIDE)? };
        Some((f.to_string(), side))
    });
    skins.chain(faces).chain(strands).collect()
}

pub struct Bodies {
    /// bodies.json: each build's sex and the frame size it was baked on.
    pub builds: Vec<(bool, f32)>,
    /// skins.json: each photographed skin's mean colour and sex.
    pub skins: Vec<(String, [f32; 3], bool)>,
}

impl Bodies {
    pub fn load(library: &assets::Library) -> Option<Bodies> {
        let builds = library.json("generated/rider/bodies.json")?;
        let builds = builds
            .as_array()?
            .iter()
            .map(|b| (b["female"].as_bool().unwrap_or(false), b["size"].as_f64().unwrap_or(1.0) as f32))
            .collect();
        let skins = library.json("generated/rider/skins.json")?;
        let skins = skins
            .as_object()?
            .iter()
            .map(|(name, s)| {
                let m = &s["mean"];
                let mean = [0, 1, 2].map(|i| m[i].as_f64().unwrap_or(0.5) as f32);
                (name.clone(), mean, s["female"].as_bool().unwrap_or(false))
            })
            .collect();
        Some(Bodies { builds, skins })
    }
}

#[allow(clippy::too_many_arguments)]
pub fn dress(
    device: &wgpu::Device,
    library: &assets::Library,
    layouts: &Layouts,
    textures: &mut Textures,
    bodies: &Bodies,
    r: &zwl::Rider,
    paints: &Paints,
    look: Option<&Look>,
) -> Option<DressedRider> {
    let index = r.index as usize;
    let build = r.build as usize % bodies.builds.len().max(1);
    let female = bodies.builds.get(build)?.0;
    let model = library.model(&format!("generated/rider/rider_{build}.glb"))?;
    let skin = model.skins.first()?;
    let skeleton = Skeleton::new(&model, skin);
    let pose = RiderPose::new(&skeleton, r.frame_scale);
    let kit_colours = kit_with_defaults(&paints.kit, index);
    let colour = |c: u8| kit_colours.get(&c).map(|s| s.color);
    let tone = colour(SKIN).unwrap_or([0.0; 3]);
    let mut jersey = colour(JERSEY).unwrap_or([0.8, 0.1, 0.1]);
    let mut accent = colour(ACCENT).unwrap_or([1.0; 3]);
    // A kit colour near the rider's skin tone reads as bare skin: the accent leads, trimmed in navy.
    if look.is_none() {
        if near(jersey, tone) {
            jersey = accent;
            accent = [0.08, 0.1, 0.16];
        } else if near(accent, tone) {
            accent = [0.08, 0.1, 0.16];
        }
    }
    let bibs = colour(BIBS_COVER).unwrap_or([0.05; 3]);
    let mut hair = HAIR_COLOURS[index % HAIR_COLOURS.len()];
    if let Some(l) = look {
        hair = l.hair;
    } else if lum(tone) < 0.25 {
        hair = HAIR_COLOURS[if index % 2 == 0 { 3 } else { 6 }];
    }
    let kit = |base: [f32; 3], accent: [f32; 3], bibs_flag: bool, design: usize| {
        let third = if lum(base) + lum(accent) > 0.9 { [0.06, 0.06, 0.07] } else { [0.95, 0.95, 0.93] };
        Params {
            base: lin4(base, Mode::Kit as u32 as f32),
            accent: lin4(accent, design as f32),
            third: lin4(third, if bibs_flag { 0.68 } else { 0.62 }),
            shorts: lin4(bibs, 0.0),
            column: [0.0, 0.0, 0.0, if bibs_flag { BIBS as f32 } else { 0.0 }],
            extra: [0.35, 0.0, 0.0, 0.0],
            ..Default::default()
        }
    };
    let design = look.map_or((index * 5 + 2) % DESIGNS, |l| l.design as usize);
    let helmet = look.map_or([[0.92, 0.92, 0.9], jersey, [0.06, 0.06, 0.07], accent][index % 4], |l| l.helmet);
    let lens = look.map_or(MIRRORS[(index * 3 + 1) % MIRRORS.len()], |l| l.lens);
    let worn_hair = format!("hair_{}", hair_style(look, female, index));
    let white = textures.white.clone();
    let material_for = |name: &str, textures: &mut Textures| -> Option<(Params, wgpu::TextureView, wgpu::TextureView)> {
        let name = name.trim_start_matches("kit_");
        let cover = COVERS.iter().position(|c| *c == name).map(|c| c as u8);
        let plain = |c: [f32; 3], rough: f32, metal: f32| Some((Params::plain(c, rough, metal), white.clone(), white.clone()));
        match cover {
            Some(JERSEY) => Some((kit(jersey, accent, false, design), white.clone(), white.clone())),
            Some(BIBS_COVER) => Some((kit(bibs, jersey, true, design), white.clone(), white.clone())),
            Some(SKIN) => {
                let c = tone;
                let (pick, mean, _) = bodies
                    .skins
                    .iter()
                    .filter(|s| s.2 == female)
                    .min_by(|a, b| (lum(a.1) - lum(c)).abs().total_cmp(&(lum(b.1) - lum(c)).abs()))?;
                let photo = textures.get(library, &skin_photo(pick), true, PHOTO_SIDE);
                let face = textures.get(library, &face(build), false, PHOTO_SIDE);
                let stubble = if female { 0.0 } else { [0.35, 0.75, 0.15, 0.55][index % 4] };
                let mut p = Params::plain([1.0; 3], 0.5, 0.0).mode(Mode::Skin);
                p.base = [c[0] / mean[0], c[1] / mean[1], c[2] / mean[2], Mode::Skin as u32 as f32];
                p.extra = [0.3, stubble, 0.0, 0.0];
                p.stubble = lin4(scaled(hair, 0.4), 0.0);
                Some((p, photo, face))
            }
            Some(HAIR) => plain(scaled(hair, 0.65), 0.8, 0.0),
            Some(c) if c <= 7 => {
                let s = kit_colours.get(&c)?;
                plain(s.color, s.roughness, s.metallic)
            }
            _ if name.starts_with("brows_") => {
                let t = textures.get(library, &format!("generated/rider/{name}.png"), true, BROWS_SIDE);
                let mut p = Params::plain(scaled(hair, 0.8), 0.8, 0.0).mode(Mode::Cutout);
                p.shorts[3] = 0.4;
                Some((p, t, white.clone()))
            }
            _ if name.starts_with("hair_") && name != worn_hair => None,
            _ if name.starts_with("hair_") => {
                let t = textures.get(library, &format!("generated/rider/{name}.png"), true, PHOTO_SIDE);
                let mut p = Params::plain(hair, 0.5, 0.0).mode(Mode::Hair);
                p.extra[0] = 0.35;
                Some((p, t, white.clone()))
            }
            _ => match name {
                "helmet" => plain(helmet, 0.3, 0.0),
                "vent" => plain([0.03, 0.03, 0.035], 0.7, 0.0),
                "lens" => plain(lens, 0.06, 1.0),
                "strap" => plain([0.04, 0.04, 0.045], 0.8, 0.0),
                "frame" => plain(if index % 2 == 0 { [0.92, 0.92, 0.9] } else { [0.03, 0.03, 0.035] }, 0.3, 0.0),
                _ => None,
            },
        }
    };
    let mut parts = Vec::new();
    let (mut all, mut kept, mut lists) = (Vec::new(), Vec::new(), Vec::new());
    let mut casters: Vec<(usize, Vec<SkinnedVertex>, std::sync::Arc<Vec<u32>>)> = Vec::new();
    for (k, p) in model.merged().into_iter().enumerate() {
        if p.joints.is_empty() || p.indices.is_empty() {
            continue;
        }
        let Some((params, t0, t1)) = material_for(&p.material, textures) else { continue };
        let cutout = [Mode::Hair, Mode::Cutout].iter().any(|m| params.base[3] == *m as u32 as f32);
        let vertices: Vec<SkinnedVertex> = (0..p.positions.len())
            .map(|i| SkinnedVertex {
                position: p.positions[i],
                normal: p.normals.get(i).copied().unwrap_or([0.0, 1.0, 0.0]),
                uv: p.uvs.get(i).copied().unwrap_or_default(),
                color: p.colors.get(i).map_or([65535; 4], |c| c.map(|v| v as u16 * 257)),
                joints: p.joints[i],
                weights: p.weights.get(i).copied().unwrap_or([1.0, 0.0, 0.0, 0.0]),
            })
            .collect();
        let (levels, shadow) = textures
            .body_lods
            .entry((build, k))
            .or_insert_with(|| {
                let levels = crate::lod::simplify(&p.positions, &p.indices);
                let shadow = levels.iter().rev().find(|l| l.error <= SHADOW_ERROR).map_or_else(|| p.indices.clone(), |l| l.indices.clone());
                (std::sync::Arc::new(levels), std::sync::Arc::new(shadow))
            })
            .clone();
        if !cutout {
            casters.push((k, vertices.clone(), shadow));
        }
        kept.push(k);
        lists.push((all.len() as u32, p.indices, levels));
        all.extend(vertices);
        parts.push((material::material(device, layouts, &textures.sampler, params, &t0, &t1), cutout));
    }
    let indices = textures
        .body_indices
        .entry((build, kept))
        .or_insert_with(|| {
            let mut buffer: Vec<u32> = Vec::new();
            let mut stretch = |list: &[u32], base: u32, from: f32, error: f32| {
                let first = buffer.len() as u32;
                buffer.extend(list.iter().map(|i| i + base));
                Stretch { first, count: list.len() as u32, from, error }
            };
            let parts = lists
                .iter()
                .map(|(base, whole, levels)| {
                    let whole = stretch(whole, *base, 0.0, 0.0);
                    (whole, levels.iter().map(|l| stretch(&l.indices, *base, l.from, l.error)).collect())
                })
                .collect();
            let buffer = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("body"),
                contents: bytemuck::cast_slice(&buffer),
                usage: wgpu::BufferUsages::INDEX,
            });
            std::sync::Arc::new(BodyIndices { buffer, parts })
        })
        .clone();
    let parts: Vec<BodyPart> = parts
        .into_iter()
        .zip(&indices.parts)
        .map(|((material, cutout), (whole, lods))| BodyPart { whole: *whole, lods: lods.clone(), material, cutout })
        .collect();
    let vertices = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: Some("body"),
        contents: bytemuck::cast_slice(&all),
        usage: wgpu::BufferUsages::VERTEX,
    });
    let indices = indices.buffer.clone();
    let worn: Vec<usize> = casters.iter().map(|c| c.0).collect();
    let first_opaque = parts.iter().position(|p| !p.cutout);
    let shadow = match textures.body_shadows.get(&(build, worn.clone())) {
        Some(s) => Some(s.clone()),
        None => {
            let list: Vec<(&[SkinnedVertex], &[u32])> = casters.iter().map(|(_, v, i)| (v.as_slice(), i.as_slice())).collect();
            ShadowBody::new(device, &list).map(|s| textures.body_shadows.entry((build, worn)).or_insert(std::sync::Arc::new(s)).clone())
        }
    }
    .zip(first_opaque);
    let joints = device.create_buffer(&wgpu::BufferDescriptor {
        label: Some("joints"),
        size: (2 * MAX_JOINTS * 64) as u64,
        usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
        mapped_at_creation: false,
    });
    let joints_group = device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: Some("joints"),
        layout: &layouts.joints,
        entries: &[wgpu::BindGroupEntry { binding: 0, resource: joints.as_entire_binding() }],
    });
    Some(DressedRider { skeleton, pose, parts, vertices, indices, shadow, joints, before: None, joints_group, centre: glam::Vec3::ZERO })
}

impl DressedRider {
    /// Poses the body for this frame: `pieces` are the app's transforms, swung here under a standing rider.
    /// `headless` folds the head away, as Zephyr World draws your body for the rider's-eye camera.
    pub fn pose(&mut self, queue: &wgpu::Queue, pieces: &mut [Mat4], standing: f32, sprint: f32, headless: bool) {
        if pieces.is_empty() {
            return;
        }
        self.pose.pose(&mut self.skeleton, pieces, standing, sprint);
        // The neck folds too, as Zephyr World's first-person copy has neither; the head goes with it.
        if headless {
            let neck = self.skeleton.find("neck_01");
            if neck != 0 {
                let at = self.skeleton.global_pose(neck);
                self.skeleton.set_global_pose(neck, at * Mat4::from_scale(glam::Vec3::splat(1e-3)));
            }
        }
        let skeleton_world = pieces[0] * self.pose.unsize;
        self.centre = skeleton_world.transform_point3(glam::Vec3::new(0.0, 0.8, 0.0));
        let now = self.skeleton.joints(skeleton_world);
        let before = self.before.replace(now).unwrap_or(now);
        queue.write_buffer(&self.joints, 0, bytemuck::cast_slice(&[now, before]));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_rider_sent_without_a_kit_still_wears_socks_gloves_grippers_and_skin() {
        // The socks are the shins (make_rider.py's kit_sock runs knee to ankle): without them the shoes float.
        for index in 0..4 {
            let kit = kit_with_defaults(&HashMap::new(), index);
            for cover in [GRIPPER, SKIN, GLOVE_COVER, SOCK] {
                assert!(kit.contains_key(&cover), "rider {index} has no cover {cover}");
            }
            assert!(lum(kit[&SKIN].color) > 0.1, "skin isn't black");
        }
        let mut sent = HashMap::new();
        let mut sock = kit_with_defaults(&HashMap::new(), 0)[&SOCK].clone();
        sock.color = [0.1, 0.2, 0.3];
        sent.insert(SOCK, sock);
        assert_eq!(kit_with_defaults(&sent, 0)[&SOCK].color, [0.1, 0.2, 0.3], "a sent kit wins");
    }

    #[test]
    fn a_rider_wears_one_hair_style_their_look_or_their_bodys() {
        let look = |s: Option<u8>| Look {
            design: 0, sponsor: 0, helmet: [1.0; 3], lens: [0.0; 3], hair: [0.1; 3], fade: [0.0; 3], rims: 0, tan_walls: false,
            hair_style: s, frame_model: 0,
        };
        for (s, name) in HAIR_STYLES.iter().enumerate() {
            assert_eq!(hair_style(Some(&look(Some(s as u8))), false, 0), *name, "a look's style wins on any body");
        }
        let men: std::collections::HashSet<_> = (0..12).map(|i| hair_style(Some(&look(None)), false, i)).collect();
        assert!(men.len() == 3 && men.iter().all(|s| s.starts_with("short")), "men without a style wear the three crops: {men:?}");
        let women: std::collections::HashSet<_> = (0..12).map(|i| hair_style(None, true, i)).collect();
        assert_eq!(women, ["ponytail01", "bob01"].into(), "women without a style wear a ponytail or a bob");
    }
}
