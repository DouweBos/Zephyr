//! The classic climbs' islands as the world builds them: hairpins, far tiles, signs, villages, one-offs, walls,
//! glaciers and snow (Swift `ClimbSceneryTests`, `ClimbDressingTests`).

mod common;

use common::*;
use meshes::place::climb_signs::PERCENT_GLYPH;
use meshes::place::climb_villages::{ClimbFeature, ClimbHouse};
use meshes::scenery::{SceneryInstance, SceneryKind as K, TileScenery};
use meshes::{glaciers, tiles};
use std::collections::BTreeSet;
use world::road::Road;

/// Every near tile's scenery along a climb road between two shares of its length, and the tiles beside if `wide`.
fn along(road: &Road, from: f64, to: f64, wide: bool) -> Vec<SceneryInstance> {
    let last = (road.samples.len() - 1) as f64;
    let samples = &road.samples[(last * from) as usize..=(last * to) as usize];
    let reach: &[i64] = if wide { &[-1, 0, 1] } else { &[0] };
    let keys: BTreeSet<_> = samples
        .iter()
        .flat_map(|s| {
            let k = key0(s.x, s.y);
            reach.iter().flat_map(move |&dx| reach.iter().map(move |&dy| meshes::TileKey::new(0, k.x + dx, k.y + dy)))
        })
        .collect();
    scatter_all(keys)
}

#[test]
fn hairpins_are_found_on_the_climbs() {
    let alpe = climb("alpe-dhuez").1.hairpins().len();
    let stelvio = climb("stelvio-prato").1.hairpins().len();
    let ventoux = climb("ventoux-bedoin").1.hairpins().len();
    // The Alpe's 21 and the Stelvio's 48, give or take bends the survey rounds off or splits.
    assert!((17..=25).contains(&alpe), "Alpe d'Huez: {alpe}");
    assert!((38..=54).contains(&stelvio), "Stelvio: {stelvio}");
    assert!(ventoux < alpe);
}

#[test]
fn far_tiles_reach_the_islands() {
    let w = world();
    let far = tiles::far_tiles(w);
    for island in &w.map.islands {
        let road = island.road();
        let middle = road[road.len() / 2];
        assert!(far.contains(&key3(middle.x, middle.y)), "{}", island.id);
    }
    assert!(far.contains(&meshes::TileKey::new(3, 0, 0)));
    // The west past where Aeolia ended before it grew: Cove Point, the High Dunes, the Gannets and Tern Isle.
    for (x, y) in [(-21_500.0, -8_500.0), (-21_500.0, 5_000.0), (-24_150.0, -3_250.0), (-18_450.0, 9_300.0)] {
        assert!(far.contains(&key3(x, y)), "{x}, {y}");
    }
}

#[test]
fn the_ventouxs_weather_station_stands_just_past_its_top() {
    let w = world();
    for island in &w.map.islands {
        let s = &climb(&island.id).1.samples;
        let (top, before) = (s[s.len() - 1], s[s.len() - 6]);
        let heading = (top.y - before.y).atan2(top.x - before.x);
        let (x, y) = (top.x + heading.cos() * 45.0, top.y + heading.sin() * 45.0);
        let towers: Vec<_> = scattered(key0(x, y)).instances.iter().filter(|i| i.kind == K::SummitTower).copied().collect();
        let ventoux = island.id == "ventoux-bedoin";
        assert_eq!(towers.len(), if ventoux { 1 } else { 0 }, "{}", island.id);
        if !ventoux {
            continue;
        }
        assert!((towers.first().map_or(0.0, height) - top.elevation_m).abs() < 8.0);
        // Seen from far down the climb: the four-kilometre tile round it carries it too.
        let far = tiles::build(key3(x, y), w);
        assert!(far.scenery.instances.iter().any(|i| i.kind == K::SummitTower), "{}", island.id);
    }
}

#[test]
fn bends_have_chevrons_and_drops_guard_rails_below_the_high_pass() {
    let placed = along(climb("alpe-dhuez").1, 0.0, 1.0, false);
    let chevrons: Vec<_> = placed.iter().filter(|i| i.kind == K::HairpinSign && i.variant > 0).collect();
    assert!(chevrons.len() > 60, "round the bends: {}", chevrons.len());
    assert!(chevrons.iter().any(|i| i.variant == 1) && chevrons.iter().any(|i| i.variant == 2), "both ways");
    let rails = placed.iter().filter(|i| i.kind == K::Parapet && i.variant == 5).count();
    let stone = placed.iter().filter(|i| i.kind == K::Parapet && i.variant != 5).count();
    assert!(rails > stone, "mostly guard rails on the drops: {rails} rails, {stone} stone");
    assert!(stone > 0, "stone in the hairpins and some stretches");
}

