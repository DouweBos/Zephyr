//! The world never steps: you, the camera and the riders round you move on evenly from frame to frame on Aeolia's own
//! roads, driven as the app drives the ride (uneven display frames, the sim at 20 Hz), alone up a climb and in a group.

use super::*;
use glam::DVec2;

/// Riders are measured where the poser places them, in f64: a step of a few centimetres in a frame is an
/// acceleration of hundreds of m/s², riding on at most a few tens.
const RIDER_ACCELERATION: f64 = 50.0;
/// A group rider lurching this hard in a frame: the sim held them off a wheel or moved them on.
const LURCH: f64 = 100.0;
/// The camera, from its f32 frame: how far a frame strays from the last frame's velocity, over the floats' rounding.
const CAMERA_STEP_M: f32 = 0.02;

fn ground(x: f32, z: f32) -> f32 {
    super::camera_tests::aeolia().height(x as f64, -z as f64) as f32
}

#[derive(Default, Clone, Copy)]
struct Track {
    at: Option<(DVec2, Option<DVec2>)>,
}

impl Track {
    /// The acceleration since the last frame, once there are two velocities to compare.
    fn push(&mut self, p: Option<DVec2>, dt: f64) -> Option<f64> {
        let (out, next) = match (p, self.at) {
            (Some(p), Some((q, v))) => {
                let now = (p - q) / dt;
                // A rider joining or leaving a slot is no step.
                if now.length() > 25.0 { (None, None) } else { (v.map(|v| (now - v).length() / dt), Some((p, Some(now)))) }
            }
            (Some(p), _) => (None, Some((p, None))),
            (None, _) => (None, None),
        };
        self.at = next;
        out
    }
}

/// Your worst acceleration (m/s²), how many times a group rider lurched, and the camera's worst step (m), once settled.
fn worst(ride: &mut LiveRide, frames: usize, mut watts: impl FnMut(&LiveRide) -> f64) -> (f64, usize, f32) {
    // A ProMotion display link under load: frames 8 to 25 ms apart.
    let gaps = [0.0083, 0.0083, 0.0167, 0.0083, 0.025, 0.0083, 0.0125];
    ride.set_camera(CameraMode::Chase);
    let slots = ride.poser.pack.len();
    let mut tracks = vec![Track::default(); slots + 1];
    let mut camera: Option<(glam::Vec3, Option<glam::Vec3>)> = None;
    let mut out = (0f64, 0usize, 0f32);
    for k in 0..frames {
        let dt = gaps[k % gaps.len()];
        ride.manual = Some((watts(ride), 88.0));
        ride.tick(dt);
        ride.frame(dt as f32, &ground);
        let settled = k > 1200;
        let s = &ride.session;
        let you = s.group.you();
        let place = |route: &Route, glide: &super::glide::Glide, lane: &super::glide::Glide, lane_speed: f64, speed: f64| {
            let (d, l) = (glide.shown()?, lane.shown()?);
            let p = lanes::drawn_pose(route, d, l, lane_speed, speed);
            Some(DVec2::new(p.x, p.y))
        };
        let m = &ride.poser.you;
        if let (Some(a), true) = (tracks[0].push(place(&s.route, &m.glide, &m.lane, you.lane_speed, s.speed), dt), settled) {
            out.0 = out.0.max(a);
        }
        let drawn = s.drawn();
        for i in 0..slots {
            let m = &ride.poser.pack[i];
            let p = drawn[i].filter(|d| d.in_group).and_then(|d| place(d.route, &m.glide, &m.lane, d.lane_speed, d.speed));
            if let (Some(a), true) = (tracks[i + 1].push(p, dt), settled) {
                if a > LURCH {
                    out.1 += 1;
                }
            }
        }
        let from = ride.poser.shot.unwrap().from;
        camera = Some(match camera {
            Some((q, v)) => {
                let now = (from - q) / dt as f32;
                if let (Some(v), true) = (v, settled) {
                    out.2 = out.2.max((now - v).length() * dt as f32);
                }
                (from, Some(now))
            }
            None => (from, None),
        });
    }
    out
}

