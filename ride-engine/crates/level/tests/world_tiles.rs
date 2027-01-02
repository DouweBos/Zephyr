//! World tiles (spec/composites/world-tiles.md): files by hash through a manifest, from the cache, the bundle or the
//! network, and the manifest the server makes current.

use level::{sha256_hex, LevelStore, TileSource, TileStore, WorldManifest};
use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Duration;

fn scratch(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("world-tiles-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

fn manifest(version: u64, files: &[(&str, &[u8])]) -> WorldManifest {
    let files: BTreeMap<String, String> = files.iter().map(|(p, b)| (p.to_string(), sha256_hex(b))).collect();
    WorldManifest { version, level: "aeolia".into(), published_at: "2027-01-02T10:00:00Z".into(), files }
}

#[test]
fn a_file_is_read_by_its_hash_and_bytes_that_dont_match_are_refused() {
    let cache = scratch("hash");
    let source = Arc::new(TileSource::new(Some(cache.clone()), None));
    source.set_online(true);
    let m = Arc::new(manifest(1, &[("terrain/0_0.bin", b"ground")]));
    let hash = sha256_hex(b"ground");
    let store = TileStore { wait: Duration::from_secs(5), ..TileStore::new(source.clone(), m) };
    let reader = std::thread::spawn({
        let store = store.clone();
        move || store.read("terrain/0_0.bin")
    });
    // The server answers the wrong bytes: refused, never cached, and the reader gives up.
    let asked = source.next(Duration::from_secs(5)).expect("a fetch");
    assert_eq!(asked.hash, hash);
    source.respond(asked.id, 200, b"not the ground");
    assert_eq!(reader.join().unwrap(), None);
    assert!(!cache.join("tiles").join(&hash).exists());
    // Asked again, the right bytes are kept under their hash.
    let reader = std::thread::spawn(move || store.read("terrain/0_0.bin"));
    let asked = source.next(Duration::from_secs(5)).expect("a fetch again");
    source.respond(asked.id, 200, b"ground");
    assert_eq!(reader.join().unwrap().as_deref(), Some(&b"ground"[..]));
    assert_eq!(std::fs::read(cache.join("tiles").join(&hash)).unwrap(), b"ground");
    let _ = std::fs::remove_dir_all(cache);
}

#[test]
fn the_cache_answers_before_the_bundle_and_the_network() {
    let (cache, bundle) = (scratch("order-cache"), scratch("order-bundle"));
    std::fs::create_dir_all(bundle.join("terrain")).unwrap();
    std::fs::write(bundle.join("terrain/0_0.bin"), b"bundled ground").unwrap();
    std::fs::write(bundle.join("terrain/1_0.bin"), b"old ground").unwrap();
    let source = Arc::new(TileSource::new(Some(cache.clone()), Some(bundle.clone())));
    source.set_online(true);
    let m = manifest(1, &[("terrain/0_0.bin", b"bundled ground"), ("terrain/1_0.bin", b"new ground"), ("terrain/2_0.bin", b"far ground")]);
    // The bundle's bytes match the manifest: read from it, nothing fetched.
    assert_eq!(source.read("terrain/0_0.bin", m.hash("terrain/0_0.bin").unwrap(), Duration::ZERO).as_deref(), Some(&b"bundled ground"[..]));
    // A bundled file the manifest has moved on from isn't used; the cache's copy of the new bytes is.
    let new = m.hash("terrain/1_0.bin").unwrap();
    assert_eq!(source.read("terrain/1_0.bin", new, Duration::ZERO), None);
    std::fs::create_dir_all(cache.join("tiles")).unwrap();
    std::fs::write(cache.join("tiles").join(new), b"new ground").unwrap();
    assert_eq!(source.read("terrain/1_0.bin", new, Duration::ZERO).as_deref(), Some(&b"new ground"[..]));
    assert!(source.next(Duration::ZERO).is_none(), "nothing went to the network");
    // Only what neither holds is fetched.
    let paths: Vec<String> = m.files.keys().cloned().collect();
    assert_eq!(source.fetch_missing(&m, &paths), vec![m.hash("terrain/2_0.bin").unwrap().to_string()]);
    assert_eq!(source.next(Duration::ZERO).map(|r| r.hash).as_deref(), m.hash("terrain/2_0.bin"));
    for d in [cache, bundle] {
        let _ = std::fs::remove_dir_all(d);
    }
}

#[test]
fn offline_a_missing_file_reads_nothing_and_fetches_nothing() {
    let source = Arc::new(TileSource::new(None, None));
    let m = Arc::new(manifest(1, &[("terrain/0_0.bin", b"ground")]));
    let store = TileStore::new(source.clone(), m);
    let start = std::time::Instant::now();
    assert_eq!(store.read("terrain/0_0.bin"), None);
    assert!(start.elapsed() < Duration::from_secs(1), "offline doesn't wait");
    assert!(source.next(Duration::ZERO).is_none());
    // Missing now but listed, so a reader mustn't remember it missing; a path the level hasn't got is simply absent.
    assert!(store.may_arrive("terrain/0_0.bin"));
    assert!(!store.may_arrive("terrain/9_9.bin"));
    // A fetch that can't be made leaves the source offline.
    source.set_online(true);
    source.ask(&sha256_hex(b"ground"));
    let asked = source.next(Duration::ZERO).unwrap();
    source.respond(asked.id, 0, &[]);
    assert!(!source.is_online());
}

#[test]
fn a_rolled_back_manifest_is_current_again() {
    let cache = scratch("rollback");
    let source = TileSource::new(Some(cache.clone()), None);
    assert!(source.current().is_none());
    let (one, two) = (manifest(1, &[("roads.json", b"[]")]), manifest(2, &[("roads.json", b"[1]")]));
    assert!(source.set_manifest(&one.to_json()).unwrap());
    assert!(source.set_manifest(&two.to_json()).unwrap());
    assert!(!source.set_manifest(&two.to_json()).unwrap(), "the same manifest changes nothing");
    // The server rolled back: the lower version is current, and stays so at the next launch, offline.
    assert!(source.set_manifest(&one.to_json()).unwrap());
    assert_eq!(source.current().unwrap().version, 1);
    assert_eq!(TileSource::new(Some(cache.clone()), None).current().as_deref(), Some(&one));
    assert!(source.set_manifest("{\"version\": 3, \"files\": {\"roads.json\": \"nope\"}}").is_err());
    let _ = std::fs::remove_dir_all(cache);
}

#[test]
fn a_levels_folder_is_a_manifest_as_the_publish_script_writes_it() {
    let dir = scratch("of-dir");
    std::fs::create_dir_all(dir.join("terrain")).unwrap();
    std::fs::write(dir.join("level.json"), b"{}").unwrap();
    std::fs::write(dir.join("terrain/0_0.bin"), b"ground").unwrap();
    std::fs::write(dir.join(".DS_Store"), b"x").unwrap();
    let m = WorldManifest::of_dir(&dir, 1, "now").unwrap();
    assert_eq!(m.files.keys().collect::<Vec<_>>(), ["level.json", "terrain/0_0.bin"]);
    assert_eq!(WorldManifest::parse(&m.to_json()).unwrap(), m);
    let _ = std::fs::remove_dir_all(dir);
}
