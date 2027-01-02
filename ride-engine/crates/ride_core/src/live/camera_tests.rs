//! The ride's cameras on Aeolia's own roads and hills (ported from the app's `RideCameraTests`): the chase framing,
//! the rider's eye and its bob, roadside cameras leapfrogging, the drone's lap, and none under or behind a hill.

use super::camera::{clear, right_of, CameraMode, CameraRig, Shot, Subject, DRONE_HEIGHT, UP};
use super::pose::placement;
use glam::{Vec2, Vec3};
use sim::route::Route;
use std::sync::OnceLock;

/// Aeolia as the app builds it from the repository's design and climbs.
pub(super) fn aeolia() -> &'static world::WorldMap {
    static MAP: OnceLock<world::WorldMap> = OnceLock::new();
    MAP.get_or_init(built_aeolia)
}

/// Aeolia with its climbs, built afresh.
pub(super) fn built_aeolia() -> world::WorldMap {
    let repo = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..");
    let resources = repo.join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let design = world::AeoliaDesign::parse(&std::fs::read_to_string(resources.join("Aeolia/aeolia.json")).unwrap()).unwrap();
    let mut names: Vec<_> = std::fs::read_dir(resources.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
    names.sort();
    let climbs = names.iter().map(|p| world::climb_data::ClimbData::read(&std::fs::read(p).unwrap()).expect("climb")).collect();
    world::WorldMap::new(std::sync::Arc::new(world::AeoliaLand::new(design)), climbs, vec![])
}

pub(super) fn route(id: &str) -> Route {
    world::route_library::by_id(aeolia(), id).unwrap_or_else(|| panic!("no route {id}"))
}

fn ground(x: f32, z: f32) -> f32 {
    aeolia().height(x as f64, -z as f64) as f32
}

fn road(route: &Route, d: f64) -> Vec3 {
    let p = route.position(d);
    Vec3::new(p.x as f32, p.elevation_m as f32, -p.y as f32)
}

/// The rider seated on the middle of the road at `d`, as the poser frames them.
fn subject(route: &Route, d: f64, speed: f64, cadence: f64, crank: f32, standing: f32) -> Subject<'_> {
    let here = route.position(d);
    let (position, _) = placement(route.rider_pose(d, 0.0, 0.0, speed));
    Subject {
        route,
        distance: d,
        position,
        forward: Vec3::new(here.heading.cos() as f32, 0.0, -here.heading.sin() as f32),
        right: right_of(here.heading),
        lane: 0.0,
        crank,
        cadence,
        standing,
        sprint: 0.0,
        lean: 0.0,
        frame_scale: 1.0,
    }
}

fn shot(rig: &mut CameraRig, route: &Route, d: f64, speed: f64, dt: f32) -> Shot {
    rig.shot(&subject(route, d, speed, 85.0, 0.0, 0.0), dt, 56.0, &ground)
}

fn rig(mode: CameraMode) -> CameraRig {
    let mut rig = CameraRig::new();
    rig.set_mode(mode);
    rig
}

fn look(s: &Shot) -> Vec3 {
    (s.look - s.from).normalize()
}

fn flat(v: Vec3) -> Vec2 {
    Vec2::new(v.x, v.z)
}

#[test]
fn the_riders_eye_looks_down_the_road_from_the_head() {
    let polder = route("polder-loop");
    let s = shot(&mut rig(CameraMode::FirstPerson), &polder, 3000.0, 8.0, 1.0);
    let (here, bike) = (road(&polder, 3000.0), subject(&polder, 3000.0, 8.0, 85.0, 0.0, 0.0).position);
    let height = s.from.y - here.y;
    assert!(height > 1.5 && height < 1.85, "at the head: {height}");
    assert!(flat(s.from).distance(flat(bike)) < 0.5, "over the bike");
    let ahead = (road(&polder, 3020.0) - here).normalize();
    let l = look(&s);
    assert!(flat(l).dot(flat(ahead)) > 0.8, "down the road");
    assert!(l.y < -0.3 && l.y > -0.5, "tipped down to the road and the bars: {}", l.y);
    assert_eq!(s.field_of_view, 80.0);
}