#[test]
fn the_alpes_hairpin_plates_carry_their_numbers() {
    let placed = along(climb("alpe-dhuez").1, 0.0, 1.0, false);
    assert_eq!(placed.iter().filter(|i| i.kind == K::HairpinSign && i.variant == 0).count(), 21);
    // 21 down to 10 take two glyphs, 9 down to 1 one: 33 on the plates.
    assert!(placed.iter().filter(|i| i.kind == K::Digit).count() >= 33);
}

#[test]
fn kilometre_stones_read_their_numbers() {
    let placed = along(climb("ventoux-bedoin").1, 0.4, 0.6, false);
    assert!(placed.iter().any(|i| i.kind == K::KmMarker));
    assert!(placed.iter().any(|i| i.kind == K::Digit && i.variant as usize == PERCENT_GLYPH));
}

#[test]
fn each_climb_has_its_own_village() {
    let houses = |id: &str, from: f64, to: f64| -> BTreeSet<u8> {
        along(climb(id).1, from, to, true).iter().filter(|i| i.kind == K::ClimbHouse).map(|i| i.variant).collect()
    };
    assert!(houses("ventoux-bedoin", 0.0, 0.03).contains(&(ClimbHouse::StoneHouse as u8)), "Bédoin's stone houses");
    assert!(houses("alpe-dhuez", 0.88, 1.0).contains(&(ClimbHouse::Apartments as u8)), "the Alpe's apartment blocks");
    assert!(houses("stelvio-prato", 0.97, 1.0).contains(&(ClimbHouse::PassHotel as u8)), "the Stelvio's pass hotels");
    let flemish = houses("koppenberg", 0.0, 1.0);
    assert!(flemish.contains(&(ClimbHouse::Farmhouse as u8)) || flemish.contains(&(ClimbHouse::Barn as u8)), "Flemish farms");
    // No generic Aeolia houses on the islands.
    assert!(!along(climb("alpe-dhuez").1, 0.88, 1.0, false).iter().any(|i| i.kind == K::House));
}

#[test]
fn the_one_offs_stand_on_their_climbs() {
    let features = |id: &str| -> BTreeSet<u8> {
        along(climb(id).1, 0.0, 1.0, false).iter().filter(|i| i.kind == K::ClimbFeature).map(|i| i.variant).collect()
    };
    assert_eq!(features("ventoux-bedoin"), BTreeSet::from([ClimbFeature::Terrace as u8]));
    assert_eq!(features("alpe-dhuez"), BTreeSet::from([ClimbFeature::Chapel as u8]));
    assert_eq!(features("stelvio-prato"), BTreeSet::from([ClimbFeature::PassSign as u8]));
}

#[test]
fn the_alpes_chapel_stands_clear_on_hairpin_sixteen_at_the_roads_height() {
    let (alpe, road) = climb("alpe-dhuez");
    let (bend, _) = alpe.numbered_hairpins(road).into_iter().find(|b| b.1 == 16).expect("hairpin 16");
    let apex = road.samples[bend.index];
    let placed = along(road, 0.0, 1.0, true);
    let chapel = placed.iter().find(|i| i.kind == K::ClimbFeature).expect("a chapel");
    let (cx, cy) = at(chapel);
    assert!((cx - apex.x).hypot(cy - apex.y) < 30.0, "on the bend");
    assert!((height(chapel) - apex.elevation_m).abs() < 1.0, "at the road's height");
    let crowded = placed.iter().filter(|i| i.kind == K::ClimbHouse).map(at).any(|(x, y)| ((x - cx) as f32).hypot((y - cy) as f32) < 30.0);
    assert!(!crowded, "no house over it");
}

#[test]
fn the_stelvio_has_low_parapets_and_snow_walls_up_top() {
    let (stelvio, road) = climb("stelvio-prato");
    let placed = along(road, 0.85, 1.0, false);
    let parapets: Vec<_> = placed.iter().filter(|i| i.kind == K::Parapet).collect();
    assert!(!parapets.is_empty() && parapets.iter().all(|i| i.variant == 3 || i.variant == 1), "knee-high stone");
    let banks: Vec<_> = placed.iter().filter(|i| i.kind == K::SnowBank).collect();
    assert!(banks.len() > 150, "nearly unbroken along the top hairpins: {}", banks.len());
    assert!(banks.iter().all(|i| height(i) - stelvio.elevation_shift > 2540.0));
}

