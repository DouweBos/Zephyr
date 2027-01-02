//! A streamed level's world keeps the manifest it was built with (spec/composites/world-tiles.md).

use level::{sha256_hex, TileSource, TileStore, WorldManifest};
use ride_core::world_source::{StreamedLevel, WorldSource};
use std::path::{Path, PathBuf};
use std::sync::Arc;

fn repo() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

#[test]
fn a_ride_keeps_its_manifest_when_a_new_one_is_published() {
    let level = repo().join("world/level/aeolia");
    let resources = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let cache = std::env::temp_dir().join(format!("world-tiles-pin-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&cache);
    let tiles = Arc::new(TileSource::new(Some(cache.clone()), Some(level.clone())));
    let one = WorldManifest::of_dir(&level, 1, "2027-01-02T10:00:00Z").unwrap();
    tiles.set_manifest(&one.to_json()).unwrap();
    let source = |tiles: &Arc<TileSource>| WorldSource {
        design: resources.join("Aeolia/aeolia.json"),
        climbs: resources.join("Climbs"),
        islands: vec![],
        level: None,
        streamed: Some(StreamedLevel(TileStore::new(tiles.clone(), tiles.current().unwrap()))),
    };
    // A ride starts on manifest 1.
    let riding = source(&tiles).world().unwrap();
    let path = one.files.keys().find(|p| p.starts_with("terrain/")).unwrap().clone();
    let before = std::fs::read(level.join(&path)).unwrap();
    assert_eq!(riding.level.as_ref().unwrap().read(&path), Some(before.clone()));
    // Manifest 2 republishes that one tile, fixed; its bytes are in the cache as if fetched.
    let fixed = std::fs::read(level.join(one.files.keys().filter(|p| p.starts_with("terrain/")).nth(7).unwrap())).unwrap();
    std::fs::create_dir_all(cache.join("tiles")).unwrap();
    std::fs::write(cache.join("tiles").join(sha256_hex(&fixed)), &fixed).unwrap();
    let mut two = one.clone();
    two.version = 2;
    two.files.insert(path.clone(), sha256_hex(&fixed));
    assert!(tiles.set_manifest(&two.to_json()).unwrap());
    // The running ride still reads manifest 1's bytes; the next ride's world reads manifest 2's.
    assert_eq!(riding.level.as_ref().unwrap().read(&path), Some(before));
    let next = source(&tiles).world().unwrap();
    assert!(!Arc::ptr_eq(&riding, &next));
    assert_eq!(next.level.as_ref().unwrap().read(&path), Some(fixed));
    let _ = std::fs::remove_dir_all(cache);
}
