//! The engine drawing a ride the app's host runs (`live::host::RideHost`): you and the bunch posed and the camera
//! framing you or the rider watched each frame, the gallery's stills from the camera a moment calls for, and the
//! Garage's stage with the rider stood still and the camera turning round them.

use glam::{Mat4, Vec3};

use crate::live::avatar;
use crate::live::camera::CameraMode;
#[cfg(not(target_arch = "wasm32"))]
use crate::live::host::gallery::{self, Moment};
use crate::live::host::RideHost;
use crate::live::pose::Poser;
use crate::Engine;

impl Engine {
    fn poser(&mut self) -> &mut Poser {
        let scales = if self.frame_scales.is_empty() { vec![1.0] } else { self.frame_scales.clone() };
        let poser = self.poser.get_or_insert_with(|| Poser::new(&scales));
        if poser.pack.len() + 1 != scales.len() {
            *poser = Poser::new(&scales);
        } else {
            poser.rescale(&scales);
        }
        poser
    }

    /// Poses the host's ride `dt` after the last frame through `camera` (RideCamera's order); you as the frame draws you.
    pub fn pose(&mut self, host: &RideHost, dt: f32, camera: u8) -> Option<crate::live::pose::Shown> {
        self.poser();
        let watched = if host.is_watching() { host.watch.as_ref().and_then(|w| w.rider_id) } else { None };
        // Watching keeps a camera off your own eye: you've stopped and the race is the picture.
        let mut mode = CameraMode::from_u8(camera);
        if watched.is_some() && mode == CameraMode::FirstPerson {
            mode = CameraMode::Chase;
        }
        let ground = &self.scene.ground;
        let height = |x: f32, z: f32| ground.sample(x, z).map_or(f32::NEG_INFINITY, |s| s.height);
        let poser = self.poser.as_mut().expect("posed");
        poser.set_camera(mode);
        let frame = poser.frame(&host.session, host.clock(), host.since_tick, watched, dt, &height);
        self.scene.apply(&self.device, &self.queue, zwl::Message::Frame(frame));
        let scale = self.frame_scales.first().copied().unwrap_or(1.0);
        let ghost = self.ghost.get_or_insert_with(|| crate::live::ghost::GhostPoser::new(scale));
        let posed = ghost.frame(&host.session, host.ghost_spot(host.since_tick), scale, dt);
        self.scene.pose_ghost(&self.queue, posed.as_ref());
        self.framed = true;
        self.poser.as_ref().and_then(|p| p.shown)
    }

    #[cfg(not(target_arch = "wasm32"))]
    /// A gallery still of `moment` from the camera it calls for, framed on the last pose, written to `path`.
    pub fn snap(&mut self, moment: &Moment, size: (u32, u32), quality: u8, path: &str) -> Result<(), String> {
        let poser = self.poser.as_ref().ok_or("nothing posed yet")?;
        let (Some(shot), Some(subject)) = (poser.shot, poser.subject) else { return Err("nothing posed yet".into()) };
        let ground = &self.scene.ground;
        let height = |x: f32, z: f32| ground.sample(x, z).map_or(f32::NEG_INFINITY, |s| s.height);
        let focus = moment.focus_x.zip(moment.focus_y).map(|(x, y)| {
            let (x, z) = (x as f32, -y as f32);
            Vec3::new(x, height(x, z).max(subject.position.y), z)
        });
        let still = gallery::still_shot(moment.kind, &subject, focus, shot, &height);
        let camera = avatar::looking(still.from, still.look, still.up);
        self.still(camera.to_cols_array(), still.field_of_view, size, quality, path)
    }

    /// The Garage: you stood at `distance` along `route`, the camera `angle` radians round you at `radius` metres.
    pub fn showcase(&mut self, route: &sim::route::Route, distance: f64, angle: f32, radius: f32, height: f32, aim: f32, field_of_view: f32) {
        let pose = route.rider_pose(distance, 0.0, 0.0, 0.0);
        let (position, _) = crate::live::pose::placement(pose);
        let heading = pose.heading as f32;
        // Turning `angle` from straight ahead towards the rider's right, as the Garage's turntable always went.
        let a = heading - angle;
        let from = position + Vec3::new(a.cos(), 0.0, -a.sin()) * radius + Vec3::Y * height;
        let camera: Mat4 = avatar::looking(from, position + Vec3::Y * aim, Vec3::Y);
        let poser = self.poser();
        let frame = poser.still_frame(route, distance, camera, field_of_view);
        self.scene.apply(&self.device, &self.queue, zwl::Message::Frame(frame));
        self.scene.pose_ghost(&self.queue, None);
        self.framed = true;
    }
}
