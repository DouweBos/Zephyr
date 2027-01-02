use super::*;

fn info(name: &str, air: [f32; 9], grade: [f32; 3]) -> zwl::ClimateInfo {
    zwl::ClimateInfo { name: name.into(), air, grade, species: [None, None, None] }
}

/// A 40 m grid 60 texels wide: temperate west of x = 1200 m, the canyon east of it, blended over the middle texels.
pub(crate) fn land(east: zwl::ClimateInfo) -> zwl::LandCover {
    let (width, height) = (60u32, 4u32);
    let size = (width * height * 4) as usize;
    let mut layers = vec![0u8; size * 6];
    for j in 0..height as usize {
        for i in 0..width as usize {
            let t = ((i as f32 - 27.0) / 6.0).clamp(0.0, 1.0);
            let at = (j * width as usize + i) * 4;
            layers[at..at + 4].copy_from_slice(&[176, 138, 82, (t * 255.0) as u8]);
            layers[size + at..size + at + 4].copy_from_slice(&[194, 162, 102, 191]);
            layers[5 * size + at..5 * size + at + 4].copy_from_slice(&[1, 0, (t * 255.0) as u8, 255]);
        }
    }
    let climates = vec![info("temperate", NEUTRAL_AIR, NEUTRAL_GRADE), east];
    zwl::LandCover {
        min: [0.0, 0.0],
        step: 40.0,
        width,
        height,
        texels: vec![0; size],
        shore: None,
        climate: Some(zwl::ClimateCover { planes: 6, layers, climates }),
    }
}

fn canyon() -> zwl::ClimateInfo {
    info("canyon", [0.0, -0.35, 0.0, 0.15, 1.15, 0.8, 1.0, 1.3, 0.0], [0.22, 1.05, 1.06])
}

fn fjord() -> zwl::ClimateInfo {
    info("fjord", [0.15, 0.3, 0.45, 1.0, 0.85, 1.2, 0.0, 1.1, 0.0], [-0.22, 0.88, 0.97])
}

fn sky() -> zwl::Atmosphere {
    let mut a = crate::atmosphere::afternoon(Vec3::new(-0.62, 0.34, 0.7).normalize());
    a.clouds = 0.6;
    a.rain = 0.5;
    a
}

#[test]
fn temperate_leaves_the_atmosphere_as_it_came() {
    let l = land(canyon());
    let mut air = Air::default();
    air.update(Some(&l), Vec3::new(200.0, 0.0, -80.0), 1.0 / 60.0);
    assert_eq!((air.air, air.grade), (NEUTRAL_AIR, NEUTRAL_GRADE));
    let (before, mut after) = (sky(), sky());
    air.apply(&mut after);
    assert_eq!(format!("{before:?}"), format!("{after:?}"), "untouched, bit for bit");
    let mut none = Air::default();
    none.update(None, Vec3::ZERO, 1.0 / 60.0);
    assert_eq!(none.air, NEUTRAL_AIR, "no climates, no change");
}

#[test]
fn the_air_eases_toward_the_climate_round_the_camera() {
    let l = land(canyon());
    let w = weights(&l, 1180.0, -80.0);
    assert!(w.len() == 2 && (w.iter().map(|e| e.1).sum::<f32>() - 1.0).abs() < 1e-4, "{w:?}");
    let mut air = Air::default();
    air.update(Some(&l), Vec3::new(1000.0, 0.0, -80.0), 1.0 / 60.0);
    assert_eq!(air.air, NEUTRAL_AIR);
    // Over the border by 350 m: no jump, so it eases.
    air.update(Some(&l), Vec3::new(1350.0, 0.0, -80.0), 1.0 / 60.0);
    let first = air.air[6];
    assert!(first > 0.0 && first < 0.05, "a frame moves it a little: {first}");
    for _ in 0..60 * 30 {
        air.update(Some(&l), Vec3::new(1350.0, 0.0, -80.0), 1.0 / 60.0);
    }
    assert!((air.air[6] - 1.0).abs() < 1e-3 && (air.grade[0] - 0.22).abs() < 1e-3, "most of the way in a few seconds, all of it within half a minute: {:?}", air.air);
    // A jump back into temperate takes its air at once.
    air.update(Some(&l), Vec3::new(100.0, 0.0, -80.0), 1.0 / 60.0);
    assert_eq!((air.air, air.grade), (NEUTRAL_AIR, NEUTRAL_GRADE));
}

#[test]
fn weather_leans_the_way_the_climate_does() {
    let mut desert = Air::default();
    desert.update(Some(&land(canyon())), Vec3::new(2000.0, 0.0, -80.0), 1.0 / 60.0);
    let mut a = sky();
    desert.apply(&mut a);
    assert!(a.rain < 0.1 && a.clouds < 0.3 && a.key_strength > 1.1, "the desert holds rain off: {a:?}");
    assert!(desert.shimmer(&crate::atmosphere::afternoon(Vec3::Y)) > 0.8, "and shimmers in clear daylight");

    let mut wet = Air::default();
    wet.update(Some(&land(fjord())), Vec3::new(2000.0, 0.0, -80.0), 1.0 / 60.0);
    let mut dry = sky();
    dry.rain = 0.0;
    wet.apply(&mut dry);
    assert!(dry.rain > 0.1 && dry.fog > 0.1 && dry.clouds > 0.85, "the fjord drizzles under cloud: {dry:?}");
}