/// JOIN's framing: behind and over the rider, the rider whole in the bottom half; up a climb it tips up with the road.
#[test]
fn the_chase_camera_frames_the_road_from_behind_and_above() {
    let polder = route("polder-loop");
    let s = shot(&mut rig(CameraMode::Chase), &polder, 3000.0, 8.0, 1.0);
    let bike = subject(&polder, 3000.0, 8.0, 85.0, 0.0, 0.0).position;
    let ahead = flat(road(&polder, 3010.0) - road(&polder, 3000.0)).normalize();
    let back = flat(bike - s.from).dot(ahead);
    assert!(back > 4.0 && back < 4.8, "behind: {back}");
    assert!(s.from.y - bike.y > 1.9 && s.from.y - bike.y < 2.3, "over the helmet: {}", s.from.y - bike.y);
    let l = look(&s);
    let pitch = 11.0f32.to_radians();
    assert!((l.y.asin() + pitch).abs() < 0.03, "tipped down to the road: {}", l.y.asin());
    assert_eq!(s.field_of_view, 46.0);
    // The rider's wheels stand in the frame's bottom half: below the middle, above the bottom edge.
    let half = (46.0f32 / 2.0).to_radians();
    let to_wheel = (bike - s.from).normalize();
    let below = (-to_wheel.y).asin() - (-l.y).asin();
    assert!(below > 0.0 && below < half, "wheels in frame: {below}");

    let alpe = route("alpe-dhuez");
    let steep = (0..=120).map(|k| 3000.0 + k as f64 * 50.0).find(|&d| alpe.smoothed_grade(d, 16.0) > 0.07).expect("a steep stretch");
    let climbing = shot(&mut rig(CameraMode::Chase), &alpe, steep, 4.0, 1.0);
    assert!(look(&climbing).y > l.y + 0.04, "tipped up the climb with the road");
}

#[test]
fn the_riders_eye_bobs_with_the_pedal_stroke_and_more_out_of_the_saddle() {
    let polder = route("polder-loop");
    let mut rig = rig(CameraMode::FirstPerson);
    let mut height = |crank: f32, cadence: f64, standing: f32| {
        let mut s = subject(&polder, 3000.0, 8.0, cadence, crank, standing);
        (s.position, s.forward, s.right) = (Vec3::ZERO, Vec3::new(0.0, 0.0, -1.0), Vec3::X);
        rig.shot(&s, 1.0, 56.0, &ground).from.y
    };
    let q = std::f32::consts::FRAC_PI_4;
    let seated = (height(q, 90.0, 0.0) - height(3.0 * q, 90.0, 0.0)).abs();
    let standing = (height(q, 70.0, 1.0) - height(3.0 * q, 70.0, 1.0)).abs();
    assert!(seated > 0.005 && seated < 0.012, "{seated}");
    assert!(standing > 0.03, "{standing}");
    assert_eq!(height(q, 0.0, 0.0), height(3.0 * q, 0.0, 0.0), "still when coasting");
}

#[test]
fn roadside_cameras_stand_ahead_off_the_road_and_leapfrog_once_passed() {
    let hills = route("beech-hills");
    let mut rig = rig(CameraMode::Roadside);
    let dt = 1.0 / 60.0;
    let first = shot(&mut rig, &hills, 6000.0, 8.0, dt).from;
    // Ahead of the rider, at the road's edge, at a tripod's height.
    let range = first.distance(road(&hills, 6000.0));
    assert!(range > 15.0 && range < 70.0, "{range}");
    assert!(first.y - ground(first.x, first.z) > 1.2);
    let nearest = (0..=150).map(|k| flat(first).distance(flat(road(&hills, 5950.0 + k as f64)))).fold(f32::MAX, f32::min) as f64;
    let half = hills.half_width(6030.0);
    assert!(nearest > half - 1.0 && nearest < half + 0.2, "{nearest} from a {half} m half-width");
    // It stays put while the rider comes by, until they're past it, when the next one is set up further on.
    let mut d = 6000.0;
    let mut now = first;
    while now.distance(first) < 0.01 && d < 6200.0 {
        d += 0.5;
        now = shot(&mut rig, &hills, d, 8.0, dt).from;
    }
    assert!(d > 6015.0, "{d}");
    assert!(now.distance(road(&hills, d)) > 15.0);
    assert!((now - road(&hills, d)).dot(road(&hills, d + 10.0) - road(&hills, d)) > 0.0, "ahead again");
}

