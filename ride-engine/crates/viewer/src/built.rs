//! A WorldLink stream built from a design by the meshes crate instead of read from a recording: the land cover and
//! the tiles wanted round a route's position, with a chase camera there or a recording's camera and riders.

use meshes::simd::{M4, V3, V4, cross, normalize, v3};
use meshes::{TileKey, World, link, tiles};
use rayon::prelude::*;
use std::path::Path;
use std::time::Instant;

/// Aeolia from its design file, with the climbs from the `Climbs` folder beside its own, drawn from the baked level
/// in `ZEPHYR_ISLAND_LEVEL` where it holds a tile; or, given a baked level's folder, from the level alone with no
/// design, as a ride on the Mac draws it (the climbs from the repository round it).
pub fn world(design: &Path) -> Result<World, String> {
    if level::LevelDir::exists(design) {
        let climbs_dir = design.join("../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources/Climbs");
        return World::from_level(meshes::baked::Baked::open(design)?, &climb_files(&climbs_dir)?, &[]);
    }
    let w = design_world(design)?;
    match std::env::var("ZEPHYR_ISLAND_LEVEL") {
        Ok(dir) => Ok(w.with_level(meshes::baked::Baked::open(Path::new(&dir))?)),
        Err(_) => Ok(w),
    }
}

fn design_world(design: &Path) -> Result<World, String> {
    let text = std::fs::read_to_string(design).map_err(|e| format!("{}: {e}", design.display()))?;
    let climbs_dir = design.parent().and_then(Path::parent).map(|p| p.join("Climbs")).ok_or("no Climbs folder")?;
    World::from_design(&text, &climb_files(&climbs_dir)?)
}

fn climb_files(dir: &Path) -> Result<Vec<Vec<u8>>, String> {
    let mut names: Vec<_> =
        std::fs::read_dir(dir).map_err(|e| format!("{}: {e}", dir.display()))?.filter_map(|e| e.ok().map(|e| e.path())).collect();
    names.sort();
    names.iter().map(std::fs::read).collect::<Result<Vec<_>, _>>().map_err(|e| e.to_string())
}

/// Where the rider is `km` along route `id`: map x, y, elevation and heading.
pub fn position(w: &World, id: &str, km: f64) -> Result<(f64, f64, f64, f64), String> {
    let route = w.route(id).ok_or_else(|| format!("no route {id}"))?;
    let p = route.position(km * 1000.0);
    Ok((p.x, p.y, p.elevation_m, p.heading))
}

/// Hello, the land cover and `keys`' tiles, built in parallel and sent nearest first as the app does (the models are
/// Zephyr World's asset files, `--assets`).
pub fn stream(w: &World, keys: &[TileKey]) -> Vec<u8> {
    let started = Instant::now();
    let mut out = link::hello();
    out.extend(link::land_cover(&meshes::land_cover::aeolia(w)));
    let models = started.elapsed();
    let built: Vec<Vec<u8>> = keys.par_iter().map(|&k| link::tile(&tiles::build(k, w))).collect();
    for t in built {
        out.extend(t);
    }
    eprintln!("built {} tiles in {:.2?} (land cover {models:.2?})", keys.len(), started.elapsed());
    out
}

/// The tiles wanted at a map position, nearest level first.
pub fn wanted(w: &World, x: f64, y: f64) -> Vec<TileKey> {
    let mut keys: Vec<TileKey> = TileKey::wanted(w, x, y).into_iter().collect();
    keys.sort_by_key(|k| (k.level, k.x, k.y));
    keys
}

/// A chase camera 7 m behind and 2.6 m above the rider on the road, looking a little ahead down it. The road's own
/// height, not the design's ground, so a world from the level alone frames it the same.
pub fn chase_frame(spot: (f64, f64, f64, f64)) -> Vec<u8> {
    camera_frame(spot, 7.0, 2.6)
}

/// The spot on the road in the renderer's space.
pub fn ground((x, y, elevation, _): (f64, f64, f64, f64)) -> glam::Vec3 {
    let at = tiles::world(x, y, elevation);
    glam::Vec3::new(at.x, at.y, at.z)
}

/// A frame whose camera stands `back` metres behind the spot and `rise` above it, looking down the road ahead.
pub fn camera_frame((x, y, elevation, heading): (f64, f64, f64, f64), back: f32, rise: f32) -> Vec<u8> {
    let at = tiles::world(x, y, elevation);
    let ahead = v3(heading.cos() as f32, 0.0, -(heading.sin() as f32));
    let eye = at - ahead * back + v3(0.0, rise, 0.0);
    let back = normalize(eye - (at + ahead * 6.0 + v3(0.0, 1.0, 0.0)));
    let right = normalize(cross(v3(0.0, 1.0, 0.0), back));
    let up = cross(back, right);
    let col = |v: V3, w: f32| V4 { x: v.x, y: v.y, z: v.z, w };
    link::frame(&M4::new(col(right, 0.0), col(up, 0.0), col(back, 0.0), col(eye, 1.0)), 60.0)
}

/// A recording's tiles as it last held them, to build the same set.
pub fn recording_tiles(bytes: &[u8]) -> Vec<TileKey> {
    let mut reader = zwl::Reader::new();
    reader.feed(bytes);
    let mut keys = std::collections::BTreeSet::new();
    while let Some(Ok(message)) = reader.next() {
        match message {
            zwl::Message::Tile(t) => {
                keys.insert(TileKey::new(t.key.level as usize, t.key.x as i64, t.key.y as i64));
            }
            zwl::Message::TileRemove(k) => {
                keys.remove(&TileKey::new(k.level as usize, k.x as i64, k.y as i64));
            }
            _ => {}
        }
    }
    let mut keys: Vec<TileKey> = keys.into_iter().collect();
    keys.sort_by_key(|k| (k.level, k.x, k.y));
    keys
}

/// A recording without its world: hello (so its riders decode at its own version), frames, riders and atmosphere.
pub fn without_world(bytes: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    let mut at = 0;
    while at + 5 <= bytes.len() {
        let len = u32::from_le_bytes(bytes[at + 1..at + 5].try_into().unwrap()) as usize;
        let end = (at + 5 + len).min(bytes.len());
        // Models 2, tiles 3, tileRemove 4 and landCover are the built world's.
        if !matches!(bytes[at], 2..=4) && bytes[at] != link::Message::LandCover as u8 {
            out.extend_from_slice(&bytes[at..end]);
        }
        at = end;
    }
    out
}
