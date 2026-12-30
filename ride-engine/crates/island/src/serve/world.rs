//! The modelled world for the page's World view: built from the open design by the `meshes` crate, as the app builds
//! it for its renderer, and streamed as WorldLink. Rebuilt when the design's revision changes.
use meshes::link::{self, Message, Writer};
use meshes::{TileKey, World, tiles};
use rayon::prelude::*;
use std::io::Write;
use std::path::Path;
use std::sync::Arc;

/// The climbs' files from the `Climbs` folder beside the design's own, as the viewer reads them.
pub fn climbs(design: &Path) -> Vec<Vec<u8>> {
    let Some(dir) = design.parent().and_then(Path::parent).map(|p| p.join("Climbs")) else { return vec![] };
    let mut names: Vec<_> = std::fs::read_dir(&dir).map(|d| d.filter_map(|e| e.ok().map(|e| e.path())).collect()).unwrap_or_default();
    names.sort();
    names.iter().filter_map(|p| std::fs::read(p).ok()).collect()
}

/// Hello and the land cover: what the page feeds before any tile (the models are the page's asset files).
pub fn base(w: &World) -> Vec<u8> {
    let mut out = link::hello();
    out.extend(land_cover(w));
    out
}

fn land_cover(w: &World) -> Vec<u8> {
    link::land_cover(&meshes::land_cover::aeolia(w))
}

/// The tiles wanted at map point `x`, `y` (metres): the page's `have` that aren't wanted are removed first, then the
/// rest built level by level, nearest first, and written as each level is done. `rebuild` resends what it has too.
pub fn tiles(
    w: Arc<World>,
    records: Arc<crate::instances::Records>,
    x: f64,
    y: f64,
    have: Vec<TileKey>,
    rebuild: bool,
) -> impl FnOnce(&mut dyn Write) -> std::io::Result<()> + Send {
    move |out: &mut dyn Write| {
        let wanted = TileKey::wanted(&w, x, y);
        if rebuild {
            out.write_all(&land_cover(&w))?;
        }
        for key in have.iter().filter(|k| !wanted.contains(k)) {
            out.write_all(&link::tile_remove(*key))?;
        }
        let mut keys: Vec<TileKey> = wanted.into_iter().filter(|k| rebuild || !have.contains(k)).collect();
        let distance = |k: &TileKey| {
            let (cx, cy) = k.center();
            (cx - x).hypot(cy - y)
        };
        keys.sort_by(|a, b| a.level.cmp(&b.level).then(distance(a).total_cmp(&distance(b))));
        for level in 0..tiles::SIZES.len() {
            let these: Vec<TileKey> = keys.iter().copied().filter(|k| k.level == level).collect();
            let built: Vec<Vec<u8>> = these.par_iter().map(|&k| link::tile(&build(k, &w, &records))).collect();
            for t in built {
                out.write_all(&t)?;
            }
            out.flush()?;
        }
        Ok(())
    }
}

/// A tile as the generator builds it, with the placed models' records applied.
pub fn build(key: TileKey, w: &World, records: &crate::instances::Records) -> tiles::TileGeometry {
    let mut t = tiles::build(key, w);
    crate::instances::apply(w, records, key, &mut t.scenery);
    t
}

/// The ground's height at a map point (metres), for the camera to land on before its tiles arrive.
pub fn ground(w: &World, x: f64, y: f64) -> f64 {
    tiles::ground_height(x, y, 0, w).0
}

/// A route as the engine rides it (ride_core's `route_json`), with its line for the page to follow.
pub fn route(w: &World, id: &str) -> Option<serde_json::Value> {
    let routes = world::route_library::aeolia(&w.map).into_iter().chain(world::route_library::climbs(&w.map));
    let route = routes.into_iter().find(|r| r.id == id)?;
    let points: Vec<[f64; 6]> = route.points.iter().map(|p| [p.distance_m, p.x, p.y, p.elevation_m, p.grade, p.heading]).collect();
    Some(serde_json::json!({
        "id": route.id,
        "name": route.name,
        "isLoop": route.is_loop,
        "points": points,
        "surfaces": route.surfaces,
        "segments": route.segments,
        "traversals": route.traversals,
        "junctionsM": route.junctions_m,
    }))
}

/// Every route's id, name and length, for the World view's ride list.
pub fn routes(w: &World) -> serde_json::Value {
    let routes = world::route_library::aeolia(&w.map).into_iter().chain(world::route_library::climbs(&w.map));
    serde_json::Value::Array(
        routes.map(|r| serde_json::json!({ "id": r.id, "name": r.name, "km": (r.length_m() / 100.0).round() / 10.0 })).collect(),
    )
}

/// A rider with no meshes of its own: the renderer dresses it in Zephyr World's body and bike when its assets are there.
pub fn rider() -> Vec<u8> {
    const PIECES: u8 = 10;
    let mut out = Writer::default();
    out.u8(0);
    out.u8(0);
    out.f32(1.0);
    out.u8(PIECES);
    for _ in 0..PIECES {
        out.u8(0);
    }
    out.message(Message::Rider)
}
