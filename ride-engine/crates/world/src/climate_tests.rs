use super::*;

fn shipped() -> AeoliaDesign {
    let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json");
    AeoliaDesign::parse(&std::fs::read_to_string(path).unwrap()).unwrap()
}

/// Two squares side by side along x, 0..4 km and 4..8 km, in the climates named.
fn two_regions(west: &str, east: &str) -> AeoliaDesign {
    let mut d = shipped();
    let square = |x0: f64| vec![vec![x0, -2.0], vec![x0 + 4.0, -2.0], vec![x0 + 4.0, 2.0], vec![x0, 2.0]];
    d.regions.truncate(2);
    d.regions[0].polygon = square(0.0);
    d.regions[0].climate = Some(west.into());
    d.regions[0].weight = 1.0;
    d.regions[1].polygon = square(4.0);
    d.regions[1].climate = Some(east.into());
    d.regions[1].weight = 1.0;
    d
}

fn share(field: &ClimateField, name: &str, x: f64, y: f64) -> f64 {
    let i = field.climates.index(name).unwrap();
    field.weights(x, y).iter().find(|(c, _)| *c == i).map_or(0.0, |e| e.1)
}

#[test]
fn regions_without_a_climate_are_temperate() {
    let d = shipped();
    assert!(d.regions.iter().all(|r| r.climate.is_none()) && d.default.climate.is_none() && d.climates.is_empty());
    let field = ClimateField::new(&d);
    assert!(field.is_temperate());
    assert_eq!(field.weights(-3000.0, 1000.0), vec![(0, 1.0)]);
}

#[test]
fn the_library_holds_every_climate_of_the_new_world() {
    let names: Vec<&str> = library().iter().map(|c| c.name.as_str()).collect();
    assert_eq!(
        names,
        ["temperate", "lowland", "limburg", "tallforest", "alpine", "fjord", "lakes", "canyon", "mediterranean", "volcanic", "jungle", "atlantic", "coastfog", "aegean", "urban"]
    );
    for c in library() {
        assert!(c.problems().is_empty(), "{}: {:?}", c.name, c.problems());
    }
    let t = &library()[0];
    assert_eq!((t.air, t.grade), (Air::default(), Grade::default()), "temperate shifts nothing");
    assert!(library().iter().filter(|c| ["canyon", "mediterranean", "volcanic", "jungle", "atlantic", "coastfog", "aegean", "urban"].contains(&c.name.as_str())).all(|c| c.snowline.is_none()));
}

#[test]
fn a_design_overrides_and_adds_climates() {
    let mut d = shipped();
    let mut alpine = library().iter().find(|c| c.name == "alpine").unwrap().clone();
    alpine.snowline = Some(900.0);
    let mut moor = alpine.clone();
    moor.name = "moor".into();
    d.climates = vec![alpine, moor];
    let c = Climates::of(&d);
    assert_eq!(c.list.len(), library().len() + 1);
    assert_eq!(c.named("alpine").unwrap().snowline, Some(900.0));
    assert_eq!(c.index("moor"), Some(library().len()));
    assert_eq!(c.index(TEMPERATE), Some(0));

    let text = r##"{"name":"salt","grass":"#808080","dry":"#808080","soil":"#ffffff","rock":"#cccccc","sand":"#eeeeee","aridity":0.9}"##;
    let salt: Climate = serde_json::from_str(text).unwrap();
    assert_eq!((salt.blend, salt.air, salt.snowline), (DEFAULT_BLEND, Air::default(), None));
    assert!(serde_json::from_str::<Climate>(&text.replace("#808080", "green")).is_err(), "colours are hex");
    assert!(serde_json::from_str::<Climate>(&text.replace("\"aridity\"", "\"aridty\"")).is_err(), "unknown keys are refused");
}

#[test]
fn climates_blend_smoothly_across_a_border() {
    let field = ClimateField::new(&two_regions("alpine", "mediterranean"));
    let (a, m) = (field.climates.list[4].blend, field.climates.list[8].blend);
    assert_eq!((a, m), (500.0, DEFAULT_BLEND));
    let mut last = 1.0;
    for k in 0..=80 {
        let x = 2000.0 + k as f64 * 50.0;
        let w = field.weights(x, 0.0);
        let total: f64 = w.iter().map(|e| e.1).sum();
        assert!((total - 1.0).abs() < 1e-9, "shares sum to one at {x}: {w:?}");
        let alpine = share(&field, "alpine", x, 0.0);
        assert!(alpine <= last + 1e-9, "alpine only fades eastward at {x}");
        assert!(last - alpine < 0.12, "no jump at {x}: {last} to {alpine}");
        last = alpine;
    }
    assert_eq!(share(&field, "alpine", 2000.0, 0.0), 1.0);
    assert_eq!(share(&field, "mediterranean", 6000.0, 0.0), 1.0);
    assert!((share(&field, "alpine", 4000.0, 0.0) - share(&field, "mediterranean", 4000.0, 0.0)).abs() < 0.2, "even-ish at the border");
    assert!(share(&field, "temperate", 4000.0, 4000.0) > 0.99, "temperate beyond both");
}
