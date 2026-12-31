//! Sweeps of the ground cover as a ride builds it, over whole routes and towns, against the world it grows in.

use glam::Vec2;

use super::big::{BIG_CHUNK, SHRUB_SPREAD};
use super::noise::Rng;
use super::props::{self, MeshId, TreeModels};
use super::terrain::Ground;
use super::{Cover, CHUNK};

fn world() -> meshes::World {
    let res = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let mut names: Vec<_> = std::fs::read_dir(res.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
    names.sort();
    let climbs: Vec<Vec<u8>> = names.iter().map(|p| std::fs::read(p).unwrap()).collect();
    meshes::World::from_design(&std::fs::read_to_string(res.join("Aeolia/aeolia.json")).unwrap(), &climbs).unwrap()
}

/// The ground of the level 0 tiles round every point, as the stream hands it to the cover.
fn ground(w: &meshes::World, points: impl Iterator<Item = (f64, f64)>) -> Ground {
    let mut keys = std::collections::BTreeSet::new();
    for (x, y) in points {
        let (kx, ky) = ((x / 256.0).floor() as i64, (y / 256.0).floor() as i64);
        for dx in -1..=1 {
            for dy in -1..=1 {
                keys.insert((kx + dx, ky + dy));
            }
        }
    }
    let mut g = Ground::default();
    g.land = Some(zwl_land(w));
    for &(x, y) in &keys {
        let bytes = meshes::link::tile(&meshes::tiles::build(meshes::TileKey::new(0, x, y), w));
        if let Ok(zwl::Message::Tile(t)) = zwl::decode(bytes[0], &bytes[5..], zwl::VERSION) {
            g.add_tile(&t);
        }
    }
    g
}

fn zwl_land(w: &meshes::World) -> zwl::LandCover {
    let bytes = meshes::link::land_cover(&meshes::land_cover::aeolia(w));
    match zwl::decode(bytes[0], &bytes[5..], zwl::VERSION) {
        Ok(zwl::Message::LandCover(l)) => l,
        _ => panic!("land cover"),
    }
}

/// The grass cards swept over every town, village, harbour and hamlet: on their built-up ground (the generator's 9 m
/// round each building) only the mown lawn's short tufts grow, none of them within 2 m of a street's
/// paving, so no meadow grass, crops or flowers stand in the plots and nothing grows out of a sidewalk or a facade.
#[test]
fn towns_grow_only_a_short_lawn_clear_of_their_streets() {
    let w = world();
    let towns = meshes::place::town::settlements(&w);
    // Built-up as the terrain marks its 2 m vertices, from the generator's 4 m grid: every corner of the cell.
    let snap = |v: f64, m: f64| (v / m).floor() * m;
    let built = |x: f64, y: f64| {
        [(0.0, 0.0), (2.0, 0.0), (0.0, 2.0), (2.0, 2.0)].iter().all(|(dx, dy)| {
            let (gx, gy) = (snap(snap(x, 2.0) + dx, 4.0), snap(snap(y, 2.0) + dy, 4.0));
            !w.in_glade(gx, gy) && meshes::place::town_plan::built_up(&w, gx, gy)
        })
    };
    let cover = Cover::default();
    let (mut lawn, mut bad) = (0, Vec::new());
    for s in towns.iter() {
        let g = ground(&w, [(s.x, s.y)].into_iter());
        let r = s.core_m.clamp(100.0, 260.0) as f32;
        let (x, z) = (s.x as f32, -s.y as f32);
        for cx in ((x - r) / CHUNK).floor() as i32..=((x + r) / CHUNK).floor() as i32 {
            for cz in ((z - r) / CHUNK).floor() as i32..=((z + r) / CHUNK).floor() as i32 {
                let origin = Vec2::new(cx as f32 * CHUNK, cz as f32 * CHUNK);
                let mut rng = Rng::new(Rng::seed(&[0, cx as i64, cz as i64]));
                for (row, tufts) in cover.cards(&g, origin, &mut rng).iter().enumerate() {
                    for t in tufts {
                        let (tx, tz) = (t.position[0], t.position[2]);
                        // The road's own mown verge keeps its grass; a pasture's or lakeshore's twin tuft lands up to 0.57 m
                        // from its root, so the lawn is judged 0.6 m in from either.
                        let (bx, by) = (tx as f64, -tz as f64);
                        let inside = [(0.0, 0.0), (0.6, 0.6), (-0.6, 0.6), (0.6, -0.6), (-0.6, -0.6)].iter().all(|(dx, dy)| built(bx + dx, by + dy));
                        if g.on_road(tx, tz, 0.6, false) || !inside {
                            continue;
                        }
                        lawn += 1;
                        if row != 0 || t.tall > 0.7 || g.on_tarmac(tx, tz, 1.9) {
                            bad.push(format!("{:?} ({tx:.0}, {:.0}) row {row} {:.2} tall", s.kind, -tz, t.tall));
                        }
                    }
                }
            }
        }
    }
    assert!(bad.is_empty(), "{} of {lawn} tufts on built-up ground aren't lawn: {:?}", bad.len(), &bad[..bad.len().min(10)]);
    assert!(lawn > 5000, "{lawn} tufts swept");
}

/// The middle layer's shrubs, swept along whole routes through woods and hills chunk by chunk as a ride builds
/// them: none reaches within a shoulder's width of the road's hard surface (as drawn) at its full spread.
#[test]
fn middle_layer_shrubs_keep_off_the_road_along_whole_routes() {
    let w = world();
    let mut points = Vec::new();
    let mut chunks = std::collections::BTreeSet::new();
    for id in ["beech-hills", "pinewood-gravel", "ridgeway", "valley-circuit"] {
        let route = world::route_library::by_id(&w.map, id).unwrap();
        for p in route.points.iter().step_by(3) {
            points.push((p.x, p.y));
            let (x, z) = (p.x as f32, -p.y as f32);
            chunks.insert(((x / BIG_CHUNK).floor() as i32, (z / BIG_CHUNK).floor() as i32));
        }
    }
    let g = ground(&w, points.into_iter());
    let (cover, models) = (Cover::default(), TreeModels::default());
    let (mut checked, mut bad) = (0, Vec::new());
    for &(cx, cz) in &chunks {
        let origin = Vec2::new(cx as f32 * BIG_CHUNK, cz as f32 * BIG_CHUNK);
        let mut rng = Rng::new(Rng::seed(&[0, cx as i64, cz as i64]));
        for (id, m) in cover.big(&g, origin, &mut rng, true, &models) {
            let MeshId::Own(own) = id else { continue };
            if !(props::SHRUBS..props::SHRUBS + 4).contains(&own) {
                continue;
            }
            let reach = SHRUB_SPREAD * m.x_axis.truncate().length().max(m.z_axis.truncate().length());
            let (x, y) = (m.w_axis.x as f64, -m.w_axis.z as f64);
            checked += 1;
            // Every road cell within the canopy and a shoulder's width of it, densely: none may be hard.
            let r = reach + 0.9;
            let n = (r / 0.25).ceil() as i32;
            let on = (-n..=n).flat_map(|i| (-n..=n).map(move |j| (i as f32 * 0.25, j as f32 * 0.25))).find(|&(dx, dz)| {
                dx.hypot(dz) <= r && g.on_tarmac(m.w_axis.x + dx, m.w_axis.z + dz, 0.0)
            });
            if let Some((dx, dz)) = on {
                bad.push(format!("({x:.0}, {y:.0}) reaching {reach:.1} m, hard ground {:.1} m off", dx.hypot(dz)));
            }
        }
    }
    assert!(bad.is_empty(), "{} of {checked} shrubs reach a road: {:?}", bad.len(), &bad[..bad.len().min(10)]);
    assert!(checked > 300, "{checked} shrubs swept");
}
