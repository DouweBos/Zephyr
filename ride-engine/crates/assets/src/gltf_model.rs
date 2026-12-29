//! A glTF binary's scene as plain data: nodes with their rest transforms, mesh primitives with every attribute the
//! world's models carry, skins and keyframed animations.

use glam::{Mat4, Quat, Vec3};
use gltf::buffer::Source;

use crate::Error;

/// One primitive: triangles under one material, named as Blender exported it (Godot's `resource_name`).
#[derive(Clone, Debug, Default)]
pub struct Primitive {
    pub material: String,
    pub base_color: [f32; 4],
    pub positions: Vec<[f32; 3]>,
    pub normals: Vec<[f32; 3]>,
    pub uvs: Vec<[f32; 2]>,
    pub uvs1: Vec<[f32; 2]>,
    /// TEXCOORD_2 and _3, Godot's CUSTOM0 (the people's elbows).
    pub uvs2: Vec<[f32; 2]>,
    pub uvs3: Vec<[f32; 2]>,
    /// COLOR_0 as unorm8, which Godot reads as COLOR (the generators store data there, not paint).
    pub colors: Vec<[u8; 4]>,
    pub joints: Vec<[u16; 4]>,
    pub weights: Vec<[f32; 4]>,
    pub indices: Vec<u32>,
}

impl Primitive {
    pub fn bounds(&self) -> (Vec3, Vec3) {
        self.positions.iter().fold((Vec3::MAX, Vec3::MIN), |(lo, hi), &p| (lo.min(p.into()), hi.max(p.into())))
    }

    /// Moves the primitive by `m` (positions and normals), as when meshes are merged into their scene's space.
    pub fn transform(&mut self, m: Mat4) {
        let n = Mat4::from_mat3(glam::Mat3::from_mat4(m).inverse().transpose());
        for p in &mut self.positions {
            *p = m.transform_point3((*p).into()).into();
        }
        for v in &mut self.normals {
            *v = n.transform_vector3((*v).into()).normalize_or_zero().into();
        }
    }
}

#[derive(Clone, Debug)]
pub struct Node {
    pub name: String,
    pub parent: Option<usize>,
    pub translation: Vec3,
    pub rotation: Quat,
    pub scale: Vec3,
    pub mesh: Option<usize>,
    pub skin: Option<usize>,
}

impl Node {
    pub fn local(&self) -> Mat4 {
        Mat4::from_scale_rotation_translation(self.scale, self.rotation, self.translation)
    }
}

#[derive(Clone, Debug)]
pub struct Skin {
    /// Node indices, in the order JOINTS_0 refers to them.
    pub joints: Vec<usize>,
    pub inverse_bind: Vec<Mat4>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Property {
    Translation,
    Rotation,
    Scale,
}

#[derive(Clone, Debug)]
pub struct Channel {
    pub node: usize,
    pub property: Property,
    pub times: Vec<f32>,
    /// xyz for translation and scale, xyzw for rotation.
    pub values: Vec<[f32; 4]>,
}

#[derive(Clone, Debug)]
pub struct Animation {
    pub name: String,
    pub channels: Vec<Channel>,
}

#[derive(Clone, Debug, Default)]
pub struct Model {
    pub nodes: Vec<Node>,
    /// Each glTF mesh's primitives.
    pub meshes: Vec<Vec<Primitive>>,
    pub skins: Vec<Skin>,
    pub animations: Vec<Animation>,
}

impl Model {
    /// Reads a `.glb` (or a `.gltf` whose buffers are embedded).
    pub fn from_bytes(bytes: &[u8]) -> Result<Model, Error> {
        let gltf = gltf::Gltf::from_slice(bytes).map_err(|e| Error(e.to_string()))?;
        let blob = gltf.blob.as_deref();
        let data = |buffer: gltf::Buffer| match buffer.source() {
            Source::Bin => blob,
            Source::Uri(_) => None,
        };
        let doc = &gltf.document;
        let mut nodes: Vec<Node> = doc
            .nodes()
            .map(|n| {
                let (t, r, s) = n.transform().decomposed();
                Node {
                    name: n.name().unwrap_or_default().to_string(),
                    parent: None,
                    translation: t.into(),
                    rotation: Quat::from_array(r),
                    scale: s.into(),
                    mesh: n.mesh().map(|m| m.index()),
                    skin: n.skin().map(|s| s.index()),
                }
            })
            .collect();
        for n in doc.nodes() {
            for c in n.children() {
                nodes[c.index()].parent = Some(n.index());
            }
        }
        let meshes = doc
            .meshes()
            .map(|mesh| {
                mesh.primitives()
                    .filter(|p| p.mode() == gltf::mesh::Mode::Triangles)
                    .map(|p| {
                        let r = p.reader(data);
                        let positions: Vec<[f32; 3]> = r.read_positions().map(Iterator::collect).unwrap_or_default();
                        let indices =
                            r.read_indices().map(|i| i.into_u32().collect()).unwrap_or_else(|| (0..positions.len() as u32).collect());
                        let material = p.material();
                        Primitive {
                            material: material.name().unwrap_or_default().to_string(),
                            base_color: material.pbr_metallic_roughness().base_color_factor(),
                            normals: r.read_normals().map(Iterator::collect).unwrap_or_default(),
                            uvs: r.read_tex_coords(0).map(|t| t.into_f32().collect()).unwrap_or_default(),
                            uvs1: r.read_tex_coords(1).map(|t| t.into_f32().collect()).unwrap_or_default(),
                            uvs2: r.read_tex_coords(2).map(|t| t.into_f32().collect()).unwrap_or_default(),
                            uvs3: r.read_tex_coords(3).map(|t| t.into_f32().collect()).unwrap_or_default(),
                            colors: r.read_colors(0).map(|c| c.into_rgba_u8().collect()).unwrap_or_default(),
                            joints: r.read_joints(0).map(|j| j.into_u16().collect()).unwrap_or_default(),
                            weights: r.read_weights(0).map(|w| w.into_f32().collect()).unwrap_or_default(),
                            positions,
                            indices,
                        }
                    })
                    .collect()
            })
            .collect();
        let skins = doc
            .skins()
            .map(|s| {
                let joints: Vec<usize> = s.joints().map(|j| j.index()).collect();
                let inverse_bind = s
                    .reader(data)
                    .read_inverse_bind_matrices()
                    .map(|m| m.map(|c| Mat4::from_cols_array_2d(&c)).collect())
                    .unwrap_or_else(|| vec![Mat4::IDENTITY; joints.len()]);
                Skin { joints, inverse_bind }
            })
            .collect();
        let animations = doc
            .animations()
            .map(|a| Animation {
                name: a.name().unwrap_or_default().to_string(),
                channels: a
                    .channels()
                    .filter_map(|c| {
                        use gltf::animation::util::ReadOutputs;
                        let r = c.reader(data);
                        let times = r.read_inputs()?.collect();
                        let (property, values) = match r.read_outputs()? {
                            ReadOutputs::Translations(t) => (Property::Translation, t.map(|v| [v[0], v[1], v[2], 0.0]).collect()),
                            ReadOutputs::Scales(s) => (Property::Scale, s.map(|v| [v[0], v[1], v[2], 0.0]).collect()),
                            ReadOutputs::Rotations(r) => (Property::Rotation, r.into_f32().collect()),
                            ReadOutputs::MorphTargetWeights(_) => return None,
                        };
                        Some(Channel { node: c.target().node().index(), property, times, values })
                    })
                    .collect(),
            })
            .collect();
        Ok(Model { nodes, meshes, skins, animations })
    }

