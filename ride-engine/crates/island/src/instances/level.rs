//! Placed models in the baked level's own instance files (`instances/<x>_<y>.jsonl`): read through the level's
//! placements, so ids are the level's, and edited in place. A hand-placed model is changed where it is; a baked one
//! becomes a new hand-placed model, leaving a locked line with no levels where the generator put it, so a re-bake
//! doesn't place it again. Models' far twins (a house's far house, a landmark's far self) follow them.
use super::store::{Changes, R};
use super::{Home, Placed, editable, generated, ground, tile_of};
use glam::{Mat3, Vec3};
use level::dir::instances_path;
use level::{Instance, InstanceTile, LevelDir};
use meshes::baked::encode;
use meshes::scenery::{KIND_NAMES, SceneryKind as K};
use meshes::{TileKey, World};
use std::collections::{BTreeMap, BTreeSet};

/// Undo's keys for the level's files start with this.
pub const PREFIX: &str = "level:";

/// Whether the level holds a near tile's placements (else the generator places them and edits are records).
pub fn covered(w: &World, tile: (i64, i64)) -> bool {
    w.level.as_ref().is_some_and(|l| l.covers(TileKey::new(1, tile.0, tile.1)))
}

/// Level ids: baked `b<level>.<x>.<y>.<n>`, scattered clutter `s<level>.<x>.<y>.<n>`, hand-placed `h.<x>.<y>.<n>`
/// after the file they were placed in.
pub fn is_level_id(id: &str) -> bool {
    id.starts_with("h.") || ((id.starts_with('b') || id.starts_with('s')) && id[1..].starts_with(|c: char| c.is_ascii_digit()) && id.contains('.'))
}

/// A scattered piece of clutter's engine tile, from its id.
fn scattered_tile(id: &str) -> Option<(usize, i64, i64)> {
    let parts: Vec<&str> = id.strip_prefix('s')?.split('.').collect();
    Some((parts.first()?.parse().ok()?, parts.get(1)?.parse().ok()?, parts.get(2)?.parse().ok()?))
}

/// A scattered piece of clutter by id, as its tile scatters it now.
pub fn find_scattered(w: &World, id: &str) -> Option<Placed> {
    let (level, x, y) = scattered_tile(id)?;
    let l = w.level.as_ref()?;
    let pl = l.placements(TileKey::new(level, x, y), w)?.into_iter().find(|p| p.id == id)?;
    let o = pl.scenery.transform.cols[3];
    let mut p = generated(pl.id, &pl.scenery, ground(w, o.x as f64, -o.z as f64));
    p.source = pl.source;
    p.home = Some(Home { file: pl.file, drawn: (x, y) });
    Some(p)
}

/// The line that keeps a scattered piece of clutter's spot: drawn where it stands, so the scatter leaves it be.
fn scatter_line(p: &Placed, w: &World) -> Instance {
    let at = [p.x as f32, p.y as f32, (ground(w, p.x, p.y) + p.lift) as f32];
    let mut i = Instance::hand(p.id.clone(), KIND_NAMES[p.kind as usize], p.variant, at, p.yaw as f32, p.scale as f32);
    if let Some(s) = p.shape {
        let m = Mat3::from_rotation_y(p.yaw as f32) * Mat3::from_diagonal(Vec3::splat(p.scale as f32)) * Mat3::from_cols_array(&s);
        i.basis = Some(m.to_cols_array());
    }
    i.source = "scatter".into();
    i
}

/// Whether `old` is scattered clutter with no line of its own in the files yet.
fn loose(b: &mut Batch, old: &Placed) -> R<bool> {
    let Some(home) = old.home else { return Ok(false) };
    Ok(old.source == "scatter" && b.tile(home.file)?.get(&old.id).is_none())
}

/// The level file an id points at: a baked one's engine tile, a hand-placed one's first file.
fn hint(id: &str) -> Option<(i64, i64)> {
    let parts: Vec<&str> = id.split('.').collect();
    let num = |k: usize| parts.get(k)?.parse::<i64>().ok();
    if parts.first() == Some(&"h") {
        return Some((num(1)?, num(2)?));
    }
    let first = parts.first()?;
    let level: usize = first.strip_prefix('b').or_else(|| first.strip_prefix('s'))?.parse().ok()?;
    let size = *meshes::tiles::SIZES.get(level)?;
    Some(level::tile_of((num(1)? as f64 + 0.5) * size, (num(2)? as f64 + 0.5) * size))
}

