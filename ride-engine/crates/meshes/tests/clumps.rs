//! No shrub, tussock or rock reaches onto a road: swept over whole routes through woods, hills and the climbs, every
//! clump's full spread against the paving, shoulder and edge lines of the road nearest it (spec `zephyr-world.md`).

mod common;

use common::*;
use meshes::place::scenery::{clump_clear, clump_reach_m};
use meshes::scenery::SceneryKind as K;

const ROUTES: [&str; 9] = ["beech-hills", "pinewood-gravel", "ridgeway", "valley-circuit", "vineyard-lanes", "alpe-dhuez", "stelvio-prato", "ventoux-bedoin", "koppenberg"];

#[test]
fn no_clump_reaches_onto_a_road_along_whole_routes() {
    let w = world();
    let mut keys = Vec::new();
    for id in ROUTES {
        for p in route(id).points.iter().step_by(4) {
            let k = key0(p.x, p.y);
            for (dx, dy) in [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)] {
                keys.push(meshes::TileKey::new(0, k.x + dx, k.y + dy));
            }
        }
    }
    let all = scatter_all(keys);
    let (mut checked, mut shrubs, mut bad) = (0, 0, Vec::new());
    for i in &all {
        let Some(reach) = clump_reach_m(i) else { continue };
        let (x, y) = at(i);
        checked += 1;
        shrubs += usize::from(i.kind == K::Shrub);
        if !clump_clear(w, x, y, reach) {
            let hit = w.map.nearest_road(x, y).unwrap();
            bad.push(format!("{:?} at ({x:.0}, {y:.0}) reaching {reach:.1} m, {:.1} m from road {}", i.kind, hit.distance_m, hit.road));
        }
    }
    assert!(bad.is_empty(), "{} of {checked} clumps reach a road: {:?}", bad.len(), &bad[..bad.len().min(12)]);
    assert!(shrubs > 500, "{shrubs} shrubs swept");
}
