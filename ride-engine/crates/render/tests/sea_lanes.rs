//! The lane boats over a day, as the renderer places them from the stretches the tiles carry: never within 12 m of
//! another boat, moored or under way, and never on land (spec `world-life.md`).

use glam::Vec2;
use meshes::place::harbours::moored;
use meshes::place::sea::sea;
use meshes::scenery::{SceneryKind as K, TileScenery};
use meshes::{TileKey, World};
use render::life::sea::{boat_on, Stretch};

fn world() -> World {
    let res = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let mut names: Vec<_> = std::fs::read_dir(res.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
    names.sort();
    let climbs: Vec<Vec<u8>> = names.iter().map(|p| std::fs::read(p).unwrap()).collect();
    World::from_design(&std::fs::read_to_string(res.join("Aeolia/aeolia.json")).unwrap(), &climbs).unwrap()
}

/// Every lane's stretches, from the near tiles along it, as a ride would load them.
fn stretches(w: &World) -> Vec<Stretch> {
    let mut keys = std::collections::BTreeSet::new();
    for lane in &sea(w).lanes {
        for p in lane.points.windows(2) {
            let len = (p[1].0 - p[0].0).hypot(p[1].1 - p[0].1);
            for i in 0..=(len / 50.0).ceil() as usize {
                let t = (i as f64 * 50.0 / len).min(1.0);
                let (x, y) = (p[0].0 + (p[1].0 - p[0].0) * t, p[0].1 + (p[1].1 - p[0].1) * t);
                let (i, j) = ((x / 256.0).floor() as i64, (y / 256.0).floor() as i64);
                for (di, dj) in [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)] {
                    keys.insert(TileKey::new(0, i + di, j + dj));
                }
            }
        }
    }
    let mut out = Vec::new();
    for k in keys {
        let mut tile = TileScenery::default();
        meshes::place::harbours::sea_life(k, w, &mut tile);
        for i in tile.instances.iter().filter(|i| i.kind == K::SeaLane) {
            let c = i.transform.cols;
            let inst = zwl::Instance {
                kind: 53,
                variant: i.variant,
                transform: zwl::Transform { basis: [[c[0].x, c[0].y, c[0].z], [c[1].x, c[1].y, c[1].z], [c[2].x, c[2].y, c[2].z]], origin: [c[3].x, c[3].y, c[3].z] },
            };
            out.push(Stretch::from_instance(&inst));
        }
    }
    out
}

#[test]
fn boats_keep_apart_and_off_the_land() {
    let w = world();
    let all = stretches(&w);
    let lanes = sea(&w).lanes.len();
    let fixed: Vec<Vec2> = moored(&w)
        .iter()
        .map(|m| Vec2::new(m.x as f32, -m.y as f32))
        .chain(w.landmarks().iter().filter(|m| m.kind == world::landmarks::LandmarkKind::Boat).map(|m| Vec2::new(m.x as f32, -m.y as f32)))
        .collect();
    let mut closest = f32::MAX;
    for step in 0..(4 * 3600 / 3) {
        let t = step as f64 * 3.0;
        let boats: Vec<Vec2> = all.iter().filter_map(|s| boat_on(s, t, 0.0)).map(|(m, _)| Vec2::new(m.w_axis.x, m.w_axis.z)).collect();
        assert_eq!(boats.len(), lanes, "one boat per lane at {t}");
        for (k, a) in boats.iter().enumerate() {
            assert!(w.map.terrain(a.x as f64, -a.y as f64) < -1.0, "a boat aground at {a} at {t}");
            for b in boats[k + 1..].iter().chain(&fixed) {
                closest = closest.min(a.distance(*b));
                assert!(a.distance(*b) >= 12.0, "boats {a} and {b} within 12 m at {t}");
            }
        }
    }
    eprintln!("closest {closest:.1} m");
}
