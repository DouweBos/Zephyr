//! The ride Zephyr for web runs: the apps' `RideHost` (the workout, pause, the finish with its summary and FIT) and
//! its trainer link, as `ride_ffi`'s session handles give the Mac, posed by the engine each frame.

use crate::RideEngine;
use ride_core::live::host::{RideHost, Setup};
use ride_core::live::trainer::{Role, TrainerLink};
use ride_core::sim;
use sim::ride::Phase;
use wasm_bindgen::prelude::*;

/// A hosted ride, apart from any renderer so its tests run natively.
pub(crate) struct Hosted {
    pub host: RideHost,
    pub link: TrainerLink,
    /// Watts and rpm from the page in place of a trainer: a mock trainer reading, as the Mac's mock trainer sends.
    pub manual: Option<(f64, f64)>,
    pub camera: u8,
    /// Frame time not yet handed to the host, which runs on the apps' 20 Hz ticks.
    pending: f64,
}

/// The HUD's numbers each frame; NaN where there's no reading.
#[derive(Debug, Clone, Copy, PartialEq)]
pub(crate) struct Numbers {
    pub power: f64,
    pub cadence: f64,
    pub heart_rate: f64,
    pub speed_kph: f64,
    pub distance_m: f64,
    pub route_m: f64,
    pub route_length_m: f64,
    pub elevation_m: f64,
    pub grade: f64,
    pub climbed_m: f64,
    pub seconds: i64,
    /// 0 ready, 1 riding, 2 finished.
    pub phase: u8,
    pub paused: bool,
    pub world_ready: bool,
    /// Bits by role: which devices are connected; bit 4 once the trainer has granted control.
    pub devices: u32,
    pub manual: bool,
    pub revision: u32,
}

impl Hosted {
    pub fn new(setup_json: &str) -> Result<Self, String> {
        let setup: Setup = serde_json::from_str(setup_json).map_err(|e| format!("setup: {e}"))?;
        Ok(Self { host: RideHost::new(setup)?, link: TrainerLink::new(false), manual: None, camera: 0, pending: 0.0 })
    }

    /// Runs the ride `dt` seconds on at link clock `now`; a manual power reads as the trainer's. Riding, every frame
    /// goes in, so the poser glides between the sim's 20 Hz ticks; before that the host drops part-ticks, so whole
    /// ones are gathered here as the apps' 20 Hz ticker gives them.
    pub fn advance(&mut self, dt: f64, now: f64, unix: f64) {
        if let Some((watts, rpm)) = self.manual {
            self.link.mock(Role::Trainer, Some(watts), Some(if watts > 0.0 { rpm } else { 0.0 }), now);
        }
        self.pending += dt;
        if self.host.session.phase == Phase::Riding || self.pending >= 1.0 / sim::ride::TICK_RATE {
            self.host.advance(self.pending, &mut self.link, now, unix);
            self.pending = 0.0;
        }
    }

    /// Back to the devices for power: drops the manual reading, unless a trainer connected and reads for itself.
    pub fn clear_manual(&mut self) {
        self.manual = None;
        if self.link.names[Role::Trainer as usize].is_none() {
            self.link.disconnected(Role::Trainer);
        }
    }

    pub fn numbers(&self, now: f64) -> Numbers {
        let h = &self.host;
        let s = &h.session;
        let m = self.link.metrics(now);
        let mut devices = (0..4).filter(|&k| self.link.names[k].is_some()).fold(0u32, |bits, k| bits | 1 << k);
        if self.link.has_control() {
            devices |= 1 << 4;
        }
        let distance = s.distance + s.speed * h.since_tick;
        Numbers {
            power: s.display_power.map(|p| p as f64).or(m.power).unwrap_or(f64::NAN),
            cadence: m.cadence.unwrap_or(f64::NAN),
            heart_rate: m.heart_rate.unwrap_or(f64::NAN),
            speed_kph: s.speed * 3.6,
            distance_m: s.ridden(),
            route_m: s.route.wrap(distance),
            route_length_m: s.route.length_m(),
            elevation_m: s.route.elevation(distance),
            grade: s.route.grade(distance),
            climbed_m: s.climbed,
            seconds: s.recorder.seconds(),
            phase: match s.phase {
                Phase::Ready => 0,
                Phase::Riding => 1,
                Phase::Finished => 2,
            },
            paused: s.is_paused,
            world_ready: h.world_ready,
            devices,
            manual: self.manual.is_some(),
            revision: h.revision,
        }
    }

