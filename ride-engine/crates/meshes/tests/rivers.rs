//! Raised and flowing water drawn inside its banks, the banks' ground and works, and the structures across it
//! (spec/composites/zephyr-world.md), on the shipped design with the river fixtures laid in.
#[path = "../../../tests/fixtures/fixture.rs"]
mod fixture;

use meshes::mesh::WorldMesh;
use meshes::place::river_works::river_works;
use meshes::scenery::{SceneryKind, TileScenery};
use meshes::{tiles, water, TileKey, World};
use serde_json::{json, Value};
use std::sync::OnceLock;
use world::land::Water;

fn world_of(design: &str) -> World {
    World::from_design(design, &[]).unwrap()
}

fn canal() -> &'static World {
    static W: OnceLock<World> = OnceLock::new();
    W.get_or_init(|| world_of(&fixture::design("raised-canal")))
}

fn river<'a>(w: &'a World, name: &str) -> &'a Water {
    w.waters().0.iter().find(|r| r.name == name).unwrap()
}

fn key(level: usize, x: f64, y: f64) -> TileKey {
    let size = tiles::SIZES[level];
    TileKey::new(level, (x / size).floor() as i64, (y / size).floor() as i64)
}

const CANAL_Y: f64 = -2600.0;

/// Map x, y of each of a mesh's vertices, with its index.
fn vertices(mesh: &WorldMesh) -> impl Iterator<Item = (usize, f64, f64, f64)> + '_ {
    mesh.positions.iter().enumerate().map(|(i, p)| (i, p.x as f64, -p.z as f64, p.y as f64))
}

#[test]
fn raised_water_stays_inside_its_waterline() {
    let w = canal();
    let c = river(w, "Raised Canal");
    for level in 0..=3 {
        for x in [-10300.0, -9700.0, -9000.0] {
            let mesh = water::water(key(level, x, CANAL_Y), w);
            let mut near = 0;
            for (_, vx, vy, h) in vertices(&mesh) {
                // Its own water: up at its level and clear of the Sluice Canal it locks down into.
                if vx > -8450.0 || h < 1.0 || c.line.is_far(vx, vy, 120.0) {
                    continue;
                }
                near += 1;
                let a = c.across(vx, vy);
                assert!(a.d <= a.section.half + 0.45, "level {level}: water {:.1} m from the middle at {vx:.0}, {vy:.0}", a.d);
            }
            assert!(near > 0, "level {level} draws the canal near {x}");
        }
    }
}

/// The highest drawn ground straight down through a point of a mesh.
fn top(mesh: &WorldMesh, x: f64, y: f64) -> Option<f64> {
    let (x, z) = (x as f32, -y as f32);
    let mut best: Option<f32> = None;
    for t in mesh.indices.chunks_exact(3) {
        let [a, b, c] = [0, 1, 2].map(|k| mesh.positions[t[k] as usize]);
        let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z);
        if d.abs() <= 1e-9 {
            continue;
        }
        let u = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d;
        let v = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d;
        if u >= -1e-4 && v >= -1e-4 && u + v <= 1.0 + 1e-4 {
            let h = u * a.y + v * b.y + (1.0 - u - v) * c.y;
            best = Some(best.map_or(h, |m| m.max(h)));
        }
    }
    best.map(f64::from)
}

#[test]
fn the_fine_ground_holds_the_banks() {
    let w = canal();
    let x = -10100.0;
    for d in [24.0, 29.0, 33.0, 40.0] {
        assert!(w.on_banks(x, CANAL_Y + d) && w.fine_ground(x, CANAL_Y + d), "{d} m out is on the banks");
    }
    assert!(!w.on_banks(x, CANAL_Y + 200.0));
    let drawn = |d: f64| top(&tiles::terrain(key(0, x, CANAL_Y + d), w), x, CANAL_Y + d).unwrap();
    let crest = drawn(29.0);
    assert!((crest - 6.3).abs() < 0.2, "the crest drawn at {crest}");
    let toe = drawn(60.0);
    assert!(toe < 3.2, "the polder drawn at {toe}");
    let face = drawn(37.0);
    assert!(face > toe + 0.5 && face < crest - 0.5, "the land-side face drawn at {face}");
}

