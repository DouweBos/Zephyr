//! A junction's piece as the author names it (spec/composites/island-level.md, Pieces): kept in the level's
//! `roads.json` under `pieces.junctions`, which the engine reads before it picks, so the junction is rebuilt with it.
use super::store::{Changes, R};
use super::tile_of;
use level::LevelDir;
use meshes::World;
use meshes::pieces::{JunctionKind, junction};
use serde_json::{Value, json};

/// Undo's key for the named pieces.
pub const KEY: &str = "pieces";

const KINDS: [JunctionKind; 7] = {
    use JunctionKind::*;
    [Through, T, Crossroads, YFork, ShallowMerge, MiniRoundabout, TownSquare]
};

fn name(k: JunctionKind) -> String {
    serde_json::to_value(k).ok().and_then(|v| v.as_str().map(String::from)).unwrap_or_default()
}

/// Whether a piece type fits a junction of `arms` arms.
fn fits(k: JunctionKind, arms: usize) -> bool {
    use JunctionKind::*;
    match k {
        Through => arms == 2,
        T | YFork | ShallowMerge => arms == 3,
        Crossroads => arms == 4,
        MiniRoundabout | TownSquare => arms >= 3,
    }
}

fn junction_at<'w>(w: &'w World, args: &Value) -> R<&'w world::road::Junction> {
    if let Some(id) = args["junction"].as_str() {
        return w.map.junction(id).ok_or_else(|| format!("no junction {id}"));
    }
    let (x, y) = (args["x"].as_f64().ok_or("needs junction, or x and y")? * 1000.0, args["y"].as_f64().ok_or("needs y")? * 1000.0);
    let reach = args["radius"].as_f64().unwrap_or(30.0);
    w.map
        .junctions
        .iter()
        .map(|j| ((j.x - x).hypot(j.y - y), j))
        .filter(|(d, _)| *d <= reach)
        .min_by(|a, b| a.0.total_cmp(&b.0))
        .map(|(_, j)| j)
        .ok_or_else(|| format!("no junction within {reach} m of [{:.3}, {:.3}] km", x / 1000.0, y / 1000.0))
}

/// The near tiles a junction's piece reaches into.
fn tiles(j: &world::road::Junction) -> Vec<(i64, i64)> {
    let reach = 80.0;
    let (a, b) = (tile_of(j.x - reach, j.y - reach), tile_of(j.x + reach, j.y + reach));
    (a.1..=b.1).flat_map(|ty| (a.0..=b.0).map(move |tx| (tx, ty))).collect()
}

/// `junction-piece`: a junction's piece (by id, or the nearest a point), whether the author named it, and the types
/// that fit it.
pub fn query(w: &World, args: &Value) -> R<Value> {
    let j = junction_at(w, args)?;
    let arms = junction::arms(w, &j.id).len();
    let named = w.level.as_ref().map(|l| l.junction_kinds()).unwrap_or_default();
    let kind = meshes::pieces::junctions(w).iter().find(|p| p.junction == j.id).map(|p| name(p.kind));
    let picked = junction::pick(w, &j.id, None).map(|p| name(p.kind));
    Ok(json!({
        "junction": { "id": j.id, "name": j.name, "x": (j.x / 1000.0 * 1e5).round() / 1e5, "y": (j.y / 1000.0 * 1e5).round() / 1e5 },
        "kind": kind, "named": named.contains_key(&j.id), "picked": picked, "arms": arms,
        "kinds": KINDS.iter().filter(|k| fits(**k, arms)).map(|k| name(*k)).collect::<Vec<_>>(),
        "editable": w.level.is_some(),
    }))
}

/// `set-junction-piece`: names a junction's piece type in roads.json (`auto` hands it back to the pick). Answers
/// what it did, the pieces as they were and are, and the near tiles to rebuild.
pub fn set(w: &World, dir: Option<&LevelDir>, args: &Value, dry_run: bool) -> R<(Value, Changes, Changes, Vec<(i64, i64)>)> {
    let dir = dir.ok_or("no baked level to keep the piece in: bake one with zephyr-island bake")?;
    let j = junction_at(w, args)?;
    let wanted = args["kind"].as_str().ok_or("needs kind")?;
    let arms = junction::arms(w, &j.id).len();
    let mut roads = dir.roads()?;
    let before = roads.pieces.as_ref().map(|p| p.to_string());
    let mut list: Vec<Value> = roads.pieces.as_ref().and_then(|p| p["junctions"].as_array().cloned()).unwrap_or_default();
    list.retain(|p| p["junction"].as_str() != Some(j.id.as_str()));
    if wanted != "auto" {
        let kind: JunctionKind = serde_json::from_value(json!(wanted)).map_err(|_| {
            format!("no piece {wanted}: one of auto, {}", KINDS.iter().map(|k| name(*k)).collect::<Vec<_>>().join(", "))
        })?;
        if !fits(kind, arms) {
            return Err(format!("a {wanted} doesn't fit {} ({arms} arms)", j.name));
        }
        let piece = junction::pick(w, &j.id, Some(kind)).ok_or_else(|| format!("{} has no piece", j.name))?;
        if kind != JunctionKind::Through && junction::build(w, &piece).is_none() {
            return Err(format!("a {wanted} can't be built at {}", j.name));
        }
        list.push(serde_json::to_value(&piece).map_err(|e| e.to_string())?);
        list.sort_by(|a, b| a["junction"].as_str().cmp(&b["junction"].as_str()));
    }
    roads.pieces = (!list.is_empty()).then(|| json!({ "junctions": list }));
    let after = roads.pieces.as_ref().map(|p| p.to_string());
    let tiles = tiles(j);
    let answer = json!({
        "ok": true, "edit": { "command": "set-junction-piece", "args": args },
        "junction": j.id, "kind": wanted, "tiles": tiles.iter().map(|t| [t.0, t.1]).collect::<Vec<_>>(),
    });
    if !dry_run && before != after {
        dir.write_roads(&roads)?;
        w.forget_memos();
    }
    Ok((answer, Changes::from([(KEY.into(), before)]), Changes::from([(KEY.into(), after)]), tiles))
}

/// Puts the named pieces back as `changes` hold them (undo, redo).
pub fn restore(dir: &LevelDir, changes: &Changes, w: &World) -> R<()> {
    let Some(text) = changes.get(KEY) else { return Ok(()) };
    let mut roads = dir.roads()?;
    roads.pieces = text.as_ref().map(|t| serde_json::from_str(t)).transpose().map_err(|e| e.to_string())?;
    dir.write_roads(&roads)?;
    w.forget_memos();
    Ok(())
}
