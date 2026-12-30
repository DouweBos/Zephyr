//! The instance commands (move, turn, scale, remove, add, duplicate, lock) and queries, validated as the placement
//! rules check: on land (boats afloat), off the roads, clear of other models' footprints. Undo puts back exactly the
//! files an edit changed.
use super::store::{Changes, InstanceStore, R};
use super::{Placed, Record, Records, TILE_M, degrees, in_tile, model, origin_tile, tile_of};
use meshes::World;
use meshes::scenery::SceneryKind as K;
use serde_json::{Value, json};

pub struct Step {
    pub entry: Value,
    pub before: Changes,
    pub after: Changes,
    pub tiles: Vec<(i64, i64)>,
}

impl Step {
    pub fn to_json(&self) -> Value {
        json!({ "entry": self.entry, "before": self.before, "after": self.after, "tiles": self.tiles.iter().map(|t| [t.0, t.1]).collect::<Vec<_>>() })
    }

    pub fn from_json(v: &Value) -> Option<Step> {
        let changes = |key: &str| -> Option<Changes> {
            v[key].as_object().map(|o| o.iter().map(|(k, t)| (k.clone(), t.as_str().map(String::from))).collect())
        };
        let tiles = v["tiles"].as_array()?.iter().filter_map(|t| Some((t[0].as_i64()?, t[1].as_i64()?))).collect();
        Some(Step { entry: v["entry"].clone(), before: changes("before")?, after: changes("after")?, tiles })
    }
}

pub struct Instances {
    pub store: Box<dyn InstanceStore>,
    pub undo: Vec<Step>,
    pub redo: Vec<Step>,
}

/// Smallest and largest scale a model may take.
pub const SCALE_RANGE: (f64, f64) = (0.25, 4.0);

/// What a kind needs round it: its footprint's radius at scale 1 (metres; 0 for none) and how it sits.
#[derive(Clone, Copy, PartialEq)]
enum Sits {
    /// Kept off the road and clear of others.
    Ground,
    /// Beside the road, off its tarmac (lamps, signs, rails).
    Roadside,
    /// Across or over the road (banners, lines, cables): no road or footprint check.
    Spans,
    /// Afloat.
    Water,
}

fn footing(kind: u8) -> (f64, Sits) {
    use Sits::*;
    let k = super::SceneryKind::from_raw(kind).unwrap_or(K::Rock);
    match k {
        K::Broadleaf => (1.0, Ground),
        K::Conifer | K::Shrub => (0.8, Ground),
        K::Poplar => (0.6, Ground),
        K::Rock => (1.6, Ground),
        K::Tussock => (0.3, Ground),
        // The inscribed circle of a house's footprint: terraces stand some 5.6 m apart.
        K::House | K::ClimbHouse | K::FarHouse | K::FarClimbHouse => (2.5, Ground),
        K::Windmill | K::Lighthouse | K::Belfry | K::Chapel | K::SummitTower | K::Refuge => (3.5, Ground),
        K::MarketHall => (5.0, Ground),
        K::Fort => (8.0, Ground),
        K::Beacon | K::Pool | K::VineBlock | K::SnowBank | K::Serac | K::ClimbFeature => (2.0, Ground),
        K::Cow | K::Horse => (0.9, Ground),
        K::Sheep | K::Fan => (0.5, Ground),
        K::StoneWall | K::Pylon => (0.4, Ground),
        K::HarbourProp | K::HarbourLight => (0.4, Roadside),
        K::LampPost | K::Railing | K::KmMarker | K::HairpinSign | K::SegmentBoard | K::Parapet | K::SnowPole | K::Flag => (0.3, Roadside),
        K::SprintBanner | K::ClimbBanner | K::StartLine | K::FinishLine | K::Bunting | K::Cable | K::Digit | K::Sails => (0.0, Spans),
        K::Pier | K::Deck | K::Quay => (0.0, Spans),
        K::Boat | K::Sailboat => (2.5, Water),
        K::SeaLane | K::Birds => (0.0, Spans),
    }
}