#[test]
fn banks_carry_revetment_and_reeds() {
    let w = canal();
    let c = river(w, "Raised Canal");
    let (mut stone, mut reeds) = (0, 0);
    let mut x = -10400.0;
    while x < -8700.0 {
        for side in [1.0, -1.0] {
            let mut out = TileScenery::default();
            river_works(key(0, x, CANAL_Y + side * 24.0), w, &mut out);
            for i in &out.instances {
                let o = i.transform.origin();
                let (ix, iy) = (o.x as f64, -o.z as f64);
                let d = c.across(ix, iy).d;
                match i.kind {
                    SceneryKind::Deck if d < 30.0 => {
                        assert!((d - 23.3).abs() < 1.0, "revetment {d:.1} m out");
                        stone += 1;
                    }
                    SceneryKind::Tussock => {
                        assert!(d > 23.0 && d < 25.0, "reeds {d:.1} m out");
                        reeds += 1;
                    }
                    _ => {}
                }
            }
        }
        x += 256.0;
    }
    assert!(stone > 20 && reeds > 20, "{stone} stones, {reeds} reeds");
}

#[test]
fn flowing_water_carries_its_current() {
    let w = canal();
    let mesh = water::water(key(0, -10000.0, CANAL_Y), w);
    let c = river(w, "Raised Canal");
    let (mut on, mut edge) = (0, 0);
    for (i, vx, vy, h) in vertices(&mesh) {
        if (h - 4.9).abs() > 0.01 || c.line.is_far(vx, vy, 30.0) {
            continue;
        }
        on += 1;
        // East along the line at 0.3 m/s: world +x.
        let uv = mesh.uvs[i];
        assert!((uv.x - 0.3).abs() < 1e-4 && uv.y.abs() < 1e-4, "its current {uv:?}");
        let n = mesh.normals[i];
        if n.x > 0.5 {
            edge += 1;
            assert!(c.across(vx, vy).d > 23.0 * 0.6, "edge closeness only toward the bank");
        }
    }
    assert!(on > 10 && edge > 0);
    // Still water keeps the wind's alone.
    let shipped = world_of(&fixture::shipped());
    let lake = water::water(key(0, 2600.0, 1400.0), &shipped);
    assert!(!lake.is_empty() && lake.uvs.iter().all(|uv| uv.x == 0.0 && uv.y == 0.0));
}

#[test]
fn locks_and_weirs_are_built_across_the_water() {
    let w = canal();
    let c = river(w, "Raised Canal");
    // The lock halfway along the second stretch.
    let (a, b) = (c.line.points[1], c.line.points[2]);
    let (lx, ly) = ((a.x + b.x) / 2.0, (a.y + b.y) / 2.0);
    let mut out = TileScenery::default();
    river_works(key(0, lx, ly), w, &mut out);
    let of = |kind: SceneryKind| -> Vec<_> {
        out.instances.iter().filter(|i| i.kind == kind).map(|i| i.transform.origin()).filter(|o| (o.x as f64 - lx).hypot(-o.z as f64 - ly) < 40.0).collect()
    };
    // A 40 by 7 m chamber: walls in 5 m modules along both sides and across both heads, a bollard or ladder on some.
    let walls = of(SceneryKind::LockWall);
    assert!(walls.len() >= 20, "chamber and head walls: {}", walls.len());
    let variants: Vec<u8> = out.instances.iter().filter(|i| i.kind == SceneryKind::LockWall).map(|i| i.variant).collect();
    assert!(variants.contains(&1) && variants.contains(&2), "bollards and a ladder");
    // Their copings at the upper water's crest, the chamber's faces 3.5 m either side of the line.
    assert!(walls.iter().all(|o| (o.y - 6.3).abs() < 0.01));
    assert!(walls.iter().any(|o| ((-o.z as f64) - ly).abs() - 3.5 < 0.01));
    // Two leaves at each end of the chamber, hinged at its walls.
    let gates = of(SceneryKind::LockGate);
    assert_eq!(gates.len(), 4);
    assert!(gates.iter().all(|o| ((o.x as f64 - lx).abs() - 20.0).abs() < 0.5 && (((-o.z as f64) - ly).abs() - 3.5).abs() < 0.01));
    assert_eq!(of(SceneryKind::LockHouse).len(), 1);
    assert!(of(SceneryKind::Deck).is_empty(), "no stone boxes");
    // A weir across a flowing beck where its level steps.
    let mut d: Value = serde_json::from_str(&fixture::design("valley-river")).unwrap();
    let pool = d["rivers"].as_array_mut().unwrap().iter_mut().find(|r| r["name"] == "Pool Beck").unwrap();
    pool["structures"] = json!([{"at": 1.5, "kind": "weir", "name": "Pool Weir"}]);
    let valley = world_of(&d.to_string());
    let beck = river(&valley, "Pool Beck");
    let (a, b) = (beck.line.points[1], beck.line.points[2]);
    let (wx, wy) = ((a.x + b.x) / 2.0, (a.y + b.y) / 2.0);
    let mut out = TileScenery::default();
    river_works(key(0, wx, wy), &valley, &mut out);
    let sill: Vec<_> = out.instances.iter().filter(|i| i.kind == SceneryKind::Deck).map(|i| i.transform.origin()).filter(|o| (o.x as f64 - wx).hypot(-o.z as f64 - wy) < 3.0).collect();
    assert_eq!(sill.len(), 1);
    // A beam's origin is its middle: the sill's top at the upper level, its body down into the bed.
    let middle = sill[0].y as f64;
    assert!(middle < beck.levels[1] && middle > beck.levels[1] - 2.0, "the sill's middle at {middle}");
}


