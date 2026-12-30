//! The Stelvio above 2,300 m: its ploughed snow wall, its tundra and the glaciers riders see from the top hairpins
//! (Swift `StelvioHighGroundTests`).

mod common;

use common::*;
use meshes::ground::ground_cover;
use meshes::place::climb::snow_walls;
use meshes::scenery::TileScenery;
use std::collections::BTreeSet;
use world::climb_data::ClimbCover;
use world::swift::remainder;

#[test]
fn the_snow_wall_is_one_continuous_ploughed_wall() {
    let (_, road) = climb("stelvio-prato");
    let upper = &road.samples[road.samples.len() * 85 / 100..];
    let keys: BTreeSet<_> = upper.iter().map(|s| key0(s.x, s.y)).collect();
    let mut out = TileScenery::default();
    for key in keys {
        snow_walls(key, world(), &mut out);
    }
    let walls = &out.instances;
    let at: Vec<(f32, f32)> = walls.iter().map(|i| (i.transform.cols[3].x, i.transform.cols[3].z)).collect();
    // Runs 4 m long every 3.2 m: each overlaps its neighbour, and only the odd gap breaks the wall.
    let joined = (0..at.len())
        .filter(|&i| (0..at.len()).any(|j| j != i && (at[j].0 - at[i].0).hypot(at[j].1 - at[i].1) < 3.6))
        .count();
    assert!(walls.len() > 150, "{} runs", walls.len());
    assert!(joined as f64 > at.len() as f64 * 0.95, "{joined} of {} joined", at.len());
    // A sheer cut face toward the road, from below the verge to most of its height.
    let bank = &meshes::models::climb_features::snow_banks()[0];
    let face: Vec<f32> = bank.paint.positions.iter().filter(|p| p.z == 0.0).map(|p| p.y).collect();
    let (lo, hi) = (face.iter().copied().fold(f32::INFINITY, f32::min), face.iter().copied().fold(f32::NEG_INFINITY, f32::max));
    assert!(!face.is_empty() && lo < -0.3 && hi > 0.75, "face from {lo} to {hi}");
    // Heights from 1.3 m, rising toward the top.
    let heights: Vec<f64> = walls.iter().map(|i| i.transform.cols[1].y as f64).collect();
    let (lo, hi) = (heights.iter().copied().fold(f64::INFINITY, f64::min), heights.iter().copied().fold(f64::NEG_INFINITY, f64::max));
    assert!(lo >= 1.29 && hi <= 2.21, "heights {lo} to {hi}");
}

#[test]
fn above_the_pastures_the_ground_is_tundra() {
    let w = world();
    let (island, road) = climb("stelvio-prato");
    let top = road.samples[road.samples.len() - 1];
    let (mut tundra, mut open) = (0, 0);
    for dx in (-30..=30).map(|k| k as f64 * 50.0) {
        for dy in (-30..=30).map(|k| k as f64 * 50.0) {
            let (x, y) = (top.x + dx, top.y + dy);
            let height = w.map.height(x, y);
            if w.map.island(x, y).map(|i| i.id.as_str()) != Some(island.id.as_str())
                || !(2450.0..=2700.0).contains(&(height - island.elevation_shift))
                || island.cover(x, y) == ClimbCover::Rock
            {
                continue;
            }
            let packed = -(ground_cover(x, y, height, 0, w, None).1 as f64) - 1.0;
            let whole = packed.floor() as i64;
            let (rock, snow) = (whole % 10, whole / 10);
            if snow != 0 {
                continue;
            }
            open += 1;
            if (1..=8).contains(&rock) && packed % 1.0 > 0.9 {
                tundra += 1;
            }
        }
    }
    assert!(open > 100, "{open} open points");
    assert!(tundra as f64 > open as f64 * 0.9, "turf in patches between scree, not pasture: {tundra} of {open}");
}

#[test]
fn riders_on_the_top_hairpins_look_straight_at_a_glacier() {
    let w = world();
    let (island, road) = climb("stelvio-prato");
    let tongues = meshes::glaciers::tongues(w);
    let ice: Vec<[f64; 3]> = tongues.iter().flat_map(|t| (t.len() / 3..t.len()).step_by(3).map(|i| t[i])).collect();
    let s = &road.samples;
    let views = (s.len() / 2..s.len() - 2)
        .step_by(4)
        .filter(|&i| s[i].elevation_m - island.elevation_shift > 2450.0)
        .filter(|&i| {
            let eye = s[i];
            let heading = (s[i + 2].y - eye.y).atan2(s[i + 2].x - eye.x);
            let from = eye.elevation_m + 2.0;
            let seen = ice
                .iter()
                .filter(|p| {
                    if remainder((p[1] - eye.y).atan2(p[0] - eye.x) - heading, 2.0 * std::f64::consts::PI).abs() >= 0.4 {
                        return false;
                    }
                    let to = w.map.height(p[0], p[1]) + 4.0;
                    (1..40).all(|k| {
                        let t = k as f64 / 40.0;
                        w.map.height(eye.x + (p[0] - eye.x) * t, eye.y + (p[1] - eye.y) * t) < from + (to - from) * t - 1.0
                    })
                })
                .count();
            seen >= 3
        })
        .count();
    assert!(views >= 3, "ice dead ahead, over the ground, from several points on the top hairpins: {views}");
}
