//! The island level's parity rule (spec/composites/island-level.md): tiles built from the baked level are the tiles
//! the generator builds from `aeolia.json`, byte for byte, at levels 0 to 3, in a town, a harbour, the polders, on the
//! coast and on the climb islands, and the level alone builds them with no design. Bakes only the level tiles those
//! need, into a scratch dir.

mod common;

use common::{repo, world};
use meshes::baked::{bake, roads_from, Baked};
use meshes::{link, tiles, TileKey, World};
use std::collections::BTreeSet;
use std::sync::OnceLock;

fn climbs() -> Vec<Vec<u8>> {
    let res = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let mut names: Vec<_> = std::fs::read_dir(res.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
    names.sort();
    names.iter().map(|p| std::fs::read(p).unwrap()).collect()
}

fn fresh_world() -> World {
    let res = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let design = std::fs::read_to_string(res.join("Aeolia/aeolia.json")).unwrap();
    World::from_design(&design, &climbs()).unwrap()
}

/// The level tiles round `keys` baked once into a scratch dir for this binary's tests.
fn baked(keys: &[(String, TileKey)]) -> &'static std::path::Path {
    static DIR: OnceLock<std::path::PathBuf> = OnceLock::new();
    DIR.get_or_init(|| {
        let dir = std::env::temp_dir().join(format!("zephyr-level-parity-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let started = std::time::Instant::now();
        let report = bake::bake(world(), &level::LevelDir::new(&dir), "aeolia", Some(&needed(keys))).unwrap();
        eprintln!("baked {report:?} in {:?}", started.elapsed());
        assert_eq!(report.strays, 0, "placements beyond where the loader looks");
        dir
    })
}

/// Engine tiles round the named junctions, at every level, and the climb island tiles nearest Aeolia.
fn keys(w: &World) -> Vec<(String, TileKey)> {
    let mut out = vec![];
    for id in ["market", "havenmouth", "quay", "polder-cross", "lighthouse", "north-hook", "windmill-corner"] {
        let j = w.map.junction(id).unwrap_or_else(|| panic!("no junction {id}"));
        for (level, size) in [(0, 256.0), (1, 256.0), (2, 1024.0), (3, 4096.0)] {
            let key = TileKey::new(level, (j.x / size).floor() as i64, (j.y / size).floor() as i64);
            out.push((format!("{id} level {level}"), key));
        }
        // The next near tile east, so a tile edge between two level tiles is crossed somewhere.
        out.push((format!("{id} east"), TileKey::new(0, (j.x / 256.0).floor() as i64 + 1, (j.y / 256.0).floor() as i64)));
    }
    let island = w.map.islands.iter().find(|i| i.id == "alpe-dhuez").expect("alpe-dhuez");
    let (cx, cy) = ((island.min_x + island.max_x) / 2.0, island.max_y);
    for (level, size) in [(0, 256.0), (2, 1024.0)] {
        out.push((format!("alpe-dhuez level {level}"), TileKey::new(level, (cx / size).floor() as i64, (cy / size).floor() as i64)));
    }
    // The Stelvio's top, in its snow and glaciers.
    let top = w.map.junction(&w.map.islands.iter().find(|i| i.id == "stelvio-prato").unwrap().top_junction()).unwrap();
    for (level, size) in [(0, 256.0), (1, 256.0)] {
        out.push((format!("stelvio top level {level}"), TileKey::new(level, (top.x / size).floor() as i64, (top.y / size).floor() as i64)));
    }
    out
}

/// The level tiles under each key and one round it, where its placements may stand.
fn needed(keys: &[(String, TileKey)]) -> Vec<(i64, i64)> {
    let mut out = BTreeSet::new();
    for (_, k) in keys {
        let r = |min: f64| ((min - 1024.0) / 1024.0).floor() as i64..=((min + k.size() + 1024.0) / 1024.0).floor() as i64;
        for y in r(k.min_y()) {
            for x in r(k.min_x()) {
                out.insert((x, y));
            }
        }
    }
    out.into_iter().collect()
}

#[test]
fn tiles_from_the_level_match_the_generators_byte_for_byte() {
    let w = world();
    let keys = keys(w);
    let dir = baked(&keys);
    let level = level::LevelDir::new(dir);

    let baked = fresh_world().with_level(Baked::open(&dir).unwrap());
    let (mut from_level, mut failures) = (0, vec![]);
    for (name, key) in &keys {
        let ours = link::tile(&tiles::build(*key, &baked));
        let theirs = link::tile(&tiles::build(*key, w));
        let covered = baked.level.as_ref().unwrap().covers(*key);
        from_level += covered as usize;
        eprintln!("{name}: {key:?} {} bytes, {}", theirs.len(), if covered { "from the level" } else { "generated" });
        if ours != theirs {
            let first = ours.iter().zip(&theirs).position(|(a, b)| a != b).unwrap_or(ours.len().min(theirs.len()));
            failures.push(format!("{name} {key:?}: {} vs {} bytes, first difference at {first}", ours.len(), theirs.len()));
        }
    }
    assert!(failures.is_empty(), "tiles differ:\n{}", failures.join("\n"));
    assert_eq!(from_level, keys.len(), "every tile came from the level");

    // And they really are the level's: a height and a placement changed in its files show in the tile.
    let market = keys[0].1;
    let (lx, ly) = level::tile_of(market.min_x(), market.min_y());
    let mut t = level.terrain(lx, ly).unwrap().unwrap();
    let (i, j) = (((market.min_x() - lx as f64 * 1024.0) / 4.0) as usize + 1, ((market.min_y() - ly as f64 * 1024.0) / 4.0) as usize + 1);
    t.set_height(i, j, t.height(i, j) + 1024);
    let mut placed = level.instances(lx, ly).unwrap();
    let gone = placed.instances.iter().position(|p| p.tile.is_some_and(|t| t[0] == market.x && t[1] == market.y)).unwrap();
    placed.instances.remove(gone);
    let edited = std::env::temp_dir().join(format!("zephyr-level-parity-edited-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&edited);
    for (path, bytes) in snapshot(&dir) {
        let to = edited.join(path.strip_prefix(&dir).unwrap());
        std::fs::create_dir_all(to.parent().unwrap()).unwrap();
        std::fs::write(to, bytes).unwrap();
    }
    let copy = level::LevelDir::new(&edited);
    copy.write_terrain(&t).unwrap();
    copy.write_instances(&placed).unwrap();
    let edited_world = fresh_world().with_level(Baked::open(&edited).unwrap());
    let tile = tiles::build(market, &edited_world);
    let original = tiles::build(market, w);
    assert_ne!(tile.terrain.positions, original.terrain.positions, "the edited height shows");
    assert_eq!(tile.scenery.instances.len() + 1, original.scenery.instances.len(), "the removed placement is gone");
    let _ = std::fs::remove_dir_all(&edited);

    // The roads read back as the world holds them, and re-baking an unchanged level changes no file.
    assert_eq!(roads_from(&level.roads().unwrap()).unwrap(), w.map.roads);
    let before = snapshot(dir);
    bake::bake(w, &level, "aeolia", Some(&needed(&keys))).unwrap();
    assert!(before == snapshot(dir), "re-baking changed files");
}

/// The level alone, with no design: the world built from its files lays the same roads, towns, landmarks and water,
/// paints the same land cover and builds every tile the level holds byte for byte as the generator does from the design.
#[test]
fn a_level_alone_builds_the_world_the_design_does() {
    let w = world();
    let keys = keys(w);
    let alone = World::from_level(Baked::open(baked(&keys)).unwrap(), &climbs(), &[]).unwrap();
    assert!(!alone.map.has_design());
    assert_eq!(alone.map.roads, w.map.roads);
    assert_eq!(alone.map.junctions, w.map.junctions);
    assert_eq!(alone.map.towns, w.map.towns);
    assert_eq!(alone.map.decks, w.map.decks);
    assert_eq!(alone.map.segments, w.map.segments);
    assert_eq!(alone.map.islands.iter().map(|i| (&i.id, i.min_x, i.max_y)).collect::<Vec<_>>(), w.map.islands.iter().map(|i| (&i.id, i.min_x, i.max_y)).collect::<Vec<_>>());
    assert_eq!(*alone.landmarks(), *w.landmarks());
    assert_eq!(*tiles::far_tiles(&alone), *tiles::far_tiles(w));
    // Every far tile's vertices, its east and north edges included, stand on the level's ground.
    let repo_level = Baked::open(&repo().join("world/level/aeolia")).unwrap();
    for k in tiles::far_tiles(w).iter() {
        let (ground, n) = (repo_level.ground(*k), (k.size() / k.step()) as i64);
        let held = (0..=n).all(|j| (0..=n).all(|i| ground.point(k.min_x() + i as f64 * k.step(), k.min_y() + j as f64 * k.step()).is_some()));
        assert!(held, "{k:?} reaches past the level");
    }
    assert!(link::land_cover(&meshes::land_cover::aeolia(&alone)) == link::land_cover(&meshes::land_cover::aeolia(w)), "the land cover");
    let mut failures = vec![];
    let mut compared = 0;
    for (name, key) in &keys {
        assert!(alone.level.as_ref().unwrap().covers(*key), "{name}: the level holds it");
        compared += 1;
        if link::tile(&tiles::build(*key, &alone)) != link::tile(&tiles::build(*key, w)) {
            failures.push(format!("{name} {key:?}"));
        }
    }
    assert!(failures.is_empty(), "tiles differ:\n{}", failures.join("\n"));
    assert_eq!(compared, keys.len());
    for id in ["polder-loop", "alpe-dhuez"] {
        let (a, b) = (alone.route(id).unwrap(), fresh_world().route(id).unwrap());
        assert!(a.points == b.points && a.segments == b.segments && a.surfaces == b.surfaces, "{id} rides the same");
    }
}

fn snapshot(dir: &std::path::Path) -> Vec<(std::path::PathBuf, Vec<u8>)> {
    let mut out = vec![];
    let mut stack = vec![dir.to_path_buf()];
    while let Some(d) = stack.pop() {
        for e in std::fs::read_dir(&d).unwrap().flatten() {
            if e.path().is_dir() {
                stack.push(e.path());
            } else {
                out.push((e.path(), std::fs::read(e.path()).unwrap()));
            }
        }
    }
    out.sort();
    out
}

/// The whole baked level in the repository (`scripts/bake-level.sh`, not in git), when there is one: every far tile,
/// and a spread of near and 1 km tiles over all of it, match the generator's. Skipped without a level.
#[test]
fn the_repositorys_baked_level_matches_the_generator() {
    use rayon::prelude::*;
    let dir = repo().join("world/level/aeolia");
    if !level::LevelDir::exists(&dir) {
        eprintln!("no baked level at {}: skipped", dir.display());
        return;
    }
    let w = world();
    let baked = fresh_world().with_level(Baked::open(&dir).unwrap());
    let l = baked.level.as_ref().unwrap();
    let mut keys: Vec<TileKey> = tiles::far_tiles(w).iter().copied().collect();
    for (k, (x, y)) in l.manifest.tiles_of(level::TileClass::Level).into_iter().enumerate() {
        keys.push(TileKey::new(2, x, y));
        // A different near tile of each level tile, cycling through its sixteen.
        let (i, j) = ((k % 4) as i64, ((k / 4) % 4) as i64);
        keys.push(TileKey::new(if k % 3 == 0 { 1 } else { 0 }, x * 4 + i, y * 4 + j));
    }
    let failures: Vec<String> = keys
        .par_iter()
        .filter_map(|&key| {
            let ours = link::tile(&tiles::build(key, &baked));
            (ours != link::tile(&tiles::build(key, w))).then(|| format!("{key:?}"))
        })
        .collect();
    let covered = keys.iter().filter(|k| l.covers(**k)).count();
    eprintln!("{} tiles compared, {covered} from the level", keys.len());
    assert!(failures.is_empty(), "{} of {} tiles differ: {:?}", failures.len(), keys.len(), &failures[..failures.len().min(20)]);
}

/// The route library from the repository's level: every route of its routes.json is built from the roads between its
/// stops exactly as the engine's own library builds it, in the same order.
#[test]
fn the_levels_routes_ride_as_the_library_does() {
    let dir = repo().join("world/level/aeolia");
    if !level::LevelDir::exists(&dir) {
        eprintln!("no baked level at {}: skipped", dir.display());
        return;
    }
    let w = world();
    let baked = fresh_world().with_level(Baked::open(&dir).unwrap());
    let ours = baked.route_entries();
    assert_eq!(ours, world::route_library::entries(&w.map), "routes.json is the library");
    for e in &ours {
        let (a, b) = (baked.route(&e.id).unwrap_or_else(|| panic!("{} doesn't build", e.id)), world::route_library::by_id(&w.map, &e.id).unwrap());
        assert_eq!((a.id.as_str(), a.length_m(), a.traversals.len()), (b.id.as_str(), b.length_m(), b.traversals.len()), "{}", e.id);
        assert_eq!(a.points.len(), b.points.len(), "{}", e.id);
        assert!(a.points.iter().zip(&b.points).all(|(p, q)| p == q), "{}: the same line", e.id);
    }
}

/// The shipped design with the test tunnel road (ride-engine/tests/tunnels/).
fn tunnel_world() -> World {
    let res = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let mut design: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(res.join("Aeolia/aeolia.json")).unwrap()).unwrap();
    let road = serde_json::from_str(&std::fs::read_to_string(repo().join("ride-engine/tests/tunnels/ridgeway.json")).unwrap()).unwrap();
    design["roads"].as_array_mut().unwrap().push(road);
    World::from_design(&design.to_string(), &climbs()).unwrap()
}

#[test]
fn a_baked_tunnel_builds_as_the_designs() {
    let w = tunnel_world();
    let bore = &meshes::tunnels::bores(&w)[0];
    let (first, last) = (bore.line[0], bore.line[bore.line.len() - 1]);
    let mut keys = vec![];
    for (name, p) in [("portal in", first), ("portal out", last)] {
        for (level, size) in [(0, 256.0), (1, 256.0), (2, 1024.0)] {
            keys.push((format!("{name} level {level}"), TileKey::new(level, (p.0 / size).floor() as i64, (p.1 / size).floor() as i64)));
        }
    }
    let dir = std::env::temp_dir().join(format!("zephyr-level-tunnel-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    bake::bake(&w, &level::LevelDir::new(&dir), "aeolia", Some(&needed(&keys))).unwrap();
    let roads = std::fs::read_to_string(dir.join("roads.json")).unwrap();
    assert!(roads.contains("\"tunnels\"") && roads.contains("Ridgeway Tunnel"), "roads.json keeps the tunnel");
    let alone = World::from_level(Baked::open(&dir).unwrap(), &climbs(), &[]).unwrap();
    assert_eq!(alone.map.roads, w.map.roads);
    let road = alone.map.roads.iter().find(|r| r.name == "Ridgeway Tunnel Road").unwrap();
    assert_eq!(road.tunnels.len(), 1);
    let ridden = alone.route("stops:ridge-foot,north-bay").unwrap();
    assert_eq!(ridden.tunnels.len(), 1, "the route through it carries the tunnel");
    for (name, key) in &keys {
        assert!(link::tile(&tiles::build(*key, &alone)) == link::tile(&tiles::build(*key, &w)), "{name} {key:?} differs");
    }
    let _ = std::fs::remove_dir_all(&dir);
}