#[test]
fn the_stelvios_glaciers_come_down_beside_the_pass() {
    let w = world();
    let tongues = glaciers::tongues(w);
    assert!(tongues.len() >= 2);
    assert!(tongues.iter().all(|t| t.len() >= 10 && t[0][2] > t[t.len() - 1][2]), "narrowing to a snout");
    let head = tongues.first().and_then(|t| t.first()).expect("a tongue");
    assert!(glaciers::on_ice(w, head[0], head[1]));
    let mut out = TileScenery::default();
    glaciers::glaciers(key3(head[0], head[1]), w, &mut out);
    assert!(out.instances.iter().filter(|i| i.kind == K::Serac).count() > 20, "seen from afar");
}

#[test]
fn snow_lies_on_the_stelvios_north_slopes_with_a_sharp_edge() {
    let w = world();
    let (stelvio, road) = climb("stelvio-prato");
    let top = road.samples[road.samples.len() - 1];
    let (mut shares, mut north, mut south, mut north_count, mut south_count) = (vec![], 0.0, 0.0, 0.0, 0.0);
    for dx in (-30..=30).map(|k| k as f64 * 40.0) {
        for dy in (-30..=30).map(|k| k as f64 * 40.0) {
            let (x, y) = (top.x + dx, top.y + dy);
            let altitude = w.map.height(x, y) - stelvio.elevation_shift;
            if !(2500.0..=2800.0).contains(&altitude) {
                continue;
            }
            let share = glaciers::snow(x, y, altitude, &|gx, gy| meshes::ground::grid_height(w, gx, gy));
            shares.push(share);
            let fall = w.map.height(x, y - 10.0) - w.map.height(x, y + 10.0);
            if fall > 4.0 {
                north += share;
                north_count += 1.0;
            } else if fall < -4.0 {
                south += share;
                south_count += 1.0;
            }
        }
    }
    let (n, s) = (north / f64::max(north_count, 1.0), south / f64::max(south_count, 1.0));
    assert!(n > 0.5 && n > 2.0 * s, "north {n}, south {s}");
    // The share ramps softly so the ground's grid interpolates it; the terrain shader cuts it between 0.42 and 0.5.
    let edge = shares.iter().filter(|&&v| v > 0.4 && v < 0.52).count();
    assert!((edge as f64) < shares.len() as f64 * 0.1, "a sharp edge: {edge} of {}", shares.len());
}

#[test]
fn the_ventoux_summit_road_is_walled_both_sides() {
    let walls = along(climb("ventoux-bedoin").1, 0.975, 0.995, false);
    let count = walls.iter().filter(|i| i.kind == K::Parapet && i.variant == 4).count();
    assert!(count > 100, "{count} lengths of wall");
}

/// Each climb island is out of sight of Aeolia and Summit Isle and of every other island: the far tiles wanted round a
/// camera are its own world's only (spec `zephyr-world.md`).
#[test]
fn a_climb_island_is_out_of_sight_of_aeolia_and_the_others() {
    let w = world();
    let zones = |x: f64, y: f64| -> BTreeSet<Option<usize>> {
        tiles::TileKey::wanted(w, x, y).iter().map(|k| tiles::zone(w, k.center().0, k.center().1)).collect()
    };
    let plaza = w.map.junctions.iter().find(|j| j.id == "gate-plaza").unwrap();
    let market = w.map.junctions.iter().find(|j| j.id == "market").unwrap();
    let aeolias = tiles::far_in_sight(w, market.x, market.y);
    for (x, y) in [(market.x, market.y), (plaza.x, plaza.y)] {
        assert_eq!(zones(x, y), BTreeSet::from([None]), "Aeolia sees no island");
    }
    for (k, island) in w.map.islands.iter().enumerate() {
        let foot = island.road()[0];
        let mine = tiles::far_in_sight(w, foot.x, foot.y);
        assert!(tiles::zone(w, foot.x, foot.y) == Some(k) && !mine.is_empty(), "{} sees its own far ground", island.id);
        assert!(mine.iter().all(|t| !aeolias.contains(t)), "{}'s far ground isn't Aeolia's", island.id);
    }
}

/// The web's main thread zones far tiles from the numbers its worker sends, as the Mac does from the world.
#[test]
fn the_webs_sight_sees_what_the_world_does() {
    let w = world();
    let sight = tiles::Sight::from_numbers(&tiles::sight(w).to_numbers());
    assert_eq!(sight, *tiles::sight(w));
    let market = w.map.junctions.iter().find(|j| j.id == "market").unwrap();
    let feet = w.map.islands.iter().map(|i| i.road()[0]).map(|s| (s.x, s.y));
    for (x, y) in feet.chain([(market.x, market.y)]) {
        assert_eq!(tiles::TileKey::wanted_among(&sight.in_sight(x, y), x, y), tiles::TileKey::wanted(w, x, y));
    }
}
