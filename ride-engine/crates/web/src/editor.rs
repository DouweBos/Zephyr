//! What the island editor app's page needs beyond a ride: a free camera over the world or a model, a scene emptied
//! for the next model, and the ground's height to keep the camera above it.
use crate::RideEngine;
use glam::Vec3;
use wasm_bindgen::prelude::*;

#[wasm_bindgen]
impl RideEngine {
    /// Puts the camera at `eye` looking at `target` (world space: x east, y up, z south), `fov` degrees vertical.
    #[allow(clippy::too_many_arguments)]
    pub fn look_at(&mut self, ex: f32, ey: f32, ez: f32, tx: f32, ty: f32, tz: f32, fov: f32) {
        let view = glam::camera::rh::view::look_at_mat4(Vec3::new(ex, ey, ez), Vec3::new(tx, ty, tz), Vec3::Y);
        self.engine.scene.camera.transform = view.inverse();
        self.engine.scene.camera.field_of_view = fov;
    }

    /// Empties the scene for another stream (the next model), keeping the dressing loaded.
    pub fn reset(&mut self) {
        let dressing = self.engine.scene.dressing.take();
        self.engine.scene = ride_core::render::Scene::default();
        self.engine.scene.dressing = dressing;
        self.engine.frame_scales.clear();
        self.engine.ride = None;
    }

    /// Thins the haze (1 as the ride has it, towards 0 for clear air) so the island shows from high up.
    pub fn set_air(&mut self, scale: f32) {
        self.engine.renderer.air_scale = scale.clamp(0.0, 1.0);
    }

    /// Stops riding; the world stays.
    pub fn stop_ride(&mut self) {
        self.engine.ride = None;
    }

    /// The ground's height under world `x`, `z` from the tiles streamed in, or NaN where there are none.
    pub fn height_at(&self, x: f32, z: f32) -> f32 {
        self.engine.scene.ground.sample(x, z).map_or(f32::NAN, |s| s.height)
    }

    /// The first rider's position (world space), for the page to follow a ride.
    pub fn focus(&self) -> Vec<f32> {
        self.engine.scene.focus.to_array().to_vec()
    }
}
