//! The towns as the world builds them: terraces of narrow town houses facing their streets, a bare headland round the
//! lighthouse, stone quays in the harbours and no house on a beach (Swift `TownSceneryTests`).

mod common;

use common::*;
use meshes::place::scenery::on_the_shore;
use meshes::scenery::{SceneryInstance, SceneryKind as K};
use meshes::TileKey;
use std::collections::BTreeSet;
use std::ops::Range;
use world::landmarks::LandmarkKind;

/// `Scenery.townHouses`: the terraced styles' variants, after the detached ones.
// Mirrors place/town.rs: six house styles (the warehouse last), then the ten town house fronts.
const WAREHOUSE: usize = 5;

fn town_houses() -> Range<usize> {
    6..16
}

/// The near tiles' scenery in a square `reach` metres round a point.
fn round(x: f64, y: f64, reach: f64) -> Vec<SceneryInstance> {
    let (lo, hi) = (key0(x - reach, y - reach), key0(x + reach, y + reach));
    scatter_all((lo.y..=hi.y).flat_map(|j| (lo.x..=hi.x).map(move |i| TileKey::new(0, i, j))))
}

#[test]
fn the_promenade_is_terraced_on_its_landward_side() {
    let w = world();
    let road = road("The Promenade");
    let middle = road.samples[road.samples.len() / 2];
    let houses: Vec<_> = round(middle.x, middle.y, 700.0)
        .into_iter()
        .filter(|i| i.kind == K::House && town_houses().contains(&(i.variant as usize)))
        .collect();
    let mut fronting = 0;
    for house in &houses {
        let (px, py) = at(house);
        match w.map.nearest_road(px, py) {
            Some(hit) if hit.road == road.id && hit.distance_m < 16.0 => {}
            _ => continue,
        }
        fronting += 1;
        // Each front (local +x) faces the street.
        let s = road.samples.iter().min_by(|a, b| (a.x - px).hypot(a.y - py).total_cmp(&(b.x - px).hypot(b.y - py))).unwrap();
        let to_road = (s.x - px, s.y - py);
        let front = (house.transform.cols[0].x as f64, -house.transform.cols[0].z as f64);
        let dot = (to_road.0 * front.0 + to_road.1 * front.1) / (to_road.0.hypot(to_road.1) * front.0.hypot(front.1));
        assert!(dot > 0.7, "the house at {px:.0}, {py:.0} faces away from the street");
    }
    assert!(fronting > 40, "{fronting} houses front the Promenade");
    let fronts: BTreeSet<u8> = houses.iter().map(|i| i.variant).collect();
    assert!(fronts.len() >= 6, "the terrace mixes its fronts");
}

#[test]
fn the_lighthouse_stands_among_rocks_on_open_turf() {
    let marks = world().landmarks();
    let light = marks.iter().find(|m| m.kind == LandmarkKind::Lighthouse).expect("a lighthouse");
    let off = |i: &SceneryInstance| {
        let (x, y) = at(i);
        (x - light.x).hypot(y - light.y)
    };
    let near: Vec<_> = round(light.x, light.y, 160.0).into_iter().filter(|i| off(i) < 150.0).collect();
    let rocks = near.iter().filter(|i| i.kind == K::Rock).count();
    let trees = near.iter().filter(|i| matches!(i.kind, K::Broadleaf | K::Conifer | K::Poplar) && off(i) < 70.0).count();
    assert!(rocks >= 12, "{rocks} rocks on the headland");
    assert_eq!(trees, 0, "{trees} trees round the lighthouse");
}

#[test]
fn harbours_have_quays() {
    let w = world();
    for id in ["havenmouth", "quay", "north-bay"] {
        let town = w.map.junction(id).unwrap_or_else(|| panic!("no junction {id}"));
        let quays: Vec<_> = round(town.x, town.y, 420.0).into_iter().filter(|i| i.kind == K::Quay).collect();
        assert!(quays.len() > 8, "{id}: {} lengths of quay", quays.len());
        for quay in &quays {
            let (px, py) = at(quay);
            // On the shore: dry behind the wall, the sea in front of it.
            let out = (quay.transform.cols[0].x as f64, -quay.transform.cols[0].z as f64);
            assert!(w.map.height(px - out.0 * 3.0, py - out.1 * 3.0) > w.map.height(px + out.0 * 3.0, py + out.1 * 3.0), "{id}");
        }
    }
}

#[test]
fn no_house_stands_on_the_beach() {
    let w = world();
    // Every town within half a kilometre of the sea, from Havenmouth to North Bay.
    let coastal: Vec<_> = w
        .map
        .towns
        .iter()
        .filter_map(|t| w.map.junction(&t.junction))
        .filter(|t| (0..16).map(|k| k as f64 * 0.4).any(|a| w.map.terrain(t.x + a.cos() * 500.0, t.y + a.sin() * 500.0) < 0.0))
        .collect();
    assert!(coastal.len() >= 3);
    // Not the street fronts or the harbours' warehouses: the Promenade's terrace and the quays face the sea on purpose.
    let mut on_beach = vec![];
    for town in &coastal {
        for i in round(town.x, town.y, 250.0) {
            if i.kind == K::House && !town_houses().contains(&(i.variant as usize)) && i.variant as usize != WAREHOUSE {
                let (px, py) = at(&i);
                if on_the_shore(px, py, w) {
                    on_beach.push(format!("{}, {} by {}", px as i64, py as i64, town.name));
                }
            }
        }
    }
    assert!(on_beach.is_empty(), "{} houses on the beach: {}", on_beach.len(), on_beach[..on_beach.len().min(5)].join("; "));
}

#[test]
fn a_limburg_village_is_vakwerk_and_marl() {
    let limburg = 16..19;
    for (id, style) in [("bergrade", true), ("kalkhoven", true), ("windmill-corner", false)] {
        let j = world().map.junctions.iter().find(|j| j.id == id).unwrap_or_else(|| panic!("no junction {id}"));
        let houses: Vec<_> = round(j.x, j.y, 260.0).into_iter().filter(|i| i.kind == K::House).collect();
        let vakwerk = houses.iter().filter(|i| limburg.contains(&i.variant)).count();
        if style {
            assert!(houses.len() >= 8 && vakwerk * 10 >= houses.len() * 8, "{id}: {vakwerk} of {} houses vakwerk or marl", houses.len());
        } else {
            assert_eq!(vakwerk, 0, "{id} is a plain village");
        }
    }
}
