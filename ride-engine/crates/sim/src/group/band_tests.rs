//! The lane band on Pinewood Gravel, ported from ZephyrKit's `GroupRideVarietyTests`; `steering` is private, so it lives here.

use super::steering::band;
use crate::surface::RoadSurface;
use std::sync::{Arc, OnceLock};

fn aeolia() -> &'static world::WorldMap {
    static MAP: OnceLock<world::WorldMap> = OnceLock::new();
    MAP.get_or_init(|| {
        let resources = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources");
        let design = world::AeoliaDesign::parse(&std::fs::read_to_string(resources.join("Aeolia/aeolia.json")).unwrap()).unwrap();
        let mut names: Vec<_> = std::fs::read_dir(resources.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        let climbs = names.iter().map(|p| world::climb_data::ClimbData::read(&std::fs::read(p).unwrap()).expect("climb")).collect();
        world::WorldMap::new(Arc::new(world::AeoliaLand::new(design)), climbs, vec![])
    })
}

#[test]
fn two_abreast_on_the_road_single_file_on_gravel_and_narrowing_ahead_of_it() {
    let route = world::route_library::by_id(aeolia(), "pinewood-gravel").expect("pinewood-gravel");
    let gravel = route.surfaces.iter().find(|s| s.surface == RoadSurface::Gravel && s.length_m() > 800.0).expect("a gravel track");
    assert_eq!(band(&route, 100.0, 0.0).abreast(), 2);
    assert_eq!(band(&route, gravel.start_m + 300.0, 0.0).abreast(), 1);
    // Lookahead: the band narrows before the track does.
    assert_eq!(band(&route, gravel.start_m - 20.0, 30.0).abreast(), 1);
}
