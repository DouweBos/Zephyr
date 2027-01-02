//! A gravel track's furniture on the shipped design's Pine Road (spec/composites/aeolia-world-design.md, Track
//! scenery): a barrier and signpost at each end of the doubletrack, waymarks along it, a cattle grid and gate where
//! it leaves the wood, the ford's stones in the brook.
mod common;

use common::repo;
use meshes::place::tracks::{runs, ENTRY_M};
use meshes::scenery::{SceneryInstance, SceneryKind as K};
use meshes::{tiles, TileKey, World};
use std::collections::BTreeSet;
use std::sync::OnceLock;
use world::road::Road;
use world::surface::TRACK_DOUBLE;

fn world() -> &'static World {
    static W: OnceLock<World> = OnceLock::new();
    W.get_or_init(|| {
        let res = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
        let design = std::fs::read_to_string(res.join("Aeolia/aeolia.json")).unwrap();
        let mut names: Vec<_> = std::fs::read_dir(res.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        let climbs: Vec<Vec<u8>> = names.iter().map(|p| std::fs::read(p).unwrap()).collect();
        World::from_design(&design, &climbs).unwrap()
    })
}

fn pine_road(w: &World) -> &Road {
    w.map.roads.iter().find(|r| r.name == "Pine Road").unwrap()
}

/// Every instance of `kind` in the level-0 tiles Pine Road crosses.
fn placed(w: &World, kind: K) -> Vec<SceneryInstance> {
    let keys: BTreeSet<TileKey> =
        pine_road(w).samples.iter().map(|s| TileKey::new(0, (s.x / 256.0).floor() as i64, (s.y / 256.0).floor() as i64)).collect();
    keys.into_iter().flat_map(|k| tiles::scenery(k, w).instances).filter(|i| i.kind == kind).collect()
}

/// Metres along Pine Road of an instance, and how far off its centre line.
fn along(road: &Road, i: &SceneryInstance) -> (f64, f64) {
    let (x, y) = (i.transform.cols[3].x as f64, -i.transform.cols[3].z as f64);
    let mut best = (0.0, f64::INFINITY);
    for (k, w) in road.samples.windows(2).enumerate() {
        let (dx, dy) = (w[1].x - w[0].x, w[1].y - w[0].y);
        let t = (((x - w[0].x) * dx + (y - w[0].y) * dy) / (dx * dx + dy * dy)).clamp(0.0, 1.0);
        let d = (w[0].x + dx * t - x).hypot(w[0].y + dy * t - y);
        if d < best.1 {
            best = ((k as f64 + t) * world::route::SPACING, d);
        }
    }
    best
}

#[test]
fn pinewood_has_its_barriers_signposts_and_ford() {
    let w = world();
    let road = pine_road(w);
    let runs = runs(road);
    assert_eq!(runs.len(), 1, "one doubletrack, hardpack and chunky: {runs:?}");
    let (start, end, track) = runs[0];
    assert_eq!(track, TRACK_DOUBLE);
    // A barrier beside the track at each end, clear of it, and a signpost across from each.
    let barriers: Vec<_> = placed(w, K::FireBarrier).iter().map(|i| along(road, i)).collect();
    assert_eq!(barriers.len(), 2, "{barriers:?}");
    for (m, off) in &barriers {
        assert!((m - start - ENTRY_M).abs() < 1.0 || (m - end + ENTRY_M).abs() < 1.0, "{m}");
        assert!(*off > 1.8 + 0.9, "{off}");
    }
    let signs: Vec<_> = placed(w, K::TrailSign).into_iter().map(|i| (i.variant, along(road, &i))).collect();
    assert_eq!(signs.iter().filter(|s| s.0 == 0).count(), 2, "{signs:?}");
    assert!(signs.iter().filter(|s| s.0 == 1).count() >= 4, "waymarks along 5 km: {signs:?}");
    // Where the track comes out of the wood into grazing, a cattle grid across it and a field gate beside.
    let grids: Vec<_> = placed(w, K::CattleGrid).iter().map(|i| along(road, i)).collect();
    assert_eq!(grids.len(), 1, "{grids:?}");
    assert!(grids[0].1 < 0.5, "{grids:?}");
    let gates: Vec<_> = placed(w, K::FieldGate).iter().map(|i| along(road, i)).collect();
    assert!(gates.len() == 1 && (gates[0].0 - grids[0].0).abs() < 1.0 && gates[0].1 > 1.8 + 2.0, "{gates:?}");
    // The ford's stones where the track dips through Pine Brook.
    let fords = placed(w, K::Ford);
    assert_eq!(fords.len(), 1);
    let (m, off) = along(road, &fords[0]);
    let (a, b) = road.fords[0];
    assert!((m - (a + b) / 2.0).abs() < 1.0 && off < 0.5, "{m} {off}");
}
