//! The ride's side of the wasm interface: start a ride on a route, feed it power or Bluetooth bytes, read its numbers.

use crate::RideEngine;
use ride_core::live::avatar::PIECES;
use ride_core::live::camera::CameraMode;
use ride_core::live::trainer::{Role, TrainerLink};
use ride_core::{zwl, RideOptions, RideState};
use wasm_bindgen::prelude::*;

/// The most riders the worlds draw besides you: the world's riders (`world_riders::DRAWN`), more than an event's 15.
const BUNCH: u8 = ride_core::sim::world_riders::DRAWN as u8;

fn role(v: u8) -> Result<Role, JsValue> {
    Role::from_u8(v).ok_or_else(|| JsValue::from_str("role is 0 trainer, 1 power meter, 2 cadence, 3 heart rate"))
}

fn set(object: &js_sys::Object, key: &str, value: f64) {
    let _ = js_sys::Reflect::set(object, &JsValue::from_str(key), &JsValue::from_f64(value));
}

#[wasm_bindgen]
impl RideEngine {
    /// Rides `route_json` (ride_core's route format) from `start_m`. `day`: days since 2001-01-01, seeding the bunch.
    pub fn start_ride(&mut self, route_json: &str, start_m: f64, ftp: f64, kg: f64, day: i32, unix: f64) -> Result<(), JsValue> {
        let route = ride_core::route_json::route_from_json(route_json).map_err(|e| JsValue::from_str(&e))?;
        self.engine.scene.tunnels = ride_core::tunnels::bores_on_route(&route);
        if self.engine.frame_scales.is_empty() {
            self.add_riders();
        }
        let options = RideOptions { start_m, ftp, kg, day: day as i64, unix, ..Default::default() };
        self.engine.start_ride(route, options);
        Ok(())
    }

    /// The trainer link of the hosted ride, else of the engine page's live ride.
    fn link(&mut self) -> Option<&mut TrainerLink> {
        match &mut self.hosted {
            Some(h) => Some(&mut h.link),
            None => self.engine.ride.as_mut().map(|r| &mut r.trainer),
        }
    }

    /// With no recording's riders, you and a bunch the size of the sim's roster, meshless so the renderer dresses
    /// each in Zephyr World's body (a build by index) and bike.
    pub(crate) fn add_riders(&mut self) {
        for index in 0..=BUNCH {
            let rider = zwl::Rider { index, build: index, frame_scale: 1.0, pieces: vec![vec![]; PIECES] };
            self.engine.frame_scales.push(rider.frame_scale);
            self.engine.scene.apply(&self.engine.device, &self.engine.queue, zwl::Message::Rider(rider));
        }
    }

    pub fn riding(&self) -> bool {
        self.engine.ride.is_some()
    }

    /// Runs the ride `dt` seconds on and poses the world for the next `render`.
    pub fn advance(&mut self, dt: f32) {
        self.engine.advance(dt);
    }

    /// Rides on this power and cadence instead of the sensors (keyboard, slider, tests).
    pub fn set_manual_power(&mut self, watts: f64, rpm: f64) {
        if let Some(r) = &mut self.engine.ride {
            r.manual = Some((watts.max(0.0), rpm.max(0.0)));
        }
    }

    /// Back to the trainer and sensors for power.
    pub fn clear_manual_power(&mut self) {
        if let Some(r) = &mut self.engine.ride {
            r.manual = None;
        }
    }

    /// RideCamera's order: 0 chase, 1 the rider's eye, 2 roadside, 3 drone, 4 high, 5 side.
    pub fn set_camera(&mut self, mode: u8) {
        if let Some(r) = &mut self.engine.ride {
            r.set_camera(CameraMode::from_u8(mode));
        }
    }

    /// The HUD's numbers; NaN where there's no reading.
    pub fn ride_state(&self) -> JsValue {
        let Some(r) = &self.engine.ride else { return JsValue::NULL };
        let s: RideState = r.state();
        let o = js_sys::Object::new();
        for (k, v) in [
            ("power", s.power_w), ("cadence", s.cadence_rpm), ("heartRate", s.heart_rate_bpm), ("speed", s.speed_kph),
            ("distance", s.distance_m), ("routeM", s.route_m), ("routeLength", s.route_length_m), ("grade", s.grade),
            ("elevation", s.elevation_m), ("climbed", s.climbed_m), ("elapsed", s.elapsed_s), ("lap", s.lap as f64),
            ("draft", s.draft), ("ergTarget", s.erg_target_w), ("devices", s.devices as f64), ("riders", s.riders as f64),
            ("manual", s.manual as f64), ("ftp", r.session.ftp), ("camera", r.poser.rig.mode as u8 as f64),
        ] {
            set(&o, k, v);
        }
        o.into()
    }

    /// The route's height every `step` metres round a lap, for the profile under the HUD.
    pub fn route_profile(&self, step: f64) -> Vec<f32> {
        let Some(r) = &self.engine.ride else { return vec![] };
        let route = &r.session.route;
        let n = (route.length_m() / step.max(1.0)).ceil() as usize;
        (0..=n).map(|k| route.elevation(k as f64 * step) as f32).collect()
    }

    pub fn route_name(&self) -> String {
        self.engine.ride.as_ref().map(|r| r.session.route.name.clone()).unwrap_or_default()
    }

    /// The 16-bit characteristic UUIDs to subscribe to on a device of `role`.
    pub fn ble_notifications(role_id: u8) -> Result<js_sys::Array, JsValue> {
        Ok(TrainerLink::notifications(role(role_id)?).iter().map(|u| JsValue::from_str(u)).collect())
    }

    /// A device is connected, with the characteristics it offers (any UUID form).
    pub fn ble_connected(&mut self, role_id: u8, name: &str, characteristics: Vec<String>) -> Result<(), JsValue> {
        let role = role(role_id)?;
        if let Some(link) = self.link() {
            link.connected(role, name, &characteristics);
        }
        Ok(())
    }

    pub fn ble_disconnected(&mut self, role_id: u8) -> Result<(), JsValue> {
        let role = role(role_id)?;
        if let Some(link) = self.link() {
            link.disconnected(role);
        }
        Ok(())
    }

    /// A notification or indication's value.
    pub fn ble_notify(&mut self, role_id: u8, characteristic: &str, bytes: &[u8]) -> Result<(), JsValue> {
        let role = role(role_id)?;
        if let Some(h) = &mut self.hosted {
            h.link.notify(role, characteristic, bytes, crate::now_ms() / 1000.0);
        } else if let Some(r) = &mut self.engine.ride {
            let now = r.clock();
            r.trainer.notify(role, characteristic, bytes, now);
        }
        Ok(())
    }

    /// The writes queued since the last call: `[{role, characteristic, bytes}]`, to make with response, in order.
    pub fn ble_writes(&mut self) -> js_sys::Array {
        let Some(link) = self.link() else { return js_sys::Array::new() };
        link.take_writes()
            .into_iter()
            .map(|w| {
                let o = js_sys::Object::new();
                set(&o, "role", w.role as u8 as f64);
                let _ = js_sys::Reflect::set(&o, &"characteristic".into(), &JsValue::from_str(w.characteristic));
                let _ = js_sys::Reflect::set(&o, &"bytes".into(), &js_sys::Uint8Array::from(w.bytes.as_slice()));
                JsValue::from(o)
            })
            .collect()
    }
}
