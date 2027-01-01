//! Summit Isle and the classic climbs moored behind its gates (spec/composites/climb-islands.md,
//! spec/composites/aeolia-world-design.md), on the shipped design.
use std::path::PathBuf;
use std::sync::{Arc, OnceLock};
use world::climb_data::ClimbData;
use world::land::EXTENT;
use world::{route_library, AeoliaDesign, AeoliaLand, WorldMap};

const RESOURCES: &str = "../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources";

fn map() -> &'static WorldMap {
    static MAP: OnceLock<WorldMap> = OnceLock::new();
    MAP.get_or_init(|| {
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join(RESOURCES);
        let design = AeoliaDesign::parse(&std::fs::read_to_string(root.join("Aeolia/aeolia.json")).unwrap()).unwrap();
        let mut names: Vec<_> = std::fs::read_dir(root.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        let climbs = names.iter().map(|p| ClimbData::read(&std::fs::read(p).unwrap()).unwrap()).collect();
        WorldMap::new(Arc::new(AeoliaLand::new(design)), climbs, vec![])
    })
}

const HUB: [&str; 4] = ["ventoux-bedoin", "alpe-dhuez", "stelvio-prato", "koppenberg"];

#[test]
fn each_climb_is_an_island_of_its_own() {
    let m = map();
    let ids: Vec<&str> = m.islands.iter().map(|i| i.id.as_str()).collect();
    assert_eq!(ids, HUB, "moored in the hub's order");
    for (k, a) in m.islands.iter().enumerate() {
        assert!(a.min_y > EXTENT.max_y, "{} lies north of Aeolia's sea", a.id);
        for b in &m.islands[k + 1..] {
            assert!(a.max_x < b.min_x, "{} and {} each have their own sea", a.id, b.id);
        }
        // Only its own roads touch it: none comes from Aeolia or another island.
        let own = |j: &str| j.starts_with(&a.id);
        for r in &m.roads {
            assert_eq!(own(&r.from), own(&r.to), "{} joins {} to {}", r.name, r.from, r.to);
        }
    }
}

#[test]
fn summit_isles_gates_lead_to_each_climb_in_order() {
    let m = map();
    let plaza = m.junction("gate-plaza").expect("the plaza");
    let mut last = f64::NEG_INFINITY;
    for id in HUB {
        let gate = m.junction(&format!("gate-{id}")).expect("a gate per climb");
        let way = (gate.y - plaza.y).atan2(gate.x - plaza.x);
        let around = (way - std::f64::consts::FRAC_PI_2).rem_euclid(2.0 * std::f64::consts::PI);
        assert!(around > last, "{id}'s gate stands on round the plaza from the one before");
        last = around;
        assert!(((gate.x - plaza.x).hypot(gate.y - plaza.y) - world::hub::LANE_M).abs() < 1.0);
        let into = m.portals.iter().find(|p| p.from == format!("gate-{id}")).expect("its portal");
        assert_eq!(into.to, format!("{id}-foot"));
        let back = m.portals.iter().find(|p| p.to == format!("gate-{id}")).expect("its return portal");
        assert_eq!(back.from, format!("{id}-summit-gate"));
        let run_out = m.roads.iter().find(|r| r.from == format!("{id}-top") && r.to == back.from).expect("a run-out past the top");
        assert!((run_out.length_m() - world::hub::RUN_OUT_M).abs() < 1.0);
    }
    assert_eq!(m.portals.len(), 2 * HUB.len());
}

#[test]
fn a_route_through_a_gate_runs_on_level() {
    let m = map();
    let route = route_library::by_id(m, "market-to-the-alpe").expect("it resolves");
    assert_eq!(route.portals_m.len(), 2, "in through the Alpe's gate and back out of its return gate");
    let foot = m.junction("alpe-dhuez-foot").unwrap();
    let gate = m.junction("gate-alpe-dhuez").unwrap();
    let p = route.portals_m[0];
    let (near, far) = (route.position(p + 4.9), route.position(p + 5.1));
    assert!((near.x - gate.x).hypot(near.y - gate.y) < 6.0, "the first half of the gate is the plaza's");
    assert!((far.x - foot.x).hypot(far.y - foot.y) < 6.0, "the second half is the climb's foot");
    assert_eq!(route.position(p + 2.0).elevation_m, route.position(p).elevation_m, "the gate is level");
    for d in [p - 30.0, p - 5.0, p, p + 5.0, p + 9.0, p + 20.0] {
        assert!(route.grade(d).abs() < 0.2, "no step in the grade at {d}: {}", route.grade(d));
    }
    // The climb is ridden as itself, and the gates don't count as climbing.
    let island = &m.islands[1];
    let real = island.climb.road[island.climb.road.len() - 1].elevation_m - island.climb.road[0].elevation_m;
    assert!(route.gain_m() > real * 0.95 && route.gain_m() < real + 400.0, "gain {} for the Alpe's {}", route.gain_m(), real);
    assert!(route.segments.iter().any(|s| s.segment.id == "alpe-dhuez"));
}

#[test]
fn a_profile_draws_a_gate_as_a_level_join() {
    let route = route_library::by_id(map(), "market-to-the-alpe").unwrap();
    // Every 10 m the profile moves no more than the steepest road does, gates included, and climbs the Alpe's height.
    let heights: Vec<f64> = (0..(route.length_m() / 10.0) as usize).map(|k| route.profile_elevation(k as f64 * 10.0)).collect();
    let step = heights.windows(2).map(|w| (w[1] - w[0]).abs()).fold(0.0, f64::max);
    assert!(step < 2.5, "a {step} m step");
    let rise = heights.iter().cloned().fold(f64::MIN, f64::max) - heights[0];
    assert!(rise > 1_000.0, "climbs {rise} m");
    // Either side of a gate the profile is the road's own shape: its grade reads as the road's.
    let p = route.portals_m[0];
    for d in [p - 100.0, p + 200.0] {
        let (a, b) = (route.profile_elevation(d) - route.profile_elevation(d + 50.0), route.elevation(d) - route.elevation(d + 50.0));
        assert!((a - b).abs() < 1e-6, "at {d}");
    }
}

