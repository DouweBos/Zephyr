//! World tiles (spec/composites/world-tiles.md): files by hash through a manifest, from the cache, the bundle or the
//! network, and the manifest the server makes current.

use level::packs::{pack_bytes, pack_group, packs_of};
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
    WorldManifest::new(version, "aeolia", "2027-01-02T10:00:00Z", files, BTreeMap::new())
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
    assert_eq!(m.pack_of("terrain/0_0.bin").map(|id| m.packs[id].clone()), Some(vec![("terrain/0_0.bin".to_string(), 6)]));
    assert!(m.pack_of("level.json").is_some());
    assert_eq!(WorldManifest::parse(&m.to_json()).unwrap(), m);
    let _ = std::fs::remove_dir_all(dir);
}

/// A packed manifest of `files`, as the publish script writes one.
fn packed(version: u64, files: &[(&str, &[u8])]) -> WorldManifest {
    let sized = files.iter().map(|(p, b)| (p.to_string(), (sha256_hex(b), b.len() as u64))).collect();
    let packs = packs_of(&sized);
    WorldManifest::new(version, "aeolia", "now", sized.into_iter().map(|(p, (h, _))| (p, h)).collect(), packs)
}

/// The server: a file by hash, or a pack by id, from `files`.
fn serve(m: &WorldManifest, files: &[(&str, &[u8])], request: &level::FetchRequest) -> Vec<u8> {
    let bytes = |p: &str| files.iter().find(|f| f.0 == p).unwrap().1;
    if request.pack {
        pack_bytes(m.packs[&request.hash].iter().map(|(p, _)| bytes(p)))
    } else {
        bytes(m.files.iter().find(|f| *f.1 == request.hash).unwrap().0).to_vec()
    }
}

#[test]
fn a_cold_device_fetches_packs_and_a_warm_one_the_fixed_file_alone() {
    assert_eq!(pack_group("terrain/-1_7.bin"), "-1_1");
    assert_eq!(pack_group("instances/3_-4.jsonl"), "0_-1");
    assert_eq!(pack_group("roads.json"), "level");
    let cache = scratch("packs");
    let source = TileSource::new(Some(cache.clone()), None);
    source.set_online(true);
    let v1: Vec<(&str, &[u8])> = vec![("level.json", b"{}"), ("terrain/0_0.bin", b"ground 0"), ("cover/0_0.bin", b"cover 0"), ("terrain/1_3.bin", b"ground 1"), ("terrain/4_0.bin", b"far")];
    let m1 = packed(1, &v1);
    assert_eq!(m1.packs.len(), 3, "the level, block 0_0 and block 1_0");
    let wanted: Vec<String> = ["level.json", "terrain/0_0.bin", "cover/0_0.bin", "terrain/1_3.bin"].map(String::from).to_vec();
    assert_eq!(source.fetch_missing(&m1, &wanted).len(), 4);
    let mut asked = vec![];
    while let Some(r) = source.next(Duration::ZERO) {
        asked.push(r.path());
        source.respond(r.id, 200, &serve(&m1, &v1, &r));
    }
    assert_eq!(asked.len(), 2, "two packs for four files: {asked:?}");
    assert!(asked.iter().all(|p| p.starts_with("api/world/packs/")));
    assert!(source.missing(&m1, &wanted).is_empty());
    assert!(source.missing(&m1, &["terrain/4_0.bin".to_string()]).len() == 1, "a block nobody wanted isn't fetched");
    // One tile fixed: its block's pack is new, but the device has most of it, so the file comes alone.
    let v2: Vec<(&str, &[u8])> = vec![("level.json", b"{}"), ("terrain/0_0.bin", b"fixed ground 0"), ("cover/0_0.bin", b"cover 0"), ("terrain/1_3.bin", b"ground 1"), ("terrain/4_0.bin", b"far")];
    let m2 = packed(2, &v2);
    assert_ne!(m2.pack_of("terrain/0_0.bin"), m1.pack_of("terrain/0_0.bin"));
    assert_eq!(m2.pack_of("level.json"), m1.pack_of("level.json"), "an unchanged pack keeps its id");
    let fixed = "terrain/0_0.bin".to_string();
    source.fetch_missing(&m2, [&fixed]);
    let r = source.next(Duration::ZERO).unwrap();
    assert_eq!(r.path(), format!("api/world/tiles/{}", sha256_hex(b"fixed ground 0")));
    source.respond(r.id, 200, &serve(&m2, &v2, &r));
    assert!(source.next(Duration::ZERO).is_none());
    let _ = std::fs::remove_dir_all(cache);
}

#[test]
fn a_pack_that_cant_be_had_falls_back_to_its_files() {
    let source = Arc::new(TileSource::new(None, None));
    source.set_online(true);
    let files: Vec<(&str, &[u8])> = vec![("terrain/0_0.bin", b"ground"), ("cover/0_0.bin", b"cover")];
    let m = Arc::new(packed(1, &files));
    let store = TileStore { wait: Duration::from_secs(5), ..TileStore::new(source.clone(), m.clone()) };
    let reader = std::thread::spawn({
        let store = store.clone();
        move || store.read("terrain/0_0.bin")
    });
    let pack = source.next(Duration::from_secs(5)).unwrap();
    assert!(pack.pack);
    // Bytes that don't unpack: each member is asked for alone, and the reader still gets its file.
    source.respond(pack.id, 200, b"not gzip");
    let mut singles = vec![];
    while let Some(r) = source.next(Duration::from_millis(200)) {
        assert!(!r.pack);
        singles.push(r.hash.clone());
        source.respond(r.id, 200, &serve(&m, &files, &r));
    }
    singles.sort();
    let mut want = vec![sha256_hex(b"ground"), sha256_hex(b"cover")];
    want.sort();
    assert_eq!(singles, want);
    assert_eq!(reader.join().unwrap().as_deref(), Some(&b"ground"[..]));
    // A pack whose one member is wrong keeps the rest.
    let source = TileSource::new(None, None);
    source.set_online(true);
    source.fetch_missing(&m, &["terrain/0_0.bin".to_string(), "cover/0_0.bin".to_string()]);
    let pack = source.next(Duration::ZERO).unwrap();
    // Members in path order: cover, then terrain.
    source.respond(pack.id, 200, &pack_bytes([&b"COVER"[..], &b"ground"[..]]));
    assert_eq!(source.missing(&m, &["terrain/0_0.bin".to_string()]), Vec::<String>::new());
    let again = source.next(Duration::ZERO).unwrap();
    assert_eq!((again.pack, again.hash.as_str()), (false, sha256_hex(b"cover").as_str()));
}
