//! `instances/<x>_<y>.jsonl`: every placed model whose position falls in the tile, one JSON object per line, in a
//! stable order (baked ones by the tile that made them and their place in its list, then the rest by id). A baked
//! line leaves out what follows from it: its id and source, and its tile when it stands in the tile that placed it
//! (`"n"`, its place in that tile's list, stands for the tile then).

use serde::{Deserialize, Serialize};

/// Where an instance came from: placed by hand, baked from the generator, or made by a brush (`brush:<name>`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Source {
    Hand,
    Bake,
    Brush(String),
}

impl Source {
    pub fn parse(s: &str) -> Option<Self> {
        match s {
            "hand" => Some(Self::Hand),
            "bake" => Some(Self::Bake),
            _ => s.strip_prefix("brush:").filter(|b| !b.is_empty()).map(|b| Self::Brush(b.to_string())),
        }
    }
    pub fn name(&self) -> String {
        match self {
            Self::Hand => "hand".into(),
            Self::Bake => "bake".into(),
            Self::Brush(b) => format!("brush:{b}"),
        }
    }
}

/// One placed model; fields at their defaults (variant 0, scale 1, levels 0 and 1) are left out of the line.
/// Positions are island metres (x east, y north) and the height of its origin.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Instance {
    /// Unique in the level. Baked ones read `b<level>.<x>.<y>.<n>` after their `tile`.
    pub id: String,
    /// The model: its kind as the asset files' sidecars name it (`broadleaf`, `house`, …).
    pub model: String,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub variant: u8,
    pub at: [f32; 3],
    /// Turn about the up axis, radians.
    #[serde(default)]
    pub yaw: f32,
    #[serde(default = "one", skip_serializing_if = "is_one")]
    pub scale: f32,
    /// The full basis (east, up and south columns, scale included) where yaw and scale can't say it exactly.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub basis: Option<[f32; 9]>,
    /// The engine's tile levels that draw it: 0 and 1 near the rider, 2 and 3 far off.
    #[serde(default = "near_levels", skip_serializing_if = "is_near")]
    pub levels: Vec<u8>,
    /// Its height in level 1's tiles where that differs from `at` (level 0 stands it on the finer ground).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub mid_height: Option<f32>,
    /// `hand`, `bake` or `brush:<name>`.
    pub source: String,
    /// Brushes and rebakes leave a locked instance as it is.
    #[serde(default, skip_serializing_if = "is_false")]
    pub locked: bool,
    /// Baked: the engine tile that placed it, at its lowest level (x, y), and its place in that tile's list.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub tile: Option<[i64; 3]>,
}

fn one() -> f32 {
    1.0
}
fn near_levels() -> Vec<u8> {
    vec![0, 1]
}
fn is_zero(v: &u8) -> bool {
    *v == 0
}
fn is_one(v: &f32) -> bool {
    *v == 1.0
}
fn is_near(v: &[u8]) -> bool {
    v == [0, 1]
}
fn is_false(b: &bool) -> bool {
    !*b
}

/// The engine's tile sizes by level, metres: a baked line's tile is one of these.
pub const ENGINE_TILE_M: [f64; 4] = [256.0, 256.0, 1024.0, 4096.0];

/// A line of the file: an instance less what follows from the rest of it.
#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Line {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    id: Option<String>,
    model: String,
    #[serde(default, skip_serializing_if = "is_zero")]
    variant: u8,
    at: [f32; 3],
    #[serde(default)]
    yaw: f32,
    #[serde(default = "one", skip_serializing_if = "is_one")]
    scale: f32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    basis: Option<[f32; 9]>,
    #[serde(default = "near_levels", skip_serializing_if = "is_near")]
    levels: Vec<u8>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    mid_height: Option<f32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    source: Option<String>,
    #[serde(default, skip_serializing_if = "is_false")]
    locked: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    tile: Option<[i64; 3]>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    n: Option<i64>,
}

/// The engine tile standing at `at` at the lowest of `levels`, and a baked id's prefix for it.
fn home(at: &[f32; 3], levels: &[u8]) -> (u8, i64, i64) {
    let lowest = levels.iter().copied().min().unwrap_or(0);
    let size = ENGINE_TILE_M[(lowest as usize).min(3)];
    (lowest, (at[0] as f64 / size).floor() as i64, (at[1] as f64 / size).floor() as i64)
}

fn baked_id(levels: &[u8], tile: [i64; 3]) -> String {
    format!("b{}.{}.{}.{}", levels.iter().copied().min().unwrap_or(0), tile[0], tile[1], tile[2])
}

impl Line {
    fn of(i: &Instance) -> Line {
        let (mut id, mut source, mut tile, mut n) = (Some(i.id.clone()), Some(i.source.clone()), i.tile, None);
        if let Some(t) = i.tile {
            let (_, x, y) = home(&i.at, &i.levels);
            if i.source == Source::Bake.name() {
                source = None;
                if i.id == baked_id(&i.levels, t) {
                    id = None;
                }
            }
            if (x, y) == (t[0], t[1]) {
                (tile, n) = (None, Some(t[2]));
            }
        }
        Line {
            id,
            model: i.model.clone(),
            variant: i.variant,
            at: i.at,
            yaw: i.yaw,
            scale: i.scale,
            basis: i.basis,
            levels: i.levels.clone(),
            mid_height: i.mid_height,
            source,
            locked: i.locked,
            tile,
            n,
        }
    }

