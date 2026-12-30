//! Placed models as the island level's step 2 edits them (spec/composites/island-level.md): every model a near tile
//! places, each with a stable id, moved, turned, scaled, removed, added, duplicated and locked through commands.
//! Where the baked level holds a tile its instance files are edited (`level`); where the generator still places
//! them (the climb islands) the edits are records over it (`store`), applied whenever a tile is built.
pub mod commands;
pub mod cover;
pub mod junctions;
pub mod level;
pub mod store;

use glam::{Mat3, Mat4, Vec3};
use meshes::scenery::{KIND_NAMES, SceneryInstance, SceneryKind, TileScenery};
use meshes::{TileKey, World};
use std::collections::BTreeMap;

/// The side of the near tiles the generator places models in, metres.
pub const TILE_M: f64 = 256.0;
/// The side of the tiles records are filed in (the level's 1 km tiles), metres.
pub const FILE_M: f64 = 1024.0;

/// One placed model. Positions are map metres (x east, y north), yaw radians counter-clockwise seen from above.
#[derive(Clone, Debug, PartialEq)]
pub struct Placed {
    pub id: String,
    pub kind: u8,
    pub variant: u8,
    pub x: f64,
    pub y: f64,
    pub yaw: f64,
    pub scale: f64,
    /// Metres above the ground under it (the generator sinks trees a little).
    pub lift: f64,
    /// The generator's shape beyond a turn and a scale (a wall's length, a cable's sag), as a basis; none for most.
    pub shape: Option<[f32; 9]>,
    /// `bake` (placed by the generator), `hand` or `brush:<name>`.
    pub source: String,
    pub locked: bool,
    /// Where the level keeps it; none for the generator's and records'.
    pub home: Option<Home>,
}

/// A level model's file and the near tile that draws it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Home {
    pub file: (i64, i64),
    pub drawn: (i64, i64),
}

/// A record over the generator: a model as edited or added, or a generated one removed.
#[derive(Clone, Debug, PartialEq)]
pub enum Record {
    Placed(Placed),
    Removed(String),
}

impl Record {
    pub fn id(&self) -> &str {
        match self {
            Record::Placed(p) => &p.id,
            Record::Removed(id) => id,
        }
    }
}

pub type Records = BTreeMap<String, Record>;

impl Placed {
    /// `house-2`: the kind and variant, as an asset file's sidecar names what it replaces.
    pub fn model(&self) -> String {
        format!("{}-{}", KIND_NAMES[self.kind as usize], self.variant)
    }

    pub fn tile(&self) -> (i64, i64) {
        tile_of(self.x, self.y)
    }

    /// Where it stands on ground `ground` metres up, as the tile message carries it.
    pub fn transform(&self, ground: f64) -> Mat4 {
        let shape = self.shape.map_or(Mat3::IDENTITY, |s| Mat3::from_cols_array(&s));
        let linear = Mat3::from_rotation_y(self.yaw as f32) * Mat3::from_diagonal(Vec3::splat(self.scale as f32)) * shape;
        Mat4::from_cols(linear.x_axis.extend(0.0), linear.y_axis.extend(0.0), linear.z_axis.extend(0.0), Vec3::new(self.x as f32, (ground + self.lift) as f32, -self.y as f32).extend(1.0))
    }

    pub fn to_json(&self) -> serde_json::Value {
        let mut v = serde_json::json!({
            "id": self.id, "model": self.model(), "x": round(self.x, 100.0), "y": round(self.y, 100.0),
            "yaw": round(self.yaw, 10_000.0), "scale": round(self.scale, 10_000.0), "source": self.source, "locked": self.locked,
        });
        if self.lift.abs() > 1e-3 {
            v["lift"] = round(self.lift, 1000.0).into();
        }
        if let Some(s) = self.shape {
            v["shape"] = s.iter().map(|f| round(*f as f64, 10_000.0)).collect::<Vec<_>>().into();
        }
        v
    }

