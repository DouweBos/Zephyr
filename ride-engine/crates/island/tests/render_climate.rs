//! The map's land tinted by climate (spec/composites/island-editor.md, Render): each climate's grass, dry grass and
//! soil mixed by its aridity, as the ride engine repaints the ground.
mod maps;
use island::render_climate::Tint;
use serde_json::json;
use world::design::Biome;

const HEATH: [f64; 3] = [0.55, 0.47, 0.45];
const MEADOW: [f64; 3] = [0.56, 0.68, 0.34];

fn tint(climate: &str) -> Option<Tint> {
    let region = json!({"name": "Plain", "biome": "heath", "base": 60, "relief": 20, "scale": 1.2, "forest": 0.0, "weight": 1, "climate": climate, "polygon": [[-6, -6], [6, -6], [6, 6], [-6, 6]]});
    let doc = maps::design(maps::arc(0.0, std::f64::consts::TAU), vec![region]);
    let e = island::editor::Editor::new(&serde_json::to_string_pretty(&doc).unwrap(), None).unwrap();
    Tint::new(&island::editor::decode(&e.document).unwrap())
}

#[test]
fn a_dry_climate_reads_as_dry_grass_and_soil_on_the_map_not_the_temperate_biome() {
    // Temperate regions keep the biome's colour: no tint at all.
    assert!(tint("temperate").is_none());
    // A steppe-like canyon climate (aridity 0.75) over heath: no mauve, its soil's warm earth.
    let canyon = tint("canyon").unwrap().at(HEATH, Biome::Heath, 0.0, 0.0);
    assert!(canyon[0] > canyon[2] + 0.12 && canyon[1] > canyon[2] + 0.05, "{canyon:?}");
    // A wet climate's meadow stays green; a dry one's goes to dry grass and earth, warmer than green.
    let wet = tint("lowland").unwrap().at(MEADOW, Biome::Meadow, 0.0, 0.0);
    let dry = tint("canyon").unwrap().at(MEADOW, Biome::Meadow, 0.0, 0.0);
    assert!(wet[1] > wet[0] + 0.1, "{wet:?}");
    assert!(dry[0] > dry[1], "{dry:?}");
    // Mediterranean (0.38) falls between them.
    let med = tint("mediterranean").unwrap().at(MEADOW, Biome::Meadow, 0.0, 0.0);
    assert!(med[0] - med[1] > wet[0] - wet[1] && med[0] - med[1] < dry[0] - dry[1], "{med:?}");
}