/// Why `p` can't stand where it is, ignoring the models in `ignore`; none when it can.
pub fn check(w: &World, records: &Records, p: &Placed, ignore: &[&str]) -> Option<String> {
    let (radius, sits) = footing(p.kind);
    let r = radius * p.scale;
    let land = w.map.terrain(p.x, p.y) > world::land::SEA_LEVEL + 0.1;
    let at = format!("[{:.3}, {:.3}] km", p.x / 1000.0, p.y / 1000.0);
    match sits {
        Sits::Water if land => return Some(format!("{} floats: {at} is on land", p.model())),
        Sits::Water => {}
        _ if !land => return Some(format!("{at} is out at sea, off the land")),
        _ => {}
    }
    if matches!(sits, Sits::Ground | Sits::Roadside) {
        if let Some(hit) = w.map.nearest_road(p.x, p.y) {
            let clear = if sits == Sits::Roadside { 0.2 } else { r };
            if hit.distance_m < hit.half_width + clear {
                let road = w.map.roads.get(hit.road).map(|r| r.name.clone()).unwrap_or_default();
                return Some(format!("{} at {at} stands on {road}: keep it {:.1} m from the centre line", p.model(), hit.half_width + clear));
            }
        }
    }
    if r <= 0.0 || sits == Sits::Spans {
        return None;
    }
    let (tx, ty) = tile_of(p.x, p.y);
    let reach = r + 10.0 * SCALE_RANGE.1;
    for dx in -1..=1 {
        for dy in -1..=1 {
            let tile = (tx + dx, ty + dy);
            let (cx, cy) = ((tile.0 as f64 + 0.5) * TILE_M, (tile.1 as f64 + 0.5) * TILE_M);
            if (cx - p.x).abs() > TILE_M / 2.0 + reach || (cy - p.y).abs() > TILE_M / 2.0 + reach {
                continue;
            }
            for o in in_tile(w, records, tile) {
                if o.id == p.id || ignore.contains(&o.id.as_str()) {
                    continue;
                }
                let (or, osits) = footing(o.kind);
                if or <= 0.0 || osits == Sits::Spans {
                    continue;
                }
                let gap = (o.x - p.x).hypot(o.y - p.y) - r - or * o.scale;
                if gap < 0.0 {
                    return Some(format!("{} at {at} overlaps {} ({}) by {:.1} m", p.model(), o.id, o.model(), -gap));
                }
            }
        }
    }
    None
}

/// An instance by id, with the records applied.
pub fn find(w: &World, records: &Records, id: &str) -> R<Placed> {
    if let Some(Record::Placed(p)) = records.get(id) {
        return Ok(p.clone());
    }
    if let Some(Record::Removed(_)) = records.get(id) {
        return Err(format!("{id} was removed"));
    }
    let tile = origin_tile(id).ok_or_else(|| format!("no instance {id}"))?;
    in_tile(w, records, tile).into_iter().find(|p| p.id == id).ok_or_else(|| format!("no instance {id}"))
}

fn arg_str<'a>(args: &'a Value, key: &str) -> R<&'a str> {
    args[key].as_str().ok_or_else(|| format!("needs {key}"))
}

fn arg_num(args: &Value, key: &str) -> R<f64> {
    args[key].as_f64().filter(|v| v.is_finite()).ok_or_else(|| format!("needs {key}, a number"))
}

fn scale_ok(s: f64) -> R<f64> {
    if s.is_finite() && (SCALE_RANGE.0..=SCALE_RANGE.1).contains(&s) {
        Ok(s)
    } else {
        Err(format!("scale is {} to {}", SCALE_RANGE.0, SCALE_RANGE.1))
    }
}

fn next_hand_id(records: &Records) -> String {
    let n = records.keys().filter_map(|k| k.strip_prefix("hand-")?.parse::<u64>().ok()).max().unwrap_or(0);
    format!("hand-{}", n + 1)
}

