//! Climates in the editor (spec/composites/aeolia-climates.md): a region's climate, the design's own profiles, their
//! queries and their validation.
mod common;
use common::{changed_lines, shipped};
use island::edit::{Edit, Pick, RegionSettings};
use island::json::Json;

const SHIPPED: &str = island::shipped::TEXT;

fn s(v: &str) -> String {
    v.to_string()
}

fn climate(name: &str) -> RegionSettings {
    RegionSettings { climate: Some(s(name)), ..Default::default() }
}

#[test]
fn a_regions_climate_is_set_in_its_own_line_and_temperate_writes_none() {
    let mut e = shipped();
    e.apply(&Edit::SetRegion { pick: Pick::Name(s("The Vineyards")), settings: climate("mediterranean") }).unwrap();
    assert_eq!(changed_lines(SHIPPED, &e.text()), 2, "its line, and the comma on the polygon before it");
    assert!(e.text().contains("\"climate\": \"mediterranean\""));
    let design = island::editor::decode(&e.document).unwrap();
    assert!(!world::climate::ClimateField::new(&design).is_temperate());
    e.apply(&Edit::SetRegion { pick: Pick::Name(s("The Vineyards")), settings: climate("temperate") }).unwrap();
    assert_eq!(e.text(), SHIPPED, "temperate is no climate at all");
    let err = e.apply(&Edit::SetRegion { pick: Pick::Name(s("The Vineyards")), settings: climate("martian") }).unwrap_err();
    assert!(err.contains("no climate called martian"), "{err}");
    assert_eq!(e.text(), SHIPPED);
}

#[test]
fn a_design_climate_is_made_changed_and_removed() {
    let mut e = shipped();
    let salt = Edit::SetClimate { name: s("salt"), from: Some(s("canyon")), fields: vec![(s("soil"), Json::str("#f2efe6")), (s("aridity"), Json::num(0.95))] };
    e.apply(&salt).unwrap();
    e.apply(&Edit::SetRegion { pick: Pick::Name(s("The Saltmarsh")), settings: climate("salt") }).unwrap();
    let design = island::editor::decode(&e.document).unwrap();
    let c = world::climate::Climates::of(&design);
    let own = c.named("salt").unwrap();
    assert_eq!((own.soil.hex().as_str(), own.aridity, own.rock), ("#f2efe6", 0.95, c.named("canyon").unwrap().rock));
    // A library climate changed in the design overrides it by name.
    e.apply(&Edit::SetClimate { name: s("alpine"), from: None, fields: vec![(s("snowline"), Json::num(900.0))] }).unwrap();
    let design = island::editor::decode(&e.document).unwrap();
    assert_eq!(world::climate::Climates::of(&design).named("alpine").unwrap().snowline, Some(900.0));
    // Out of range, unknown, temperate and a climate in use can't be set or removed.
    for bad in [
        Edit::SetClimate { name: s("salt"), from: None, fields: vec![(s("aridity"), Json::num(3.0))] },
        Edit::SetClimate { name: s("moor"), from: None, fields: vec![] },
        Edit::SetClimate { name: s("temperate"), from: None, fields: vec![(s("aridity"), Json::num(0.5))] },
        Edit::RemoveClimate { name: s("salt") },
    ] {
        let before = e.text();
        assert!(e.apply(&bad).is_err(), "{bad:?}");
        assert_eq!(e.text(), before);
    }
    assert!(Edit::new("set-climate", &Json::parse(r#"{"name": "x", "grass": "green"}"#).unwrap()).is_err(), "colours are hex");
    e.apply(&Edit::SetRegion { pick: Pick::Name(s("The Saltmarsh")), settings: climate("temperate") }).unwrap();
    e.apply(&Edit::RemoveClimate { name: s("salt") }).unwrap();
    e.apply(&Edit::RemoveClimate { name: s("alpine") }).unwrap();
    assert_eq!(e.text(), SHIPPED);
}

#[test]
fn climates_are_listed_shown_and_validated() {
    let mut e = shipped();
    e.apply(&Edit::SetRegion { pick: Pick::Name(s("Gull Head")), settings: climate("volcanic") }).unwrap();
    let list = island::queries::run("list", &Json::parse(r#"{"what": "climates"}"#).unwrap(), &e).unwrap();
    let names: Vec<&str> = list.as_array().unwrap().iter().filter_map(|c| c.str_at("name")).collect();
    assert!(names.starts_with(&["temperate", "lowland"]) && names.contains(&"aegean") && names.contains(&"coastfog"));
    let shown = island::queries::run("show-climate", &Json::parse(r#"{"name": "volcanic"}"#).unwrap(), &e).unwrap();
    assert_eq!(shown.str_at("source"), Some("library"));
    assert_eq!(shown.get("regions").unwrap().as_array().unwrap()[0].as_str(), Some("Gull Head"));
    assert!(shown.get("profile").unwrap().get("air").is_some());

    let mut design = island::editor::decode(&e.document).unwrap();
    design.regions[0].climate = Some(s("martian"));
    let mut broken = world::climate::library()[1].clone();
    broken.aridity = 2.0;
    design.climates = vec![broken, world::climate::library()[0].clone()];
    let codes: Vec<String> = island::climates::issues(&design, None).into_iter().map(|i| i.code).collect();
    assert!(codes.contains(&s("climate-unknown")) && codes.contains(&s("climate-invalid")) && codes.contains(&s("climate-temperate-fixed")), "{codes:?}");
    let dir = std::env::temp_dir().join(format!("climate-trees-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let warned = island::climates::issues(&island::editor::decode(&e.document).unwrap(), Some(&dir));
    assert!(warned.iter().any(|i| i.code == "climate-species-unknown" && !i.error), "a missing tree model warns");
    let _ = std::fs::remove_dir_all(dir);
    assert!(island::validation::errors(&island::validation::check(&shipped())).is_empty());
}
