//! Keeping the baked level in step with the design: after a design edit, the level tiles round what changed are
//! baked again (hand-placed, locked and removed models kept), so the level never goes stale.
use crate::edit::R;
use crate::tool::Tool;
use serde_json::Value;
use std::collections::{BTreeSet, HashMap};
use std::path::{Path, PathBuf};
use std::sync::Arc;

/// How far round a changed element the generator's output can change (towns' cores, verges, fields), km.
const REACH_KM: f64 = 1.5;

/// The level tiles (1 km) a design edit from `old` to `new` can change; none to bake everywhere.
pub fn touched(old: &str, new: &str) -> Option<Vec<(i64, i64)>> {
    let (a, b): (Value, Value) = (serde_json::from_str(old).ok()?, serde_json::from_str(new).ok()?);
    let (ao, bo) = (a.as_object()?, b.as_object()?);
    let places = Places::new(&a, &b);
    let mut out = BTreeSet::new();
    let empty = vec![];
    let list = |v: &'_ Value| -> Option<Vec<Value>> { if v.is_null() { Some(empty.clone()) } else { v.as_array().cloned() } };
    for key in ao.keys().chain(bo.keys()).collect::<BTreeSet<_>>() {
        let (x, y) = (ao.get(key).unwrap_or(&Value::Null), bo.get(key).unwrap_or(&Value::Null));
        if x == y || key == "comment" {
            continue;
        }
        let (Some(xs), Some(ys)) = (list(x), list(y)) else {
            // The defaults and anything else island-wide.
            return None;
        };
        let count = |list: &Vec<Value>| list.iter().fold(HashMap::new(), |mut m: HashMap<String, i64>, v| {
            *m.entry(v.to_string()).or_default() += 1;
            m
        });
        let (cx, cy) = (count(&xs), count(&ys));
        let changed = xs.iter().filter(|v| cy.get(&v.to_string()).copied().unwrap_or(0) < cx[&v.to_string()])
            .chain(ys.iter().filter(|v| cx.get(&v.to_string()).copied().unwrap_or(0) < cy[&v.to_string()]));
        for element in changed {
            let mut points = vec![];
            places.collect(element, &mut points);
            if points.is_empty() {
                return None;
            }
            let (min_x, max_x) = points.iter().fold((f64::MAX, f64::MIN), |(lo, hi), p| (lo.min(p.0), hi.max(p.0)));
            let (min_y, max_y) = points.iter().fold((f64::MAX, f64::MIN), |(lo, hi), p| (lo.min(p.1), hi.max(p.1)));
            let (a, b) = (level::tile_of((min_x - REACH_KM) * 1000.0, (min_y - REACH_KM) * 1000.0), level::tile_of((max_x + REACH_KM) * 1000.0, (max_y + REACH_KM) * 1000.0));
            out.extend((a.1..=b.1).flat_map(|ty| (a.0..=b.0).map(move |tx| (tx, ty))));
        }
    }
    Some(out.into_iter().collect())
}

/// Where the design's names stand, in both versions: junctions by id, roads by name (their paths).
struct Places {
    junctions: HashMap<String, (f64, f64)>,
    roads: HashMap<String, Vec<(f64, f64)>>,
}

impl Places {
    fn new(a: &Value, b: &Value) -> Places {
        let mut junctions = HashMap::new();
        let mut roads: HashMap<String, Vec<(f64, f64)>> = HashMap::new();
        for d in [a, b] {
            for j in d["junctions"].as_array().into_iter().flatten() {
                if let (Some(id), Some(x), Some(y)) = (j["id"].as_str(), j["x"].as_f64(), j["y"].as_f64()) {
                    junctions.insert(id.to_string(), (x, y));
                }
            }
        }
        for d in [a, b] {
            for r in d["roads"].as_array().into_iter().flatten() {
                let Some(name) = r["name"].as_str() else { continue };
                let entry = roads.entry(name.to_string()).or_default();
                entry.extend(r["path"].as_array().into_iter().flatten().filter_map(point));
                for end in ["from", "to"] {
                    entry.extend(r[end].as_str().and_then(|j| junctions.get(j)).copied());
                }
            }
        }
        Places { junctions, roads }
    }

