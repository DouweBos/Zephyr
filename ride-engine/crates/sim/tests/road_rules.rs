//! Road widths the group fits on, ported from ZephyrKit's `AeoliaDesignTests` and `PolderCycleLaneTests` checks that
//! named `GroupRide.laneRange`.

mod common;
mod group_rig;

use group_rig::route;
use sim::group::LANE_RANGE;
use std::collections::BTreeSet;
use world::road::{ROAD_HALF_WIDTH, Road, RoadClass};
use world::surface::RoadSurface;

fn road(name: &str) -> &'static Road {
    common::aeolia().roads.iter().find(|r| r.name == name).unwrap_or_else(|| panic!("no road {name}"))
}

/// Every lane the group rides in, shifted towards the centre, lands on a road `hw` either side.
fn group_fits(hw: f64) -> bool {
    let shift = (ROAD_HALF_WIDTH - hw).max(0.0) * 0.95;
    LANE_RANGE.0 - shift > -hw && LANE_RANGE.1 - shift < hw
}

#[test]
fn lanes_and_tracks_are_narrow_and_the_group_stays_on_them() {
    assert_eq!(road("Vine Lane").half_width, RoadClass::Lane.half_width());
    let r = route("pinewood-gravel");
    // Pine Road is a doubletrack: 3.6 m of hardpack, narrower than its lane.
    let gravel = r.surfaces.iter().find(|s| s.surface == RoadSurface::Hardpack && s.length_m() > 500.0).unwrap();
    let middle = (gravel.start_m + gravel.end_m) / 2.0;
    assert_eq!(r.half_width(middle), 1.8);
    let (shift, hw) = (r.lane_shift(middle), r.half_width(middle));
    assert!(LANE_RANGE.0 - shift > -hw && LANE_RANGE.1 - shift < hw);
    // The road narrows over tens of metres, not in a step.
    assert!((r.half_width(gravel.start_m) - r.half_width(gravel.start_m - 10.0)).abs() < 0.6);
}

#[test]
fn every_road_class_is_laid_and_the_group_fits_on_it() {
    let world = common::aeolia();
    let laid: BTreeSet<&str> = world.roads.iter().map(|r| r.road_class.name()).collect();
    assert_eq!(laid, RoadClass::NAMES.iter().copied().collect());
    let of = |c: RoadClass| world.roads.iter().filter(move |r| r.road_class == c);
    assert_eq!(of(RoadClass::Pass).filter(|r| r.name.starts_with("Col du Vent")).count(), 3);
    assert!(of(RoadClass::Dyke).any(|r| r.name == "Long Dyke"));
    assert!(of(RoadClass::Coast).any(|r| r.name == "Corniche"));
    for island in &world.islands {
        let want = if island.id == "koppenberg" { RoadClass::Lane } else { RoadClass::Pass };
        assert!(world.roads.iter().filter(|r| r.from == island.foot_junction()).all(|r| r.road_class == want), "{}", island.id);
    }
    for class in RoadClass::ALL {
        // 5–6 m of tarmac on a pass, about 4 m on a lane, a single lane on a dyke.
        assert!(group_fits(class.half_width()), "{class:?}");
    }
    assert!((2.5..=3.0).contains(&RoadClass::Pass.half_width()) && (1.75..=2.25).contains(&RoadClass::Lane.half_width()));
    // A village widens a lane to a street with kerbs.
    let market = road("Market Lane");
    assert_eq!(market.half_width_at(5.0), RoadClass::Country.half_width());
    assert_eq!(market.half_width_at(market.length_m() / 2.0), RoadClass::Lane.half_width());
}

#[test]
fn the_group_rides_the_carriageway_not_the_fietspad() {
    for name in ["Long Dyke", "Sluice Road"] {
        let hw = road(name).road_class.half_width();
        let shift = (ROAD_HALF_WIDTH - hw).max(0.0) * 0.95;
        assert!(LANE_RANGE.1 - shift < hw, "{name}");
        assert!(LANE_RANGE.1 - shift < RoadClass::POLDER_PATH_M.0, "{name}");
    }
}