#[test]
fn the_drone_circles_high_over_the_road() {
    let hills = route("beech-hills");
    let mut rig = rig(CameraMode::Drone);
    let dt = 1.0 / 60.0;
    let start = shot(&mut rig, &hills, 6000.0, 8.0, dt).from;
    assert!(start.y - road(&hills, 6000.0).y >= DRONE_HEIGHT - 0.5, "{}", start.y - road(&hills, 6000.0).y);
    let mut later = start;
    for k in 1..=600 {
        later = shot(&mut rig, &hills, 6000.0 + k as f64 * 0.1, 8.0, dt).from;
    }
    // Round the rider as posed (on the drawn curve), which a bend can set a metre or two off the route's samples.
    let seat = |d: f64| subject(&hills, d, 8.0, 85.0, 0.0, 0.0).position;
    let a = flat(start - seat(6000.0)).normalize();
    let b = flat(later - seat(6060.0)).normalize();
    let turned = a.dot(b).clamp(-1.0, 1.0).acos();
    assert!((turned - 2.0 * std::f32::consts::PI * 10.0 / 120.0).abs() < 0.05, "a twelfth of a lap in 10 s: {turned}");
}

/// Over the polder's poplars (up to about 21 m) and near enough that a bunch 15 m long fills a third of the frame.
#[test]
fn the_drone_frames_the_bunch_from_over_the_trees() {
    let polder = route("polder-loop");
    let mut rig = rig(CameraMode::Drone);
    for k in 0..240 {
        let d = 2000.0 + k as f64 * 0.5;
        let s = shot(&mut rig, &polder, d, 8.0, 1.0 / 30.0);
        let rider = road(&polder, d);
        assert!(s.from.y - rider.y > 24.0, "under the crowns: {}", s.from.y - rider.y);
        let across = 2.0 * s.from.distance(rider + UP) * (s.field_of_view.to_radians() / 2.0).tan() * 16.0 / 9.0;
        assert!(15.0 / across > 0.33, "the bunch too small: {across} m across");
    }
}

/// Up the hairpins and over the passes, every camera stays over the ground with no hillside between it and the rider.
#[test]
fn no_camera_goes_under_the_ground_or_behind_a_hill() {
    let climbs = [("alpe-dhuez", 2000.0, 14_000.0), ("high-passes", 8000.0, 16_000.0)];
    for mode in CameraMode::ALL {
        for (id, from, to) in climbs {
            let r = route(id);
            let mut rig = rig(mode);
            let mut d = from;
            while d <= to {
                let at = shot(&mut rig, &r, d, 6.0, 1.0 / 30.0).from;
                let rider = road(&r, d) + UP;
                assert!(at.y > ground(at.x, at.z) + 0.3, "{mode:?} under the ground at {id} {d}");
                if mode != CameraMode::FirstPerson {
                    assert!(clear(at, rider, &ground), "{mode:?} behind the hill at {id} {d}");
                }
                d += 750.0;
            }
        }
    }
}

#[test]
fn the_camera_cuts_through_a_gate_and_the_far_island_streams_in_first() {
    let route = route("market-to-the-alpe");
    let gate = route.portals_m[0];
    let far = route.position(gate + 10.0);
    let mut poser = super::pose::Poser::new(&[1.0]);
    let mut beyond_before = None;
    let mut d = gate - 700.0;
    while d < gate + 60.0 {
        let s = subject(&route, d, 10.0, 85.0, 0.0, 0.0);
        poser.through_gates(&route, d);
        let shot = poser.rig.shot(&s, 1.0 / 60.0, 56.0, &ground);
        // Never further from the rider than a chase camera sits, whichever side of the gate.
        assert!(shot.from.distance(s.position) < 12.0, "camera {} m off at {d}", shot.from.distance(s.position));
        if d > gate - 590.0 && d < gate {
            beyond_before = beyond_before.or(poser.beyond);
        }
        d += 10.0 / 60.0;
    }
    let (bx, by) = beyond_before.expect("the far side streams in before the gate");
    assert!((bx - far.x).hypot(by - far.y) < 1.0);
    assert!(poser.beyond.is_none_or(|b| b != (bx, by)), "past the gate it no longer asks for it");
    // Nobody leans into the jump to another island: the lane runs straight into its gate.
    for k in -20..12 {
        let c = super::posture::curvature(&route, gate + k as f64, 6.0);
        assert!(c.abs() < 0.01, "curvature {c} at {k} m from the gate");
    }
}

