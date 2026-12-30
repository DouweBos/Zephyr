//! A glTF skin as Godot's Skeleton3D sees it: bones with rest and posed local transforms, posed by setting a bone's
//! pose in the skeleton's space (its children following), and the joint matrices that skin the mesh.

use glam::{Mat3, Mat4, Vec3};

use super::material::MAX_JOINTS;

pub struct Skeleton {
    pub names: Vec<String>,
    parents: Vec<Option<usize>>,
    rest: Vec<Mat4>,
    local: Vec<Mat4>,
    global: Vec<Mat4>,
    inverse_bind: Vec<Mat4>,
    /// Bones in an order where every parent comes before its children.
    order: Vec<usize>,
}

pub fn transform(basis: Mat3, origin: Vec3) -> Mat4 {
    Mat4::from_cols(basis.x_axis.extend(0.0), basis.y_axis.extend(0.0), basis.z_axis.extend(0.0), origin.extend(1.0))
}

pub fn origin(m: &Mat4) -> Vec3 {
    m.w_axis.truncate()
}

pub fn basis(m: &Mat4) -> Mat3 {
    Mat3::from_mat4(*m)
}

impl Skeleton {
    /// The skin's joints as bones, in the space of the root joint's parent (Godot's skeleton node).
    pub fn new(model: &assets::Model, skin: &assets::Skin) -> Skeleton {
        let bone_of = |node: usize| skin.joints.iter().position(|&j| j == node);
        let names = skin.joints.iter().map(|&j| model.nodes[j].name.clone()).collect();
        let mut parents = Vec::new();
        let mut rest = Vec::new();
        for &j in &skin.joints {
            // Nodes between a joint and its parent joint fold into its rest.
            let (mut local, mut at) = (model.nodes[j].local(), model.nodes[j].parent);
            let parent = loop {
                match at {
                    Some(p) if bone_of(p).is_some() => break bone_of(p),
                    Some(p) if model.nodes[p].parent.is_some() => {
                        local = model.nodes[p].local() * local;
                        at = model.nodes[p].parent;
                    }
                    _ => break None,
                }
            };
            parents.push(parent);
            rest.push(local);
        }
        let mut order = Vec::new();
        let mut placed = vec![false; parents.len()];
        while order.len() < parents.len() {
            for b in 0..parents.len() {
                if !placed[b] && parents[b].is_none_or(|p| placed[p]) {
                    placed[b] = true;
                    order.push(b);
                }
            }
        }
        let mut s = Skeleton {
            names,
            parents,
            local: rest.clone(),
            global: rest.clone(),
            rest,
            inverse_bind: skin.inverse_bind.clone(),
            order,
        };
        s.update();
        s
    }

    pub fn find(&self, name: &str) -> usize {
        self.names.iter().position(|n| n == name).unwrap_or(0)
    }

    pub fn len(&self) -> usize {
        self.names.len()
    }

    fn update(&mut self) {
        for &b in &self.order {
            self.global[b] = match self.parents[b] {
                Some(p) => self.global[p] * self.local[b],
                None => self.local[b],
            };
        }
    }

    pub fn reset(&mut self) {
        self.local.clone_from(&self.rest);
        self.update();
    }

    pub fn global_rest(&self, bone: usize) -> Mat4 {
        match self.parents[bone] {
            Some(p) => self.global_rest(p) * self.rest[bone],
            None => self.rest[bone],
        }
    }

    pub fn global_pose(&self, bone: usize) -> Mat4 {
        self.global[bone]
    }

    /// Poses `bone` so it sits at `pose` in the skeleton's space; its children keep their local poses and follow.
    pub fn set_global_pose(&mut self, bone: usize, pose: Mat4) {
        let parent = self.parents[bone].map_or(Mat4::IDENTITY, |p| self.global[p]);
        self.local[bone] = parent.inverse() * pose;
        self.update();
    }

    /// Each joint's skinning matrix in the world, given the skeleton's own world transform.
    pub fn joints(&self, skeleton_world: Mat4) -> [[[f32; 4]; 4]; MAX_JOINTS] {
        let mut out = [Mat4::IDENTITY.to_cols_array_2d(); MAX_JOINTS];
        for (i, slot) in out.iter_mut().enumerate().take(self.len()) {
            *slot = (skeleton_world * self.global[i] * self.inverse_bind[i]).to_cols_array_2d();
        }
        out
    }
}
