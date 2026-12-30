//! `paint-cover`: the ground cover painted in the baked level's `cover/` files (spec/composites/island-level.md): a
//! class over a circle, which the clutter then scatters from, or the ground kept clear of scatter (or let grow again).
use super::store::{Changes, R};
use super::tile_of;
use level::dir::cover_path;
use level::{Class, LevelDir, GRID_M, N};
use meshes::World;
use serde_json::{Value, json};
use std::collections::BTreeMap;

/// Undo's keys for the cover files start with this; the files are kept as hex.
pub const PREFIX: &str = "cover:";

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn unhex(text: &str) -> R<Vec<u8>> {
    (0..text.len()).step_by(2).map(|i| u8::from_str_radix(&text[i..i + 2], 16).map_err(|e| e.to_string())).collect()
}

/// Paints the grid points within `radius` m of `x`, `y` km. Answers what it did, the files as they were and are, and
/// the near tiles to rebuild.
pub fn paint(w: &World, dir: Option<&LevelDir>, args: &Value, dry_run: bool) -> R<(Value, Changes, Changes, Vec<(i64, i64)>)> {
    let dir = dir.ok_or("no baked level to paint: bake one with zephyr-island bake")?;
    let (x, y) = (args["x"].as_f64().ok_or("needs x")? * 1000.0, args["y"].as_f64().ok_or("needs y")? * 1000.0);
    let radius = args["radius"].as_f64().unwrap_or(10.0);
    if !(0.0..=200.0).contains(&radius) {
        return Err("radius is 0 to 200 m".into());
    }
    let class = args["class"]
        .as_str()
        .map(|c| Class::named(c).ok_or_else(|| format!("no class {c}: one of {}", Class::NAMES.join(", "))))
        .transpose()?;
    let clear = args["keepClear"].as_bool();
    if class.is_none() && clear.is_none() {
        return Err("needs class, keepClear or both".into());
    }
    let manifest = dir.manifest()?;
    let mut tiles: BTreeMap<(i64, i64), level::CoverTile> = BTreeMap::new();
    let mut painted = 0;
    let g = |v: f64| (v / GRID_M).round() as i64;
    for gy in g(y - radius)..=g(y + radius) {
        for gx in g(x - radius)..=g(x + radius) {
            if (gx as f64 * GRID_M - x).hypot(gy as f64 * GRID_M - y) > radius {
                continue;
            }
            let n = N as i64;
            let t = (gx.div_euclid(n), gy.div_euclid(n));
            if manifest.class(t.0, t.1) != Some(level::TileClass::Level) {
                continue;
            }
            if !tiles.contains_key(&t) {
                let c = dir.cover(t.0, t.1)?.ok_or_else(|| format!("level tile {t:?} has no cover file"))?;
                tiles.insert(t, c);
            }
            let c = tiles.get_mut(&t).expect("just read");
            let (i, j) = (gx.rem_euclid(n) as usize, gy.rem_euclid(n) as usize);
            if let Some(class) = class {
                c.paint(i, j, class);
            }
            if let Some(clear) = clear {
                c.keep_clear(i, j, clear);
            }
            painted += 1;
        }
    }
    if painted == 0 {
        return Err(format!("no level ground within {radius} m of [{:.3}, {:.3}] km", x / 1000.0, y / 1000.0));
    }
    let (mut before, mut after) = (Changes::new(), Changes::new());
    for (t, c) in &tiles {
        let path = cover_path(t.0, t.1);
        let was = std::fs::read(dir.root.join(&path)).ok().map(|b| hex(&b));
        let now = Some(hex(&c.encode()));
        if was != now {
            before.insert(format!("{PREFIX}{path}"), was);
            after.insert(format!("{PREFIX}{path}"), now);
        }
    }
    let reach = radius + 8.0;
    let (a, b) = (tile_of(x - reach, y - reach), tile_of(x + reach, y + reach));
    let near: Vec<(i64, i64)> = (a.1..=b.1).flat_map(|ty| (a.0..=b.0).map(move |tx| (tx, ty))).collect();
    if !dry_run {
        restore(dir, &after, w)?;
    }
    let answer = json!({
        "ok": true, "edit": { "command": "paint-cover", "args": args }, "points": painted,
        "tiles": near.iter().map(|t| [t.0, t.1]).collect::<Vec<_>>(),
    });
    Ok((answer, before, after, near))
}

/// Puts the cover files in `changes` back as they hold them (undo, redo), and drops the level's cache of them.
pub fn restore(dir: &LevelDir, changes: &Changes, w: &World) -> R<()> {
    for (key, text) in changes {
        let Some(rel) = key.strip_prefix(PREFIX) else { continue };
        match text {
            Some(t) => dir.write(rel, &unhex(t)?)?,
            None => dir.remove(rel)?,
        };
        let stem = rel.trim_start_matches("cover/").trim_end_matches(".bin");
        if let (Some(l), Some((x, y))) = (&w.level, stem.split_once('_')) {
            if let (Ok(x), Ok(y)) = (x.parse(), y.parse()) {
                l.forget(x, y);
            }
        }
    }
    Ok(())
}

/// The class painted at a point, and whether it's kept clear: for `cover-at`.
pub fn query(w: &World, args: &Value) -> R<Value> {
    let (x, y) = (args["x"].as_f64().ok_or("needs x")? * 1000.0, args["y"].as_f64().ok_or("needs y")? * 1000.0);
    let l = w.level.as_ref().ok_or("no baked level")?;
    let ground = meshes::baked::LevelGround::new(l, w, meshes::TileKey::new(0, (x / 256.0).floor() as i64, (y / 256.0).floor() as i64));
    use meshes::clutter::Ground;
    Ok(json!({ "class": ground.class(x, y).name(), "keepClear": ground.kept_clear(x, y) }))
}