/// The far tiles' model for a near one: a house's far house, a landmark itself; none for what far tiles don't draw.
fn far_model(kind: u8) -> Option<&'static str> {
    let k = K::from_raw(kind)?;
    let far = match k {
        K::House => K::FarHouse,
        K::ClimbHouse => K::FarClimbHouse,
        K::Windmill | K::Lighthouse | K::Belfry | K::Chapel | K::Beacon | K::Fort | K::Refuge | K::MarketHall | K::SummitTower => k,
        K::FarmCourt | K::VillageChurch | K::CastleRuin => k,
        K::SprintBanner | K::ClimbBanner | K::Boat | K::SegmentBoard | K::StartLine | K::FinishLine | K::KmMarker => k,
        _ => return None,
    };
    Some(KIND_NAMES[far as usize])
}

/// A level instance as the editor's placement, standing as level 0 draws it; none for a removed one.
pub fn placed(i: &Instance, file: (i64, i64), w: &World) -> Option<Placed> {
    let s = encode::scenery(i, 0)?;
    if !editable(s.kind as u8) || i.levels.is_empty() {
        return None;
    }
    let mut p = generated(i.id.clone(), &s, ground(w, i.at[0] as f64, i.at[1] as f64));
    p.source = i.source.clone();
    p.locked = i.locked;
    let drawn = match i.tile {
        Some([x, y, _]) if i.levels.iter().any(|&l| l <= 1) => (x, y),
        _ => tile_of(p.x, p.y),
    };
    p.home = Some(Home { file, drawn });
    Some(p)
}

/// A near tile's models as the level holds them: what its level 0 and level 1 tiles draw.
pub fn in_tile(w: &World, tile: (i64, i64)) -> Vec<Placed> {
    let Some(l) = &w.level else { return vec![] };
    let mut seen = BTreeSet::new();
    let mut out = vec![];
    for level in [0, 1] {
        for pl in l.placements(TileKey::new(level, tile.0, tile.1), w).unwrap_or_default() {
            if !editable(pl.scenery.kind as u8) || !seen.insert(pl.id.clone()) {
                continue;
            }
            let o = pl.scenery.transform.cols[3];
            let mut p = generated(pl.id, &pl.scenery, ground(w, o.x as f64, -o.z as f64));
            p.source = pl.source;
            p.locked = pl.locked;
            let drawn = if p.source == "bake" || p.source == "scatter" { tile } else { tile_of(p.x, p.y) };
            p.home = Some(Home { file: pl.file, drawn });
            out.push(p);
        }
    }
    out
}

/// The level's files an edit reads and changes, kept until it's committed, with what they held before.
pub struct Batch<'a> {
    dir: &'a LevelDir,
    files: BTreeMap<(i64, i64), InstanceTile>,
    before: BTreeMap<(i64, i64), Option<String>>,
}

impl<'a> Batch<'a> {
    pub fn new(dir: &'a LevelDir) -> Self {
        Batch { dir, files: BTreeMap::new(), before: BTreeMap::new() }
    }

    fn tile(&mut self, f: (i64, i64)) -> R<&mut InstanceTile> {
        if !self.files.contains_key(&f) {
            let text = std::fs::read_to_string(self.dir.root.join(instances_path(f.0, f.1))).ok();
            let t = match &text {
                Some(t) => InstanceTile::parse(f.0, f.1, t)?,
                None => InstanceTile::new(f.0, f.1),
            };
            self.before.insert(f, text);
            self.files.insert(f, t);
        }
        Ok(self.files.get_mut(&f).expect("just read"))
    }

    fn get(&mut self, f: (i64, i64), id: &str) -> R<Instance> {
        self.tile(f)?.get(id).cloned().ok_or_else(|| format!("no instance {id}"))
    }