#[test]
fn up_the_alpe_alone_you_and_the_camera_never_step_across() {
    let route = super::camera_tests::route("alpe-dhuez");
    let mut ride = LiveRide::new(route, RideOptions { start_m: 12000.0, day: 9500, ..Default::default() }, &[1.0]);
    let (you, _, camera) = worst(&mut ride, 120 * 25, |_| 266.0);
    assert!(you < RIDER_ACCELERATION, "you lurched at {you} m/s²");
    assert!(camera < CAMERA_STEP_M, "the camera stepped {camera} m in a frame");
}

#[test]
fn in_a_pacers_group_nobody_steps_across() {
    let routes = super::spacing_tests::world_routes();
    let slots = sim::world_riders::DRAWN;
    for (pacer, hour) in [(902i64, 12.0), (902, 9.25), (902, 13.5), (902, 18.5), (900, 18.5), (901, 18.5)] {
        let p = sim::world_riders::pacer(pacer).unwrap();
        let route = routes.iter().find(|r| r.id == p.route_id).unwrap().clone();
        let mut ride = LiveRide::new(route, RideOptions { day: 9500, ..Default::default() }, &vec![1.0; slots + 1]);
        ride.session.second_of_day = hour * 3600.0;
        ride.session.pacer = Some(pacer);
        ride.session.populate(routes.clone());
        let (you, group, camera) = worst(&mut ride, 120 * 40, |ride| {
            let lead = ride.session.group.rider(pacer).map(|r| (r.distance, r.power));
            lead.map_or(200.0, |(d, w)| (w * 0.8 + 25.0 * (d - 7.0 - ride.session.distance)).clamp(40.0, 450.0))
        });
        let name = format!("{} at {hour}h", p.name);
        // Riders still ride into one another and are moved off (a few times a second across the whole group, where
        // the floors and steps of the road's room and the sim's 20 cm shoves made thousands).
        assert!(you < LURCH, "{name}: you lurched at {you} m/s²");
        assert!(group <= 150, "{name}: the group's riders lurched {group} times in 40 s");
        assert!(camera < CAMERA_STEP_M, "{name}'s group: the camera stepped {camera} m");
    }
}

#[test]
fn drawn_places_across_never_step_along_the_road() {
    for id in ["alpe-dhuez", "windmill-run", "polder-ring"] {
        let route = super::camera_tests::route(id);
        for lane in [0.5, 2.0, 3.5] {
            let (mut last, mut step) = (None::<(f64, f64)>, None::<f64>);
            let mut d = 0.0;
            while d < route.length_m().min(15_000.0) {
                let pose = lanes::drawn_pose(&route, d, lane, 0.0, 9.0);
                // Through a gate the rider is cut to the far island, as the camera is.
                if route.gate_at(d).is_some() {
                    (last, step) = (None, None);
                    d += 0.01;
                    continue;
                }
                if let Some((x, y)) = last {
                    let moved = (pose.x - x).hypot(pose.y - y);
                    // Every 1 cm along the road moves the rider about as far as the last: a turnaround's half circle
                    // bends the line, a step jumps it.
                    if let Some(was) = step {
                        assert!((moved - was).abs() < 0.05, "{id}, lane {lane}: at {d:.2} m a 1 cm step moved {moved:.3} m after {was:.3}");
                    }
                    step = Some(moved);
                }
                last = Some((pose.x, pose.y));
                d += 0.01;
            }
        }
    }
}


