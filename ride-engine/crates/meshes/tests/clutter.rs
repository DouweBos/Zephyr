//! Ground clutter scattered from the level's cover (spec/composites/island-level.md, Anatomy): no clutter in the
//! level's instance files, the same scatter from the level as from the generator, and the author's edits win: ground
//! kept clear, a class painted, a model placed by hand, a scattered piece removed. Junction pieces stay bare. The climb
//! islands' woods scatter the same way.

mod common;

use common::world;
use level::{Class, Instance, LevelDir};
use meshes::baked::{bake, Baked};
use meshes::scenery::{SceneryInstance, SceneryKind as K};
use meshes::{tiles, TileKey, World};

fn fresh_world() -> World {
    let res = common::repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let design = std::fs::read_to_string(res.join("Aeolia/aeolia.json")).unwrap();
    let mut names: Vec<_> = std::fs::read_dir(res.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
    names.sort();
    World::from_design(&design, &names.iter().map(|p| std::fs::read(p).unwrap()).collect::<Vec<_>>()).unwrap()
}

fn at(i: &SceneryInstance) -> (f64, f64) {
    (i.transform.cols[3].x as f64, -i.transform.cols[3].z as f64)
}

fn clutter_near(list: &[SceneryInstance], x: f64, y: f64, r: f64) -> usize {
    list.iter().filter(|i| i.kind == K::Tussock && { let p = at(i); (p.0 - x).hypot(p.1 - y) < r }).count()
}

#[test]
fn clutter_scatters_from_the_cover_and_gives_way_to_the_author() {
    let w = world();
    // The dunes north-west: marram everywhere, in one level tile and the ring round it.
    let (x, y) = (-6500.0, 7600.0);
    let (lx, ly) = level::tile_of(x, y);
    let dir = std::env::temp_dir().join(format!("zephyr-level-clutter-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let level = LevelDir::new(&dir);
    let ring: Vec<(i64, i64)> = (-1..=1).flat_map(|dy| (-1..=1).map(move |dx| (lx + dx, ly + dy))).collect();
    bake::bake(w, &level, "aeolia", Some(&ring)).unwrap();

    // Nothing the scatter grows is written down, yet the tile from the level has it all, as the generator does.
    let lines = level.instances(lx, ly).unwrap().instances;
    assert!(lines.iter().all(|i| !matches!(i.model.as_str(), "tussock" | "vineBlock")), "clutter left in the instance files");
    let key = TileKey::new(0, (x / 256.0).floor() as i64, (y / 256.0).floor() as i64);
    let generated = tiles::scenery(key, w).instances;
    let leveled = fresh_world().with_level(Baked::open(&dir).unwrap());
    let from_level = tiles::build(key, &leveled).scenery.instances;
    assert_eq!(from_level, generated);
    let (cx, cy) = (key.min_x() + 128.0, key.min_y() + 128.0);
    let before = clutter_near(&from_level, cx, cy, 30.0);
    assert!(before > 20, "marram round the middle of the tile: {before}");
    assert_eq!(leveled.level.as_ref().unwrap().scenery(key, &leveled).unwrap().instances, from_level);

    // Kept clear: nothing grows within the circle, the rest as it was.
    let mut cover = level.cover(lx, ly).unwrap().unwrap();
    let point = |px: f64, py: f64| (((px - lx as f64 * 1024.0) / 4.0).round() as usize, ((py - ly as f64 * 1024.0) / 4.0).round() as usize);
    let circle = |cx: f64, cy: f64, r: f64| {
        let mut out = vec![];
        for j in -10..=10 {
            for i in -10..=10 {
                let (px, py) = (cx + i as f64 * 4.0, cy + j as f64 * 4.0);
                if (px - cx).hypot(py - cy) <= r {
                    out.push(point(px, py));
                }
            }
        }
        out
    };
    for (i, j) in circle(cx, cy, 30.0) {
        cover.keep_clear(i, j, true);
    }
    level.write_cover(&cover).unwrap();
    let w2 = fresh_world().with_level(Baked::open(&dir).unwrap());
    let cleared = tiles::build(key, &w2).scenery.instances;
    assert_eq!(clutter_near(&cleared, cx, cy, 27.0), 0, "kept clear");
    assert_eq!(clutter_near(&cleared, cx + 80.0, cy, 20.0), clutter_near(&from_level, cx + 80.0, cy, 20.0), "the rest grows as before");

    // Painted grass: the marram there goes too, and the class reads back.
    let (gx, gy) = (cx - 70.0, cy);
    for (i, j) in circle(gx, gy, 20.0) {
        cover.paint(i, j, Class::Grass);
    }
    level.write_cover(&cover).unwrap();
    let w3 = fresh_world().with_level(Baked::open(&dir).unwrap());
    let painted = tiles::build(key, &w3).scenery.instances;
    assert!(clutter_near(&from_level, gx, gy, 12.0) > 0);
    assert_eq!(clutter_near(&painted, gx, gy, 12.0), 0, "painted grass grows no marram");

    // A house placed by hand: nothing pokes through its footprint. A scattered tussock removed: its line keeps it gone.
    let (hx, hy) = (cx + 60.0, cy + 60.0);
    let mut file = level.instances(lx, ly).unwrap();
    file.add(Instance::hand("h.test.1", "house", 0, [hx as f32, hy as f32, 5.0], 0.0, 1.0)).unwrap();
    let gone = from_level.iter().find(|i| i.kind == K::Tussock && { let p = at(i); (p.0 - cx).hypot(p.1 - cy) > 40.0 && (p.0 - hx).hypot(p.1 - hy) > 10.0 }).unwrap();
    let (tx, ty) = at(gone);
    let mut retired = Instance::hand("s0.test", "tussock", gone.variant, [tx as f32, ty as f32, 0.0], 0.0, 1.0);
    (retired.levels, retired.locked, retired.source) = (vec![], true, "scatter".into());
    file.add(retired).unwrap();
    level.write_instances(&file).unwrap();
    let w4 = fresh_world().with_level(Baked::open(&dir).unwrap());
    let edited = tiles::build(key, &w4).scenery.instances;
    assert!(clutter_near(&from_level, hx, hy, 2.5) > 0 || clutter_near(&from_level, hx, hy, 4.0) > 0, "marram where the house goes");
    assert_eq!(clutter_near(&edited, hx, hy, 2.5 + 0.3), 0, "the house's footprint stays clear");
    assert!(!edited.iter().any(|i| i.kind == K::Tussock && at(i) == (tx, ty)), "the removed tussock stays gone");
    assert!(edited.iter().any(|i| i.kind == K::House), "the house is drawn");
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn no_clutter_on_a_junctions_tarmac() {
    let w = world();
    let mut keys: Vec<TileKey> = meshes::pieces::built(w)
        .iter()
        .map(|b| TileKey::new(0, (b.centre.0 / 256.0).floor() as i64, (b.centre.1 / 256.0).floor() as i64))
        .collect();
    keys.sort();
    keys.dedup();
    let scattered = common::scatter_all(keys);
    for b in meshes::pieces::built(w).iter() {
        for i in scattered.iter().filter(|i| meshes::clutter::is_clutter(i.kind)) {
            let (x, y) = at(i);
            assert!(!meshes::pieces::junction::inside(&b.outline, x, y), "{:?} on {}'s tarmac at {x:.1}, {y:.1}", i.kind, b.piece.junction);
        }
    }
}

#[test]
fn a_climb_islands_woods_scatter_from_the_cover_and_give_way_to_the_author() {
    let w = world();
    // The pinewoods round Alpe d'Huez's hairpins, 12 km along the route.
    let p = w.route("alpe-dhuez").unwrap().position(12_000.0);
    let (lx, ly) = level::tile_of(p.x, p.y);
    let dir = std::env::temp_dir().join(format!("zephyr-level-woods-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let level = LevelDir::new(&dir);
    let ring: Vec<(i64, i64)> = (-1..=1).flat_map(|dy| (-1..=1).map(move |dx| (lx + dx, ly + dy))).collect();
    bake::bake(w, &level, "aeolia", Some(&ring)).unwrap();

    let trees = |list: &[SceneryInstance], x: f64, y: f64, r: f64| {
        list.iter().filter(|i| matches!(i.kind, K::Conifer | K::Broadleaf) && { let q = at(i); (q.0 - x).hypot(q.1 - y) < r }).count()
    };
    let key = TileKey::new(0, (p.x / 256.0).floor() as i64, (p.y / 256.0).floor() as i64);
    let lines = level.instances(lx, ly).unwrap().instances;
    // Only the villages' own trees are written down.
    assert!(lines.iter().all(|i| i.model != "conifer"), "the island's woods left in the instance files");
    let leveled = fresh_world().with_level(Baked::open(&dir).unwrap());
    let from_level = tiles::build(key, &leveled).scenery.instances;
    assert_eq!(from_level, tiles::scenery(key, w).instances);
    // The densest 30 m of woods in the tile, away from its edges.
    let inner = |q: (f64, f64)| q.0 > key.min_x() + 60.0 && q.0 < key.min_x() + 196.0 && q.1 > key.min_y() + 60.0 && q.1 < key.min_y() + 196.0;
    let (cx, cy) = from_level.iter().map(at).filter(|&q| inner(q)).max_by_key(|q| trees(&from_level, q.0, q.1, 30.0)).unwrap();
    assert!(trees(&from_level, cx, cy, 30.0) > 8, "woods round {cx:.0}, {cy:.0}");

    // Kept clear: no tree within the circle. A scattered tree retired by the author stays gone.
    let mut cover = level.cover(lx, ly).unwrap().unwrap();
    for j in -10i64..=10 {
        for i in -10i64..=10 {
            let (px, py) = (cx + i as f64 * 4.0, cy + j as f64 * 4.0);
            if (px - cx).hypot(py - cy) <= 30.0 {
                cover.keep_clear(((px - lx as f64 * 1024.0) / 4.0).round() as usize, ((py - ly as f64 * 1024.0) / 4.0).round() as usize, true);
            }
        }
    }
    level.write_cover(&cover).unwrap();
    let gone = from_level.iter().find(|i| matches!(i.kind, K::Conifer | K::Broadleaf) && { let q = at(i); inner(q) && (q.0 - cx).hypot(q.1 - cy) > 50.0 }).unwrap();
    let (tx, ty) = at(gone);
    let mut file = level.instances(lx, ly).unwrap();
    let mut retired = Instance::hand("s0.test", meshes::baked::encode::kind_name(gone.kind), gone.variant, [tx as f32, ty as f32, 0.0], 0.0, 1.0);
    (retired.levels, retired.locked, retired.source) = (vec![], true, "scatter".into());
    file.add(retired).unwrap();
    level.write_instances(&file).unwrap();
    let edited = tiles::build(key, &fresh_world().with_level(Baked::open(&dir).unwrap())).scenery.instances;
    assert_eq!(trees(&edited, cx, cy, 27.0), 0, "kept clear");
    assert!(!edited.iter().any(|i| i.kind == gone.kind && at(i) == (tx, ty)), "the retired tree stays gone");
    assert_eq!(trees(&edited, tx, ty, 20.0) + 1, trees(&from_level, tx, ty, 20.0), "the rest grows as before");
    let _ = std::fs::remove_dir_all(&dir);
}