    fn instance(self) -> Result<Instance, String> {
        let tile = match (self.tile, self.n) {
            (Some(t), _) => Some(t),
            (None, Some(n)) => {
                let (_, x, y) = home(&self.at, &self.levels);
                Some([x, y, n])
            }
            (None, None) => None,
        };
        let source = self.source.unwrap_or_else(|| if tile.is_some() { Source::Bake } else { Source::Hand }.name());
        let id = match (self.id, tile) {
            (Some(id), _) => id,
            (None, Some(t)) => baked_id(&self.levels, t),
            (None, None) => return Err("a line with no id".into()),
        };
        Ok(Instance {
            id,
            model: self.model,
            variant: self.variant,
            at: self.at,
            yaw: self.yaw,
            scale: self.scale,
            basis: self.basis,
            levels: self.levels,
            mid_height: self.mid_height,
            source,
            locked: self.locked,
            tile,
        })
    }
}

impl Instance {
    /// A model placed by hand, drawn near the rider.
    pub fn hand(id: impl Into<String>, model: impl Into<String>, variant: u8, at: [f32; 3], yaw: f32, scale: f32) -> Self {
        Self {
            id: id.into(),
            model: model.into(),
            variant,
            at,
            yaw,
            scale,
            basis: None,
            levels: near_levels(),
            mid_height: None,
            source: Source::Hand.name(),
            locked: false,
            tile: None,
        }
    }

    pub fn source(&self) -> Option<Source> {
        Source::parse(&self.source)
    }

    /// The level tile its position falls in, so the file it belongs in.
    pub fn level_tile(&self) -> (i64, i64) {
        crate::tile_of(self.at[0] as f64, self.at[1] as f64)
    }

    /// The order lines are kept in: baked by their tile and place, then the rest by id.
    fn order(&self) -> (u8, u8, i64, i64, i64, &str) {
        match self.tile {
            Some([x, y, n]) => (0, self.levels.iter().copied().min().unwrap_or(0), x, y, n, ""),
            None => (1, 0, 0, 0, 0, &self.id),
        }
    }

    /// Moves it, keeping its turn and scale; it then stands at `at` in every level.
    pub fn move_to(&mut self, at: [f32; 3]) {
        self.at = at;
        self.mid_height = None;
    }

    /// Turns it to `yaw`, dropping any exact basis it carried.
    pub fn turn_to(&mut self, yaw: f32) {
        self.yaw = yaw;
        self.basis = None;
    }

    /// Scales it, dropping any exact basis it carried.
    pub fn scale_to(&mut self, scale: f32) {
        self.scale = scale;
        self.basis = None;
    }
}

/// One file's instances.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct InstanceTile {
    pub x: i64,
    pub y: i64,
    pub instances: Vec<Instance>,
}

impl InstanceTile {
    pub fn new(x: i64, y: i64) -> Self {
        Self { x, y, instances: vec![] }
    }

    pub fn parse(x: i64, y: i64, text: &str) -> Result<Self, String> {
        let instances = text
            .lines()
            .enumerate()
            .filter(|(_, l)| !l.trim().is_empty())
            .map(|(k, l)| {
                serde_json::from_str::<Line>(l)
                    .map_err(|e| e.to_string())
                    .and_then(Line::instance)
                    .map_err(|e| format!("instances/{}.jsonl:{}: {e}", crate::tile_name(x, y), k + 1))
            })
            .collect::<Result<Vec<Instance>, _>>()?;
        Ok(Self { x, y, instances })
    }

    /// One line per instance, in the stable order, ending in a newline.
    pub fn to_text(&self) -> String {
        let mut sorted: Vec<&Instance> = self.instances.iter().collect();
        sorted.sort_by(|a, b| a.order().cmp(&b.order()));
        let mut out = String::with_capacity(sorted.len() * 110);
        for i in sorted {
            out.push_str(&serde_json::to_string(&Line::of(i)).expect("instance serialises"));
            out.push('\n');
        }
        out
    }

    pub fn get(&self, id: &str) -> Option<&Instance> {
        self.instances.iter().find(|i| i.id == id)
    }

    pub fn get_mut(&mut self, id: &str) -> Option<&mut Instance> {
        self.instances.iter_mut().find(|i| i.id == id)
    }

    /// Adds an instance; an error if its id is taken here or it stands in another tile.
    pub fn add(&mut self, instance: Instance) -> Result<(), String> {
        if self.get(&instance.id).is_some() {
            return Err(format!("instance {} already exists", instance.id));
        }
        if instance.level_tile() != (self.x, self.y) {
            return Err(format!("instance {} stands in tile {:?}, not {:?}", instance.id, instance.level_tile(), (self.x, self.y)));
        }
        self.instances.push(instance);
        Ok(())
    }

    pub fn remove(&mut self, id: &str) -> Option<Instance> {
        let k = self.instances.iter().position(|i| i.id == id)?;
        Some(self.instances.remove(k))
    }

    /// Locks or unlocks an instance; false when there's none with that id.
    pub fn lock(&mut self, id: &str, locked: bool) -> bool {
        self.get_mut(id).map(|i| i.locked = locked).is_some()
    }
}