#[test]
fn a_classic_climbs_route_starts_at_its_foot_and_comes_back_through_its_gates() {
    let m = map();
    for id in HUB {
        let route = route_library::by_id(m, id).expect("a route per climb");
        let foot = m.junction(&format!("{id}-foot")).unwrap();
        let start = route.position(0.0);
        assert!((start.x - foot.x).hypot(start.y - foot.y) < 1.0, "{id} starts at its foot");
        assert!(route.is_loop);
        assert_eq!(route.portals_m.len(), 2, "{id}: the return gate, then its gate back to the foot");
        assert_eq!(route.portals_m[1], route.length_m() - world::route::SPACING, "{id} laps through its gate");
        let climb = m.roads.iter().find(|r| r.from == foot.id && r.to == format!("{id}-top")).unwrap();
        let expected = climb.length_m() + world::hub::RUN_OUT_M + 2.0 * world::hub::LANE_M + 2.0 * world::hub::GATE_M;
        assert!((route.length_m() - expected).abs() < expected * 0.01, "{id}: {} for {expected}", route.length_m());
    }
    // `-ZephyrRoute alpe-dhuez -ZephyrRouteKm 12` starts up the hairpins on the island itself.
    let alpe = route_library::by_id(m, "alpe-dhuez").unwrap();
    let at = alpe.position(12_000.0);
    assert!(m.islands[1].contains(at.x, at.y));
    assert!(at.elevation_m > alpe.position(0.0).elevation_m + 800.0, "{} over {}", at.elevation_m, alpe.position(0.0).elevation_m);
}

#[test]
fn the_summit_bridge_is_a_deck_over_the_sea() {
    let m = map();
    let bridge = m.roads.iter().find(|r| r.name == "Summit Bridge").expect("the bridge");
    assert!(m.decks.contains_key(&bridge.id));
    assert!(bridge.is_bridge(bridge.length_m() / 2.0));
    let middle = bridge.samples[bridge.samples.len() / 2];
    assert!(m.terrain(middle.x, middle.y) < 0.0, "the sea stays under its deck");
    assert!(middle.elevation_m > 8.0);
}

#[test]
fn the_paving_through_both_gates_of_a_way_is_the_same_and_level() {
    use world::road::{Road, ROAD_HALF_WIDTH};
    use world::surface::RoadSurface;
    let m = map();
    // A road's paving as it leaves a gate: (half width, surface, drawn as the gate's, shoulder, height) every metre
    // of the gate's 10 m, measured from the gate on along it.
    let paving = |road: &Road, at_end: bool| -> Vec<(f64, RoadSurface, bool, f64, f64)> {
        (0..=10)
            .map(|k| {
                let d = k as f64 * 0.98;
                let along = if at_end { road.length_m() - d - 0.01 } else { d + 0.01 };
                let s = road.stretch(along).expect("a stretch");
                (road.half_width_at(along), s.surface, s.gate, road.shoulder_at(along), road.elevation(along))
            })
            .collect()
    };
    let spur = |j: &str| m.roads.iter().find(|r| r.name.ends_with("Spur") && (r.from == j || r.to == j)).unwrap();
    assert_eq!(m.portals.len(), 2 * HUB.len());
    for p in &m.portals {
        let into = m.roads.iter().find(|r| r.to == p.from && !r.name.ends_with("Spur")).unwrap();
        let out_is_plaza = m.portals.iter().any(|q| q.from == p.to);
        let out = m.roads.iter().find(|r| if out_is_plaza { r.to == p.to } else { r.from == p.to } && !r.name.ends_with("Spur")).unwrap();
        let ends = [
            (paving(into, true), into.name.as_str()),
            (paving(out, out_is_plaza), out.name.as_str()),
            (paving(spur(&p.from), spur(&p.from).from != p.from), "the near spur"),
            (paving(spur(&p.to), spur(&p.to).from != p.to), "the far spur"),
        ];
        let reference = &ends[0].0;
        // The same height at the join: each road meets its gate at the gate's own height.
        let height = |j: &str| m.junctions.iter().find(|x| x.id == j).unwrap().elevation_m;
        assert!((ends[0].0[0].4 - height(&p.from)).abs() < 0.01 && (ends[1].0[0].4 - height(&p.to)).abs() < 0.01, "{} meets its gates level", p.name);
        for (ride, name) in &ends {
            for (k, (a, b)) in ride.iter().zip(reference.iter()).enumerate() {
                assert!((a.0 - ROAD_HALF_WIDTH).abs() < 1e-9 && a.1 == RoadSurface::Asphalt && a.2, "{}: {name} at {k} m is {a:?}", p.name);
                assert!((a.0 - b.0).abs() < 1e-9 && a.1 == b.1 && a.2 == b.2 && (a.3 - b.3).abs() < 1e-9, "{}: {name} at {k} m differs", p.name);
                // Level through the gate: the same height as at the frame, so the join has no step or kink.
                // Level through the gate (the feet's real roads rise at most 6 cm in it), so the join has no step or kink.
                assert!((a.4 - ride[0].4).abs() < 0.08, "{}: {name} climbs {:.2} m in its first {k} m", p.name, a.4 - ride[0].4);
            }
        }
    }
}