    /// The finished ride's FIT file, once it was long enough to save.
    pub fn fit(&self, utc_offset_s: i32) -> Vec<u8> {
        self.host.activity.as_ref().map(|a| sim::fit::encode(a, utc_offset_s)).unwrap_or_default()
    }
}

fn set(object: &js_sys::Object, key: &str, value: f64) {
    let _ = js_sys::Reflect::set(object, &JsValue::from_str(key), &JsValue::from_f64(value));
}

fn now_s() -> f64 {
    crate::now_ms() / 1000.0
}

#[wasm_bindgen]
impl RideEngine {
    /// Starts a hosted ride from the apps' setup JSON (route, rider, workout; `worldReady: false` to wait for the
    /// world). It replaces any ride under way.
    pub fn host_start(&mut self, setup_json: &str) -> Result<(), JsValue> {
        let hosted = Hosted::new(setup_json).map_err(|e| JsValue::from_str(&e))?;
        // The world is in the workers: the tunnels are lit from the ride's route.
        self.engine.scene.tunnels = ride_core::tunnels::bores_on_route(&hosted.host.session.route);
        if self.engine.frame_scales.is_empty() {
            self.add_riders();
        }
        self.engine.ride = None;
        self.hosted = Some(hosted);
        Ok(())
    }

    /// The world's riders' routes (`world_rider_routes`' ids, each as `World.route` gives it): the riders come out
    /// round the ride, a pacer start in its pacer's group when it hasn't started yet.
    pub fn host_world_riders(&mut self, routes: js_sys::Array) -> Result<(), JsValue> {
        let Some(h) = &mut self.hosted else { return Err(JsValue::from_str("no ride")) };
        let parsed: Result<Vec<_>, String> = routes.iter().filter_map(|v| v.as_string()).map(|json| ride_core::route_json::route_from_json(&json)).collect();
        h.host.populate(std::sync::Arc::new(parsed.map_err(|e| JsValue::from_str(&e))?));
        Ok(())
    }

    /// The routes the world's riders ride, by id.
    pub fn world_rider_routes() -> js_sys::Array {
        sim::world_riders::route_ids().iter().map(|id| JsValue::from_str(id)).collect()
    }

    /// The pacer ladder for a rider of `ftp` W and `kg` as JSON (as `ride_engine_pacers` gives the apps): the pacer
    /// nearest `steady_target_wkg` (NaN for none) suggested.
    pub fn pacers(ftp: f64, kg: f64, steady_target_wkg: f64) -> String {
        let target = steady_target_wkg.is_finite().then_some(steady_target_wkg);
        serde_json::to_string(&sim::world_riders::ladder(ftp, kg, target)).unwrap_or_default()
    }

    /// The world round the start is in: the clock, the recording and the trainer may go.
    pub fn host_world_loaded(&mut self, unix: f64) {
        if let Some(h) = &mut self.hosted {
            h.host.world_loaded(unix);
        }
    }

    /// Runs the ride `dt` seconds on and poses it for the next `render`.
    pub fn host_advance(&mut self, dt: f32, unix: f64) {
        let Some(h) = &mut self.hosted else { return };
        h.advance(dt as f64, now_s(), unix);
        self.engine.pose(&h.host, dt, h.camera);
    }

    /// One control as the apps send it: `{"do": "pause"}`, `{"do": "finish"}`, `{"do": "skip"}`.
    pub fn host_command(&mut self, json: &str, unix: f64) -> Result<(), JsValue> {
        let Some(h) = &mut self.hosted else { return Err(JsValue::from_str("no ride")) };
        h.host.command(json, unix).map_err(|e| JsValue::from_str(&e))?;
        h.host.apply_commands(&mut h.link, now_s());
        Ok(())
    }

    /// The ride's state as JSON (the workout, the pacer's group, segments, laps), as `ride_session_status` gives the apps.
    pub fn host_status(&self) -> String {
        self.hosted.as_ref().map(|h| h.host.status_json().to_string()).unwrap_or_default()
    }

    /// What happened since the last call, as JSON: the start, chimes, the finish with its summary.
    pub fn host_events(&mut self) -> String {
        let Some(h) = &mut self.hosted else { return "[]".into() };
        RideHost::events_json(h.host.take_events()).to_string()
    }

