//! The island editor's picking and overlay: what's under a point of the canvas, the selection's box and the gizmo's
//! lines drawn over the frame. Positions are world space (x east, y up, z south); canvas points are -1 to 1 up.
use crate::RideEngine;
use glam::{Mat4, Vec3, Vec4Swizzles};
use ride_core::render::pick::{Hit, LineVertex, box_lines};
use wasm_bindgen::prelude::*;

/// The renderer's near plane, for the same projection it draws with.
const NEAR: f32 = 0.15;

impl RideEngine {
    fn clip_from_world_matrix(&self, aspect: f32) -> Mat4 {
        let camera = self.engine.scene.camera;
        let projection = glam::camera::rh::proj::directx::perspective_infinite_reverse(camera.field_of_view.to_radians(), aspect, NEAR);
        projection * camera.transform.inverse()
    }

    /// The ray from the eye through canvas point `nx`, `ny`.
    fn ray(&self, nx: f32, ny: f32, aspect: f32) -> (Vec3, Vec3) {
        let camera = self.engine.scene.camera;
        let tan = (camera.field_of_view.to_radians() * 0.5).tan();
        let local = Vec3::new(nx * tan * aspect, ny * tan, -1.0);
        (camera.transform.w_axis.xyz(), camera.transform.transform_vector3(local).normalize())
    }
}

#[wasm_bindgen]
impl RideEngine {
    /// Keeps every tile's placements from now on so `pick` can find them (the editor's World view only).
    pub fn enable_picking(&mut self) {
        self.engine.scene.editor.enabled = true;
    }

    /// What's under canvas point `nx`, `ny` (`aspect` is the canvas's width over height): `[]` for nothing,
    /// `[1, x, y, z, road]` for the ground, `[2, x, y, z, level, tile x, tile y, index, kind, variant, ox, oy, oz]` for
    /// a placed model, `o` where it stands.
    pub fn pick(&self, nx: f32, ny: f32, aspect: f32) -> Vec<f32> {
        let (origin, dir) = self.ray(nx, ny, aspect);
        match self.engine.scene.pick(origin, dir) {
            None => vec![],
            Some(Hit::Ground { point, road }) => vec![1.0, point.x, point.y, point.z, if road { 1.0 } else { 0.0 }],
            Some(Hit::Instance { tile, index, kind, variant, transform, point, .. }) => {
                let o = transform.w_axis;
                vec![2.0, point.x, point.y, point.z, tile.level as f32, tile.x as f32, tile.y as f32, index as f32, kind as f32, variant as f32, o.x, o.y, o.z]
            }
        }
    }

    /// Where canvas point `nx`, `ny` meets the ground, ignoring models: `[x, y, z]`, or `[]`.
    pub fn pick_ground(&self, nx: f32, ny: f32, aspect: f32) -> Vec<f32> {
        let (origin, dir) = self.ray(nx, ny, aspect);
        self.engine.scene.pick_ground(origin, dir).map_or_else(Vec::new, |p| p.to_array().to_vec())
    }

    /// The placement of `kind` and `variant` nearest world `x`, `z` within `reach` metres: `[level, tile x, tile y,
    /// index]`, or `[]`.
    pub fn find_placed(&self, kind: u8, variant: u8, x: f32, z: f32, reach: f32) -> Vec<f32> {
        self.engine.scene.find_placed(kind, variant, x, z, reach).map_or_else(Vec::new, |(k, i, _)| vec![k.level as f32, k.x as f32, k.y as f32, i as f32])
    }

    /// A placement's box as line pairs (`x, y, z, r, g, b, a` a point) in the colour given, or `[]` if it's gone.
    #[allow(clippy::too_many_arguments)]
    pub fn box_lines(&self, level: u8, x: i32, y: i32, index: usize, r: f32, g: f32, b: f32, a: f32) -> Vec<f32> {
        let key = ride_core::zwl::TileKey { level, x, y };
        let Some(&(kind, variant, transform)) = self.engine.scene.editor.placed.get(&key).and_then(|l| l.get(index)) else { return vec![] };
        let (min, max) = ride_core::render::pick::bounds(&self.engine.scene, kind, variant);
        box_lines(transform, min, max, [r, g, b, a]).iter().flat_map(|v| v.position.into_iter().chain(v.color)).collect()
    }

    /// Lines drawn over the frame: `x, y, z, r, g, b, a` a point, two points a line. Empty clears them.
    pub fn set_lines(&mut self, data: Vec<f32>) {
        let lines = data.chunks_exact(7).map(|c| LineVertex { position: [c[0], c[1], c[2]], color: [c[3], c[4], c[5], c[6]] }).collect();
        self.engine.scene.editor.set_lines(lines);
    }

    /// The matrix the renderer draws through (column-major), for the page to place handles on the canvas.
    pub fn clip_from_world(&self, aspect: f32) -> Vec<f32> {
        self.clip_from_world_matrix(aspect).to_cols_array().to_vec()
    }
}