    /// An instance by id: in the file its id points at or one beside it, else wherever the level holds it.
    pub fn find(&mut self, id: &str) -> R<((i64, i64), Instance)> {
        if let Some(h) = hint(id) {
            for (dx, dy) in [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)] {
                let f = (h.0 + dx, h.1 + dy);
                if let Some(i) = self.tile(f)?.get(id) {
                    return Ok((f, i.clone()));
                }
            }
        }
        if let Some(f) = self.dir.find_instance(id)? {
            return Ok((f, self.get(f, id)?));
        }
        Err(format!("no instance {id}"))
    }

    /// A new hand-placed id, unique among the ids of the file at `x`, `y` and those round it.
    fn next_id(&mut self, x: f64, y: f64) -> R<String> {
        let f = level::tile_of(x, y);
        let prefix = format!("h.{}.{}.", f.0, f.1);
        let mut n = 0u64;
        for dy in -1..=1 {
            for dx in -1..=1 {
                for i in &self.tile((f.0 + dx, f.1 + dy))?.instances {
                    if let Some(k) = i.id.strip_prefix(&prefix).and_then(|r| r.split('.').next()).and_then(|k| k.parse::<u64>().ok()) {
                        n = n.max(k);
                    }
                }
            }
        }
        Ok(format!("{prefix}{}", n + 1))
    }

    fn put(&mut self, i: Instance) -> R<()> {
        self.tile(i.level_tile())?.add(i)
    }

    fn take(&mut self, f: (i64, i64), id: &str) -> R<Instance> {
        self.tile(f)?.remove(id).ok_or_else(|| format!("no instance {id}"))
    }

    /// A baked instance left as a locked line with no levels where it stands: drawn nowhere, kept by re-bakes.
    fn retire(&mut self, f: (i64, i64), id: &str) -> R<()> {
        let i = self.tile(f)?.get_mut(id).ok_or_else(|| format!("no instance {id}"))?;
        i.levels.clear();
        i.locked = true;
        Ok(())
    }

    /// The far tiles' own instances of a near model standing at `x`, `y`.
    fn far_twins(&mut self, kind: u8, x: f64, y: f64) -> R<Vec<((i64, i64), Instance)>> {
        let Some(model) = far_model(kind) else { return Ok(vec![]) };
        let mut files = BTreeSet::new();
        for (dx, dy) in [(-2.0, -2.0), (2.0, -2.0), (-2.0, 2.0), (2.0, 2.0)] {
            files.insert(level::tile_of(x + dx, y + dy));
        }
        let mut out = vec![];
        for f in files {
            for i in &self.tile(f)?.instances {
                let far = !i.levels.is_empty() && i.levels.iter().all(|&l| l >= 2);
                if far && i.model == model && (i.at[0] as f64 - x).abs() < 1.0 && (i.at[1] as f64 - y).abs() < 1.0 {
                    out.push((f, i.clone()));
                }
            }
        }
        Ok(out)
    }

    /// The files as they were and would be, changed ones only, keyed as undo keeps them.
    pub fn changes(&self) -> (Changes, Changes) {
        let (mut before, mut after) = (Changes::new(), Changes::new());
        for (f, t) in &self.files {
            let now = (!t.instances.is_empty()).then(|| t.to_text());
            let was = self.before.get(f).cloned().flatten();
            if now != was {
                let key = format!("{PREFIX}{}", instances_path(f.0, f.1));
                before.insert(key.clone(), was);
                after.insert(key, now);
            }
        }
        (before, after)
    }

    /// Writes the changed files and drops the level's cache of them.
    pub fn commit(self, w: &World) -> R<(Changes, Changes)> {
        let (before, after) = self.changes();
        restore(self.dir, &after, w)?;
        Ok((before, after))
    }
}

/// Puts the level's files in `changes` back as they were (undo, redo).
pub fn restore(dir: &LevelDir, changes: &Changes, w: &World) -> R<()> {
    for (key, text) in changes {
        let Some(rel) = key.strip_prefix(PREFIX) else { continue };
        match text {
            Some(t) => dir.write(rel, t.as_bytes())?,
            None => dir.remove(rel)?,
        };
        let stem = rel.trim_start_matches("instances/").trim_end_matches(".jsonl");
        if let (Some(l), Some((x, y))) = (&w.level, stem.split_once('_')) {
            if let (Ok(x), Ok(y)) = (x.parse(), y.parse()) {
                l.forget(x, y);
            }
        }
    }
    Ok(())
}

/// Moves, turns and scales `i` from where `old` stood to `p`, keeping what didn't change exactly as it was.
fn pose(i: &mut Instance, old: &Placed, p: &Placed, w: &World) {
    let (dx, dy) = (p.x - old.x, p.y - old.y);
    if dx != 0.0 || dy != 0.0 {
        let (x, y) = (i.at[0] as f64 + dx, i.at[1] as f64 + dy);
        let lift = i.at[2] as f64 - ground(w, i.at[0] as f64, i.at[1] as f64);
        i.move_to([x as f32, y as f32, (ground(w, x, y) + lift) as f32]);
    }
    if p.yaw != old.yaw || p.scale != old.scale {
        match p.shape {
            None => {
                i.turn_to(p.yaw as f32);
                i.scale_to(p.scale as f32);
            }
            Some(s) => {
                let m = Mat3::from_rotation_y(p.yaw as f32) * Mat3::from_diagonal(Vec3::splat(p.scale as f32)) * Mat3::from_cols_array(&s);
                (i.yaw, i.scale, i.basis) = (p.yaw as f32, p.scale as f32, Some(m.to_cols_array()));
            }
        }
    }
}