#[test]
fn a_fog_bank_lies_low_and_clears_higher_up() {
    let bay = info("coastfog", [0.5, 0.1, 0.0, 1.0, 1.0, 1.2, 0.0, 1.0, 250.0], [-0.05, 0.95, 0.98]);
    let (low, _) = blend(&[bay.clone(), bay.clone()], &[(1, 1.0)], 20.0);
    let (high, _) = blend(&[bay.clone(), bay], &[(1, 1.0)], 600.0);
    assert!((low[0] - 0.5).abs() < 1e-4 && high[0] == 0.0, "fog on the water, none on the hill: {} {}", low[0], high[0]);
    assert!((low[8] - 1.0 / 250.0).abs() < 1e-6, "its haze held low");
}

#[test]
fn a_climate_picks_its_own_species() {
    use crate::dressing::trees::{climate_picks, ClimatePick, SPECIES};
    let index = |name: &str| SPECIES.iter().position(|s| s.file == name).unwrap();
    let mut east = canyon();
    east.species = [Some(vec![]), Some(vec![]), Some(vec!["pine_0".into()])];
    let mut ground = crate::ground::Ground::default();
    ground.land = Some(land(east));
    assert_eq!(climate_picks(&ground, 200.0, -80.0), [ClimatePick::Keep; 3], "temperate keeps the habitat's pick");
    let pine = ClimatePick::Species(index("pine_0"));
    assert_eq!(climate_picks(&ground, 2000.0, -80.0), [pine, ClimatePick::Nothing, pine], "no broadleaf: a pine there");
    // Across the border each tree rolls its own climate, so the two mix rather than meeting in a line.
    let border: Vec<[ClimatePick; 3]> = (0..200).map(|k| climate_picks(&ground, 1200.0 + (k % 20) as f32, -10.0 - (k / 20) as f32 * 7.0)).collect();
    assert!(border.iter().any(|p| p[2] == pine) && border.iter().any(|p| p[2] == ClimatePick::Keep));
    let mut unknown = canyon();
    unknown.species = [Some(vec!["baobab_9".into()]), None, None];
    let mut ground = crate::ground::Ground::default();
    ground.land = Some(land(unknown));
    assert_eq!(climate_picks(&ground, 2000.0, -80.0), [ClimatePick::Keep; 3], "a model not built yet leaves today's tree");
}

#[test]
fn nothing_grows_on_a_climates_bare_rock() {
    use crate::dressing::trees::{climate_picks, ClimatePick, SPECIES};
    let mut east = canyon();
    east.species = [Some(vec!["olive_0".into()]), Some(vec!["maquis_0".into()]), Some(vec!["pine_0".into()])];
    let mut l = land(east);
    let c = l.climate.as_mut().unwrap();
    let size = 60 * 4 * 4;
    // A lava field over the grid's eastern ten texels (x past 2000 m).
    for j in 0..4 {
        for i in 50..60 {
            c.layers[3 * size + (j * 60 + i) * 4 + 3] = 255;
        }
    }
    let mut ground = crate::ground::Ground::default();
    ground.land = Some(l);
    let olive = ClimatePick::Species(SPECIES.iter().position(|s| s.file == "olive_0").unwrap());
    assert_eq!(climate_picks(&ground, 1800.0, -80.0)[0], olive, "the climate's own tree off the rock");
    for k in 0..20 {
        assert_eq!(climate_picks(&ground, 2100.0 + k as f32 * 7.0, -60.0), [ClimatePick::Nothing; 3], "bare rock");
    }
    assert_eq!(ground.climate_at(2200.0, -80.0).map(|c| c.outcrop), Some(1.0));
}

#[test]
fn the_climates_trees_grow_only_where_a_climate_names_them() {
    use crate::dressing::trees::{by_file, pick, Habitat, SPECIES, TEMPERATE_SPECIES};
    for s in &SPECIES[TEMPERATE_SPECIES..] {
        assert_eq!(s.habitat, [0.0; 3], "{} has no habitat of its own", s.file);
    }
    // Today's trees keep their places among their kind, so pinned trees and the impostor atlas don't move.
    assert_eq!(by_file("pine_0"), Some((2, 3)));
    assert_eq!(by_file("apple_0"), Some((0, 7)));
    // Heuvelland pins its hand-placed trees by their place among the broadleaves.
    use meshes::place::heuvelland::{CANOPY_BEECH, HOOGSTAM_APPLE, HOOGSTAM_PEAR};
    let pinned = |v: usize| Some((0, (v - crate::dressing::trees::PINNED as usize) as u8));
    assert_eq!(by_file("hoogstam_apple_0"), pinned(HOOGSTAM_APPLE));
    assert_eq!(by_file("hoogstam_pear_0"), pinned(HOOGSTAM_PEAR));
    assert_eq!(by_file("beech_2"), pinned(CANOPY_BEECH));
    let conifers: Vec<usize> = (0..SPECIES.len()).filter(|&i| SPECIES[i].kind == 2).collect();
    for roll in [0.0, 0.3, 0.6, 0.99] {
        assert!(conifers[pick(&conifers, Habitat::default(), roll)] < TEMPERATE_SPECIES, "temperate never picks a climate's tree");
    }
}
