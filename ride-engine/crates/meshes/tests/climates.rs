//! The climates as the land cover paints them and the link carries them (spec/composites/aeolia-climates.md).

mod common;

use common::*;
use meshes::climate_picture::{self, ClimatePicture, PLANES, SNOW_STEP};
use meshes::land_cover::{self, Picture};
use std::sync::Arc;
use world::climate::ClimateField;
use world::design::AeoliaDesign;

fn design() -> AeoliaDesign {
    let text = std::fs::read_to_string(repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json")).unwrap();
    AeoliaDesign::parse(&text).unwrap()
}

fn with(region: &str, climate: &str) -> AeoliaDesign {
    let mut d = design();
    d.regions.iter_mut().find(|r| r.name == region).unwrap().climate = Some(climate.into());
    d
}

/// A 1 km-step picture of the island's middle, four bytes a texel a plane.
fn picture(d: &AeoliaDesign) -> Option<ClimatePicture> {
    climate_picture::paint(&ClimateField::new(d), -12_000.0, -12_000.0, 250.0, 97, 97)
}

fn texel(p: &ClimatePicture, x: f64, y: f64, plane: usize) -> [u8; 4] {
    let (i, j) = (((x + 12_000.0) / 250.0).round() as usize, ((y + 12_000.0) / 250.0).round() as usize);
    let at = plane * p.width * p.height * 4 + (j * p.width + i) * 4;
    p.layers[at..at + 4].try_into().unwrap()
}

#[test]
fn a_temperate_island_paints_no_climate_picture() {
    assert!(picture(&design()).is_none());
    assert!(land_cover::aeolia(world()).climate.is_none(), "today's land cover carries nothing new");
}

#[test]
fn a_climate_paints_its_palette_and_fades_at_its_border() {
    let d = with("The Vineyards", "mediterranean");
    let p = picture(&d).expect("a picture");
    assert_eq!(p.layers.len(), PLANES * 97 * 97 * 4);
    let med = ClimateField::new(&d).climates.named("mediterranean").unwrap().clone();
    let inside = texel(&p, 4500.0, -5500.0, 0);
    assert_eq!(inside[3], 255, "all Mediterranean in the Vineyards' middle");
    let want = med.grass.0.map(|c| (c * 255.0).round() as u8);
    assert_eq!(&inside[..3], &want[..]);
    assert_eq!(texel(&p, 4500.0, -5500.0, 1)[3], (med.aridity * 255.0).round() as u8);
    assert_eq!(texel(&p, 4500.0, -5500.0, 2)[3], (med.snow() / SNOW_STEP).round().min(255.0) as u8);
    assert_eq!(texel(&p, -3500.0, 500.0, 0)[3], 0, "the Downs stay temperate");
    // Across the border the share falls step by step, never jumping.
    let shares: Vec<u8> = (0..=24).map(|k| texel(&p, 4500.0, -5500.0 + k as f64 * 250.0, 0)[3]).collect();
    assert!(shares.windows(2).all(|w| w[0] >= w[1] && w[0] - w[1] < 100), "{shares:?}");
    assert!(shares.iter().any(|&s| s > 20 && s < 235), "a blend at the border: {shares:?}");
    let ids = texel(&p, 4500.0, -5500.0, 5);
    assert_eq!(p.climates[ids[0] as usize].name, "mediterranean");
}

#[test]
fn the_climate_goes_over_the_link_whole() {
    let d = with("Gull Head", "volcanic");
    let p = picture(&d).unwrap();
    let cover = Picture {
        min_x: -12_000.0,
        min_y: -12_000.0,
        step: 250.0,
        width: 97,
        height: 97,
        texels: vec![7; 97 * 97 * 4],
        shore: vec![3; 97 * 97 * 4],
        climate: Some(Arc::new(p.clone())),
    };
    let message = meshes::link::land_cover(&cover);
    let zwl::Message::LandCover(read) = zwl::decode(message[0], &message[5..], zwl::VERSION).unwrap() else { panic!("a land cover") };
    let c = read.climate.expect("its climates");
    assert_eq!((c.planes as usize, &c.layers), (PLANES, &p.layers));
    assert_eq!(c.climates.len(), p.climates.len());
    let volcanic = p.climates.iter().position(|k| k.name == "volcanic").unwrap();
    let (info, want) = (&c.climates[volcanic], &p.climates[volcanic]);
    assert_eq!(info.air[1], want.air.clouds as f32);
    assert_eq!(info.grade, [want.grade.warmth, want.grade.saturation, want.grade.contrast].map(|v| v as f32));
    assert_eq!(info.species[2], want.species.of_kind(2).map(<[String]>::to_vec));
    assert_eq!(c.climates[0].name, "temperate");
    assert_eq!(c.climates[0].species, [None, None, None], "temperate keeps today's trees");
}

#[test]
fn outcrops_are_baked_as_patches_where_a_climate_has_them() {
    use climate_picture::outcrop;
    let grid: Vec<(f64, f64)> = (0..100).flat_map(|j| (0..100).map(move |i| (i as f64 * 97.0, j as f64 * 103.0))).collect();
    let cover = |share: f64| grid.iter().filter(|&&(x, y)| outcrop(x, y, share) > 0.5).count() as f64 / grid.len() as f64;
    assert_eq!(cover(0.0), 0.0, "none without outcrops");
    let (some, more) = (cover(0.22), cover(0.45));
    assert!(some > 0.03 && some < 0.35 && more > some, "a share of the ground, more for more: {some} {more}");
    // Patches, not speckle: 40 m apart the mask mostly agrees.
    let same = grid.iter().filter(|&&(x, y)| (outcrop(x, y, 0.3) > 0.5) == (outcrop(x + 40.0, y, 0.3) > 0.5)).count();
    assert!(same as f64 / grid.len() as f64 > 0.9, "{same}");
    // Painted into the rock plane's alpha by the climate's share; temperate ground has none.
    let d = with("The Vineyards", "mediterranean");
    let p = picture(&d).unwrap();
    let med = ClimateField::new(&d).climates.named("mediterranean").unwrap().clone();
    assert!(med.outcrops > 0.0);
    let want = (outcrop(4500.0, -5500.0, (med.outcrops * 255.0).round() / 255.0) * 255.0).round() as u8;
    assert_eq!(texel(&p, 4500.0, -5500.0, 3)[3], want);
    assert_eq!(texel(&p, -3500.0, 500.0, 3)[3], 0, "the Downs have no outcrops");
}

#[test]
fn a_climates_woods_close_into_stands() {
    let climbs = || -> Vec<Vec<u8>> {
        let res = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Climbs");
        let mut names: Vec<_> = std::fs::read_dir(res).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        names.iter().map(|p| std::fs::read(p).unwrap()).collect()
    };
    let text = std::fs::read_to_string(repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json")).unwrap();
    let mut design: serde_json::Value = serde_json::from_str(&text).unwrap();
    for r in design["regions"].as_array_mut().unwrap() {
        r["climate"] = serde_json::json!("pineta");
    }
    design["default"]["climate"] = serde_json::json!("pineta");
    let mut pineta = serde_json::to_value(world::climate::library().iter().find(|c| c.name == "mediterranean").unwrap()).unwrap();
    pineta["name"] = serde_json::json!("pineta");
    pineta["stand"] = serde_json::json!(1.0);
    design["climates"] = serde_json::json!([pineta]);
    let closed = meshes::World::from_design(&design.to_string(), &climbs()).unwrap();
    let open = world();
    let grid: Vec<(f64, f64)> = (0..120).flat_map(|j| (0..120).map(move |i| (-14_000.0 + i as f64 * 190.0, -9_000.0 + j as f64 * 170.0))).collect();
    let (mut woods, mut filled, mut bare) = (0, 0, 0);
    for &(x, y) in &grid {
        let (a, b) = (meshes::place::scenery::woods(x, y, open), meshes::place::scenery::woods(x, y, &closed));
        assert!(b >= a - 1e-9, "a stand never thins the woods at {x},{y}: {a} {b}");
        if a == 0.0 {
            assert_eq!(b, 0.0, "open ground stays open at {x},{y}");
            bare += 1;
        } else if a > 0.3 {
            woods += 1;
            filled += (b > 0.95) as usize;
        }
    }
    assert!(bare > 100 && woods > 100, "{bare} {woods}");
    assert!(filled as f64 / woods as f64 > 0.9, "woods close into stands: {filled} of {woods}");
}