    pub fn from_json(v: &serde_json::Value) -> Result<Placed, String> {
        let id = v["id"].as_str().ok_or("an instance needs an id")?.to_string();
        let (kind, variant) = model(v["model"].as_str().ok_or_else(|| format!("{id} has no model"))?)?;
        let num = |k: &str, default: Option<f64>| v[k].as_f64().or(default).ok_or_else(|| format!("{id} has no {k}"));
        let shape = v["shape"].as_array().map(|a| {
            let mut s = [0.0f32; 9];
            a.iter().take(9).enumerate().for_each(|(i, f)| s[i] = f.as_f64().unwrap_or(0.0) as f32);
            s
        });
        Ok(Placed {
            kind,
            variant,
            x: num("x", None)?,
            y: num("y", None)?,
            yaw: num("yaw", Some(0.0))?,
            scale: num("scale", Some(1.0))?,
            lift: num("lift", Some(0.0))?,
            shape,
            source: v["source"].as_str().unwrap_or("hand").to_string(),
            locked: v["locked"].as_bool().unwrap_or(false),
            home: None,
            id,
        })
    }
}

fn round(v: f64, k: f64) -> serde_json::Value {
    ((v * k).round() / k).into()
}

/// `house-2` (or `house`, variant 0) as a kind and variant.
pub fn model(name: &str) -> Result<(u8, u8), String> {
    let (kind, variant) = match name.rsplit_once('-') {
        Some((k, v)) if v.parse::<u8>().is_ok() => (k, v.parse::<u8>().unwrap()),
        _ => (name, 0),
    };
    let kind = KIND_NAMES.iter().position(|k| *k == kind).ok_or_else(|| format!("no model {name}: a model is <kind>-<variant>, e.g. house-2"))?;
    if editable(kind as u8) { Ok((kind as u8, variant)) } else { Err(format!("{name} isn't a model that can be placed")) }
}

/// Boat lanes and birds' haunts are the life's, not models.
pub fn editable(kind: u8) -> bool {
    kind != SceneryKind::SeaLane as u8 && kind != SceneryKind::Birds as u8
}

/// The near tile a map point stands in.
pub fn tile_of(x: f64, y: f64) -> (i64, i64) {
    ((x / TILE_M).floor() as i64, (y / TILE_M).floor() as i64)
}

/// The near tile a generated id was placed in (`<x>_<y>/…`), or none for a hand-placed one.
pub fn origin_tile(id: &str) -> Option<(i64, i64)> {
    let (tile, _) = id.split_once('/')?;
    let (x, y) = tile.split_once('_')?;
    Some((x.parse().ok()?, y.parse().ok()?))
}

/// The generator's placement as a record: its turn and scale read back out of its transform, the rest kept as shape.
pub fn generated(id: String, i: &SceneryInstance, ground: f64) -> Placed {
    let c = i.transform.cols;
    let m = Mat3::from_cols(Vec3::new(c[0].x, c[0].y, c[0].z), Vec3::new(c[1].x, c[1].y, c[1].z), Vec3::new(c[2].x, c[2].y, c[2].z));
    let yaw = (-m.x_axis.z).atan2(m.x_axis.x);
    let scale = m.y_axis.length().max(1e-4);
    let shape = Mat3::from_rotation_y(-yaw) * m * (1.0 / scale);
    let plain = shape.abs_diff_eq(Mat3::IDENTITY, 1e-3);
    Placed {
        id,
        kind: i.kind as u8,
        variant: i.variant,
        x: c[3].x as f64,
        y: -c[3].z as f64,
        yaw: yaw as f64,
        scale: scale as f64,
        lift: c[3].y as f64 - ground,
        shape: (!plain).then(|| shape.to_cols_array()),
        source: "bake".into(),
        locked: false,
        home: None,
    }
}