    /// A node's transform in the scene's space, at rest.
    pub fn global(&self, node: usize) -> Mat4 {
        let n = &self.nodes[node];
        match n.parent {
            Some(p) => self.global(p) * n.local(),
            None => n.local(),
        }
    }

    pub fn find(&self, name: &str) -> Option<usize> {
        self.nodes.iter().position(|n| n.name == name)
    }

    /// Every unskinned mesh's primitives moved into the scene's space, merged by material: a file of dozens of meshes
    /// becomes a draw per material (bike_model.gd's `_merged`). Skinned primitives are left in their mesh's space.
    pub fn merged(&self) -> Vec<Primitive> {
        let mut out: Vec<Primitive> = Vec::new();
        for (i, node) in self.nodes.iter().enumerate() {
            let Some(mesh) = node.mesh else { continue };
            let to_scene = if node.skin.is_some() { Mat4::IDENTITY } else { self.global(i) };
            for p in &self.meshes[mesh] {
                let mut p = p.clone();
                p.transform(to_scene);
                match out.iter_mut().find(|o| o.material == p.material) {
                    Some(o) => append(o, &p),
                    None => out.push(p),
                }
            }
        }
        out
    }

    /// Bounds of every mesh in the scene's space.
    pub fn bounds(&self) -> (Vec3, Vec3) {
        self.merged().iter().map(Primitive::bounds).fold((Vec3::MAX, Vec3::MIN), |(lo, hi), (a, b)| (lo.min(a), hi.max(b)))
    }
}

/// Appends `p`'s triangles to `o`, filling attributes one has and the other lacks with defaults.
fn append(o: &mut Primitive, p: &Primitive) {
    let base = o.positions.len();
    o.indices.extend(p.indices.iter().map(|i| i + base as u32));
    extend(&mut o.normals, &p.normals, base, p.positions.len(), [0.0, 1.0, 0.0]);
    extend(&mut o.uvs, &p.uvs, base, p.positions.len(), [0.0; 2]);
    extend(&mut o.uvs1, &p.uvs1, base, p.positions.len(), [0.0; 2]);
    extend(&mut o.uvs2, &p.uvs2, base, p.positions.len(), [0.0; 2]);
    extend(&mut o.uvs3, &p.uvs3, base, p.positions.len(), [0.0; 2]);
    extend(&mut o.colors, &p.colors, base, p.positions.len(), [255; 4]);
    extend(&mut o.joints, &p.joints, base, p.positions.len(), [0; 4]);
    extend(&mut o.weights, &p.weights, base, p.positions.len(), [1.0, 0.0, 0.0, 0.0]);
    o.positions.extend_from_slice(&p.positions);
}

fn extend<T: Copy>(dst: &mut Vec<T>, src: &[T], base: usize, count: usize, default: T) {
    if dst.is_empty() && src.is_empty() {
        return;
    }
    dst.resize(base, default);
    if src.is_empty() {
        dst.extend(std::iter::repeat_n(default, count));
    } else {
        dst.extend_from_slice(src);
    }
}
