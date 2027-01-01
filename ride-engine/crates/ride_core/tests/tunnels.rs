//! The web lights a tunnel from the ride's route (spec/composites/tunnels.md): the same bore the world's tunnel gives.

use std::path::PathBuf;

#[test]
fn a_routes_tunnels_light_as_the_worlds_do() {
    let repo = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..");
    let res = repo.join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let mut design: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(res.join("Aeolia/aeolia.json")).unwrap()).unwrap();
    let road = serde_json::from_str(&std::fs::read_to_string(repo.join("ride-engine/tests/tunnels/ridgeway.json")).unwrap()).unwrap();
    design["roads"].as_array_mut().unwrap().push(road);
    let mut names: Vec<_> = std::fs::read_dir(res.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
    names.sort();
    let climbs: Vec<Vec<u8>> = names.iter().map(|p| std::fs::read(p).unwrap()).collect();
    let w = ride_core::meshes::World::from_design(&design.to_string(), &climbs).unwrap();
    let route = w.route("stops:ridge-foot,north-bay").unwrap();
    let (worlds, routes) = (ride_core::tunnels::bores(&w), ride_core::tunnels::bores_on_route(&route));
    assert_eq!((worlds.len(), routes.len()), (1, 1));
    let (a, b) = (&worlds[0], &routes[0]);
    assert!((a.length_m - b.length_m).abs() < 1.0 && a.style == b.style);
    assert!((a.clear_half_m - b.clear_half_m).abs() < 1.5, "{} {}", a.clear_half_m, b.clear_half_m);
    for along in [0.0, a.length_m / 2.0, a.length_m] {
        assert!(a.at(along).distance(b.at(along)) < 1.0, "{along}: {} {}", a.at(along), b.at(along));
    }
}