fn unlocked(p: &Placed) -> R<()> {
    if p.locked { Err(format!("{} is locked: unlock it with lock-instance locked=false first", p.id)) } else { Ok(()) }
}

/// The answer's view of an instance: km and degrees, as the other commands speak.
pub fn describe(p: &Placed) -> Value {
    let mut v = p.to_json();
    v["x"] = json!((p.x / 1000.0 * 1e5).round() / 1e5);
    v["y"] = json!((p.y / 1000.0 * 1e5).round() / 1e5);
    v["yaw"] = json!(degrees(p.yaw));
    v["tile"] = json!([p.tile().0, p.tile().1]);
    v
}

impl Instances {
    pub fn new(store: Box<dyn InstanceStore>) -> Instances {
        Instances { store, undo: Vec::new(), redo: Vec::new() }
    }

    /// Runs an instance edit: answers what it did, the instance and the near tiles to rebuild.
    pub fn edit(&mut self, name: &str, args: &Value, w: &World, dry_run: bool, save: bool) -> R<Value> {
        let mut records = self.store.records().clone();
        let (placed, tiles) = apply(name, args, w, &mut records)?;
        let mut out = json!({ "ok": true, "edit": { "command": name, "args": args } });
        if let Some(p) = &placed {
            out["instance"] = describe(p);
        }
        out["tiles"] = json!(tiles.iter().map(|t| [t.0, t.1]).collect::<Vec<_>>());
        if dry_run {
            out["saved"] = Value::Null;
            return Ok(out);
        }
        let (before, after) = self.store.set(records, save)?;
        out["files"] = json!(after.keys().collect::<Vec<_>>());
        out["saved"] = if save { json!(self.store.location()) } else { Value::Null };
        self.undo.push(Step { entry: json!({ "command": name, "args": args }), before, after, tiles });
        self.redo.clear();
        Ok(out)
    }

    /// Steps back (or forward) one edit: the command and the tiles it touched.
    pub fn step(&mut self, undo: bool, save: bool) -> R<(String, Vec<(i64, i64)>)> {
        let step = if undo { self.undo.pop() } else { self.redo.pop() }.ok_or("nothing to undo")?;
        self.store.restore(if undo { &step.before } else { &step.after }, save)?;
        let out = (step.entry["command"].as_str().unwrap_or("").to_string(), step.tiles.clone());
        if undo { self.redo.push(step) } else { self.undo.push(step) }
        Ok(out)
    }

    /// The instance queries: `instances` round a point, `instance-at` nearest a point, `show-instance` by id.
    pub fn query(&self, name: &str, args: &Value, w: &World) -> R<Value> {
        let records = self.store.records();
        match name {
            "show-instance" => Ok(json!({ "instance": describe(&find(w, records, arg_str(args, "id")?)?) })),
            "instances" | "instance-at" => {
                let (x, y) = (arg_num(args, "x")? * 1000.0, arg_num(args, "y")? * 1000.0);
                let reach = args["radius"].as_f64().unwrap_or(if name == "instances" { 50.0 } else { 3.0 }).clamp(0.0, 300.0);
                let wanted = args["model"].as_str().map(model).transpose()?;
                let (tx0, ty0) = tile_of(x - reach, y - reach);
                let (tx1, ty1) = tile_of(x + reach, y + reach);
                let mut found: Vec<(f64, Placed)> = Vec::new();
                for tx in tx0..=tx1 {
                    for ty in ty0..=ty1 {
                        for p in in_tile(w, records, (tx, ty)) {
                            let d = (p.x - x).hypot(p.y - y);
                            if d <= reach && wanted.is_none_or(|m| m == (p.kind, p.variant)) {
                                found.push((d, p));
                            }
                        }
                    }
                }
                found.sort_by(|a, b| a.0.total_cmp(&b.0));
                if name == "instance-at" {
                    let (_, p) = found.into_iter().next().ok_or_else(|| format!("no model within {reach} m of [{:.3}, {:.3}] km", x / 1000.0, y / 1000.0))?;
                    return Ok(json!({ "instance": describe(&p) }));
                }
                let count = found.len();
                let list: Vec<Value> = found.into_iter().take(200).map(|(_, p)| describe(&p)).collect();
                Ok(json!({ "count": count, "instances": list }))
            }
            _ => Err(format!("no query {name}")),
        }
    }
}

