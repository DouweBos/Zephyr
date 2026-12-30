//! Writes one of Aeolia's routes as the engine reads it (`route_json`), for front ends riding a recording's world.
//!
//!     cargo run --release -p ride_core --example route -- polder-loop web/routes/polder-loop.json

use std::path::PathBuf;
use std::sync::Arc;
use world::climb_data::ClimbData;
use world::{AeoliaDesign, AeoliaLand, WorldMap};

fn main() {
    let mut args = std::env::args().skip(1);
    let id = args.next().expect("route id");
    let out = PathBuf::from(args.next().expect("output path"));
    let resources = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let design = AeoliaDesign::parse(&std::fs::read_to_string(resources.join("Aeolia/aeolia.json")).unwrap()).unwrap();
    let mut files: Vec<_> = std::fs::read_dir(resources.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
    files.sort();
    let climbs = files.iter().map(|p| ClimbData::read(&std::fs::read(p).unwrap()).expect("climb")).collect();
    let map = WorldMap::new(Arc::new(AeoliaLand::new(design)), climbs, vec![]);
    let route = world::route_library::aeolia(&map).into_iter().find(|r| r.id == id).expect("no such route");
    std::fs::write(&out, ride_core::route_json::route_to_json(&route)).unwrap();
    println!("{} · {:.1} km · {} points -> {}", route.name, route.length_m() / 1000.0, route.points.len(), out.display());
}