/// The ids of a near tile's generated placements, in their order: the tile, the model and where it stands to the
/// decimetre, so an id survives the generator placing other things round it.
pub fn generated_ids(tile: (i64, i64), list: &[SceneryInstance]) -> Vec<String> {
    let mut seen: BTreeMap<String, usize> = BTreeMap::new();
    list.iter()
        .map(|i| {
            let o = i.transform.cols[3];
            let base = format!("{}_{}/{}-{}@{},{}", tile.0, tile.1, KIND_NAMES[i.kind as usize], i.variant, (o.x * 10.0).round() as i64, (-o.z * 10.0).round() as i64);
            let n = seen.entry(base.clone()).or_insert(0);
            *n += 1;
            if *n == 1 { base } else { format!("{base}#{n}") }
        })
        .collect()
}

/// The ground a placement stands on, as the near tiles place it.
pub fn ground(w: &World, x: f64, y: f64) -> f64 {
    w.map.height(x, y)
}

/// A near tile's models: the level's where it holds the tile, else the generator's with the records applied
/// (generated ones as edited or gone, and those moved or added here).
pub fn in_tile(w: &World, records: &Records, tile: (i64, i64)) -> Vec<Placed> {
    if level::covered(w, tile) {
        return level::in_tile(w, tile);
    }
    let scenery = meshes::tiles::scenery(TileKey::new(1, tile.0, tile.1), w);
    let ids = generated_ids(tile, &scenery.instances);
    let mut out = Vec::new();
    let mut here = std::collections::BTreeSet::new();
    for (id, i) in ids.into_iter().zip(&scenery.instances) {
        if !editable(i.kind as u8) {
            continue;
        }
        match records.get(&id) {
            Some(Record::Removed(_)) => {}
            Some(Record::Placed(p)) => {
                if p.tile() == tile {
                    out.push(p.clone());
                    here.insert(id);
                }
            }
            None => {
                let o = i.transform.cols[3];
                out.push(generated(id, i, ground(w, o.x as f64, -o.z as f64)));
            }
        }
    }
    out.extend(arrivals(records, tile, |id| here.contains(id)).cloned());
    out
}

/// Records standing in `tile` that aren't already there as an edited generated placement.
fn arrivals<'a>(records: &'a Records, tile: (i64, i64), already: impl Fn(&str) -> bool + 'a) -> impl Iterator<Item = &'a Placed> + 'a {
    records.values().filter_map(move |r| match r {
        Record::Placed(p) if p.tile() == tile && !already(&p.id) => Some(p),
        _ => None,
    })
}

/// Applies the records to a built tile's placements (near tiles only: the far ones draw the generator's own).
pub fn apply(w: &World, records: &Records, key: TileKey, scenery: &mut TileScenery) {
    if key.level > 1 || records.is_empty() || level::covered(w, (key.x, key.y)) {
        return;
    }
    let tile = (key.x, key.y);
    let ids = generated_ids(tile, &scenery.instances);
    let mut kept = Vec::with_capacity(scenery.instances.len());
    let mut here = std::collections::BTreeSet::new();
    for (id, i) in ids.into_iter().zip(&scenery.instances) {
        match records.get(&id) {
            Some(Record::Removed(_)) => {}
            Some(Record::Placed(p)) => {
                if p.tile() == tile {
                    kept.push(instance(p, w));
                    here.insert(id);
                }
            }
            None => kept.push(*i),
        }
    }
    kept.extend(arrivals(records, tile, |id| here.contains(id)).map(|p| instance(p, w)));
    scenery.instances = kept;
}

fn instance(p: &Placed, w: &World) -> SceneryInstance {
    let m = p.transform(ground(w, p.x, p.y));
    let col = |v: glam::Vec4| meshes::simd::V4::new(v.x, v.y, v.z, v.w);
    let kind = SceneryKind::from_raw(p.kind).unwrap_or(SceneryKind::Rock);
    SceneryInstance { kind, variant: p.variant, transform: meshes::simd::M4 { cols: [col(m.x_axis), col(m.y_axis), col(m.z_axis), col(m.w_axis)] } }
}

/// A yaw in degrees, 0 to 360, for answers.
pub fn degrees(yaw: f64) -> f64 {
    let d = yaw.to_degrees().rem_euclid(360.0);
    (d * 10.0).round() / 10.0
}