#[test]
fn the_level_carries_banks_flow_structures_and_outflows() {
    for (name, w) in [("raised-canal", canal()), ("valley-river", &world_of(&fixture::design("valley-river")))] {
        let text = serde_json::to_string(&meshes::baked::features::water_file(w)).unwrap();
        let file = level::WaterFile::parse(&text).unwrap();
        let design = &w.map.land().design;
        let rivers = meshes::baked::features::rivers(&file);
        assert_eq!(rivers.len(), design.rivers.len());
        for (read, made) in rivers.iter().zip(&design.rivers) {
            assert_eq!((&read.name, &read.extras, read.canal, &read.line), (&made.name, &made.extras, made.canal, &made.line), "{name}");
        }
        let outflows: Vec<_> = meshes::baked::features::lakes(&file).into_iter().map(|l| l.outflow).collect();
        assert_eq!(outflows, design.lakes.iter().map(|l| l.outflow.clone()).collect::<Vec<_>>());
    }
    // A plain river writes none of them.
    let shipped = world_of(&fixture::shipped());
    let text = serde_json::to_string(&meshes::baked::features::water_file(&shipped)).unwrap();
    assert!(!text.contains("banks") && !text.contains("flow") && !text.contains("structures") && !text.contains("outflow"));
}

#[test]
fn nothing_grows_in_raised_water() {
    let w = canal();
    let land = w.map.land();
    let mut wet = Vec::new();
    for (level, x) in [(0, -9240.0), (0, -9700.0), (1, -9240.0), (1, -9700.0)] {
        let k = key(level, x, CANAL_Y);
        for i in tiles::scenery(k, w).instances.iter().filter(|i| !matches!(i.kind, SceneryKind::Deck | SceneryKind::Tussock | SceneryKind::Pier)) {
            let o = i.transform.origin();
            let (x, y) = (o.x as f64, -o.z as f64);
            // Reeds stand in the margin and piers in the channel; anything else must be on dry ground.
            if land.water_floor(x, y).is_some() {
                wet.push((level, i.kind, x.round(), y.round()));
            }
        }
    }
    assert!(wet.is_empty(), "in the water: {wet:?}");
    // The renderer grows its own cover from the terrain's uv: under the water it reads as mown (roadside under 7.35 m).
    let mesh = tiles::terrain(key(0, -9240.0, CANAL_Y), w);
    let under: Vec<_> = vertices(&mesh).filter(|&(_, x, y, _)| land.water_floor(x, y).is_some()).map(|(i, ..)| mesh.uvs[i].x % 100.0).collect();
    assert!(!under.is_empty() && under.iter().all(|&r| r < 7.35), "the bed's roadside: {under:?}");
}

#[test]
fn a_dyke_is_mown_grass_down_both_faces() {
    let w = canal();
    let x = -10100.0;
    let mesh = tiles::terrain(key(0, x, CANAL_Y - 30.0), w);
    // The south side has no road along its crest. The terrain's uv.x packs metres to the road: the faces read as a kept verge, never the polder's parcels.
    let roadside = |d: f64| {
        let (i, ..) = vertices(&mesh).min_by(|a, b| (a.1 - x).hypot(a.2 - CANAL_Y - d).total_cmp(&(b.1 - x).hypot(b.2 - CANAL_Y - d))).unwrap();
        mesh.uvs[i].x % 100.0
    };
    for d in [-25.0, -33.0, -37.0] {
        let r = roadside(d);
        assert!(r >= 7.35 && r < 8.5, "{d} m out reads as {r} m from a road");
    }
    assert!(roadside(-120.0) > 20.0, "the polder beyond is fields again");
    let trees = tiles::scenery(key(0, x, CANAL_Y - 30.0), w).instances.into_iter().filter(|i| matches!(i.kind, SceneryKind::Broadleaf | SceneryKind::Poplar | SceneryKind::Conifer)).filter(|i| {
        let o = i.transform.origin();
        w.dyke_face(o.x as f64, -o.z as f64).is_some_and(|p| p < 0.0)
    }).count();
    assert_eq!(trees, 0, "trees on the dyke");
}