/// `i` as a hand-placed copy under a new id, drawn wherever it stands.
fn handed(i: &Instance, id: String) -> Instance {
    Instance { id, source: level::Source::Hand.name(), tile: None, locked: false, ..i.clone() }
}

/// Writes `p`, edited from `old`, into the level with its far twins; answers it as it now stands (a baked model
/// comes back under its new hand-placed id).
pub fn update(b: &mut Batch, w: &World, old: &Placed, p: &Placed) -> R<Placed> {
    let home = old.home.ok_or("not a level model")?;
    if loose(b, old)? {
        // Its spot is kept by a retired line, as a baked model's is; it comes back as the author's.
        let line = scatter_line(old, w);
        b.put(Instance { levels: vec![], locked: true, ..line.clone() })?;
        let id = b.next_id(p.x, p.y)?;
        let mut inst = handed(&line, id.clone());
        pose(&mut inst, old, p, w);
        b.put(inst.clone())?;
        return placed(&inst, inst.level_tile(), w).ok_or_else(|| format!("{id} can't be drawn"));
    }
    let mut inst = b.get(home.file, &old.id)?;
    let twins = b.far_twins(old.kind, old.x, old.y)?;
    let id = if inst.source == "bake" || inst.source == "scatter" {
        b.retire(home.file, &old.id)?;
        let id = b.next_id(p.x, p.y)?;
        inst = handed(&inst, id.clone());
        id
    } else {
        b.take(home.file, &old.id)?;
        old.id.clone()
    };
    pose(&mut inst, old, p, w);
    b.put(inst.clone())?;
    for (k, (f, t)) in twins.into_iter().enumerate() {
        let mut twin = if t.source == "bake" {
            b.retire(f, &t.id)?;
            handed(&t, format!("{id}.far{}", if k == 0 { String::new() } else { (k + 1).to_string() }))
        } else {
            b.take(f, &t.id)?
        };
        pose(&mut twin, old, p, w);
        b.put(twin)?;
    }
    placed(&inst, inst.level_tile(), w).ok_or_else(|| format!("{id} can't be drawn"))
}

/// Locks or unlocks a model where it stands.
pub fn lock(b: &mut Batch, w: &World, old: &Placed, locked: bool) -> R<Placed> {
    let home = old.home.ok_or("not a level model")?;
    if old.source == "scatter" {
        // Locked, its line stands in for the scatter there; unlocked, the line goes and the scatter grows it again.
        let line = Instance { locked: true, ..scatter_line(old, w) };
        if loose(b, old)? {
            if locked {
                b.put(line.clone())?;
            }
        } else if !locked {
            b.take(home.file, &old.id)?;
        }
        return Ok(Placed { locked, ..old.clone() });
    }
    b.tile(home.file)?.lock(&old.id, locked);
    placed(&b.get(home.file, &old.id)?, home.file, w).ok_or_else(|| format!("{} can't be drawn", old.id))
}

/// Removes a model and its far twins: hand-placed ones' lines go, baked ones are retired.
pub fn remove(b: &mut Batch, w: &World, old: &Placed) -> R<()> {
    let home = old.home.ok_or("not a level model")?;
    if loose(b, old)? {
        return b.put(Instance { levels: vec![], locked: true, ..scatter_line(old, w) });
    }
    let mut gone = vec![(home.file, b.get(home.file, &old.id)?)];
    gone.extend(b.far_twins(old.kind, old.x, old.y)?);
    for (f, i) in gone {
        if i.source == "bake" || i.source == "scatter" { b.retire(f, &i.id)? } else { b.take(f, &i.id).map(|_| ())? }
    }
    Ok(())
}

/// Adds `p` as a hand-placed model, seen from afar as the far tiles would draw its kind.
pub fn add(b: &mut Batch, w: &World, p: &Placed) -> R<Placed> {
    let id = b.next_id(p.x, p.y)?;
    let at = [p.x as f32, p.y as f32, (ground(w, p.x, p.y) + p.lift) as f32];
    let mut i = Instance::hand(id.clone(), KIND_NAMES[p.kind as usize], p.variant, at, 0.0, 1.0);
    let flat = Placed { yaw: 0.0, scale: 1.0, shape: None, ..p.clone() };
    pose(&mut i, &flat, p, w);
    match far_model(p.kind) {
        Some(m) if m == i.model => i.levels = vec![0, 1, 2, 3],
        Some(m) => b.put(Instance { id: format!("{id}.far"), model: m.into(), levels: vec![2, 3], ..i.clone() })?,
        None => {}
    }
    b.put(i.clone())?;
    placed(&i, i.level_tile(), w).ok_or_else(|| format!("{id} can't be drawn"))
}
