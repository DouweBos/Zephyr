use crate::*;

fn scratch(name: &str) -> std::path::PathBuf {
    let dir = std::env::temp_dir().join(format!("level-test-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    dir
}

#[test]
fn terrain_reads_back_exactly() {
    let mut t = TerrainTile::flat(-3, 2, height_units(-30.0));
    for j in 0..N {
        for i in 0..N {
            t.set_height(i, j, height_units(40.0 + (i as f64 * 0.37).sin() * 12.5 + j as f64 * 0.731));
        }
    }
    t.fine.insert(5, [1, -2, 300_000]);
    t.fine.insert((N * N - 1) as u32, [7, 8, 9]);
    let back = TerrainTile::decode(&t.encode()).unwrap();
    assert_eq!(back, t);
    assert_eq!(back.cell_fine(5, 0), [1, -2, 300_000]);
    assert_eq!(back.cell_fine(6, 0)[0], terrain::between(t.height(6, 0), t.height(7, 0)));
    assert_eq!(quantize_height(height_m(height_units(12.3456))), height_m(height_units(12.3456)));
}

#[test]
fn cover_reads_back_exactly() {
    let mut c = CoverTile::empty(0, 0);
    c.polder[17] = 255;
    c.forest[300] = 9;
    c.fine.insert(17, [3, 4, 5]);
    c.paint(40, 2, Class::VinesY);
    c.keep_clear(41, 2, true);
    assert!(!c.is_empty());
    assert_eq!(CoverTile::decode(&c.encode()).unwrap(), c);
    assert_eq!(polder_share(polder_units(1.0)), 1.0);
    assert_eq!(polder_share(polder_units(0.0)), 0.0);
    let back = CoverTile::decode(&c.encode()).unwrap();
    assert_eq!(Class::from_byte(back.class(40, 2)), Class::VinesY);
    assert_eq!(back.class(41, 2) & KEEP_CLEAR, KEEP_CLEAR);
    assert_eq!(Class::from_byte(back.class(41, 2)), Class::Sea);
    for c in Class::ALL {
        assert_eq!(Class::named(c.name()), Some(c));
    }
}

#[test]
fn instance_files_are_stable_and_ordered() {
    let mut tile = InstanceTile::new(0, 0);
    let mut baked = Instance::hand("b0.1.1.2", "shrub", 1, [300.25, 400.5, 3.125], 1.5, 0.8);
    baked.source = Source::Bake.name();
    baked.tile = Some([1, 1, 2]);
    let mut first = baked.clone();
    first.id = "b0.1.1.0".into();
    first.tile = Some([1, 1, 0]);
    tile.add(Instance::hand("lamp", "lampPost", 0, [10.0, 20.0, 1.0], 0.0, 1.0)).unwrap();
    tile.add(baked).unwrap();
    tile.add(first).unwrap();
    let text = tile.to_text();
    let ids: Vec<String> = InstanceTile::parse(0, 0, &text).unwrap().instances.into_iter().map(|i| i.id).collect();
    assert_eq!(ids, ["b0.1.1.0", "b0.1.1.2", "lamp"]);
    assert_eq!(InstanceTile::parse(0, 0, &text).unwrap().to_text(), text);
    // A baked line standing in the tile that placed it leaves its id, source and tile to follow from the rest.
    let line = text.lines().nth(1).unwrap();
    assert!(!line.contains("\"id\"") && !line.contains("source") && line.ends_with("\"n\":2}"), "{line}");
    assert_eq!(InstanceTile::parse(0, 0, &text).unwrap().get("b0.1.1.2"), tile.get("b0.1.1.2"));
    assert!(tile.add(Instance::hand("far", "rock", 0, [2000.0, 0.0, 0.0], 0.0, 1.0)).is_err());
}

#[test]
fn edits_touch_only_their_tiles() {
    let dir = LevelDir::new(scratch("edits"));
    let mut m = Manifest::new("test", [-1, -1, 1, 1], -30.0, [0.0, 1.0, 0.0]);
    m.set_class(0, 0, TileClass::Level);
    assert!(dir.write_manifest(&m).unwrap());
    assert!(!dir.write_manifest(&m).unwrap(), "unchanged writes nothing");
    assert_eq!(dir.manifest().unwrap(), m);
    assert_eq!(m.tiles_of(TileClass::Level), [(0, 0)]);

    dir.add_instance(Instance::hand("tree-1", "broadleaf", 2, [100.0, 100.0, 5.0], 0.5, 1.0)).unwrap();
    dir.lock_instance(0, 0, "tree-1", true).unwrap();
    assert!(dir.instances(0, 0).unwrap().get("tree-1").unwrap().locked);
    assert_eq!(dir.find_instance("tree-1").unwrap(), Some((0, 0)));
    assert_eq!(dir.move_instance(0, 0, "tree-1", [1100.0, 100.0, 6.0]).unwrap(), (1, 0));
    assert!(dir.instances(0, 0).unwrap().instances.is_empty());
    assert!(!dir.root.join("instances/0_0.jsonl").exists(), "an emptied tile's file goes");
    let moved = dir.remove_instance(1, 0, "tree-1").unwrap();
    assert_eq!(moved.at, [1100.0, 100.0, 6.0]);

    let mut t = TerrainTile::flat(0, 0, 0);
    t.set_height(3, 4, height_units(2.5));
    dir.write_terrain(&t).unwrap();
    assert_eq!(dir.terrain(0, 0).unwrap(), Some(t));
    assert_eq!(dir.terrain(1, 0).unwrap(), None);
    let _ = std::fs::remove_dir_all(&dir.root);
}

#[test]
fn json_lays_out_for_diffs() {
    let v: serde_json::Value = serde_json::from_str(r#"{"a":[1,2.5],"b":[[1,2],[3,4]],"c":{"d":"e"}}"#).unwrap();
    assert_eq!(json::pretty(&v), "{\n  \"a\": [1,2.5],\n  \"b\": [\n    [1,2],\n    [3,4]\n  ],\n  \"c\": {\n    \"d\": \"e\"\n  }\n}\n");
}