#[test]
fn a_flowing_beck_has_its_stones() {
    let valley = world_of(&fixture::design("valley-river"));
    let beck = river(&valley, "Pool Beck");
    let (mut stones, mut tiles) = (vec![], std::collections::HashSet::new());
    for p in &beck.line.points {
        let k = key(0, p.x, p.y);
        if tiles.insert((k.x, k.y)) {
            let mut out = TileScenery::default();
            river_works(k, &valley, &mut out);
            stones.extend(out.instances.iter().filter(|i| i.kind == SceneryKind::Rock).map(|i| i.transform.origin()));
        }
    }
    // Stones at its edges, half in the water, and a few out in the stream.
    let length: f64 = beck.line.points.windows(2).map(|w| (w[1].x - w[0].x).hypot(w[1].y - w[0].y)).sum();
    let near: Vec<f64> = stones.iter().map(|o| beck.across(o.x as f64, -o.z as f64)).map(|a| a.d - a.section.half).collect();
    eprintln!("{} stones along {length} m", near.len());
    assert!(near.len() as f64 > length / 20.0, "{} stones", near.len());
    assert!(near.iter().all(|&d| d < 0.8));
    assert!(near.iter().any(|&d| d < -1.0), "some out in the stream");
}

#[test]
fn a_natural_lake_shore_is_calm_and_reedy() {
    let valley = world_of(&fixture::design("valley-river"));
    // Reed beds along the pool's shore, standing in its shallows.
    let lakes = valley.waters().1;
    let pool = &lakes[lakes.len() - 1];
    let (sx, sy) = (3640.0, 4300.0);
    let mut out = TileScenery::default();
    river_works(key(0, sx, sy), &valley, &mut out);
    let reeds: Vec<_> = out.instances.iter().filter(|i| i.kind == SceneryKind::Tussock).map(|i| i.transform.origin()).collect();
    eprintln!("{} reeds", reeds.len());
    assert!(reeds.len() > 40);
    assert!(reeds.iter().all(|o| (-9.0..1.0).contains(&world::land::lake_distance(lakes, o.x as f64, -o.z as f64, 20.0))));
    // No knobs of fine relief break the shore: it runs in the outline's slow curves.
    let land = valley.map.land();
    for k in 0..60 {
        let a = k as f64 * std::f64::consts::TAU / 60.0;
        let (mut x, mut y) = (3680.0, 4440.0);
        while pool.shore(x, y, 400.0) > 0.0 {
            (x, y) = (x + a.cos() * 2.0, y + a.sin() * 2.0);
        }
        assert!(land.detail(x, y).abs() < 0.3, "relief {} at the shore ({x}, {y})", land.detail(x, y));
    }
}

#[test]
fn nothing_woody_stands_in_a_lake() {
    let w = world_of(&fixture::shipped());
    let size = tiles::SIZES[0];
    let mut wet = Vec::new();
    for lake in w.waters().1 {
        let p = &lake.shape.points;
        let (x0, x1) = p.iter().fold((f64::MAX, f64::MIN), |(a, b), q| (a.min(q.x), b.max(q.x)));
        let (y0, y1) = p.iter().fold((f64::MAX, f64::MIN), |(a, b), q| (a.min(q.y), b.max(q.y)));
        for ty in (y0 / size).floor() as i64..=(y1 / size).floor() as i64 {
            for tx in (x0 / size).floor() as i64..=(x1 / size).floor() as i64 {
                for i in tiles::scenery(TileKey::new(0, tx, ty), &w).instances {
                    let o = i.transform.origin();
                    let woody = matches!(i.kind, SceneryKind::Broadleaf | SceneryKind::Conifer | SceneryKind::Poplar | SceneryKind::Shrub);
                    if woody && lake.shore(o.x as f64, -o.z as f64, 20.0) > 0.0 {
                        wet.push((i.kind, o.x.round(), (-o.z).round()));
                    }
                }
            }
        }
    }
    assert!(wet.is_empty(), "standing in a lake: {wet:?}");
}