/// Aeolia with the test tunnel's road (`ride-engine/tests/tunnels/ridgeway.json`), and the route along it.
fn tunnelled() -> &'static (world::WorldMap, Route) {
    static T: OnceLock<(world::WorldMap, Route)> = OnceLock::new();
    T.get_or_init(|| {
        let repo = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..");
        let resources = repo.join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
        let mut design: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(resources.join("Aeolia/aeolia.json")).unwrap()).unwrap();
        let road = serde_json::from_str(&std::fs::read_to_string(repo.join("ride-engine/tests/tunnels/ridgeway.json")).unwrap()).unwrap();
        design["roads"].as_array_mut().unwrap().push(road);
        let mut names: Vec<_> = std::fs::read_dir(resources.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        let climbs = names.iter().map(|p| world::climb_data::ClimbData::read(&std::fs::read(p).unwrap()).unwrap()).collect();
        let design = world::AeoliaDesign::parse(&design.to_string()).unwrap();
        let map = world::WorldMap::new(std::sync::Arc::new(world::AeoliaLand::new(design)), climbs, vec![]);
        let entry = world::route_library::Entry { id: "t".into(), name: "t".into(), style: Default::default(), stops: vec!["ridge-foot".into(), "north-bay".into()] };
        let route = world::route_library::from_entry(&map, &entry).unwrap();
        (map, route)
    })
}

fn tunnel_ground(x: f32, z: f32) -> f32 {
    tunnelled().0.height(x as f64, -z as f64) as f32
}

#[test]
fn the_chase_camera_stays_under_a_tunnels_roof() {
    let route = &tunnelled().1;
    let t = route.tunnels[0].clone();
    let mut rig = rig(CameraMode::Chase);
    let mut d = t.start_m - 60.0;
    while d < t.end_m {
        let s = subject(route, d, 10.0, 85.0, 0.0, 0.0);
        let shot = rig.shot(&s, 1.0 / 60.0, 56.0, &tunnel_ground);
        if d > t.start_m + 10.0 {
            let road = road(route, d - 4.4);
            assert!(shot.from.y < road.y.max(s.position.y) + world::tunnel::CROWN_M as f32 - 0.9, "over the roof at {d}: {:.1} m up", shot.from.y - road.y);
            assert!(shot.from.y > s.position.y + 0.5, "in the road at {d}");
            assert!(flat(shot.from - road).length() < 3.2, "in the wall at {d}");
            assert!(look(&shot).dot(s.forward) > 0.8);
        }
        d += 10.0 / 6.0;
    }
}

#[test]
fn outside_cameras_come_down_to_the_chase_in_a_tunnel() {
    let route = &tunnelled().1;
    let t = route.tunnels[0].clone();
    for mode in [CameraMode::Drone, CameraMode::High, CameraMode::Side, CameraMode::Roadside] {
        let mut rig = rig(mode);
        let mut chase = super::camera::CameraRig::new();
        for d in [t.start_m - 100.0, t.start_m - 10.0, (t.start_m + t.end_m) / 2.0, t.end_m + 100.0] {
            let s = subject(route, d, 10.0, 85.0, 0.0, 0.0);
            let shot = rig.shot(&s, 1.0 / 60.0, 56.0, &tunnel_ground);
            let inside = d > t.start_m - 20.0 && d < t.end_m;
            if inside {
                chase.cut();
                let expected = chase.shot(&s, 1.0 / 60.0, 56.0, &tunnel_ground);
                assert!(shot.from.distance(s.position) < 6.0, "{mode:?} {:.1} m off at {d}", shot.from.distance(s.position));
                assert!(shot.from.distance(expected.from) < 4.0 || shot.from.y < s.position.y + 6.0, "{mode:?} isn't the chase at {d}");
            } else if mode != CameraMode::Roadside {
                assert!(shot.from.distance(s.position) > 3.0, "{mode:?} still down at {d}");
            }
            assert_eq!(rig.mode, mode, "the chosen camera stays chosen");
        }
    }
}

#[test]
fn the_chase_rides_out_of_a_tunnel_without_a_jump() {
    let route = &tunnelled().1;
    let t = route.tunnels[0].clone();
    let mut rig = rig(CameraMode::Chase);
    let (mut d, mut last): (f64, Option<Vec3>) = (t.end_m - 30.0, None);
    while d < t.end_m + 40.0 {
        let s = subject(route, d, 10.0, 85.0, 0.0, 0.0);
        let shot = rig.shot(&s, 1.0 / 60.0, 56.0, &tunnel_ground);
        assert!(shot.from.y < s.position.y + 4.0, "lifted {:.1} m over the rider {:.1} m past the end", shot.from.y - s.position.y, d - t.end_m);
        if let Some(l) = last {
            assert!(shot.from.distance(l) < 0.6, "a {:.1} m jump {:.1} m past the end", shot.from.distance(l), d - t.end_m);
        }
        last = Some(shot.from);
        d += 10.0 / 60.0;
    }
}