#[test]
fn through_a_gate_you_ride_on_without_a_pause() {
    let route = super::camera_tests::route("market-to-the-alpe");
    let gate = route.portals_m[0];
    let mut ride = LiveRide::new(route, RideOptions { start_m: gate - 80.0, day: 9500, ..Default::default() }, &[1.0]);
    let mut last: Option<DVec2> = None;
    while ride.session.distance < gate + 40.0 {
        ride.manual = Some((350.0, 88.0));
        ride.tick(1.0 / 60.0);
        ride.frame(1.0 / 60.0, &ground);
        let m = &ride.poser.you;
        let (Some(d), Some(lane)) = (m.glide.shown(), m.lane.shown()) else { continue };
        let p = lanes::drawn_pose(&ride.session.route, d, lane, 0.0, ride.session.speed);
        let p = DVec2::new(p.x, p.y);
        // Every frame moves you on, a frame's riding, except the one cut to the far island.
        if let (Some(q), true) = (last, ride.session.speed > 3.0) {
            let step = (p - q).length();
            assert!(step > ride.session.speed / 60.0 * 0.5 && (step < 0.5 || step > 1000.0), "a step of {step} m at {} m from the gate", d - gate);
        }
        last = Some(p);
    }
}

#[test]
fn the_camera_never_stands_past_a_veil_it_wasnt_carried_through() {
    let route = super::camera_tests::route("market-to-the-alpe");
    let gate = route.portals_m[0];
    let near = route.position(gate + 5.0 - 1e-6);
    let (veil, forward) = (glam::Vec3::new(near.x as f32, near.elevation_m as f32, -near.y as f32), glam::Vec3::new(near.heading.cos() as f32, 0.0, -near.heading.sin() as f32));
    let mut ride = LiveRide::new(route, RideOptions { start_m: gate - 80.0, day: 9500, ..Default::default() }, &[1.0]);
    let (mut last, mut jumps) = (None::<glam::Vec3>, 0);
    while ride.session.distance < gate + 30.0 {
        ride.manual = Some((350.0, 88.0));
        ride.tick(1.0 / 60.0);
        let eye = glam::Vec3::from(ride.frame(1.0 / 60.0, &ground).camera.origin);
        // On the near island the camera stays short of the veil: past it the window is gone and the plaza's spur shows.
        if eye.distance(veil) < 100.0 {
            assert!((eye - veil).dot(forward) < -0.2, "the camera {:.2} m past the veil", (eye - veil).dot(forward));
        }
        if let Some(l) = last {
            let step = eye.distance(l);
            jumps += usize::from(step > 100.0);
            // A frame's riding is some 20 cm here: the cut at the gate's middle moves the camera no further.
            assert!(step > 100.0 || step < 0.4, "the camera stepped {step:.2} m at {:.1} m from the gate", ride.session.distance - gate);
        }
        last = Some(eye);
    }
    assert_eq!(jumps, 1, "carried through once, and on from there without a second step");
}

#[test]
fn the_carried_camera_and_the_window_make_the_same_move_through_each_gate() {
    let world = meshes::World::new(super::camera_tests::built_aeolia());
    let ways = meshes::place::portals::ways(&world);
    for id in ["market-to-the-alpe", "alpe-dhuez", "ventoux-bedoin"] {
        let route = super::camera_tests::route(id);
        for &gate in &route.portals_m {
            let p = route.position(gate - 20.0);
            let way = meshes::place::portals::facing(&ways, p.x, p.y, crate::gates::REACH_M).expect("a gate ahead");
            let (window, carry) = (crate::gates::portal(&way, true).through(), super::gate_view::through(&route, gate));
            for spot in [glam::Vec3::new(p.x as f32, p.elevation_m as f32 + 1.5, -p.y as f32), glam::Vec3::new(p.x as f32 + 3.0, p.elevation_m as f32 + 4.0, -p.y as f32 - 2.0)] {
                let (a, b) = (window.transform_point3(spot), carry.transform_point3(spot));
                assert!(a.distance(b) < 0.05, "{id} gate at {gate}: the window carries {spot} to {a}, the camera to {b}");
            }
        }
    }
}