    /// The HUD's numbers; NaN where there's no reading.
    pub fn host_numbers(&self) -> JsValue {
        let Some(h) = &self.hosted else { return JsValue::NULL };
        let n = h.numbers(now_s());
        let o = js_sys::Object::new();
        for (k, v) in [
            ("power", n.power), ("cadence", n.cadence), ("heartRate", n.heart_rate), ("speed", n.speed_kph),
            ("distance", n.distance_m), ("routeM", n.route_m), ("routeLength", n.route_length_m),
            ("elevation", n.elevation_m), ("grade", n.grade), ("climbed", n.climbed_m), ("seconds", n.seconds as f64),
            ("phase", n.phase as f64), ("paused", n.paused as u8 as f64), ("worldReady", n.world_ready as u8 as f64),
            ("devices", n.devices as f64), ("manual", n.manual as u8 as f64), ("revision", n.revision as f64),
        ] {
            set(&o, k, v);
        }
        o.into()
    }

    /// Rides on this power and cadence in place of a trainer (the keyboard, the stepper, tests).
    pub fn host_set_manual(&mut self, watts: f64, rpm: f64) {
        if let Some(h) = &mut self.hosted {
            h.manual = Some((watts.max(0.0), rpm.max(0.0)));
        }
    }

    /// Back to the trainer and sensors for power.
    pub fn host_clear_manual(&mut self) {
        if let Some(h) = &mut self.hosted {
            h.clear_manual();
        }
    }

    /// RideCamera's order: 0 chase, 1 the rider's eye, 2 roadside, 3 drone, 4 high, 5 side.
    pub fn host_set_camera(&mut self, mode: u8) {
        if let Some(h) = &mut self.hosted {
            h.camera = mode % 6;
        }
    }

    /// The route's height every `step` metres round a lap, for the profile under the HUD.
    pub fn host_profile(&self, step: f64) -> Vec<f32> {
        let Some(h) = &self.hosted else { return vec![] };
        let route = &h.host.session.route;
        let n = (route.length_m() / step.max(1.0)).ceil() as usize;
        (0..=n).map(|k| route.elevation(k as f64 * step) as f32).collect()
    }

    /// The finished ride's FIT file; empty before the finish or for a ride too short to save.
    pub fn host_fit(&self, utc_offset_s: i32) -> Vec<u8> {
        self.hosted.as_ref().map(|h| h.fit(utc_offset_s)).unwrap_or_default()
    }

