//! Each design's ground, kept in memory and on disk so a CLI run needn't rebuild it.
use crate::json::Json;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use world::land::{Extent, STEP, channel};
use world::shapes::Field;
use world::{AeoliaDesign, AeoliaLand};

static LANDS: Mutex<Vec<(String, Arc<AeoliaLand>)>> = Mutex::new(vec![]);
static DISK: Mutex<Option<(PathBuf, String)>> = Mutex::new(None);

/// Keeps grids in `folder`; `salt` names the build, so a changed shaper never reads an old grid.
pub fn cache_in(folder: PathBuf, salt: String) {
    *DISK.lock().unwrap() = Some((folder, salt));
}

/// The parts of a design its ground is shaped from: everything but roads, landmarks, streets and bridges, and only
/// the harbour towns' junctions.
pub fn land_key(doc: &Json) -> String {
    let keys = ["extent", "coast", "islets", "default", "regions", "ridges", "flats", "rivers", "lakes", "clearings", "towns", "seabed"];
    let towns = doc.get("towns").and_then(|t| t.as_array()).cloned().unwrap_or_default();
    let harbours: Vec<String> = towns
        .iter()
        .filter(|row| row.as_array().and_then(|a| a.last()).and_then(|v| v.as_str()) == Some("harbour"))
        .filter_map(|row| row.as_array().and_then(|a| a.first()).and_then(|v| v.as_str()).map(String::from))
        .collect();
    let junctions: Vec<Json> = doc
        .get("junctions")
        .and_then(|j| j.as_array())
        .map(|a| a.iter().filter(|j| harbours.iter().any(|h| Some(h.as_str()) == j.str_at("id"))).cloned().collect())
        .unwrap_or_default();
    let parts: Vec<String> = keys.iter().map(|k| doc.get(k).map(|v| v.compact()).unwrap_or_default()).collect();
    format!("{}|{}", parts.join("|"), Json::array(junctions).compact())
}

pub fn fnv(text: &str) -> String {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for b in text.bytes() {
        hash = (hash ^ b as u64).wrapping_mul(0x100_0000_01b3);
    }
    format!("{hash:x}")
}

pub fn land(doc: &Json, design: &AeoliaDesign) -> Arc<AeoliaLand> {
    let key = land_key(doc);
    if let Some((_, l)) = LANDS.lock().unwrap().iter().find(|(k, _)| *k == key) {
        return l.clone();
    }
    let file = DISK.lock().unwrap().as_ref().map(|(folder, salt)| folder.join(format!("{}.grid", fnv(&(key.clone() + salt)))));
    let land = Arc::new(AeoliaLand::with_grid(design.clone(), file.as_ref().and_then(|f| read_grid(f, Extent::of(design)))));
    if let Some(file) = &file {
        if !file.exists() {
            write_grid(&land.grid, file);
        }
    }
    let mut list = LANDS.lock().unwrap();
    list.push((key, land.clone()));
    if list.len() > 3 {
        list.remove(0);
    }
    land
}

/// The grid as the extent lays it out: three Int32s (nx, ny, channels), then the floats, native byte order.
fn read_grid(path: &PathBuf, e: Extent) -> Option<Field> {
    let data = std::fs::read(path).ok()?;
    if data.len() <= 12 {
        return None;
    }
    let int = |k: usize| i32::from_ne_bytes(data[k * 4..k * 4 + 4].try_into().unwrap()) as usize;
    let (nx, ny, channels) = (int(0), int(1), int(2));
    if channels != channel::COUNT || data.len() != 12 + nx * ny * channels * 4 {
        return None;
    }
    let values = data[12..].chunks_exact(4).map(|c| f32::from_ne_bytes(c.try_into().unwrap())).collect();
    Some(Field { min_x: e.min_x, min_y: e.min_y, step: STEP, nx, ny, channels, values })
}

fn write_grid(grid: &Field, path: &PathBuf) {
    let mut data = Vec::with_capacity(12 + grid.values.len() * 4);
    for v in [grid.nx, grid.ny, grid.channels] {
        data.extend_from_slice(&(v as i32).to_ne_bytes());
    }
    for v in &grid.values {
        data.extend_from_slice(&v.to_ne_bytes());
    }
    let Some(folder) = path.parent() else { return };
    let _ = std::fs::create_dir_all(folder);
    let tmp = path.with_extension("grid.tmp");
    if std::fs::write(&tmp, &data).is_ok() {
        let _ = std::fs::rename(&tmp, path);
    }
    // A few designs' worth: older grids go.
    let mut dated: Vec<(PathBuf, std::time::SystemTime)> = std::fs::read_dir(folder)
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.extension().is_some_and(|e| e == "grid"))
        .map(|p| {
            let t = std::fs::metadata(&p).and_then(|m| m.modified()).unwrap_or(std::time::UNIX_EPOCH);
            (p, t)
        })
        .collect();
    dated.sort_by(|a, b| b.1.cmp(&a.1));
    for (old, _) in dated.into_iter().skip(8) {
        let _ = std::fs::remove_file(old);
    }
}

/// Ground built only over `area` (metres) at `step`, not the whole extent at 40 m, for a draft render; the rest of the
/// map reads as seabed.
pub fn draft(design: &AeoliaDesign, area: Extent, step: f64) -> Arc<AeoliaLand> {
    let key = format!("{}|{:?}|{step}", fnv(&format!("{design:?}")), (area.min_x, area.min_y, area.max_x, area.max_y));
    if let Some((_, l)) = LANDS.lock().unwrap().iter().find(|(k, _)| *k == key) {
        return l.clone();
    }
    let empty = Field { min_x: 0.0, min_y: 0.0, step: 1.0, nx: 0, ny: 0, channels: channel::COUNT, values: vec![] };
    let mut land = AeoliaLand::with_grid(design.clone(), Some(empty));
    let grid = {
        let shaper = world::shaper::Shaper::new(&land);
        Field::fill(area.min_x, area.min_y, area.max_x, area.max_y, step, channel::COUNT, |x, y, out| shaper.cell(x, y, out))
    };
    land.grid = grid;
    let land = Arc::new(land);
    LANDS.lock().unwrap().push((key, land.clone()));
    land
}