/// The edit itself on `records`: the instance as it now stands (none once removed) and the near tiles it touched.
fn apply(name: &str, args: &Value, w: &World, records: &mut Records) -> R<(Option<Placed>, Vec<(i64, i64)>)> {
    let km = |key: &str| arg_num(args, key).map(|v| v * 1000.0);
    let put = |records: &mut Records, p: &Placed, ignore: &[&str]| -> R<()> {
        if let Some(why) = check(w, records, p, ignore) {
            return Err(why);
        }
        records.insert(p.id.clone(), Record::Placed(p.clone()));
        Ok(())
    };
    match name {
        "add-instance" => {
            let (kind, variant) = model(arg_str(args, "model")?)?;
            let p = Placed {
                id: next_hand_id(records),
                kind,
                variant,
                x: km("x")?,
                y: km("y")?,
                yaw: args["yaw"].as_f64().unwrap_or(0.0).to_radians(),
                scale: scale_ok(args["scale"].as_f64().unwrap_or(1.0))?,
                lift: 0.0,
                shape: None,
                source: "hand".into(),
                locked: false,
            };
            put(records, &p, &[])?;
            Ok((Some(p.clone()), vec![p.tile()]))
        }
        "move-instance" | "turn-instance" | "scale-instance" | "lock-instance" => {
            let id = arg_str(args, "id")?;
            let mut p = find(w, records, id)?;
            let was = p.tile();
            if name != "lock-instance" {
                unlocked(&p)?;
            }
            match name {
                "move-instance" => {
                    p.x = km("x")?;
                    p.y = km("y")?;
                }
                "turn-instance" => p.yaw = arg_num(args, "yaw")?.to_radians(),
                "scale-instance" => p.scale = scale_ok(arg_num(args, "scale")?)?,
                _ => p.locked = args["locked"].as_bool().unwrap_or(true),
            }
            if matches!(name, "move-instance" | "scale-instance") {
                put(records, &p, &[])?;
            } else {
                records.insert(p.id.clone(), Record::Placed(p.clone()));
            }
            let mut tiles = vec![was];
            if p.tile() != was {
                tiles.push(p.tile());
            }
            Ok((Some(p), tiles))
        }
        "remove-instance" => {
            let id = arg_str(args, "id")?;
            let p = find(w, records, id)?;
            unlocked(&p)?;
            if origin_tile(id).is_some() {
                records.insert(id.to_string(), Record::Removed(id.to_string()));
            } else {
                records.remove(id);
            }
            Ok((None, vec![p.tile()]))
        }
        "duplicate-instance" => {
            let source = find(w, records, arg_str(args, "id")?)?;
            let mut p = Placed { id: next_hand_id(records), source: "hand".into(), locked: false, ..source.clone() };
            if args.get("x").is_some() || args.get("y").is_some() {
                p.x = km("x")?;
                p.y = km("y")?;
                put(records, &p, &[])?;
            } else {
                // Beside it, the first side that's clear.
                let step = (footing(p.kind).0 * p.scale * 2.0 + 1.0).max(2.0);
                let mut why = String::new();
                let placed = [(1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0)].iter().any(|(dx, dy)| {
                    let mut q = p.clone();
                    q.x += dx * step;
                    q.y += dy * step;
                    match put(records, &q, &[]) {
                        Ok(()) => {
                            p = q;
                            true
                        }
                        Err(e) => {
                            why = e;
                            false
                        }
                    }
                });
                if !placed {
                    return Err(format!("no clear spot beside {}: {why}", source.id));
                }
            }
            Ok((Some(p.clone()), vec![p.tile()]))
        }
        _ => Err(format!("no instance command {name}")),
    }
}