    /// Closes the ride.
    pub fn host_close(&mut self) {
        self.hosted = None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use ride_core::world::route_library;

    fn setup(workout: bool) -> String {
        let w = crate::world::tests::world();
        let route = route_library::by_id(&w.map, "polder-loop").unwrap();
        let route: serde_json::Value = serde_json::from_str(&ride_core::route_json::route_to_json(&route)).unwrap();
        let mut s = serde_json::json!({ "route": route, "ftp": 250.0, "kg": 72.0, "thresholdHR": 170.0, "day": 9000, "worldReady": false });
        if workout {
            let step = |kind: &str, sec: i64, p: f64| serde_json::json!({ "kind": kind, "durationSec": sec, "powerLow": p, "powerHigh": p, "allOut": false, "freeRide": false, "maxSustainable": false, "cues": [] });
            s["workout"] = serde_json::json!({ "id": "test", "name": "Test intervals", "steps": [step("warmup", 60, 0.5), step("interval", 60, 1.0), step("cooldown", 60, 0.5)], "plannedTSS": 5.0, "sessionID": "s1" });
        }
        s.to_string()
    }

    fn ride(h: &mut Hosted, seconds: f64, clock: &mut f64) {
        let dt = 1.0 / 60.0;
        for _ in 0..(seconds / dt) as i64 {
            *clock += dt;
            h.advance(dt, *clock, 1.8e9 + *clock);
        }
    }

    #[test]
    fn a_hosted_ride_waits_for_the_world_then_starts_on_manual_power() {
        let mut h = Hosted::new(&setup(false)).unwrap();
        h.manual = Some((200.0, 88.0));
        let mut clock = 0.0;
        ride(&mut h, 5.0, &mut clock);
        assert_eq!(h.numbers(clock).phase, 0, "waits while the world loads");
        assert_eq!(h.numbers(clock).distance_m, 0.0);
        h.host.world_loaded(1.8e9 + clock);
        ride(&mut h, 30.0, &mut clock);
        let n = h.numbers(clock);
        assert_eq!(n.phase, 1);
        assert!(n.distance_m > 100.0, "{}", n.distance_m);
        assert!((n.power - 200.0).abs() < 1.0, "{}", n.power);
        assert!(n.manual);
        let t = h.host.since_tick;
        h.advance(1.0 / 60.0, clock, 1.8e9 + clock);
        assert!((h.host.since_tick - (t + 1.0 / 60.0)).abs() < 1e-9 || h.host.since_tick < t, "frames between ticks reach the poser");
    }

    #[test]
    fn a_pacer_start_rides_in_its_group_once_the_world_riders_are_in() {
        let w = crate::world::tests::world();
        let route = route_library::by_id(&w.map, "windmill-run").unwrap();
        let json: serde_json::Value = serde_json::from_str(&ride_core::route_json::route_to_json(&route)).unwrap();
        let setup = serde_json::json!({ "route": json, "ftp": 250.0, "kg": 72.0, "thresholdHR": 170.0, "day": 9000, "worldReady": false, "pacer": 902, "secondOfDay": 61_200.0, "worldRiders": true });
        let mut h = Hosted::new(&setup.to_string()).unwrap();
        let routes: Vec<_> = sim::world_riders::route_ids().iter().filter_map(|id| route_library::by_id(&w.map, id)).collect();
        h.host.populate(std::sync::Arc::new(routes));
        h.host.world_loaded(1.8e9);
        h.manual = Some((210.0, 88.0));
        let mut clock = 0.0;
        ride(&mut h, 3.0, &mut clock);
        let status = h.host.status_json();
        assert_eq!(status["pacerGroup"]["name"], "Marit Dahl");
        assert_eq!(status["pacerGroup"]["isIn"], true);
        assert!(status["ridingOnAeolia"].as_u64().unwrap() > 100);
    }

    #[test]
    fn pause_holds_the_ride_and_finish_gives_its_summary_and_fit() {
        let mut h = Hosted::new(&setup(true)).unwrap();
        h.manual = Some((180.0, 90.0));
        h.host.world_loaded(1.8e9);
        let mut clock = 0.0;
        ride(&mut h, 90.0, &mut clock);
        let status: serde_json::Value = serde_json::from_str(&h.host.status_json().to_string()).unwrap();
        assert_eq!(status["player"]["currentIndex"], 1, "in the interval at 90 s");
        h.host.command(r#"{"do":"pause"}"#, 1.8e9 + clock).unwrap();
        let before = h.numbers(clock);
        ride(&mut h, 10.0, &mut clock);
        let after = h.numbers(clock);
        assert!(after.paused);
        assert_eq!(before.seconds, after.seconds, "the recording holds while paused");
        h.host.command(r#"{"do":"pause"}"#, 1.8e9 + clock).unwrap();
        ride(&mut h, 5.0, &mut clock);
        assert!(!h.numbers(clock).paused);
        assert!(h.fit(0).is_empty(), "no FIT before the finish");
        h.host.command(r#"{"do":"finish"}"#, 1.8e9 + clock).unwrap();
        let events: serde_json::Value = RideHost::events_json(h.host.take_events());
        let finished = events.as_array().unwrap().iter().find(|e| e["type"] == "finished").expect("finished");
        let summary = &finished["summary"];
        assert_eq!(summary["activity"]["name"], "Test intervals");
        assert_eq!(summary["sessionID"], "s1");
        assert!(summary["activity"]["durationSec"].as_i64().unwrap() >= 90);
        assert_eq!(h.numbers(clock).phase, 2);
        let fit = h.fit(3600);
        assert_eq!(&fit[8..12], b".FIT");
    }

    #[test]
    fn a_ride_under_a_minute_finishes_with_nothing_to_save() {
        let mut h = Hosted::new(&setup(false)).unwrap();
        h.manual = Some((200.0, 88.0));
        h.host.world_loaded(1.8e9);
        let mut clock = 0.0;
        ride(&mut h, 20.0, &mut clock);
        h.host.command(r#"{"do":"finish"}"#, 1.8e9 + clock).unwrap();
        let events = RideHost::events_json(h.host.take_events());
        let finished = events.as_array().unwrap().iter().find(|e| e["type"] == "finished").unwrap().clone();
        assert!(finished["summary"].is_null());
        assert!(h.fit(0).is_empty());
    }

    #[test]
    fn a_trainer_connected_on_manual_power_stays_connected_when_it_takes_over() {
        let mut h = Hosted::new(&setup(false)).unwrap();
        h.manual = Some((200.0, 88.0));
        h.host.world_loaded(1.8e9);
        let mut clock = 0.0;
        ride(&mut h, 5.0, &mut clock);
        h.link.connected(Role::Trainer, "KICKR", &["2AD2".to_string(), "2AD9".to_string()]);
        h.clear_manual();
        let n = h.numbers(clock);
        assert!(!n.manual);
        assert_eq!(n.devices & 1, 1, "the trainer is still connected");
        let mut h = Hosted::new(&setup(false)).unwrap();
        h.manual = Some((200.0, 88.0));
        ride(&mut h, 1.0, &mut clock);
        h.clear_manual();
        assert_eq!(h.numbers(clock).devices & 1, 0);
    }
}
