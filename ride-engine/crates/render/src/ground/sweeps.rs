//! Sweeps of the ground cover as a ride builds it, over whole routes and towns, against the world it grows in.

use glam::Vec2;

use super::big::BIG_CHUNK;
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

/// The middle layer, swept along whole routes through woods, hills, polder and vines chunk by chunk as a ride builds
/// it: no shrub, hedge, pollard, post, wire, bale, trough or vine row reaches within a shoulder's width of the road's
/// hard surface (as drawn) at its full footprint below head height, nor a tree's trunk or a stone, nor a hedgerow
/// tree's crown; and no grass card roots on it (spec `zephyr-world.md`, roads kept clear).
#[test]
fn the_ground_cover_keeps_off_the_road_along_whole_routes() {
    let w = world();
    let mut points = Vec::new();
    let mut chunks = std::collections::BTreeSet::new();
    for id in ["beech-hills", "pinewood-gravel", "ridgeway", "valley-circuit", "polder-classic", "vineyard-lanes", "chapel-circuit"] {
        let route = world::route_library::by_id(&w.map, id).unwrap();
        for p in route.points.iter().step_by(3) {
            points.push((p.x, p.y));
            let (x, z) = (p.x as f32, -p.y as f32);
            chunks.insert(((x / BIG_CHUNK).floor() as i32, (z / BIG_CHUNK).floor() as i32));
        }
    }
    let g = ground(&w, points.into_iter());
    let models = TreeModels { broadleaf: vec![(0, 0)], ..TreeModels::default() };
    let cover = Cover::default();
    let footprints = props::footprints(2.6);
    let (mut checked, mut hedges, mut tufts, mut bad) = (0, 0, 0, Vec::new());
    let mut hedge_trees = 0;
    for &(cx, cz) in &chunks {
        let origin = Vec2::new(cx as f32 * BIG_CHUNK, cz as f32 * BIG_CHUNK);
        let mut rng = Rng::new(Rng::seed(&[0, cx as i64, cz as i64]));
        for (id, m) in cover.big(&g, origin, &mut rng, true, &models) {
            // An own model's footprint, or a tree's trunk and a stone's middle.
            let (f, what) = match id {
                MeshId::Own(own) => (footprints[own as usize], format!("own {own}")),
                MeshId::App(kind, v) => ([-0.35, 0.35, -0.35, 0.35], format!("kind {kind}-{v}")),
            };
            checked += usize::from(matches!(id, MeshId::Own(_)));
            hedges += usize::from(matches!(id, MeshId::Own(o) if (props::HEDGES..props::HEDGES + 6).contains(&o)));
            let (nx, nz) = (((f[1] - f[0]) / 0.25).ceil().max(1.0) as i32, ((f[3] - f[2]) / 0.25).ceil().max(1.0) as i32);
            let on = (0..=nx).flat_map(|i| (0..=nz).map(move |j| (i, j))).map(|(i, j)| {
                m.transform_point3(glam::Vec3::new(f[0] + (f[1] - f[0]) * i as f32 / nx as f32, 0.0, f[2] + (f[3] - f[2]) * j as f32 / nz as f32))
            }).find(|q| g.on_tarmac(q.x, q.z, 0.9));
            if let Some(q) = on {
                bad.push(format!("{what} at ({:.0}, {:.0}) within 0.9 m of hard ground at ({:.1}, {:.1})", m.w_axis.x, -m.w_axis.z, q.x, -q.z));
            }
            // A hedgerow tree's whole crown, the widest oak's reach at its size.
            if id == MeshId::App(0, 0) {
                hedge_trees += 1;
                let reach = 6.5 * m.x_axis.length();
                if g.on_tarmac(m.w_axis.x, m.w_axis.z, reach) {
                    bad.push(format!("a hedgerow tree at ({:.0}, {:.0}) whose {reach:.1} m crown reaches the road", m.w_axis.x, -m.w_axis.z));
                }
            }
        }
    }
    for &(cx, cz) in &chunks {
        for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
            let (x, z) = (cx * 2 + i, cz * 2 + j);
            let origin = Vec2::new(x as f32 * CHUNK, z as f32 * CHUNK);
            let mut rng = Rng::new(Rng::seed(&[0, x as i64, z as i64]));
            for t in cover.cards(&g, origin, &mut rng).iter().flatten() {
                tufts += 1;
                // Its root on the hard surface itself, past the cells' interpolation.
                if g.edge_distance(t.position[0], t.position[2]) < -0.1 {
                    let (bx, by) = (t.position[0] as f64, -t.position[2] as f64);
                    let road = w.map.nearest_road(bx, by).map_or(String::new(), |h| format!("{} {:?} {:.1}/{:.1}", w.map.roads[h.road].name, h.surface, h.distance_m, h.half_width));
                    bad.push(format!("a grass tuft at ({bx:.1}, {by:.1}) edge {:.2} by {road}", g.edge_distance(t.position[0], t.position[2])));
                }
            }
        }
    }
    assert!(bad.is_empty(), "{} of {checked} models and {tufts} tufts on or by a road: {:?}", bad.len(), &bad[..bad.len().min(12)]);
    assert!(checked > 3000 && hedges > 300 && hedge_trees > 3, "{checked} models, {hedges} hedge segments, {hedge_trees} hedgerow trees swept");
}
