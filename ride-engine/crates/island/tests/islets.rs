//! Islets (spec/composites/aeolia-world-design.md, Coast): rings of coast of their own off the island, the land the
//! union of the coast and every islet, so one laid over the shore joins it as a causeway does.
mod common;
use common::{preview, shipped};
use island::edit::{CoastRow, Edit, Pick};
use island::json::Json;
use world::land::SEA_LEVEL;

/// Open sea well off the south coast, inside the map: about 2.7 km past the cliffs, 30 m deep.
const SEA: (f64, f64) = (4.0, -10.8);

fn row(x: f64, y: f64, kind: &str, height: Option<f64>) -> CoastRow {
    CoastRow { x, y, kind: kind.into(), height }
}

fn ring(x: f64, y: f64, r: f64, kind: &str, height: Option<f64>) -> Vec<CoastRow> {
    (0..8)
        .map(|k| {
            let a = k as f64 / 8.0 * 2.0 * std::f64::consts::PI;
            row(x + r * a.cos(), y + r * a.sin(), kind, height)
        })
        .collect()
}

fn islet(name: &str, coast: Vec<CoastRow>) -> Edit {
    Edit::AddIslet { name: name.into(), coast }
}

#[test]
fn an_islet_raises_land_out_at_sea_with_sea_round_it() {
    let mut e = shipped();
    let (x, y) = SEA;
    assert!(preview(&e).ground(x * 1000.0, y * 1000.0) < SEA_LEVEL - 5.0);
    e.apply(&islet("Test Rock", ring(x, y, 0.5, "cliff", Some(40.0)))).unwrap();
    let p = preview(&e);
    // A cliff-girt top above the sea, open water between it and the coast.
    assert!(p.ground(x * 1000.0, y * 1000.0) > 20.0);
    assert!(p.ground(x * 1000.0, (y + 0.8) * 1000.0) < SEA_LEVEL);
    assert!(p.land.inland(x * 1000.0, y * 1000.0) > 300.0);
    assert!(p.land.sea_cliff(x * 1000.0, (y + 0.47) * 1000.0) > 0.5);
    let listed = island::queries::run("list", &Json::object(vec![("what", Json::str("islets"))]), &e).unwrap();
    assert_eq!(listed.as_array().unwrap().last().unwrap().str_at("name"), Some("Test Rock"));
    e.apply(&Edit::RemoveIslet { pick: Pick::Name("Test Rock".into()) }).unwrap();
    assert_eq!(e.text(), island::shipped::TEXT);
}

#[test]
fn an_islet_over_the_shore_joins_the_island_as_a_causeway() {
    let mut e = shipped();
    let (x, y) = SEA;
    // A straight strip from inland out to sea: dyke points keep it ruled and unroughened.
    let strip = vec![
        row(x - 0.08, y + 3.3, "dyke", None),
        row(x + 0.08, y + 3.3, "dyke", None),
        row(x + 0.08, y, "dyke", None),
        row(x - 0.08, y, "dyke", None),
    ];
    e.apply(&islet("Test Causeway", strip)).unwrap();
    let p = preview(&e);
    for k in 0..=8 {
        let t = 0.2 + 0.3 * k as f64;
        assert!(p.ground(x * 1000.0, (y + t) * 1000.0) > SEA_LEVEL, "{t} km along");
    }
    // Still sea either side of it.
    assert!(p.ground((x + 0.5) * 1000.0, (y + 0.4) * 1000.0) < SEA_LEVEL);
}

#[test]
fn an_islet_needs_a_name_and_a_shore() {
    let mut e = shipped();
    let (x, y) = SEA;
    let beach = || ring(x, y, 0.3, "beach", None);
    assert!(e.apply(&islet("", beach())).is_err());
    assert!(e.apply(&islet("Two", beach().into_iter().take(2).collect())).is_err());
    assert!(e.apply(&islet("Bare", ring(x, y, 0.3, "cliff", None))).is_err());
    assert!(e.apply(&islet("Far", ring(99.0, y, 0.3, "beach", None))).is_err());
    e.apply(&islet("Once", beach())).unwrap();
    assert!(e.apply(&islet("Once", beach())).is_err());
}
