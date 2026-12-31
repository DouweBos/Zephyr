//! Towns several rows deep (spec `zephyr-world.md`): back rows behind gardens, walls, hedges and fences, limes round
//! the greens, farmsteads out of town, and built-up ground classed as town.

mod common;

use common::*;
use meshes::clutter::Classifier;
use meshes::place::town::settlements;
use meshes::place::town_plan::{plan, APPLE, LIME};
use meshes::scenery::SceneryKind as K;
use world::design::TownKind;

#[test]
fn a_market_town_is_several_rows_deep() {
    let w = world();
    let lots = &plan(w).lots;
    for town in settlements(w).iter().filter(|s| matches!(s.kind, TownKind::Market | TownKind::Harbour)) {
        let houses: Vec<_> = lots.iter().filter(|l| l.kind == K::House && (l.x - town.x).hypot(l.y - town.y) < town.core_m + 20.0).collect();
        // Back rows stand behind the frontage's gardens and back street, well off any real road.
        let back = houses.iter().filter(|l| w.map.nearest_road(l.x, l.y).is_some_and(|r| r.distance_m > r.half_width + 30.0)).count();
        assert!(houses.len() > 60, "{} houses in the town at ({:.0}, {:.0})", houses.len(), town.x, town.y);
        assert!(back * 4 > houses.len(), "{back} of {} houses in the back rows at ({:.0}, {:.0})", houses.len(), town.x, town.y);
    }
}

#[test]
fn gardens_are_bounded_and_greens_ringed_with_limes() {
    let lots = &plan(world()).lots;
    let count = |f: &dyn Fn(&meshes::place::town_plan::Lot) -> bool| lots.iter().filter(|l| f(l)).count();
    assert!(count(&|l| l.kind == K::StoneWall) > 100, "garden and yard walls");
    assert!(count(&|l| l.kind == K::Parapet && l.variant == 1) > 100, "garden fences");
    assert!(count(&|l| l.kind == K::Shrub) > 200, "garden hedges");
    assert!(count(&|l| l.kind == K::Broadleaf && l.variant == APPLE) > 50, "apple trees in gardens and orchards");
    assert!(count(&|l| l.kind == K::Broadleaf && l.variant == LIME) > 40, "limes along the streets and round the greens");
}

#[test]
fn farmsteads_stand_out_of_town() {
    let w = world();
    let barns = plan(w).lots.iter().filter(|l| l.kind == K::House && l.variant == 2 && (l.scale - 1.2).abs() < 1e-3).count();
    assert!(barns >= w.map.towns.len(), "{barns} barns for {} towns", w.map.towns.len());
}

#[test]
fn built_up_ground_is_classed_as_town() {
    let w = world();
    let lots = &plan(w).lots;
    let mut town = 0;
    let houses: Vec<_> = lots.iter().filter(|l| l.kind == K::House).step_by(25).collect();
    for l in &houses {
        let (gx, gy) = ((l.x / 4.0).floor() * 4.0, (l.y / 4.0).floor() * 4.0);
        let c = Classifier::new(w, gx - 1.0, gy - 1.0, 2.0);
        let units = level::height_units(w.map.height(gx, gy));
        town += (c.classify(gx, gy, units) == level::Class::Town) as usize;
    }
    assert!(town * 10 > houses.len() * 9, "{town} of {} houses on town ground", houses.len());
}
