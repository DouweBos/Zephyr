//! What a ride wants of the streamed level, fetched when a route is picked and ahead of a free rider, and which
//! routes are on the device (spec/composites/world-tiles.md).

use super::*;
use ride_core::meshes::baked::Baked;
use ride_core::world::free_ride::Spot;
use std::path::Path;

fn repo() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

fn level_dir() -> PathBuf {
    repo().join("world/level/aeolia")
}

/// A source with nothing but the level-wide files in its cache, online, and the world built from them.
fn streamed(name: &str) -> (Arc<World>, Arc<TileSource>, Arc<WorldManifest>, PathBuf) {
    let cache = std::env::temp_dir().join(format!("world-tiles-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&cache);
    std::fs::create_dir_all(cache.join("tiles")).unwrap();
    let manifest = Arc::new(WorldManifest::of_dir(&level_dir(), 1, "2027-01-02T10:00:00Z").unwrap());
    for path in ride_core::meshes::baked::wants::LEVEL_WIDE {
        if let Some(h) = manifest.hash(path) {
            std::fs::copy(level_dir().join(path), cache.join("tiles").join(h)).unwrap();
        }
    }
    let tiles = Arc::new(TileSource::new(Some(cache.clone()), None));
    tiles.set_online(true);
    let climbs_dir = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Climbs");
    let mut names: Vec<PathBuf> = std::fs::read_dir(&climbs_dir).unwrap().map(|e| e.unwrap().path()).filter(|p| p.extension().is_some_and(|x| x == "json")).collect();
    names.sort();
    let climbs: Vec<Vec<u8>> = names.iter().map(|p| std::fs::read(p).unwrap()).collect();
    // Building reads only the level-wide files: the ground comes as the tiles ask for it.
    let store = TileStore { wait: Duration::ZERO, ..TileStore::new(tiles.clone(), manifest.clone()) };
    let world = Arc::new(World::from_level(Baked::new(Box::new(store)).unwrap(), &climbs, &[]).unwrap());
    (world, tiles, manifest, cache)
}

/// Answers every fetch queued from the checkout's level, files and packs, until none comes for a moment; how many.
fn serve(tiles: &TileSource, manifest: &WorldManifest) -> usize {
    let by_hash: HashMap<&str, &str> = manifest.files.iter().map(|(p, h)| (h.as_str(), p.as_str())).collect();
    let read = |p: &str| std::fs::read(level_dir().join(p)).unwrap();
    let mut served = 0;
    while let Some(r) = tiles.next(Duration::from_millis(200)) {
        let bytes = if r.pack {
            let members: Vec<Vec<u8>> = manifest.packs[&r.hash].iter().map(|(p, _)| read(p)).collect();
            level::packs::pack_bytes(members.iter().map(Vec::as_slice))
        } else {
            read(by_hash[r.hash.as_str()])
        };
        tiles.respond(r.id, 200, &bytes);
        served += 1;
    }
    served
}

#[test]
fn routes_are_on_the_device_only_when_every_file_they_want_is() {
    let (world, tiles, manifest, cache) = streamed("on-device");
    let entries = world.route_entries();
    assert!(routes_on_device(&world, &tiles, &manifest).is_empty(), "nothing but the level-wide files is here");
    // Fetch one route's files: it's offered offline, and routes that need more aren't.
    let id = entries[0].id.clone();
    for (path, hash) in route_files(&world, &manifest, &id).unwrap().iter().filter_map(|p| manifest.hash(p).map(|h| (p, h))) {
        let _ = std::fs::copy(level_dir().join(path), cache.join("tiles").join(hash));
    }
    let here = routes_on_device(&world, &tiles, &manifest);
    assert!(here.contains(&id));
    assert!(here.len() < entries.len(), "{} of {} routes on the device", here.len(), entries.len());
    let _ = std::fs::remove_dir_all(cache);
}

#[test]
fn a_routes_prefetch_fetches_what_it_wants_and_says_when_its_in() {
    let (world, tiles, manifest, cache) = streamed("prefetch");
    let id = world.route_entries()[0].id.clone();
    let mut job = prefetch(&world, &tiles, &manifest, &id);
    assert!(job.total > 100 && !job.missing.is_empty() && !job.done());
    let wanted = job.missing.len();
    // The app carries the fetches, in packs; once they're in, the job is done and the route is on the device.
    let requests = serve(&tiles, &manifest);
    assert!(requests > 0 && requests * 10 < wanted, "{requests} requests for {wanted} files");
    job.poll(&tiles);
    assert!(job.done(), "{:?} still missing", job.missing.len());
    assert!(routes_on_device(&world, &tiles, &manifest).contains(&id));
    // Offline, a route whose files can't come fails instead of waiting for ever.
    let other = world.route_entries().into_iter().map(|e| e.id).find(|r| !routes_on_device(&world, &tiles, &manifest).contains(r)).unwrap();
    let mut job = prefetch(&world, &tiles, &manifest, &other);
    tiles.set_online(false);
    job.poll(&tiles);
    assert_eq!(job.failed.as_deref(), Some("offline"));
    let _ = std::fs::remove_dir_all(cache);
}

#[test]
fn a_free_ride_fetches_the_ways_on_ahead_of_the_rider() {
    let (world, tiles, manifest, cache) = streamed("free-ride");
    let ground = Ground::new(world.clone(), tiles.clone(), manifest.clone());
    let (ride, _) = Spot::market_square(&world.map).free_ride(&world.map);
    let mut roads = vec![ride.traversals[0]];
    roads.extend(ride.ways_ahead(&world.map));
    assert!(roads.len() >= 3);
    assert!(roads.iter().all(|&t| !ground.on_device(t)));
    ground.fetch(&roads);
    assert!(serve(&tiles, &manifest) > 0);
    // Every way on at the next junction is on the device before the rider gets there.
    assert!(roads.iter().all(|&t| ground.on_device(t)));
    let _ = std::fs::remove_dir_all(cache);
}