    /// Every point an element names: its own coordinates, and the junctions and roads it refers to.
    fn collect(&self, v: &Value, out: &mut Vec<(f64, f64)>) {
        if let Some(p) = point(v) {
            out.push(p);
        }
        match v {
            Value::Array(list) => list.iter().for_each(|e| self.collect(e, out)),
            Value::Object(map) => {
                if let (Some(x), Some(y)) = (map.get("x").and_then(Value::as_f64), map.get("y").and_then(Value::as_f64)) {
                    out.push((x, y));
                }
                map.values().for_each(|e| self.collect(e, out));
            }
            Value::String(s) => {
                out.extend(self.junctions.get(s).copied());
                out.extend(self.roads.get(s).into_iter().flatten().copied());
            }
            _ => {}
        }
    }
}

/// The baked level beside a design: `ZEPHYR_ISLAND_LEVEL`, or the repository's `world/level/aeolia` for the shipped
/// design, when it holds a `level.json`.
pub fn level_dir(design: &Path, repository: Option<&Path>) -> Option<PathBuf> {
    let dir = std::env::var("ZEPHYR_ISLAND_LEVEL").map(PathBuf::from).ok().or_else(|| {
        let repo = repository?;
        let shipped = repo.join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json");
        (crate::tool::standardized(&shipped) == crate::tool::standardized(design)).then(|| repo.join("world/level/aeolia"))
    })?;
    dir.join("level.json").exists().then_some(dir)
}

impl Tool {
    /// Draws (and edits) the world from the baked level in `dir` instead, or from the design alone.
    pub fn set_level(&mut self, dir: Option<PathBuf>) {
        self.instances.level = dir.clone().map(level::LevelDir::new);
        self.level = dir;
        self.world = None;
    }

    /// Bakes again the level tiles a design edit from `before` touched, keeping hand-placed, locked and removed
    /// models, so the level keeps up with the design. Answers how many tiles it baked (none without a level).
    pub(crate) fn rebake(&mut self, before: &str) -> R<Option<usize>> {
        let Some(dir) = self.level.clone() else { return Ok(None) };
        let text = self.editor.text();
        let tiles = crate::rebake::touched(before, &text);
        if tiles.as_ref().is_some_and(|t| t.is_empty()) {
            return Ok(Some(0));
        }
        let climbs = self.climbs.get_or_insert_with(|| crate::serve::world::climbs(&self.design));
        let mut w = meshes::World::from_design(&text, climbs)?.with_level(meshes::baked::Baked::open(&dir)?);
        let report = meshes::baked::bake::bake(&w, &level::LevelDir::new(&dir), "aeolia", tiles.as_deref())?;
        // A fresh read of what was just written, and the junctions' pieces worked out again.
        w.level = Some(Arc::new(meshes::baked::Baked::open(&dir)?));
        w.forget_memos();
        self.world = Some((self.revision(), Arc::new(w)));
        Ok(Some(tiles.map_or(report.level_tiles + report.sea_tiles, |t| t.len())))
    }

}

/// `[x, y, …]`: a point in km.
fn point(v: &Value) -> Option<(f64, f64)> {
    let a = v.as_array()?;
    Some((a.first()?.as_f64()?, a.get(1)?.as_f64()?))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_moved_road_point_touches_the_tiles_round_its_road() {
        let old = r#"{"junctions":[{"id":"a","x":0,"y":0},{"id":"b","x":2,"y":0}],"roads":[{"name":"R","from":"a","to":"b","path":[[1,0]]}],"default":{"base":1}}"#;
        let new = old.replace("[[1,0]]", "[[1,0.5]]");
        let tiles = touched(old, &new).unwrap();
        assert!(tiles.contains(&(0, 0)) && tiles.contains(&(1, 0)) && tiles.contains(&(-2, -2)) && tiles.contains(&(3, 1)));
        assert!(!tiles.contains(&(5, 0)) && !tiles.contains(&(0, 4)));
        assert!(touched(old, &old.replace("\"base\":1", "\"base\":2")).is_none(), "an island-wide edit bakes everywhere");
        assert_eq!(touched(old, old), Some(vec![]));
    }
}
