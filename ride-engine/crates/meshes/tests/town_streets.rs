//! What makes a town read as one (spec `zephyr-world.md`): a boulevard's red cycle lanes, kerbs and footpaths only on
//! its town stretches, a main road with grey edge lines out of town.

mod common;

use common::*;
use meshes::pieces::{self, ChangeKind};
use meshes::road_profile::drawn_class;
use world::road::RoadClass;

#[test]
fn a_boulevard_is_kerbed_and_red_only_in_town() {
    let w = world();
    let mut country = 0.0;
    for r in w.map.roads.iter().filter(|r| r.road_class == RoadClass::Boulevard) {
        for s in &r.surfaces {
            let class = drawn_class(r, (s.start_m + s.end_m) / 2.0);
            assert_eq!(class == RoadClass::Boulevard, s.town, "{} at {:.0} m", r.name, s.start_m);
            if !s.town {
                country += s.length_m();
            }
        }
    }
    assert!(country > 25_000.0, "{country:.0} m of main road out of town");
    // The arteries leave the market square kerbed and run on through the country as main roads.
    let cross = road("Cross Island Road");
    assert_eq!(drawn_class(&cross, 100.0), RoadClass::Boulevard);
    assert_eq!(drawn_class(&cross, cross.length_m() / 2.0), RoadClass::Main);
    for name in ["The Promenade", "Newland Road", "Westgate Road"] {
        let r = road(name);
        assert!(r.surfaces.iter().all(|s| s.town), "{name} is town all the way");
    }
    // Where it leaves town a gateway marks the change.
    let changes = pieces::changes(w);
    assert!(changes.iter().any(|c| c.road == cross.id && c.kind == ChangeKind::TownGateway), "no gateway out of the market");
}
