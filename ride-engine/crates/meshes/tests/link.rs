//! The WorldLink messages the world builder writes: their framing, meshes packed tight, a tile's scenery inside it,
//! and rivers and the lake in their tiles' water (Swift `WorldLinkTests`).

mod common;

use common::*;
use meshes::link::{self, Message, Writer};
use meshes::mesh::WorldMesh;
use meshes::simd::v3;
use meshes::{tiles, TileKey};

#[test]
fn messages_carry_their_type_and_length() {
    let hello = link::hello();
    assert_eq!(hello[0], Message::Hello as u8);
    assert_eq!(hello.len(), 1 + 4 + 8 + 12);
    let remove = link::tile_remove(TileKey::new(2, -3, 4));
    assert_eq!(remove.len(), 1 + 4 + 9);
    assert_eq!(remove[5], 2);
}

#[test]
fn meshes_pack_tight() {
    let mut mesh = WorldMesh::default();
    let up = v3(0.0, 1.0, 0.0);
    let (a, b, c) = (mesh.vertex0(v3(0.0, 0.0, 0.0), up), mesh.vertex0(v3(1.0, 0.0, 0.0), up), mesh.vertex0(v3(0.0, 0.0, 1.0), up));
    mesh.triangle(a, b, c);
    let mut writer = Writer::default();
    writer.mesh(&mesh);
    assert_eq!(writer.data.len(), 4 + 3 * (3 + 3 + 2) * 4 + 4 + 3 * 4);
}

#[test]
fn scenery_records_what_it_places() {
    let here = route("beech-hills").position(6000.0);
    let key = key0(here.x, here.y);
    let scenery = meshes::place::scenery::scatter(key, world());
    assert!(!scenery.instances.is_empty());
    for i in &scenery.instances {
        let x = i.transform.cols[3].x as f64;
        assert!(x >= key.min_x() - 40.0 && x < key.min_x() + key.size() + 40.0, "{:?} at x {x}", i.kind);
    }
}

#[test]
fn rivers_and_the_lake_come_with_their_tiles() {
    let w = world();
    // The River Aeol below Market Square, and the middle of the Stillmere.
    for (x, y) in [(100.0, -3600.0), (2500.0, 1400.0)] {
        let level = w.map.land().water_level(x, y).unwrap_or_else(|| panic!("no water at {x}, {y}"));
        let tile = tiles::build(key0(x, y), w);
        let distance = |p: &meshes::simd::V3| (p.x as f64 - x).hypot(-p.z as f64 - y);
        let surface = tile.water.positions.iter().min_by(|a, b| distance(a).total_cmp(&distance(b))).expect("water");
        assert!((surface.y as f64 - level).abs() < 0.5, "surface {} for level {level}", surface.y);
        assert!(w.map.height(x, y) < level - 0.3, "the bed lies under the water");
    }
    let dry = w.map.junction("col").expect("the col");
    assert!(tiles::build(key0(dry.x, dry.y), w).water.is_empty());
}
