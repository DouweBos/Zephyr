//! Gravel grades and track classes (spec/composites/aeolia-world-design.md, spec/engine/ride-simulation.md), on the
//! shipped design's Pine Road: a doubletrack of hardpack with a chunky stretch and a ford over Pine Brook.
use std::path::PathBuf;
use std::sync::{Arc, OnceLock};
use world::climb_data::ClimbData;
use world::road::Road;
use world::surface::{RoadSurface, Tyres, TRACK_DOUBLE};
use world::{AeoliaDesign, AeoliaLand, WorldMap};

fn repo() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

fn map() -> &'static WorldMap {
    static M: OnceLock<WorldMap> = OnceLock::new();
    M.get_or_init(|| {
        let dir = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Climbs");
        let mut names: Vec<_> = std::fs::read_dir(dir).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        let climbs = names.iter().map(|p| ClimbData::read(&std::fs::read(p).unwrap()).unwrap()).collect();
        let text = std::fs::read_to_string(repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json")).unwrap();
        WorldMap::new(Arc::new(AeoliaLand::new(AeoliaDesign::parse(&text).unwrap())), climbs, vec![])
    })
}

fn pine_road() -> &'static Road {
    map().roads.iter().find(|r| r.name == "Pine Road").unwrap()
}

#[test]
fn a_tracks_grade_and_class_lay_its_surface_and_width() {
    let road = pine_road();
    let gravel: Vec<_> = road.surfaces.iter().filter(|s| s.surface.is_gravel()).collect();
    assert!(!gravel.is_empty());
    // Every gravel stretch is the doubletrack's 3.6 m; its paved ends keep the lane's width and no track.
    for s in &gravel {
        assert_eq!(s.track, TRACK_DOUBLE, "{s:?}");
        assert!((s.half_width - 1.8).abs() < 1e-9, "{s:?}");
    }
    assert!(road.surfaces.iter().filter(|s| !s.surface.is_gravel()).all(|s| s.track == 0));
    // The road's grade end to end, with its named chunky stretch laid over it.
    let metres = |surface| road.surfaces.iter().filter(|s| s.surface == surface).map(|s| s.end_m - s.start_m).sum::<f64>();
    assert!(metres(RoadSurface::Hardpack) > 3000.0);
    assert!(metres(RoadSurface::Chunky) > 500.0);
    assert!(road.surfaces.iter().any(|s| s.surface == RoadSurface::Chunky && s.name.as_deref() == Some("Pinewood Rocks")));
    assert_eq!(metres(RoadSurface::Gravel), 0.0);
    // The ford: the road dips into Pine Brook instead of bridging it.
    assert_eq!(road.fords.len(), 1);
    let (a, b) = road.fords[0];
    assert!(b > a && road.surface_at((a + b) / 2.0).is_gravel());
}

#[test]
fn each_grade_rolls_by_its_tyres() {
    use RoadSurface::*;
    let road = |s: RoadSurface| s.crr_on(Tyres::Road);
    let wide = |s: RoadSurface| s.crr_on(Tyres::Gravel);
    // The rougher the grade the harder it rolls, on either tyre; sand hardest.
    for pair in [Hardpack, Gravel, Forest, Chunky, Sand].windows(2) {
        assert!(road(pair[0]) < road(pair[1]) && wide(pair[0]) < wide(pair[1]), "{pair:?}");
    }
    assert_eq!([road(Hardpack), road(Gravel), road(Forest), road(Chunky), road(Sand)], [0.008, 0.012, 0.013, 0.020, 0.060]);
    assert_eq!([wide(Hardpack), wide(Gravel), wide(Forest), wide(Chunky), wide(Sand)], [0.006, 0.009, 0.010, 0.014, 0.042]);
    // Gravel tyres give up a quarter more on everything else.
    for s in [Asphalt, Worn, Cobbles, Concrete] {
        assert!((wide(s) - road(s) * 1.25).abs() < 1e-12, "{s:?}");
    }
    // Sand mostly sinks rather than shakes: only a fifth of its excess is vibration.
    assert!((Sand.vibration_crr_on(Tyres::Road) - (0.060 - Asphalt.crr()) * 0.2).abs() < 1e-12);
    assert!((Chunky.vibration_crr_on(Tyres::Road) - (0.020 - Asphalt.crr())).abs() < 1e-12);
}
