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
fn two_abreast_in_the_ruts_single_file_on_narrow_track() {
    let mut route = world::route_library::by_id(aeolia(), "pinewood-gravel").expect("pinewood-gravel");
    let track = route.surfaces.iter().find(|s| s.surface == RoadSurface::Hardpack && s.length_m() > 800.0).expect("a doubletrack");
    let (start, end) = (track.start_m, track.end_m);
    let middle = start + 300.0;
    assert_eq!(band(&route, 100.0, 0.0).abreast(), 2);
    // On the doubletrack the pair rides its two ruts, either side of the grass crown.
    let ruts = band(&route, middle, 0.0);
    let shift = route.lane_shift(middle);
    assert_eq!(ruts.abreast(), 2);
    assert!((ruts.left - (shift - super::steering::RUT_M)).abs() < 1e-9 && (ruts.right - (shift + super::steering::RUT_M)).abs() < 1e-9);
    // The same stretch as a narrow track files the group down its one line, narrowing ahead of it.
    for s in route.surfaces.iter_mut().filter(|s| s.start_m >= start && s.end_m <= end) {
        s.track = crate::surface::TRACK_NARROW;
        s.half_width = 1.0;
    }
    assert_eq!(band(&route, middle, 0.0).abreast(), 1);
    assert_eq!(band(&route, start - 20.0, 30.0).abreast(), 1);
}
